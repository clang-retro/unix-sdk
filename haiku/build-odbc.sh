#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build ODBC for Haiku: the unixODBC driver manager (with libltdl and
# libiconv) and SQLite from the HaikuPorts packages, and the SQLite 3
# ODBC driver (sqliteodbc), which HaikuPorts does not have, from its
# source.
#
#   haiku/build-odbc.sh SYSROOT OUT
#
#   SYSROOT   a sysroot from build-sysroot.sh for the same ARCH
#   ARCH      x86_64 (default) or x86 (32-bit)
#   BRANCH    the package repositories' branch: master (default)
#   WORK      directory for the downloads (default: ./build-odbc-$ARCH).
#             The script uses the files that are already there again.
#   CC        the C compiler (default: clang)
#
# OUT gets the shared libraries that a program needs at run time:
#
#   libodbc.so.2, libodbcinst.so.2   the driver manager
#   libltdl.so.7, libiconv.so.2      the libraries that it uses
#   libsqlite3.so.0                  SQLite
#   libsqlite3odbc.so                the driver
#
# Copy OUT to Haiku and set LIBRARY_PATH to it. A connection string
# names the driver by its path: "Driver=/path/libsqlite3odbc.so;
# Database=FILE". The installed system does not change.
#
# It needs curl and Python 3 with the "zstandard" module.
set -e
sysroot=${1:?usage: build-odbc.sh SYSROOT OUT}
out=${2:?usage: build-odbc.sh SYSROOT OUT}
ARCH=${ARCH:-x86_64}
BRANCH=${BRANCH:-master}
CC=${CC:-clang}
here=$(cd "$(dirname "$0")" && pwd)
hpkg="python3 -I $here/tools/hpkg.py"
SQLITEODBC=sqliteodbc-0.99991
SQLITEODBC_SHA256=4d94adb8d3cde1fa94a28aeb0dfcc7be73145bcdfcdf3d5e225434db31dc8a5c
case $ARCH in
x86_64) REPO_ARCH=x86_64 TRIPLE=x86_64-unknown-haiku SUFFIX= LIBDIR=lib ;;
x86) REPO_ARCH=x86_gcc2 TRIPLE=i586-pc-haiku SUFFIX=_x86 LIBDIR=lib/x86 ;;
*) echo "ARCH must be x86_64 or x86" >&2; exit 1 ;;
esac
WORK=${WORK:-$PWD/build-odbc-$ARCH}
BASE=https://eu.hpkg.haiku-os.org/haikuports/$BRANCH/$REPO_ARCH/current
mkdir -p "$out" "$WORK"
out=$(cd "$out" && pwd) WORK=$(cd "$WORK" && pwd) sysroot=$(cd "$sysroot" && pwd)

# The packages: the newest of each name in the repository index.
index=$WORK/haikuports.repo
[ -s "$index" ] || curl -fsSL -o "$index" "$BASE/repo"
set -- $($hpkg resolve "$index" unixodbc$SUFFIX unixodbc${SUFFIX}_devel sqlite$SUFFIX sqlite${SUFFIX}_devel \
  libtool${SUFFIX}_libltdl libiconv$SUFFIX)
ov=$WORK/files
rm -rf "$ov"
for p in "$@"; do
  [ -s "$WORK/$p" ] || curl -fsSL -o "$WORK/$p" "$BASE/packages/$p"
  $hpkg extract "$WORK/$p" "$ov"
done
# The headers of a secondary architecture are in develop/headers/x86.
inc=$ov/develop/headers
[ -d "$inc/x86" ] && [ "$ARCH" = x86 ] && inc="$inc/x86 -I$inc"

# The driver's source, checked against its SHA-256.
tarball=$WORK/$SQLITEODBC.tar.gz
[ -s "$tarball" ] || curl -fsSL -o "$tarball" "http://www.ch-werner.de/sqliteodbc/$SQLITEODBC.tar.gz"
if command -v sha256sum >/dev/null 2>&1; then
  echo "$SQLITEODBC_SHA256  $tarball" | sha256sum -c - >/dev/null
else
  echo "$SQLITEODBC_SHA256  $tarball" | shasum -a 256 -c - >/dev/null
fi
rm -rf "$WORK/$SQLITEODBC"
tar xzf "$tarball" -C "$WORK"

# The flags that the driver's configure script finds for unixODBC and
# SQLite 3.
flags="-DHAVE_UNIXODBC=1 -DHAVE_ODBCINSTEXT_H=1 -DHAVE_SQLLEN=1 -DHAVE_SQLULEN=1 -DHAVE_SQLSETPOSIROW=1"
flags="$flags -DHAVE_SQLWCHAR=1 -DHAVE_LONG_LONG=1 -DHAVE_USLEEP=1 -DHAVE_NANOSLEEP=1 -DHAVE_LOCALECONV=1"
flags="$flags -DHAVE_LOCALTIME_R=1 -DHAVE_GMTIME_R=1"
# As configure makes it by default: no SQL*W() functions. The driver
# manager changes the wide-character calls to UTF-8.
flags="$flags -DWITHOUT_WINTERFACE=1"
flags="$flags -DCOLATTRIBUTE_LAST_ARG_TYPE=SQLLEN_PTR -DSETSTMTOPTION_LAST_ARG_TYPE=SQLULEN"
for f in COLUMNTABLENAME COLUMNDATABASENAME COLUMNORIGINNAME LOADEXTENSION PREPAREV2 VFS CLOSEV2 \
  TABLECOLUMNMETADATA STRNICMP PROFILE; do
  flags="$flags -DHAVE_SQLITE3$f=1"
done
# shellcheck disable=SC2086
$CC --target=$TRIPLE --sysroot="$sysroot" -fuse-ld=lld -O2 -fPIC -shared -w $flags -DWITHOUT_SHELL=1 \
  -I$inc "$WORK/$SQLITEODBC/sqlite3odbc.c" "$ov/$LIBDIR/libsqlite3.so.0" "$ov/$LIBDIR/libodbcinst.so.2" \
  -Wl,-soname,libsqlite3odbc.so -o "$out/libsqlite3odbc.so"

# The run-time libraries, by the names that programs load.
for l in libodbc.so.2 libodbcinst.so.2 libsqlite3.so.0 libltdl.so.7 libiconv.so.2; do
  cp -L "$ov/$LIBDIR/$l" "$out/$l"
done
echo "ODBC for $TRIPLE in $out"
