#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
"""Write unix98-xsh.txt, the reference list for measure.py.

The list has the interfaces and the headers of the Single UNIX
Specification, Version 2 (UNIX 98), System Interfaces and Headers (XSH).
The script reads the index page of the specification and the SYNOPSIS
section of the page of each interface from The Open Group's web site.

    python3 -I tools/completeness/fetch-unix98.py > unix98-xsh.txt

You do not usually run this script. The repository has the list.
"""
import concurrent.futures
import html
import re
import sys
import urllib.request

BASE = "https://pubs.opengroup.org/onlinepubs/7908799/"

# Index entries that are pages about a subject, not interfaces.
NOT_INTERFACES = {
    "compilation", "datatypes", "errors", "feature", "interfaces",
    "ipc", "realtime", "stdio", "STREAMS", "threads",
    # "exec" is the page for the execl() to execvp() family.
    "exec",
}


def fetch(path):
    """Get the page at BASE + path and return its text."""
    with urllib.request.urlopen(BASE + path, timeout=60) as r:
        return r.read().decode("latin-1")


# Errors in UNIX 98 that a later issue of the specification corrects.
# These interfaces use the headers of POSIX.1-2001 (Issue 6).
CORRECTIONS = {
    "wcrtomb": ["wchar.h"],
    "optarg": ["unistd.h"],
}


def synopsis_headers(name, page):
    """Return the headers that the SYNOPSIS of a page includes for NAME.

    A page can show more than one interface. The headers for NAME are the
    #include lines before the first line that declares NAME. If no line
    declares NAME, the headers are all of the #include lines.
    """
    if name in CORRECTIONS:
        return CORRECTIONS[name]
    if "SYNOPSIS" not in page:
        return []
    text = page.split("SYNOPSIS", 1)[1].split("DESCRIPTION", 1)[0]
    text = html.unescape(re.sub(r"<[^>]+>", "", text))
    headers = []
    for line in text.splitlines():
        m = re.match(r"\s*#include\s*<([^>]+)>", line)
        if m:
            headers.append(m.group(1))
        elif re.search(r"\b%s\b" % re.escape(name), line):
            return headers
    return headers


def main():
    """Read the index and the pages, and write the list to stdout."""
    index = fetch("xshix.html")
    entries = re.findall(r'<a href="xsh/([^"]*)\.html">([^<]*)</a>',
                         index, re.I)
    headers, names = [], []
    for page, text in entries:
        text = text.strip()
        if text.endswith(".h"):
            if text not in headers:
                headers.append(text)
        elif (re.fullmatch(r"\w+", text) and page == text
              and text not in NOT_INTERFACES and text not in names):
            names.append(text)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        pages = list(pool.map(lambda n: fetch("xsh/%s.html" % n), names))
    out = sys.stdout
    out.write(
        "# The interfaces of the Single UNIX Specification, Version 2 (UNIX 98),\n"
        "# System Interfaces and Headers (XSH), Issue 5.\n"
        "# Source: %sxshix.html\n"
        "# and the SYNOPSIS section of the page of each interface.\n"
        "#\n"
        "# Each line is \"i NAME HEADER...\" (an interface and the headers that\n"
        "# declare it) or \"h HEADER\" (a header).\n"
        "# tools/completeness/fetch-unix98.py writes this file again.\n" % BASE)
    for h in headers:
        out.write("h %s\n" % h)
    for name, page in zip(names, pages):
        out.write(" ".join(["i", name] + synopsis_headers(name, page)) + "\n")


if __name__ == "__main__":
    main()
