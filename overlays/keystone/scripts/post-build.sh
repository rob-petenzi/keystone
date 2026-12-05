#!/bin/sh
set -eu

TARGET_DIR="$1"
mkdir -p "$TARGET_DIR/usr/bin"
"$HOST_DIR/bin/riscv64-buildroot-linux-gnu-gcc" -O2 -static -Wall -Wextra \
    "$BR2_EXTERNAL_KEYSTONE_PATH/../../../scripts/m5_guest.c" \
    -o "$TARGET_DIR/usr/bin/m5"
