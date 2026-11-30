#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
"""openbsd-vm: run static i386 OpenBSD programs on a real OpenBSD kernel.

    openbsd-vm.py CDISO PROGDIR [COMMAND...]

CDISO is an OpenBSD/i386 install CD image (cdXY.iso from an OpenBSD
mirror; OpenBSD is free software, so CI can get it). PROGDIR is a directory
of programs. The script boots the CD's installer kernel (bsd.rd) in
qemu-system-i386 with a serial console, picks the shell, mounts PROGDIR
(made into a second CD) on /mnt, and runs each COMMAND (default:
"/mnt/run.sh") in /tmp. /tmp is an empty MS-DOS file system on a hard
disk, which the installer of every release can mount and write: the RAM
disk has almost no free space, and OpenBSD 6.0 and later do not run
programs from an MS-DOS file system. It prints the console output and
exits with the status of the last command.

The boot loader has the PC screen and keyboard, not the serial line: the
script reads the text screen from the VGA memory through the QEMU monitor
and types "set tty com0" at the boot> prompt with the monitor's sendkey.
After that the loader reads the serial line, and the script types "boot"
there.

Needs qemu-system-i386, xorriso and mkfs.fat. KVM is used when /dev/kvm is there.
"""
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time

TIMEOUT = int(os.environ.get("OPENBSD_VM_TIMEOUT", "900"))
VERBOSE = os.environ.get("OPENBSD_VM_VERBOSE", "") != ""
# Commands for the kernel's configuration editor (boot -c), separated by
# ";". OpenBSD 5.6 and 5.7 panic on the MP table of QEMU: "disable mpbios".
UKC = os.environ.get("OPENBSD_VM_UKC", "")


def log(msg):
    """Write a progress message to standard error."""
    print("openbsd-vm: " + msg, file=sys.stderr, flush=True)


class Monitor:
    """The QEMU human monitor, on a Unix socket."""

    def __init__(self, path):
        """Connect to the monitor socket at path."""
        self.sock = socket.socket(socket.AF_UNIX)
        for _ in range(100):
            try:
                self.sock.connect(path)
                break
            except OSError:
                time.sleep(0.1)
        self.read_until_prompt()

    def read_until_prompt(self):
        """Read monitor output up to the next (qemu) prompt."""
        data = b""
        while not data.endswith(b"(qemu) "):
            chunk = self.sock.recv(65536)
            if not chunk:
                break
            data += chunk
        return data.decode("latin-1")

    def cmd(self, line):
        """Send one monitor command and return its output."""
        self.sock.sendall(line.encode() + b"\n")
        return self.read_until_prompt()

    def screen(self):
        """Return the PC text screen (80x25) as a string."""
        out = self.cmd("xp /2000hx 0xb8000")
        chars = []
        for word in re.findall(r"0x([0-9a-f]{4})", out.split("\n", 1)[1]):
            c = int(word, 16) & 0xFF
            chars.append(chr(c) if 32 <= c < 127 else " ")
        return "".join(chars)

    def type(self, text):
        """Type text on the PC keyboard."""
        names = {" ": "spc", "\n": "ret", "-": "minus", "/": "slash", ".": "dot"}
        for ch in text:
            self.cmd("sendkey " + names.get(ch, ch))
            time.sleep(0.05)


class Serial:
    """The guest's first serial port, on a Unix socket."""

    def __init__(self, path):
        """Connect to the serial socket at path."""
        self.sock = socket.socket(socket.AF_UNIX)
        for _ in range(100):
            try:
                self.sock.connect(path)
                break
            except OSError:
                time.sleep(0.1)
        self.sock.settimeout(1.0)
        self.buf = ""
        self.all = ""

    def poll(self):
        """Read what the guest has written; return False at end of file."""
        try:
            chunk = self.sock.recv(65536)
        except socket.timeout:
            return True
        if not chunk:
            return False
        text = chunk.decode("latin-1").replace("\r", "")
        self.buf += text
        self.all += text
        if VERBOSE:
            sys.stderr.write(text)
            sys.stderr.flush()
        return True

    def expect(self, pattern, deadline):
        """Wait for pattern (a regular expression) in the output; consume
        the output up to its end and return the match."""
        while time.time() < deadline:
            m = re.search(pattern, self.buf)
            if m:
                self.buf = self.buf[m.end():]
                return m
            if not self.poll():
                break
        raise TimeoutError("no %r on the console; last output:\n%s" % (pattern, self.all[-2000:]))

    def send(self, text):
        """Write text to the guest's serial line."""
        self.sock.sendall(text.encode())


