#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
"""bsd-vm: run static BSD programs on a real BSD kernel in QEMU.

    bsd-vm.py SYSTEM MEDIA[,MEDIA2] PROGDIR [COMMAND...]

SYSTEM is one of the names in SYSTEMS below (for example netbsd-mipsel).
MEDIA is the installer kernel or CD image of that system (and MEDIA2 its
RAM disk, for some systems), from the BSD's own mirror (the BSDs are free software, so CI can get them). PROGDIR is a
directory of programs and a run.sh.

The script boots the installer in QEMU with a serial console, goes to its
shell, mounts a memory file system on /tmp, and sends each file of PROGDIR
over the serial line into /tmp: gzip-compressed, as printf commands of
the shell. gunzip checks each file. Then it runs each COMMAND
(default: "sh ./run.sh") in /tmp. It prints the console output of the
commands and exits with the status of the last command (124 on a
timeout).

This needs no disk image and no file system tools on the host: only QEMU
and the installer. Set BSD_VM_VERBOSE=1 to see all of the console.
"""
import gzip
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

TIMEOUT = int(os.environ.get("BSD_VM_TIMEOUT", "1800"))
# The longest printf line, and the number of lines sent together.
LINE = 200
BATCH = 4
VERBOSE = os.environ.get("BSD_VM_VERBOSE", "") != ""

# NetBSD's installer (sysinst): the language menu, then the main menu,
# whose "x" exits to the shell.
NETBSD_SYSINST = [
    (r"Installation messages in English.*?qqqj", "\n"),
    (r"Exit Install System", "x\n"),
]

# FreeBSD's installer (bsdinstall): the console type, then the first
# dialog, whose "Shell" button (S) gives the shell.
FREEBSD_BSDINSTALL = [
    (r"Console type \[vt100\]: ", "vt100\n"),
    (r"Live System", "S"),
]

# Each system: the QEMU command (MEDIA is put in for {media}), the steps to
# get from the boot to the installer's shell (a regular expression to wait
# for, and the text to send), and the command that gives a writable /tmp.
SYSTEMS = {
    # NetBSD/evbmips on the MIPS Malta board. QEMU does not set the PCI
    # interrupt routing that YAMON sets, so the USB controller and the
    # network card make the kernel stop: they are disabled (boot -c and
    # -nic none). The console is the serial line, thus QEMU gets no VGA
    # card (-vga none). The 4Kc has no FPU; NetBSD emulates it.
    "netbsd-mipsel": {
        "qemu": ["qemu-system-mipsel", "-M", "malta", "-cpu", "4Kc", "-m", "256",
                 "-nic", "none", "-vga", "none", "-kernel", "{media}", "-append", "-c"],
        "boot": [(r"uc> ", "disable uhci\n"), (r"uc> ", "quit\n")] + NETBSD_SYSINST,
        "tmp": "mount -t tmpfs tmpfs /tmp",
    },
    # NetBSD/virt68k (NetBSD 11 and later) on QEMU's virt machine (68040):
    # the GENERIC kernel and the installer's RAM disk.
    "netbsd-m68k": {
        "qemu": ["qemu-system-m68k", "-M", "virt", "-m", "256", "-kernel", "{media}",
                 "-initrd", "{media2}"],
        "boot": NETBSD_SYSINST,
        "tmp": "mount -t tmpfs tmpfs /tmp",
    },
    # FreeBSD/amd64 from the bootonly CD, with its loader.conf changed for
    # the serial console (see freebsd_serial_cd). The installer's shell
    # has a writable /tmp.
    "freebsd-x86_64": {
        "qemu": ["qemu-system-x86_64", "-m", "1024", "-cdrom", "{media}", "-nic", "none"],
        "kvm": True,
        # The uart driver keeps only 384 received bytes until the terminal
        # takes them: one line at a time.
        "batch": 1,
        "patch": "freebsd_serial_cd",
        "boot": FREEBSD_BSDINSTALL,
        "tmp": "true",
    },
    # NetBSD/amd64 from boot-com.iso, which has the serial console.
    "netbsd-x86_64": {
        "qemu": ["qemu-system-x86_64", "-m", "512", "-cdrom", "{media}", "-nic", "none"],
        "kvm": True,
        "boot": [(r"Terminal type.*?: $", "vt100\n")] + NETBSD_SYSINST,
        "tmp": "mount -t tmpfs tmpfs /tmp",
    },
}


def log(msg):
    """Write a progress message to standard error."""
    print("bsd-vm: " + msg, file=sys.stderr, flush=True)


