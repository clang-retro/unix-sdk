# Running programs in Haiku

`tools/haiku-vm.py` starts Haiku in QEMU and runs shell commands in it
from the host. Use it to test programs in CI without a person.

## Get an image

Use an anyboot image of Haiku, for example a nightly image from
<https://download.haiku-os.org/nightly-images/>. Use the `x86_64` image
for x86_64 programs, and the `x86_gcc2h` image for 32-bit programs.

## Commands

| Command | What it does |
|---|---|
| `haiku-vm.py serve IMAGE [--files DIR] [--shots DIR] [--port N] [--memory MB] [--sound FILE.wav\|none]` | starts Haiku and waits for commands |
| `haiku-vm.py exec [--port N] COMMAND` | runs COMMAND in Haiku, writes its output and exits with its status |
| `haiku-vm.py shot [--port N] NAME` | writes a screenshot to `NAME.png` in the shots directory |
| `haiku-vm.py stop [--port N]` | stops QEMU |
| `haiku-vm.py run IMAGE SCRIPT [--files DIR] [--shots DIR]` | starts Haiku, runs the shell script SCRIPT, stops QEMU and exits with the status of the script |

The default port is 8765.

With `--sound`, the machine has an HD Audio sound card (`ich9-intel-hda`
and `hda-duplex`). With a file name, QEMU writes the output of the card
to that WAV file. QEMU's WAV driver has no input. With `none`, the card
plays to nothing and has an input that gives silence.

Note: Haiku gets no frames from the input of the HD Audio card of QEMU,
and a recording stops the output of the card too. Thus do not record in
the virtual machine.

## How it works

1. The tool starts QEMU with a copy of the image. QEMU uses KVM when
   `/dev/kvm` is available. Without KVM, the start takes some minutes.
2. The tool reads the serial output of Haiku. When the first-boot dialog
   shows, the tool pushes Enter to start the desktop.
3. The tool opens Terminal with the keyboard (through the Tracker
   windows) and types one command. This command gets a small agent from
   the host and starts it. On the 32-bit image (`x86_gcc2h`), the name
   `curl` is not on the `PATH` (the program is `/bin/curl-x86`). Thus the
   tool first makes the link `~/config/non-packaged/bin/curl`.
   If the agent does not start in 150 seconds, the tool writes the screen
   to `boot-N.png` in the `--shots` directory, closes the windows, and
   tries again (3 times at most), with longer pauses. Set
   `HAIKU_VM_DEBUG=1` to write each HTTP request to standard error.
4. The agent asks the host for jobs over HTTP. QEMU's user network gives
   the host the address `10.0.2.2`. The agent runs each job with `sh` and
   sends the output and the exit status back to the host.

In Haiku, a job can get files from the host:

    curl -sf -o prog http://10.0.2.2:8765/files/prog

The file comes from the `--files` directory. A job can also ask for a
screenshot:

    curl -s http://10.0.2.2:8765/shot/NAME

The host writes `NAME.png` into the `--shots` directory.

A job can also use the mouse (the PS/2 mouse of QEMU):

    curl -s http://10.0.2.2:8765/input/move/DX/DY
    curl -s http://10.0.2.2:8765/input/button/N

`move` moves the mouse by DX and DY (from -4096 to 4096). Haiku
accelerates the mouse, thus a program that must go to a point reads the
position (`get_mouse`) and moves again. `button` sets the buttons that
are held: bit 0 is the left button, bit 1 the right button and bit 2 the
middle button. `button/0` releases all buttons.

## Requirements

- `qemu-system-x86_64` (also for the 32-bit image) on the PATH.
- Python 3.
- QEMU 7.1 or later, which can write PNG screenshots.
