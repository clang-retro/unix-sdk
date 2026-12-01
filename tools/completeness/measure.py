#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
"""Measure the completeness of a sysroot against UNIX 98 (SUSv2 XSH).

For each interface in unix98-xsh.txt, the script compiles and links a
small program that includes the headers of the interface and uses the
address of the interface. The interface is present if the link is
successful (or if the headers define it as a macro). For each header,
the script compiles a program that includes only that header.

    python3 -I tools/completeness/measure.py \\
      --cc "clang --target=mips64-sgi-irix6.5 -mabi=n32 --sysroot=S -static"

Options:
    --cc CMD        the compiler and its flags (required)
    --ref FILE      the reference list (default: unix98-xsh.txt here)
    --jobs N        the number of compilers that run at the same time
    --missing       also write the names of the missing interfaces
    --markdown      write a table for docs/completeness.md
"""
import argparse
import collections
import concurrent.futures
import os
import shlex
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))

# <regexp.h> needs these macros before the #include line.
REGEXP_PRELUDE = """\
#define INIT register char *sp = instring;
#define GETC() (*sp++)
#define PEEKC() (*sp)
#define UNGETC(c) (--sp)
#define RETURN(c) return c;
#define ERROR(c) return 0;
"""


def read_reference(path):
    """Read the reference list. Return (headers, [(name, headers)])."""
    headers, interfaces = [], []
    with open(path) as f:
        for line in f:
            words = line.split()
            if not words or words[0].startswith("#"):
                continue
            if words[0] == "h":
                headers.append(words[1])
            elif words[0] == "i":
                interfaces.append((words[1], words[2:]))
    return headers, interfaces


def includes(headers):
    """Return the C text that includes the headers."""
    text = "#define _XOPEN_SOURCE 500\n"
    for h in headers:
        if h == "regexp.h":
            text += REGEXP_PRELUDE
        text += "#include <%s>\n" % h
    return text


def interface_program(name, headers):
    """Return a C program that uses the interface NAME."""
    text = includes(headers)
    if not headers:
        # environ has no header in UNIX 98.
        text += "extern char **%s;\n" % name
    text += ("#ifndef %s\n"
             "void *volatile completeness_ref = (void *)&%s;\n"
             "#endif\n" % (name, name))
    return text + "int main(void) { return 0; }\n"


def header_program(header):
    """Return a C program that includes only HEADER."""
    return includes([header]) + "int main(void) { return 0; }\n"


def builds(cc, program, work, tag):
    """Compile and link PROGRAM with CC. Return True if it is successful."""
    src = os.path.join(work, tag + ".c")
    with open(src, "w") as f:
        f.write(program)
    cmd = cc + ["-O0", "-w", src, "-o", os.path.join(work, tag + ".out")]
    r = subprocess.run(cmd, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL)
    return r.returncode == 0


def percent(n, total):
    """Return n / total as a whole percentage, rounded down."""
    return 100 * n // total if total else 0


def main():
    """Parse the options, do the tests and write the results."""
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--cc", required=True)
    p.add_argument("--ref", default=os.path.join(HERE, "unix98-xsh.txt"))
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    p.add_argument("--missing", action="store_true")
    p.add_argument("--markdown", action="store_true")
    args = p.parse_args()
    cc = shlex.split(args.cc)
    headers, interfaces = read_reference(args.ref)

    with tempfile.TemporaryDirectory() as work, \
            concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        if not builds(cc, "int main(void) { return 0; }\n", work, "empty"):
            sys.exit("measure.py: the compiler cannot link an empty program")
        hres = list(pool.map(
            lambda i: builds(cc, header_program(headers[i]), work, "h%d" % i),
            range(len(headers))))
        ires = list(pool.map(
            lambda i: builds(cc, interface_program(*interfaces[i]), work,
                             "i%d" % i),
            range(len(interfaces))))

    # Put each interface in the group of its last header (the first
    # headers are usually <sys/types.h> and the like).
    groups = collections.OrderedDict()
    for (name, hs), ok in zip(interfaces, ires):
        g = groups.setdefault(hs[-1] if hs else "(none)", [0, 0, []])
        g[1] += 1
        if ok:
            g[0] += 1
        else:
            g[2].append(name)

    nh, ni = sum(hres), sum(ires)
    print("Interfaces: %d of %d (%d%%)" % (ni, len(interfaces),
                                         percent(ni, len(interfaces))))
    print("Headers:    %d of %d (%d%%)" % (nh, len(headers),
                                         percent(nh, len(headers))))
    if args.markdown:
        print()
        print("| Header | Interfaces | Present | % |")
        print("|---|---|---|---|")
        for g in sorted(groups):
            ok, total, _ = groups[g]
            print("| `%s` | %d | %d | %d |" % (g, total, ok,
                                              percent(ok, total)))
    if args.missing:
        print()
        print("Missing headers: " +
              " ".join(h for h, ok in zip(headers, hres) if not ok))
        for g in sorted(groups):
            if groups[g][2]:
                print("Missing from %s: %s" % (g, " ".join(groups[g][2])))


if __name__ == "__main__":
    main()