def main():
    """Boot the CD, run the commands, and return their exit status."""
    if len(sys.argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    cdiso, progdir = sys.argv[1], sys.argv[2]
    commands = sys.argv[3:] or ["/mnt/run.sh"]
    work = tempfile.mkdtemp(prefix="openbsd-vm.")
    try:
        progiso = os.path.join(work, "progs.iso")
        subprocess.run(["xorriso", "-as", "mkisofs", "-quiet", "-R", "-o", progiso, progdir],
                       check=True)
        # A 64 MB disk with one FAT16 partition from 1 MB: OpenBSD calls
        # it wd0i.
        disk = os.path.join(work, "progs.img")
        with open(disk, "wb") as f:
            f.truncate(64 << 20)
            # The master boot record: one partition of type 6 (FAT16).
            entry = struct.pack("<B3sB3sII", 0, b"\xfe\xff\xff", 6, b"\xfe\xff\xff",
                                2048, (64 << 11) - 2048)
            f.seek(446)
            f.write(entry)
            f.seek(510)
            f.write(b"\x55\xaa")
        subprocess.run(["mkfs.fat", "-F", "16", "--offset", "2048", disk, str(63 << 10)],
                       check=True, stdout=subprocess.DEVNULL)
        mon_path = os.path.join(work, "mon")
        ser_path = os.path.join(work, "ser")
        qemu = ["qemu-system-i386", "-m", "256", "-display", "none", "-vga", "std",
                "-no-reboot", "-boot", "d",
                "-drive", "file=%s,format=raw,index=0" % disk,
                "-drive", "file=%s,media=cdrom,index=2,readonly=on" % cdiso,
                "-drive", "file=%s,media=cdrom,index=3,readonly=on" % progiso,
                "-monitor", "unix:%s,server=on,wait=off" % mon_path,
                "-chardev", "socket,id=s0,path=%s,server=on,wait=off" % ser_path,
                "-serial", "chardev:s0", "-net", "none"]
        if os.access("/dev/kvm", os.R_OK | os.W_OK):
            qemu += ["-accel", "kvm"]
        log("booting " + os.path.basename(cdiso))
        vm = subprocess.Popen(qemu)
        try:
            time.sleep(0.5)
            mon = Monitor(mon_path)
            ser = Serial(ser_path)
            deadline = time.time() + TIMEOUT
            # The boot loader's prompt, on the PC screen.
            while "boot>" not in mon.screen():
                if time.time() > deadline or vm.poll() is not None:
                    raise TimeoutError("no boot> prompt; screen:\n" + mon.screen())
                ser.poll()
                time.sleep(0.2)
            mon.type("set tty com0\n")
            # From here the boot loader reads the serial line.
            time.sleep(1)
            if UKC:
                # boot -c: the kernel's configuration editor, before the
                # devices attach.
                ser.send("boot -c\n")
                for line in UKC.split(";"):
                    ser.expect(r"UKC> $", deadline)
                    ser.send(line.strip() + "\n")
                ser.expect(r"UKC> $", deadline)
                ser.send("quit\n")
            else:
                ser.send("boot\n")
            # The installer asks what to do: the shell.
            ser.expect(r"\(S\)hell\? ", deadline)
            ser.send("s\n")
            ser.expect(r"# $", deadline)
            setup = ("cd /dev && (test -b wd0i || sh ./MAKEDEV wd0 >/dev/null 2>&1); "
                     "(test -b cd1a || sh ./MAKEDEV cd1 >/dev/null 2>&1); "
                     "cd / && mount -t cd9660 /dev/cd1a /mnt && "
                     "mount -t msdos /dev/wd0i /tmp && cd /tmp && echo MOUNTED\n")
            ser.send(setup)
            ser.expect(r"MOUNTED\n", deadline)
            status = 0
            for command in commands:
                ser.expect(r"# $", deadline)
                ser.send("%s; echo \"EXIT-STATUS=$?\"\n" % command)
                m = ser.expect(r"EXIT-STATUS=(\d+)\n", deadline)
                status = int(m.group(1))
            out = ser.all
            start = out.find("MOUNTED\n")
            sys.stdout.write(out[start + 8:] if start >= 0 else out)
            ser.send("halt -p\n")
            try:
                vm.wait(timeout=60)
            except subprocess.TimeoutExpired:
                pass
            return status
        finally:
            if vm.poll() is None:
                vm.kill()
                vm.wait()
    except TimeoutError as e:
        log(str(e))
        return 124
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
