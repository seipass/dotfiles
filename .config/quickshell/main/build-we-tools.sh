#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT

echo "[1/3] Building hade-we-engine (C++20 / OpenGL 3.3 Core / EGL / Wayland / libmpv)..."
"$DIR/we-engine/build.sh"

echo "[2/3] Building QtWayland layer-shell integration plugin..."
cat <<'XML' > "$BUILD/wlr-layer-shell-unstable-v1.xml"
<?xml version="1.0" encoding="UTF-8"?>
<protocol name="wlr_layer_shell_unstable_v1">
  <interface name="zwlr_layer_shell_v1" version="4">
    <request name="get_layer_surface">
      <arg name="id" type="new_id" interface="zwlr_layer_surface_v1"/>
      <arg name="surface" type="object" interface="wl_surface"/>
      <arg name="output" type="object" interface="wl_output" allow-null="true"/>
      <arg name="layer" type="uint" enum="layer"/>
      <arg name="namespace" type="string"/>
    </request>
    <enum name="error">
      <entry name="role" value="0"/>
      <entry name="invalid_layer" value="1"/>
      <entry name="already_constructed" value="2"/>
    </enum>
    <enum name="layer">
      <entry name="background" value="0"/>
      <entry name="bottom" value="1"/>
      <entry name="top" value="2"/>
      <entry name="overlay" value="3"/>
    </enum>
    <request name="destroy" type="destructor" since="3"/>
  </interface>
  <interface name="zwlr_layer_surface_v1" version="4">
    <request name="set_size"><arg name="width" type="uint"/><arg name="height" type="uint"/></request>
    <request name="set_anchor"><arg name="anchor" type="uint" enum="anchor"/></request>
    <request name="set_exclusive_zone"><arg name="zone" type="int"/></request>
    <request name="set_margin">
      <arg name="top" type="int"/><arg name="right" type="int"/>
      <arg name="bottom" type="int"/><arg name="left" type="int"/>
    </request>
    <request name="set_keyboard_interactivity"><arg name="keyboard_interactivity" type="uint"/></request>
    <request name="get_popup"><arg name="popup" type="object" interface="xdg_popup"/></request>
    <request name="ack_configure"><arg name="serial" type="uint"/></request>
    <request name="destroy" type="destructor"/>
    <event name="configure">
      <arg name="serial" type="uint"/><arg name="width" type="uint"/><arg name="height" type="uint"/>
    </event>
    <event name="closed"/>
    <enum name="keyboard_interactivity">
      <entry name="none" value="0"/><entry name="exclusive" value="1"/><entry name="on_demand" value="2"/>
    </enum>
    <enum name="error">
      <entry name="invalid_surface_state" value="0"/><entry name="invalid_size" value="1"/>
      <entry name="invalid_anchor" value="2"/><entry name="invalid_keyboard_interactivity" value="3"/>
    </enum>
    <enum name="anchor" bitfield="true">
      <entry name="top" value="1"/><entry name="bottom" value="2"/>
      <entry name="left" value="4"/><entry name="right" value="8"/>
    </enum>
    <request name="set_layer" since="2"><arg name="layer" type="uint" enum="zwlr_layer_shell_v1.layer"/></request>
  </interface>
</protocol>
XML

XDG_XML="/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml"
wayland-scanner client-header "$XDG_XML" "$BUILD/xdg-shell-client-protocol.h"
wayland-scanner private-code  "$XDG_XML" "$BUILD/xdg-shell-protocol.c"
wayland-scanner client-header "$BUILD/wlr-layer-shell-unstable-v1.xml" "$BUILD/wlr-layer-shell-unstable-v1-client-protocol.h"
wayland-scanner private-code  "$BUILD/wlr-layer-shell-unstable-v1.xml" "$BUILD/wlr-layer-shell-unstable-v1-protocol.c"

gcc -O2 -fPIC -c "$BUILD/xdg-shell-protocol.c" -o "$BUILD/xdg-shell-protocol.o"
gcc -O2 -fPIC -c "$BUILD/wlr-layer-shell-unstable-v1-protocol.c" -o "$BUILD/wlr-layer-shell-protocol.o"

QT_VER="$(pkg-config --modversion Qt6WaylandClient)"
MOC="/usr/lib/qt6/moc"
[[ -x "$MOC" ]] || MOC="$(command -v moc)"

"$MOC" -I"$DIR" \
    -I"/usr/include/qt6/QtWaylandClient/$QT_VER" \
    -I"/usr/include/qt6/QtWaylandClient/$QT_VER/QtWaylandClient" \
    -I"/usr/include/qt6/QtWaylandGlobal/$QT_VER" \
    "$DIR/hade-layer-shell-plugin.cpp" -o "$BUILD/hade-layer-shell-plugin.moc"

mkdir -p "$DIR/qt-plugins/wayland-shell-integration"
g++ -O2 -std=c++20 -fPIC -shared \
    -I"$BUILD" -I"$DIR" \
    -I"/usr/include/qt6/QtWaylandClient/$QT_VER" \
    -I"/usr/include/qt6/QtWaylandClient/$QT_VER/QtWaylandClient" \
    -I"/usr/include/qt6/QtWaylandGlobal/$QT_VER" \
    -I"/usr/include/qt6/QtGui/$QT_VER" \
    -I"/usr/include/qt6/QtGui/$QT_VER/QtGui" \
    -I"/usr/include/qt6/QtCore/$QT_VER" \
    -I"/usr/include/qt6/QtCore/$QT_VER/QtCore" \
    "$DIR/hade-layer-shell-plugin.cpp" \
    "$BUILD/xdg-shell-protocol.o" \
    "$BUILD/wlr-layer-shell-protocol.o" \
    $(pkg-config --cflags --libs Qt6WaylandClient Qt6Gui Qt6Core wayland-client) \
    -o "$DIR/qt-plugins/wayland-shell-integration/libhade-layer-shell.so"
echo "  -> $DIR/qt-plugins/wayland-shell-integration/libhade-layer-shell.so"

echo "[3/3] Building hade-we-web (Qt6WebEngine)..."
g++ -O2 -std=c++20 -fPIC \
    "$DIR/hade-we-web.cpp" \
    $(pkg-config --cflags --libs Qt6WebEngineWidgets Qt6Gui Qt6Core) \
    -o "$DIR/hade-we-web"
chmod +x "$DIR/hade-we-web"
echo "  -> $DIR/hade-we-web"
echo "All Wallpaper Engine tools built successfully."
