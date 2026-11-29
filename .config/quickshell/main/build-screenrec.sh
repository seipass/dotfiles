#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC="$DIR/hade-screenrec.c"
OUT="${1:-$DIR/hade-screenrec}"
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT

PROTO_COPY="/usr/share/wayland-protocols/staging/ext-image-copy-capture/ext-image-copy-capture-v1.xml"
PROTO_SRC="/usr/share/wayland-protocols/staging/ext-image-capture-source/ext-image-capture-source-v1.xml"
PROTO_TOP="/usr/share/wayland-protocols/staging/ext-foreign-toplevel-list/ext-foreign-toplevel-list-v1.xml"
PROTO_XDG="/usr/share/wayland-protocols/unstable/xdg-output/xdg-output-unstable-v1.xml"

for p in "$PROTO_COPY" "$PROTO_SRC" "$PROTO_TOP" "$PROTO_XDG"; do
    [[ -f "$p" ]] || { echo "Missing protocol XML: $p" >&2; exit 1; }
done

wayland-scanner client-header "$PROTO_TOP" "$BUILD/ext-foreign-toplevel-list-v1-client-protocol.h"
wayland-scanner private-code  "$PROTO_TOP" "$BUILD/ext-foreign-toplevel-list-v1-protocol.c"
wayland-scanner client-header "$PROTO_SRC" "$BUILD/ext-image-capture-source-v1-client-protocol.h"
wayland-scanner private-code  "$PROTO_SRC" "$BUILD/ext-image-capture-source-v1-protocol.c"
wayland-scanner client-header "$PROTO_COPY" "$BUILD/ext-image-copy-capture-v1-client-protocol.h"
wayland-scanner private-code  "$PROTO_COPY" "$BUILD/ext-image-copy-capture-v1-protocol.c"
wayland-scanner client-header "$PROTO_XDG" "$BUILD/xdg-output-unstable-v1-client-protocol.h"
wayland-scanner private-code  "$PROTO_XDG" "$BUILD/xdg-output-unstable-v1-protocol.c"

gcc -O2 -Wall -Wextra -I"$BUILD" \
    "$SRC" \
    "$BUILD/ext-foreign-toplevel-list-v1-protocol.c" \
    "$BUILD/ext-image-capture-source-v1-protocol.c" \
    "$BUILD/ext-image-copy-capture-v1-protocol.c" \
    "$BUILD/xdg-output-unstable-v1-protocol.c" \
    -lwayland-client -o "$OUT"

chmod +x "$OUT"
echo "Built $OUT"