class Serial:
    """The guest's first serial port, on a Unix socket."""

    def __init__(self, path, vm):
        """Connect to the serial socket at path, of the QEMU process vm."""
        self.vm = vm
        self.sock = socket.socket(socket.AF_UNIX)
        for _ in range(200):
            try:
                self.sock.connect(path)
                break
            except OSError:
                time.sleep(0.1)
        self.sock.settimeout(1.0)
        self.buf = ""
        self.all = ""
        # The number of printf lines sent before the guest answers.
        self.batch = BATCH

    def poll(self):
        """Read what the guest has written; return False at end of file."""
        try:
            chunk = self.sock.recv(65536)
        except socket.timeout:
            return self.vm.poll() is None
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
            m = re.search(pattern, self.buf, re.S)
            if m:
                self.buf = self.buf[m.end():]
                return m
            if not self.poll():
                break
        raise TimeoutError("no %r on the console; last output:\n%s" % (pattern, self.all[-2000:]))

    def send(self, data):
        """Write text or bytes to the guest's serial line."""
        if isinstance(data, str):
            data = data.encode("latin-1")
        self.sock.sendall(data)

    def shell(self, command, deadline):
        """Run a shell command; return its output and exit status."""
        mark = "%08x" % (int(time.time() * 1000) & 0xFFFFFFFF)
        line = "%s; echo \"EXIT-%s=$?\"" % (command, mark)
        self.send(line + "\n")
        m = self.expect(r"(.*?)EXIT-%s=(\d+)\n" % mark, deadline)
        out = m.group(1)
        # The terminal's echo of the command, if it is on.
        echo = out.find(line + "\n")
        if echo >= 0:
            out = out[echo + len(line) + 1:]
        return out, int(m.group(2))

    def upload(self, path, name, deadline):
        """Send the file at path to the guest as /tmp/name.

        The file goes gzip-compressed, as printf commands of the shell
        (a built-in command) of at most LINE characters each, which add to
        the file. Bytes that are not printable go as octal escapes. Only
        a few lines are sent before the shell says that it has done them,
        so that the terminal's input queue cannot fill: the serial line
        has no flow control, and a full queue loses bytes. The guest's
        cksum of the compressed file (if it has cksum) and gunzip must
        agree with ours; if not, the file is sent again (at most three
        times)."""
        data = gzip.compress(open(path, "rb").read(), 9)
        lines = printf_lines(data)
        want = "%d %d " % (posix_cksum(data), len(data))
        for attempt in range(3):
            self.send_lines(lines, name, len(data), deadline)
            # Some installers (NetBSD's RAM disks) have no cksum; then
            # gunzip's own check must do.
            out, status = self.shell("stty echo; cksum %s.gz || echo NO-CKSUM" % name, deadline)
            if want in out or "NO-CKSUM" in out:
                out, status = self.shell("rm -f %s; gunzip %s.gz && chmod +x %s" %
                                         (name, name, name), deadline)
                if status == 0:
                    return
            log("%s: damaged on the way; sending again:\n%s" % (name, out.strip()))
        raise TimeoutError("%s did not get to the guest" % name)

    def send_lines(self, lines, name, size, deadline):
        """Write the printf lines into /tmp/name.gz in the guest."""
        # A second shell reads the commands through a pipe: it is not
        # interactive, so it has no line editor (which can lose input that
        # comes fast) and writes no prompts. The batches start when this
        # shell has started and the terminal does not echo: on a slow CPU,
        # text that comes before this is echoed, and the echo can fill the
        # queue. A line editor (FreeBSD's sh) can drop text that comes
        # before the command starts, so the "echo READY" line is sent again
        # until the second shell answers. The quotes make the echo of the
        # line differ from its output.
        self.send("stty -echo; : >%s.gz; cat | sh\n" % name)
        while True:
            time.sleep(1)
            self.send("echo READY-''%s\n" % name)
            try:
                self.expect(r"READY-%s\n" % re.escape(name), min(deadline, time.time() + 10))
                break
            except TimeoutError:
                if time.time() >= deadline or self.vm.poll() is not None:
                    raise
        n = self.batch
        for i in range(0, len(lines), n):
            if i % (n * 100) == 0:
                log("%s: %d of %d bytes" % (name, i * size // len(lines), size))
            batch = lines[i:i + n]
            self.send("".join("printf '%s' >>%s.gz\n" % (line, name) for line in batch) +
                      "echo ACK-%d\n" % i)
            self.expect(r"ACK-%d\n" % i, deadline)
        # End of file (control-D) stops cat, and then the second shell.
        self.send("\x04")
        self.expect(r"# $", deadline)


def printf_lines(data):
    """Return the arguments of the printf commands that write data."""
    lines = []
    cur = ""
    escaped = False
    for byte in data:
        ch = chr(byte)
        if len(cur) + 4 > LINE:
            lines.append(cur)
            cur = ""
        # A digit after an octal escape is an escape too: some printf
        # commands read a fourth digit after "\0". printf takes a format
        # that starts with "-" as an option.
        if ch == "%":
            piece = "%%"
        elif (0x20 <= byte < 0x7F and ch not in "\\'" and not (escaped and ch in "01234567")
              and not (cur == "" and ch == "-")):
            piece = ch
        else:
            piece = "\\%03o" % byte
        escaped = piece.startswith("\\")
        cur += piece
    if cur:
        lines.append(cur)
    return lines


def posix_cksum(data):
    """Return the CRC of data that the POSIX cksum command prints."""
    crc = 0
    for byte in data:
        crc ^= byte << 24
        for _ in range(8):
            crc = ((crc << 1) ^ 0x04C11DB7) if crc & 0x80000000 else crc << 1
            crc &= 0xFFFFFFFF
    n = len(data)
    while n:
        crc ^= (n & 0xFF) << 24
        for _ in range(8):
            crc = ((crc << 1) ^ 0x04C11DB7) if crc & 0x80000000 else crc << 1
            crc &= 0xFFFFFFFF
        n >>= 8
    return ~crc & 0xFFFFFFFF


def freebsd_serial_cd(media, work):
    """Return a copy of the FreeBSD CD image media in work, with a loader.conf
    that selects the serial console and boots after 1 second.

    The new loader.conf has the same length as the old one and takes its
    place in the image, so the CD stays bootable without being made again.
    """
    data = bytearray(open(media, "rb").read())
    m = re.search(rb'vfs\.mountroot\.timeout="10"\n[^\0]*?loader_menu_multi_user_prompt="Installer"\n',
                  bytes(data))
    if not m:
        raise TimeoutError("no loader.conf in " + media)
    new = b'vfs.mountroot.timeout="10"\nconsole="comconsole"\nautoboot_delay="1"\n'
    old = m.group(0)
    new += b"#" * (len(old) - len(new) - 1) + b"\n"
    data[m.start():m.end()] = new
    path = os.path.join(work, os.path.basename(media))
    open(path, "wb").write(data)
    return path


def main():
    """Boot the installer, run the commands, and return their exit status."""
    if len(sys.argv) < 4 or sys.argv[1] not in SYSTEMS:
        print(__doc__, file=sys.stderr)
        print("systems: " + " ".join(sorted(SYSTEMS)), file=sys.stderr)
        return 2
    system = SYSTEMS[sys.argv[1]]
    media = [os.path.abspath(m) for m in sys.argv[2].split(",")]
    progdir = sys.argv[3]
    commands = sys.argv[4:] or ["sh ./run.sh"]
    work = tempfile.mkdtemp(prefix="bsd-vm.")
    try:
        ser_path = os.path.join(work, "ser")
        if "patch" in system:
            media[0] = globals()[system["patch"]](media[0], work)
        qemu = [a.replace("{media}", media[0]).replace("{media2}", media[-1])
                for a in system["qemu"]]
        # The host's KVM, if it can run the guest's CPU; else QEMU's own
        # emulation.
        if system.get("kvm") and os.access("/dev/kvm", os.R_OK | os.W_OK):
            qemu += ["-accel", "kvm"]
        qemu += ["-display", "none", "-monitor", "none", "-no-reboot",
                 "-chardev", "socket,id=s0,path=%s,server=on,wait=on" % ser_path,
                 "-serial", "chardev:s0"]
        log("booting %s from %s" % (sys.argv[1], os.path.basename(media[0])))
        vm = subprocess.Popen(qemu)
        try:
            ser = Serial(ser_path, vm)
            ser.batch = system.get("batch", ser.batch)
            deadline = time.time() + TIMEOUT
            for pattern, text in system["boot"]:
                ser.expect(pattern, deadline)
                time.sleep(0.5)
                ser.send(text)
            ser.expect(r"# $", deadline)
            out, status = ser.shell("%s && cd /tmp && echo MOUNTED" % system["tmp"], deadline)
            if "MOUNTED" not in out:
                raise TimeoutError("no writable /tmp:\n" + out)
            for name in sorted(os.listdir(progdir)):
                log("sending " + name)
                ser.upload(os.path.join(progdir, name), name, deadline)
            start = len(ser.all)
            status = 0
            for command in commands:
                log("running " + command)
                out, status = ser.shell(command, deadline)
                sys.stdout.write(out)
            sys.stdout.flush()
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
