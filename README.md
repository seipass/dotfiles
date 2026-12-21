<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hade-logo-dark.svg"/>
  <source media="(prefers-color-scheme: light)" srcset="assets/hade-logo-light.svg"/>
  <img src="assets/hade-logo.svg" alt="HaDE Logo" width="108"/>
</picture>

# HaDE — Windows 11 Edition (`win11`)

### **Hyprland that looks and feels like Windows 11 (24H2)**

*A translucent **Fluent Design System 2 / WinUI 3** desktop built from scratch in **Quickshell (Qt6 QML)**, **Python**, **C/C++**, and **Hyprland Lua** — zero `waybar`, zero `wl-clipboard`, zero external color generators.*

[![OS](https://img.shields.io/badge/Arch_Linux-1793D1?style=for-the-badge&logo=arch-linux&logoColor=white)](https://archlinux.org/)
[![WM](https://img.shields.io/badge/Hyprland_Lua-58E1FF?style=for-the-badge&logo=hyprland&logoColor=11151a)](https://github.com/hyprwm/Hyprland)
[![Shell](https://img.shields.io/badge/Quickshell-Qt6_QML-41CD52?style=for-the-badge&logo=qt&logoColor=white)](https://git.outfoxxed.me/quickshell/quickshell)
[![Design](https://img.shields.io/badge/Fluent_2-WinUI_3-60cdff?style=for-the-badge&logoColor=11151a)](#highlights)
[![License](https://img.shields.io/badge/License-MIT-e1e5ea?style=for-the-badge)](LICENSE)

[Gallery](#gallery) · [Highlights](#highlights) · [Installation](#installation) · [Keybindings](#keybindings) · [IPC](#ipc) · [Directory Structure](#directory-structure)

<br/>

<img src="screenshots/01-desktop.png" alt="Windows 11 Fluent Desktop on Hyprland" width="100%"/>

*Arch Linux + Hyprland + Quickshell — Translucent Acrylic taskbar with Fluent 2 Weather widget, centered Start / Search / Task View / pinned apps, desktop icons, IME indicator, and system tray.*

> **Heads-up:** It's still Hyprland underneath, so windows tile by default unless you add floating rules in `~/.config/hypr/hyprland.lua`. UI strings in the `win11` branch are currently **Japanese-only** (`設定`, `検索`, `通知`, etc.).

</div>

---

## Gallery

<table>
  <tr>
    <td width="58%" align="center" valign="top">
      <img src="screenshots/02-start-menu.png" alt="Windows 11 Start Menu" width="100%"/>
      <br/>
      <b>Start Menu & Search (<code>Super</code> / <code>Super + Space</code>)</b><br/>
      <sub>Acrylic Start menu with pinned apps, recommended recent files, app/command search, user profile, and power menu.</sub>
    </td>
    <td width="42%" align="center" valign="top">
      <img src="screenshots/03-notification-center.png" alt="Notification Center and Calendar" width="100%"/>
      <br/>
      <b>Notification Center & Calendar (<code>Super + N</code>)</b><br/>
      <sub>Grouped notifications, Do Not Disturb toggle, monthly calendar, and Focus session timer.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="screenshots/04-quick-settings.png" alt="Quick Settings and Media Controls" height="420"/>
      <br/>
      <b>Quick Settings & Media Controls (<code>Super + A</code>)</b><br/>
      <sub>MPRIS media card, Ethernet/Wi-Fi, Bluetooth, Night Light, Do Not Disturb, Caffeine, Snipping Tool, and PipeWire volume slider.</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="screenshots/05-emoji-clipboard.png" alt="Emoji, Kaomoji, Symbols and Clipboard Panel" height="420"/>
      <br/>
      <b>Emoji & Clipboard Panel (<code>Super + .</code> / <code>Super + V</code>)</b><br/>
      <sub>Windows 11-style Emoji, Kaomoji, Symbols, and Wayland image/text clipboard history powered by pure-Python <code>ext_data_control_v1</code>.</sub>
    </td>
  </tr>
</table>

---

## Highlights

### Authentic Fluent 2 / WinUI 3 Visuals & Motion
- **True Acrylic Backdrop Blur**: Paired with Hyprland's Gaussian blur + noise (`win11-acrylic` layer rule) and translucent surface tokens in [`Theme.js`](.config/quickshell/main/Theme.js) (zero opaque slabs over Acrylic).
- **144Hz VSync Motion Engine**: Smooth exponential deceleration / crisp acceleration curves in [`Win11Motion.qml`](.config/quickshell/main/Win11Motion.qml) and [`hyprland.lua`](.config/hypr/hyprland.lua) (`win11Decel`, `win11Accel`, `win11Standard`) with zero bounce and edge-clipped flyouts.
- **Segoe Fluent Icons & Windows Typography**: Native glyph rendering via [`FluentIcon.qml`](.config/quickshell/main/FluentIcon.qml) and `Yu Gothic UI` / `Segoe UI Variable` type ramp.

### Windows 11 Shell Components (`Quickshell`)
- **Taskbar ([`Win11Taskbar.qml`](.config/quickshell/main/Win11Taskbar.qml))**: Centered Start button, Search pill, Task View, drag-reorderable pinned & running apps, live hover window previews, authentic Jump List context menus, left-aligned Fluent 2 Weather widget, Fcitx5 IME indicator, tray overflow, and clock/date.
- **Start Menu & Inline Tools ([`Launcher.qml`](.config/quickshell/main/Launcher.qml), [`launcher-tools.py`](.config/quickshell/main/launcher-tools.py))**: Pinned apps grid, Recommended recent files, fuzzy search, and inline `/` commands (`/calc`, `/time`, `/color`, `/qr`, `/weather`, `/web`).
- **Quick Settings ([`Win11QuickSettings.qml`](.config/quickshell/main/Win11QuickSettings.qml))**: Ethernet/Wi-Fi, Bluetooth, Night Light shader (`nightlight.frag`), Do Not Disturb, Caffeine, Snipping Tool shortcut, PipeWire volume slider, and MPRIS media card.
- **Notification Center & Calendar ([`Win11NotificationCenter.qml`](.config/quickshell/main/Win11NotificationCenter.qml))**: Grouped notification history, DND toggle, monthly calendar, and Focus timer.
- **Widgets Board, Task View & Alt+Tab**: Fluent 2 hourly weather & widgets board ([`Win11WidgetsBoard.qml`](.config/quickshell/main/Win11WidgetsBoard.qml)), workspace overview clipped above the taskbar ([`WorkspaceOverview.qml`](.config/quickshell/main/WorkspaceOverview.qml)), and live window switcher ([`Win11AltTab.qml`](.config/quickshell/main/Win11AltTab.qml)).
- **Clipboard & Emoji Panel ([`ClipboardPopup.qml`](.config/quickshell/main/ClipboardPopup.qml), [`clipboard-daemon.py`](.config/quickshell/main/clipboard-daemon.py))**: Pure-Python Wayland `ext_data_control_v1` (with `zwlr_data_control_manager_v1` fallback) capturing text & images (`PNG`, `WebP`, `JPEG`, `GIF`, `BMP`) alongside Emoji, Kaomoji, and Symbols — **no `wl-clipboard` or `cliphist` needed**.
- **Snipping Tool & Native Screen Recorder ([`CaptureOverlay.qml`](.config/quickshell/main/CaptureOverlay.qml), [`hade-screenrec.c`](.config/quickshell/main/hade-screenrec.c))**: Region/window/fullscreen capture with annotations and native Wayland screen recording.
- **Desktop Icons & Native Wallpaper Engine Runtime ([`DesktopIcons.qml`](.config/quickshell/main/DesktopIcons.qml), [`we-engine/`](.config/quickshell/main/we-engine))**: Desktop icons with Windows-style context menu, plus a native single-process OpenGL/EGL/libmpv Wallpaper Engine host (`hade-we-engine`) supporting scene, video, and web wallpapers.
- **Unified Settings ([`SettingsWindow.qml`](.config/quickshell/main/SettingsWindow.qml)) & Afterglow SDDM Theme**: Windows 11 Mica-styled Settings window (Wi-Fi, Bluetooth, Sound, Personalization/Wallpapers, Maintenance, About) and matching Qt6 SDDM theme at [`.local/share/sddm/themes/afterglow`](.local/share/sddm/themes/afterglow).

---

## Installation

### 1. Install Dependencies (Arch Linux)

**Core stack**:

```bash
sudo pacman -S --needed \
  hyprland quickshell kitty pipewire wireplumber \
  networkmanager network-manager-applet bluez-utils \
  qt6ct qt6-declarative qt6-svg qt6-5compat \
  xdg-desktop-portal xdg-desktop-portal-hyprland xdg-desktop-portal-gtk \
  python python-dbus glib2 curl grim ffmpeg wayland-protocols gcc htop dolphin wofi \
  breeze-icons adwaita-icon-theme noto-fonts-cjk noto-fonts-emoji
```

**Optional packages** (Wallpaper Engine native runtime, IME, media/brightness, OCR, SDDM):

```bash
sudo pacman -S --needed \
  libepoxy mpv lz4 libpng libjpeg-turbo libwebp yyjson \
  fcitx5 fcitx5-mozc \
  playerctl ddcutil brightnessctl pavucontrol \
  tesseract tesseract-data-eng pacman-contrib sddm
```

**Recommended Windows 11 Fonts** (for authentic Fluent icons and typography):
- **`Segoe Fluent Icons`** — required for taskbar, Quick Settings, Notification Center, and Settings icons (`FluentIcon.qml`).
- **`Yu Gothic UI`** / **`Segoe UI Variable`** — primary UI fonts (`Theme.js` falls back to `Noto Sans CJK JP` if absent).
- **`Segoe UI Emoji`** — optional (falls back to `Noto Color Emoji`).

> Copy your licensed Windows 11 `.ttf` font files into `~/.local/share/fonts/` and run `fc-cache -fv`.

### 2. Clone the `win11` Branch & Install

```bash
git clone -b win11 https://github.com/seipass/dotfiles.git ~/dotfiles
cd ~/dotfiles

./install.sh --dry-run   # preview every action safely first
./install.sh             # backs up existing configs to ~/.local/state/dotfiles-backup-*
```

Installer options:
- `./install.sh --copy` — copy configs into `$HOME` (default; creates backups if files exist)
- `./install.sh --link` — symlink configs from the repo instead of copying
- `./install.sh --with-sddm` — also install the Afterglow SDDM theme into `/usr/share/sddm/themes/afterglow`
- `./install.sh --dry-run` — print all planned actions without modifying any files

To enable the SDDM theme after running `--with-sddm`, add `/etc/sddm.conf.d/afterglow.conf`:

```ini
[Theme]
Current=afterglow
```

### 3. Post-Install Adjustments
1. **Monitor Layout**: Edit `hl.monitor(...)` outputs (`DP-3`, `HDMI-A-1`, `DP-2`) in `~/.config/hypr/hyprland.lua` to match `hyprctl monitors`.
2. **Keyboard Layout**: Update `kb_layout = "jp"` in `~/.config/hypr/hyprland.lua` if you use another layout (e.g. `"us"`).
3. **Optional User Services**: `install.sh` deploys `hade-ocr.service` and `hade-streamdeck.service` to `~/.config/systemd/user/`. Enable them only if you use local OCR or an Elgato Stream Deck MK.2:
   ```bash
   systemctl --user daemon-reload
   systemctl --user enable --now hade-ocr.service
   systemctl --user enable --now hade-streamdeck.service
   ```

---

## Keybindings

Defined in [`.config/hypr/hyprland.lua`](.config/hypr/hyprland.lua):

| Keybind | Action |
| :--- | :--- |
| `Super` (tap) / `Super + Space` | Toggle Start Menu / Launcher |
| `Super + A` | Toggle Quick Settings |
| `Super + N` | Toggle Notification Center & Calendar |
| `Super + W` | Toggle Widgets Board |
| `Super + I` | Open Settings (`設定`) |
| `Super + Tab` | Toggle Task View (Workspace Overview) |
| `Alt + Tab` / `Alt + Shift + Tab` | Cycle Windows (`Win11AltTab`) |
| `Super + V` | Toggle Clipboard History (Text & Images) |
| `Super + .` | Open Emoji, Kaomoji & Symbols Panel |
| `Super + Shift + S` | Open Snipping Tool (`CaptureOverlay.qml`) |
| `Super + Shift + R` | Toggle Native Wayland Screen Recording |
| `Super + Return` | Launch `kitty` |
| `Super + E` | Open File Manager (`dolphin`) |
| `Super + R` | Open `wofi` |
| `Super + Q` / `Super + C` | Close active window (`Super + Shift + Q` to force kill) |
| `Super + F` / `Super + Shift + V` | Toggle fullscreen / toggle floating |
| `Super + P` / `Super + J` | Pseudo-tile / toggle split |
| `Super + S` / `Super + Alt + S` | Toggle / move window to scratchpad (`special:magic`) |
| `Super + Arrows` | Move window focus |
| `Super + [0-9]` / `Shift + [0-9]` | Switch to / move window to workspace `1–10` |
| `Super + LMB` / `Super + RMB` | Drag / resize windows |
| `XF86Audio*` / `XF86MonBrightness*` | PipeWire volume (`wpctl`), backlight (`brightnessctl`), media (`playerctl`) |

---

## IPC

Control the running shell via Quickshell IPC:

```bash
qs ipc --config main call launcher toggle
qs ipc --config main call win11 quickSettings
qs ipc --config main call win11 notifications
qs ipc --config main call win11 widgets
qs ipc --config main call win11 closeAll
qs ipc --config main call clipboard toggle
qs ipc --config main call clipboard openEmoji
qs ipc --config main call overview toggle
qs ipc --config main call alttab next
qs ipc --config main call capture screenshot
qs ipc --config main call capture toggleRecord
qs ipc --config main call settings open
qs ipc --config main call palette select blue          # auto | blue | pink | green
```

---

## Directory Structure

```text
.
├── .config/
│   ├── environment.d/         # Qt6, Wayland, cursor & IME session env
│   ├── fcitx5/conf/classicui.conf
│   ├── gtk-3.0/               # gtk.css, settings.ini, shell-palette.css
│   ├── gtk-4.0/               # gtk.css, settings.ini, shell-palette.css
│   ├── hypr/                  # hyprland.lua (Win11 blur, curves, binds), generated-accent
│   ├── kdeglobals             # KDE/Dolphin color scheme
│   ├── kitty/                 # kitty.conf, shell-palette.conf
│   ├── qt6ct/                 # qt6ct.conf, colors/shell-live.conf, qss/shell-live.qss
│   ├── quickshell/main/       # Win11 Fluent QML shell, Polkit, capture, we-engine & helpers
│   ├── systemd/user/          # Optional hade-ocr & hade-streamdeck user services
│   ├── user-dirs.dirs
│   └── user-dirs.locale
├── .local/share/
│   ├── color-schemes/         # ShellLive.colors
│   ├── fcitx5/themes/         # caelestia-shell & shell-live Fcitx5 themes
│   └── sddm/themes/afterglow/ # Qt6 SDDM theme & theme.conf
├── assets/                    # HaDE brand logo mark & app icon (SVG)
├── screenshots/               # Windows 11 edition showcase captures
├── install.sh                 # Backup-safe installer (--copy / --link / --with-sddm)
├── LICENSE
└── README.md
```

---

## Credits & Licensing

- **HaDE** original QML, Lua, C/C++, Python, and shell scripts are licensed under the **[MIT License](LICENSE)**.
- **`Doto.ttf`**: SIL Open Font License 1.1 — The Doto Project Authors ([`Doto-OFL.txt`](.config/quickshell/main/fonts/Doto-OFL.txt)).
- **`GoogleSansFlex.ttf`**: SIL Open Font License 1.1 — The Google Sans Flex Authors ([`OFL.txt`](.config/quickshell/main/fonts/OFL.txt)).
- **`codex-badge.svg`**: Mozilla Public License 2.0 ([`codex-badge-LICENSE`](.config/quickshell/main/codex-badge-LICENSE)).
- **`launcher-data/`**: Bundled emoji dataset & pure-Python QR encoder ([`emoji-LICENSE`](.config/quickshell/main/launcher-data/emoji-LICENSE), [`qrcode-LICENSE`](.config/quickshell/main/launcher-data/qrcode-LICENSE)).
