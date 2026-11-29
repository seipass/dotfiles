#!/usr/bin/env python3
"""Generate shell colour tokens for the running QML palette."""
import colorsys
import hashlib
import json
import re
import sys
import os
from pathlib import Path
import subprocess
import tempfile

mode = sys.argv[1]
sync_desktop = "--sync-desktop" in sys.argv[2:]
extra_args = [arg for arg in sys.argv[2:] if arg != "--sync-desktop"]
seed = extra_args[0] if extra_args else ""
presets = {"blue": "#a9c7ff", "green": "#a6d0a0", "pink": "#ffb0ca"}
if mode == "auto":
    seed = seed if re.fullmatch(r"#[0-9a-fA-F]{6}", seed) else presets["pink"]
else:
    seed = presets.get(mode, presets["pink"])

if mode == "pink":
    colors = {
        "surface": "#191114", "surfaceContainer": "#261d20",
        "surfaceContainerHigh": "#31282a", "primary": "#ffb0ca",
        "primaryContainer": "#6f334a", "onPrimary": "#541d34",
        "onSurface": "#efdfe2", "onSurfaceVariant": "#d5c2c6",
        "outlineVariant": "#514347",
    }
else:
    rgb = tuple(int(seed[i:i+2], 16) / 255 for i in (1, 3, 5))
    hue, lightness, saturation = colorsys.rgb_to_hls(*rgb)
    saturation = max(0.28, min(0.70, saturation))

    def tone(light, sat):
        values = colorsys.hls_to_rgb(hue, light, sat)
        return "#" + "".join(f"{round(c * 255):02x}" for c in values)

    colors = {
        "surface": tone(0.085, 0.20),
        "surfaceContainer": tone(0.13, 0.17),
        "surfaceContainerHigh": tone(0.18, 0.16),
        "primary": tone(0.80, saturation),
        "primaryContainer": tone(0.32, saturation * 0.75),
        "onPrimary": tone(0.16, saturation * 0.75),
        "onSurface": tone(0.90, 0.18),
        "onSurfaceVariant": tone(0.77, 0.16),
        "outlineVariant": tone(0.29, 0.13),
    }

def update(path, text):
    if path.exists() and path.read_text() == text:
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as file:
        file.write(text)
    os.replace(file.name, path)
    return True


def run(*args):
    try:
        subprocess.run(args, timeout=3, check=True, stdout=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr)


def build_fcitx5_theme(c, name="Shell Live", description="Borderless Material 3 Expressive theme matching HaDE"):
    theme_conf = f"""[Metadata]
Name={name}
Name[ja]={name}
Version=2
Author=HaDE
Description={description}
ScaleWithDPI=True

[InputPanel]
NormalColor={c['onSurface']}
HighlightCandidateColor={c['onSurface']}
CandidateLabelColor={c['onSurfaceVariant']}
HighlightCandidateLabelColor={c['primary']}
LabelTextSizeFactor=88
CandidateCommentColor={c['onSurfaceVariant']}
HighlightCandidateCommentColor={c['onSurfaceVariant']}
CommentTextSizeFactor=86
HighlightColor={c['onPrimary']}
HighlightBackgroundColor={c['primary']}
FullWidthHighlight=True
PageButtonAlignment=Last Candidate

[InputPanel/TextMargin]
Left=14
Right=14
Top=6
Bottom=6

[InputPanel/ContentMargin]
Left=8
Right=8
Top=8
Bottom=8

[InputPanel/ShadowMargin]
Left=0
Right=0
Top=0
Bottom=0

[InputPanel/Background]
Image=background.svg
Color={c['surfaceContainerHigh']}
BorderColor={c['surfaceContainerHigh']}
BorderWidth=0

[InputPanel/Background/Margin]
Left=20
Right=20
Top=20
Bottom=20

[InputPanel/Highlight]
Image=highlight.svg
Color={c['primaryContainer']}

[InputPanel/Highlight/Margin]
Left=14
Right=14
Top=14
Bottom=14

[InputPanel/Highlight/HighlightClickMargin]
Left=0
Right=0
Top=0
Bottom=0

[InputPanel/PrevPage]
Image=prev.svg

[InputPanel/PrevPage/ClickMargin]
Left=6
Right=6
Top=4
Bottom=4

[InputPanel/NextPage]
Image=next.svg

[InputPanel/NextPage/ClickMargin]
Left=6
Right=6
Top=4
Bottom=4

[Menu]
NormalColor={c['onSurface']}
HighlightCandidateColor={c['onSurface']}
Spacing=2

[Menu/Background]
Image=background.svg
Color={c['surfaceContainerHigh']}
BorderColor={c['surfaceContainerHigh']}
BorderWidth=0

[Menu/Background/Margin]
Left=20
Right=20
Top=20
Bottom=20

[Menu/ContentMargin]
Left=8
Right=8
Top=8
Bottom=8

[Menu/Highlight]
Image=highlight.svg
Color={c['primaryContainer']}

[Menu/Highlight/Margin]
Left=14
Right=14
Top=14
Bottom=14

[Menu/CheckBox]
Image=check.svg

[Menu/SubMenu]
Image=next.svg

[Menu/TextMargin]
Left=12
Right=12
Top=6
Bottom=6

[Menu/Separator]
Color={c['outlineVariant']}
"""
    background_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">\n'
        f'  <rect x="0" y="0" width="64" height="64" rx="20" ry="20" fill="{c["surfaceContainerHigh"]}"/>\n'
        "</svg>\n"
    )
    highlight_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48">\n'
        f'  <rect x="0" y="0" width="48" height="48" rx="14" ry="14" fill="{c["primaryContainer"]}"/>\n'
        "</svg>\n"
    )
    prev_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">\n'
        f'  <path d="M10 3.75 5.75 8 10 12.25" fill="none" stroke="{c["onSurfaceVariant"]}" '
        'stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>\n'
        "</svg>\n"
    )
    next_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">\n'
        f'  <path d="M6 3.75 10.25 8 6 12.25" fill="none" stroke="{c["onSurfaceVariant"]}" '
        'stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>\n'
        "</svg>\n"
    )
    check_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">\n'
        f'  <path d="M3.2 8.4 6.5 11.6 12.8 4.8" fill="none" stroke="{c["primary"]}" '
        'stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>\n'
        "</svg>\n"
    )
    return {
        "theme.conf": theme_conf,
        "background.svg": background_svg,
        "highlight.svg": highlight_svg,
        "prev.svg": prev_svg,
        "next.svg": next_svg,
        "check.svg": check_svg,
    }


if sync_desktop:
    home = Path.home()
    try:
        accent = colors["primary"][1:]
        update(home / ".config/hypr/generated-accent", accent + "\n")
        run("hyprctl", "eval", f'hl.config({{general={{col={{active_border="rgba({accent}ff)"}}}}}})')
        kitty = home / ".config/kitty"
        kitty_tokens = {
            "background": "surface", "foreground": "onSurface",
            "cursor": "primary", "cursor_text_color": "onPrimary",
            "selection_background": "primaryContainer", "selection_foreground": "onSurface",
            "url_color": "primary", "active_border_color": "primary",
            "inactive_border_color": "outlineVariant", "tab_bar_background": "surfaceContainer",
            "active_tab_background": "primary", "active_tab_foreground": "onPrimary",
            "inactive_tab_background": "surfaceContainerHigh", "inactive_tab_foreground": "onSurfaceVariant",
            "color0": "surfaceContainer", "color5": "primary", "color7": "onSurfaceVariant",
            "color13": "primary", "color15": "onSurface",
        }
        kitty_palette = "".join(f"{key} {colors[token]}\n" for key, token in kitty_tokens.items())
        if update(kitty / "shell-palette.conf", kitty_palette):
            # Existing Kitty instances already watch the main config, even
            # if this include did not exist when they started.
            config = kitty / "kitty.conf"
            text = config.read_text()
            if "include shell-palette.conf" in text.splitlines():
                text = re.sub(r"(?m)^# Shell palette revision: [0-9a-f]+\n", "", text)
                revision = hashlib.sha256(kitty_palette.encode()).hexdigest()[:12]
                config.write_text(text.replace("\ninclude shell-palette.conf\n",
                                                f"\n# Shell palette revision: {revision}\ninclude shell-palette.conf\n", 1))
        themes = Path(os.environ.get("XDG_DATA_HOME", home / ".local/share")) / "fcitx5/themes"
        changed = False
        for filename, content in build_fcitx5_theme(colors).items():
            changed |= update(themes / "shell-live" / filename, content)
        if changed:
            run("busctl", "--user", "call", "org.fcitx.Fcitx5", "/controller",
                "org.fcitx.Fcitx.Controller1", "ReloadAddonConfig", "s", "classicui")
    except OSError as error:
        print(error, file=sys.stderr)
    try:
        def argb(hex_color, alpha="ff"):
            return f"#{alpha}{hex_color[1:]}"

        def rgb_csv(hex_color):
            return f"{int(hex_color[1:3], 16)},{int(hex_color[3:5], 16)},{int(hex_color[5:7], 16)}"

        def shade_hex(hex_color, factor):
            return "#" + "".join(
                f"{max(0, min(255, round(int(hex_color[i:i+2], 16) * factor))):02x}"
                for i in (1, 3, 5)
            )

        def adwaita_accent_name(hex_color):
            r, g, b = (int(hex_color[i:i+2], 16) / 255 for i in (1, 3, 5))
            h, _, s = colorsys.rgb_to_hls(r, g, b)
            if s < 0.12:
                return "slate"
            deg = (h * 360.0) % 360.0
            if deg < 20 or deg >= 345:
                return "red"
            if deg < 48:
                return "orange"
            if deg < 75:
                return "yellow"
            if deg < 155:
                return "green"
            if deg < 195:
                return "teal"
            if deg < 255:
                return "blue"
            if deg < 305:
                return "purple"
            return "pink"

        c = colors
        shadow_hex = shade_hex(c["surface"], 0.55)
        hover_tint = shade_hex(c["surfaceContainerHigh"], 1.16)
        qt_active = [
            argb(c["onSurface"]), argb(c["surfaceContainerHigh"]), argb(c["outlineVariant"]),
            argb(c["surfaceContainerHigh"]), argb(c["surface"]), argb(c["outlineVariant"]),
            argb(c["onSurface"]), argb(c["onSurface"]), argb(c["onSurface"]),
            argb(c["surfaceContainer"]), argb(c["surface"]), argb(shadow_hex),
            argb(c["primary"]), argb(c["onPrimary"]), argb(c["primary"]), argb(c["onSurfaceVariant"]),
            argb(c["surfaceContainerHigh"]), argb(c["surface"]), argb(c["surfaceContainerHigh"]),
            argb(c["onSurface"]), argb(c["onSurfaceVariant"], "80"), argb(c["primary"]),
        ]
        qt_disabled = [
            argb(c["onSurfaceVariant"], "73"), argb(c["surfaceContainer"]), argb(c["outlineVariant"]),
            argb(c["surfaceContainerHigh"]), argb(c["surface"]), argb(c["outlineVariant"]),
            argb(c["onSurfaceVariant"], "73"), argb(c["onSurfaceVariant"], "73"), argb(c["onSurfaceVariant"], "73"),
            argb(c["surfaceContainer"]), argb(c["surface"]), argb(shadow_hex),
            argb(c["primaryContainer"]), argb(c["onSurfaceVariant"], "73"), argb(c["onSurfaceVariant"], "73"),
            argb(c["onSurfaceVariant"], "73"), argb(c["surfaceContainerHigh"]), argb(c["surface"]),
            argb(c["surfaceContainerHigh"]), argb(c["onSurfaceVariant"], "73"), argb(c["onSurfaceVariant"], "55"),
            argb(c["primaryContainer"]),
        ]
        qt_inactive = list(qt_active)
        qt_inactive[12] = argb(c["primaryContainer"])
        qt_inactive[13] = argb(c["onSurface"])
        qt_inactive[21] = argb(c["primaryContainer"])
        qt_scheme = (
            "[ColorScheme]\n"
            f"active_colors={', '.join(qt_active)}\n"
            f"disabled_colors={', '.join(qt_disabled)}\n"
            f"inactive_colors={', '.join(qt_inactive)}\n"
        )
        scheme_path = str(home / ".config/qt6ct/colors/shell-live.conf")
        update(Path(scheme_path), qt_scheme)

        qss_dir = home / ".config/qt6ct/qss"
        chevron_svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" width="12" height="12" viewBox="0 0 12 12">\n'
            f'  <path d="M2.5 4.25 6 7.75 9.5 4.25" fill="none" stroke="{c["onSurfaceVariant"]}" '
            'stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>\n'
            "</svg>\n"
        )
        chevron_up_svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" width="12" height="12" viewBox="0 0 12 12">\n'
            f'  <path d="M2.5 7.75 6 4.25 9.5 7.75" fill="none" stroke="{c["onSurfaceVariant"]}" '
            'stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>\n'
            "</svg>\n"
        )
        check_svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 14 14">\n'
            f'  <path d="M3 7.3 5.7 10 11 4.2" fill="none" stroke="{c["onPrimary"]}" '
            'stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>\n'
            "</svg>\n"
        )
        chevron_path = str(qss_dir / "chevron-down.svg")
        chevron_up_path = str(qss_dir / "chevron-up.svg")
        check_path = str(qss_dir / "check.svg")
        update(Path(chevron_path), chevron_svg)
        update(Path(chevron_up_path), chevron_up_svg)
        update(Path(check_path), check_svg)
        progress_chunk_hex = shade_hex(c["primaryContainer"], 1.25)

        qt_qss = f"""/* HaDE Material 3 Expressive Qt6 stylesheet (generated by apply-palette.py) */
QWidget {{
    selection-background-color: {c['primaryContainer']};
    selection-color: {c['onSurface']};
}}
QMainWindow, QDialog, QMessageBox, QInputDialog, QFileDialog, QWizard, QMdiArea {{
    background-color: {c['surface']};
    color: {c['onSurface']};
}}
QFrame[frameShape="4"], QFrame[frameShape="5"] {{
    color: {c['outlineVariant']};
}}
QToolBar {{
    background-color: {c['surface']};
    border: none;
    spacing: 4px;
    padding: 4px 6px;
}}
QToolBar::separator {{
    background-color: {c['outlineVariant']};
    width: 1px;
    margin: 4px 6px;
}}
QToolBar QToolButton {{
    background-color: transparent;
    color: {c['onSurface']};
    border: none;
    border-radius: 10px;
    padding: 5px 8px;
}}
QToolBar QToolButton:hover {{
    background-color: {c['surfaceContainerHigh']};
}}
QToolBar QToolButton:pressed, QToolBar QToolButton:checked {{
    background-color: {c['primaryContainer']};
    color: {c['primary']};
}}
QToolBar QToolButton:disabled {{
    background-color: transparent;
    color: {argb(c['onSurfaceVariant'], '66')};
}}
QMenuBar {{
    background-color: {c['surface']};
    color: {c['onSurface']};
    border: none;
}}
QMenuBar::item {{
    background: transparent;
    padding: 5px 10px;
    border-radius: 8px;
}}
QMenuBar::item:selected {{
    background-color: {c['primaryContainer']};
    color: {c['onSurface']};
}}
QMenu {{
    background-color: {c['surfaceContainerHigh']};
    color: {c['onSurface']};
    border: 1px solid {c['outlineVariant']};
    padding: 6px;
}}
QMenu::item {{
    padding: 7px 14px;
    border-radius: 8px;
    margin: 1px 0;
}}
QMenu::item:selected {{
    background-color: {c['primaryContainer']};
    color: {c['onSurface']};
}}
QMenu::item:disabled {{
    color: {argb(c['onSurfaceVariant'], '73')};
}}
QMenu::separator {{
    height: 1px;
    background: {c['outlineVariant']};
    margin: 5px 10px;
}}
QMenu::indicator {{
    width: 16px;
    height: 16px;
    margin-left: 6px;
    border-radius: 5px;
    border: 2px solid {c['onSurfaceVariant']};
    background-color: transparent;
}}
QMenu::indicator:checked {{
    background-color: {c['primary']};
    border: 2px solid {c['primary']};
    image: url({check_path});
}}
QToolTip {{
    background-color: {c['surfaceContainerHigh']};
    color: {c['onSurface']};
    border: 1px solid {c['outlineVariant']};
    border-radius: 8px;
    padding: 6px 10px;
}}
QPushButton, QToolButton {{
    background-color: {c['surfaceContainerHigh']};
    color: {c['onSurface']};
    border: none;
    border-radius: 10px;
    padding: 6px 14px;
}}
QPushButton:hover, QToolButton:hover {{
    background-color: {hover_tint};
}}
QPushButton:pressed, QToolButton:pressed {{
    background-color: {c['primaryContainer']};
}}
QPushButton:default {{
    background-color: {c['primary']};
    color: {c['onPrimary']};
    font-weight: 600;
}}
QToolButton:checked, QPushButton:checked {{
    background-color: {c['primaryContainer']};
    color: {c['primary']};
}}
QPushButton:disabled, QToolButton:disabled {{
    background-color: {c['surfaceContainer']};
    color: {argb(c['onSurfaceVariant'], '73')};
}}
QLineEdit, QComboBox, QAbstractSpinBox {{
    background-color: {c['surfaceContainerHigh']};
    color: {c['onSurface']};
    border: 2px solid transparent;
    border-radius: 10px;
    padding: 5px 10px;
}}
QLineEdit:hover, QComboBox:hover, QAbstractSpinBox:hover {{
    background-color: {hover_tint};
}}
QPlainTextEdit, QTextEdit {{
    background-color: {c['surfaceContainer']};
    color: {c['onSurface']};
    border: 2px solid transparent;
    border-radius: 12px;
    padding: 6px 10px;
}}
QLineEdit:focus, QPlainTextEdit:focus, QTextEdit:focus, QComboBox:focus, QAbstractSpinBox:focus {{
    background-color: {c['surfaceContainer']};
    border: 2px solid {c['primary']};
}}
QComboBox {{
    padding-right: 28px;
}}
QComboBox::drop-down {{
    subcontrol-origin: border;
    subcontrol-position: top right;
    border: none;
    width: 26px;
    background: transparent;
}}
QComboBox::down-arrow {{
    image: url({chevron_path});
    width: 12px;
    height: 12px;
}}
QComboBox QAbstractItemView {{
    background-color: {c['surfaceContainerHigh']};
    color: {c['onSurface']};
    border: 1px solid {c['outlineVariant']};
    padding: 4px;
    selection-background-color: {c['primaryContainer']};
    selection-color: {c['onSurface']};
    outline: 0;
}}
QAbstractSpinBox {{
    padding-right: 26px;
}}
QAbstractSpinBox::up-button {{
    subcontrol-origin: border;
    subcontrol-position: top right;
    width: 22px;
    border: none;
    border-top-right-radius: 10px;
    background: transparent;
}}
QAbstractSpinBox::down-button {{
    subcontrol-origin: border;
    subcontrol-position: bottom right;
    width: 22px;
    border: none;
    border-bottom-right-radius: 10px;
    background: transparent;
}}
QAbstractSpinBox::up-button:hover, QAbstractSpinBox::down-button:hover {{
    background-color: {hover_tint};
}}
QAbstractSpinBox::up-arrow {{
    image: url({chevron_up_path});
    width: 10px;
    height: 10px;
}}
QAbstractSpinBox::down-arrow {{
    image: url({chevron_path});
    width: 10px;
    height: 10px;
}}
QCheckBox, QRadioButton {{
    spacing: 8px;
    color: {c['onSurface']};
}}
QCheckBox:disabled, QRadioButton:disabled {{
    color: {argb(c['onSurfaceVariant'], '73')};
}}
QCheckBox::indicator {{
    width: 16px;
    height: 16px;
    border-radius: 5px;
    border: 2px solid {c['onSurfaceVariant']};
    background-color: transparent;
}}
QCheckBox::indicator:hover {{
    border-color: {c['primary']};
}}
QCheckBox::indicator:checked {{
    background-color: {c['primary']};
    border: 2px solid {c['primary']};
    image: url({check_path});
}}
QCheckBox::indicator:disabled {{
    border-color: {argb(c['onSurfaceVariant'], '55')};
    background-color: transparent;
}}
QCheckBox::indicator:checked:disabled {{
    background-color: {argb(c['onSurfaceVariant'], '55')};
    border-color: transparent;
    image: url({check_path});
}}
QRadioButton::indicator {{
    width: 16px;
    height: 16px;
    border-radius: 10px;
    border: 2px solid {c['onSurfaceVariant']};
    background-color: transparent;
}}
QRadioButton::indicator:hover {{
    border-color: {c['primary']};
}}
QRadioButton::indicator:checked {{
    width: 10px;
    height: 10px;
    border-radius: 10px;
    border: 5px solid {c['primary']};
    background-color: {c['surface']};
}}
QRadioButton::indicator:disabled {{
    border-color: {argb(c['onSurfaceVariant'], '55')};
}}
QListView, QTreeView, QTableView, QColumnView {{
    background-color: {c['surfaceContainer']};
    alternate-background-color: {c['surface']};
    color: {c['onSurface']};
    border: none;
    border-radius: 12px;
    padding: 4px;
    outline: 0;
    gridline-color: transparent;
}}
QListView::item, QTreeView::item, QTableView::item, QColumnView::item {{
    border-radius: 8px;
    padding: 4px 8px;
}}
QListView::item:hover:!selected, QTreeView::item:hover:!selected, QTableView::item:hover:!selected {{
    background-color: {c['surfaceContainerHigh']};
}}
QListView::item:selected, QTreeView::item:selected, QTableView::item:selected, QColumnView::item:selected {{
    background-color: {c['primaryContainer']};
    color: {c['onSurface']};
}}
QTableCornerButton::section {{
    background-color: {c['surfaceContainer']};
    border: none;
    border-bottom: 1px solid {c['outlineVariant']};
}}
QAbstractScrollArea {{
    border: none;
}}
QTabWidget::pane {{
    border: none;
    background-color: {c['surfaceContainer']};
    border-radius: 14px;
}}
QTabBar::tab {{
    background-color: transparent;
    color: {c['onSurfaceVariant']};
    border: none;
    border-radius: 10px;
    padding: 7px 14px;
    margin: 2px;
}}
QTabBar::tab:hover {{
    background-color: {c['surfaceContainer']};
    color: {c['onSurface']};
}}
QTabBar::tab:selected {{
    background-color: {c['primaryContainer']};
    color: {c['primary']};
    font-weight: 600;
}}
QGroupBox {{
    background-color: {c['surfaceContainer']};
    border: none;
    border-radius: 14px;
    margin-top: 20px;
    padding: 12px 10px 10px 10px;
    font-weight: 600;
}}
QGroupBox::title {{
    subcontrol-origin: margin;
    subcontrol-position: top left;
    left: 10px;
    top: 2px;
    color: {c['onSurfaceVariant']};
}}
QDockWidget::title {{
    background-color: {c['surfaceContainer']};
    color: {c['onSurface']};
    padding: 6px 10px;
    border-radius: 8px;
}}
QScrollBar:vertical, QScrollBar:horizontal {{
    background: transparent;
    border: none;
    width: 8px;
    height: 8px;
    margin: 2px;
}}
QScrollBar::handle:vertical, QScrollBar::handle:horizontal {{
    background: {c['outlineVariant']};
    border-radius: 4px;
    min-height: 28px;
    min-width: 28px;
}}
QScrollBar::handle:vertical:hover, QScrollBar::handle:horizontal:hover {{
    background: {c['primary']};
}}
QScrollBar::add-line, QScrollBar::sub-line, QScrollBar::add-page, QScrollBar::sub-page {{
    background: transparent;
    border: none;
    width: 0px;
    height: 0px;
}}
QSlider::groove:horizontal {{
    background: {c['surfaceContainerHigh']};
    height: 6px;
    border-radius: 3px;
}}
QSlider::sub-page:horizontal {{
    background: {c['primary']};
    height: 6px;
    border-radius: 3px;
}}
QSlider::handle:horizontal {{
    background: {c['primary']};
    border: none;
    width: 16px;
    height: 16px;
    margin: -5px 0;
    border-radius: 8px;
}}
QSlider::groove:vertical {{
    background: {c['surfaceContainerHigh']};
    width: 6px;
    border-radius: 3px;
}}
QSlider::add-page:vertical {{
    background: {c['primary']};
    width: 6px;
    border-radius: 3px;
}}
QSlider::handle:vertical {{
    background: {c['primary']};
    border: none;
    width: 16px;
    height: 16px;
    margin: 0 -5px;
    border-radius: 8px;
}}
QProgressBar {{
    background-color: {c['surfaceContainerHigh']};
    color: {c['onSurface']};
    border: none;
    border-radius: 6px;
    text-align: center;
    min-height: 14px;
}}
QProgressBar::chunk {{
    background-color: {progress_chunk_hex};
    border-radius: 6px;
}}
QSplitter::handle {{
    background-color: {c['surface']};
}}
QHeaderView::section {{
    background-color: {c['surfaceContainer']};
    color: {c['onSurfaceVariant']};
    border: none;
    border-bottom: 1px solid {c['outlineVariant']};
    padding: 6px 10px;
    font-weight: 600;
}}
QStatusBar {{
    background-color: {c['surface']};
    color: {c['onSurfaceVariant']};
    border: none;
}}
"""
        qss_path = str(qss_dir / "shell-live.qss")
        update(Path(qss_path), qt_qss)

        kde_colors = f"""[ColorEffects:Disabled]
Color={rgb_csv(c['surface'])}
ColorAmount=0
ColorEffect=0
ContrastAmount=0.65
ContrastEffect=1
IntensityAmount=0.1
IntensityEffect=2

[ColorEffects:Inactive]
ChangeSelectionColor=true
Color={rgb_csv(c['surfaceContainer'])}
ColorAmount=0.025
ColorEffect=2
ContrastAmount=0.1
ContrastEffect=2
Enable=false
IntensityAmount=0
IntensityEffect=0

[Colors:Button]
BackgroundAlternate={rgb_csv(c['surfaceContainer'])}
BackgroundNormal={rgb_csv(c['surfaceContainerHigh'])}
DecorationFocus={rgb_csv(c['primary'])}
DecorationHover={rgb_csv(c['primary'])}
ForegroundActive={rgb_csv(c['primary'])}
ForegroundInactive={rgb_csv(c['onSurfaceVariant'])}
ForegroundLink={rgb_csv(c['primary'])}
ForegroundNegative=255,180,171
ForegroundNeutral={rgb_csv(c['primary'])}
ForegroundNormal={rgb_csv(c['onSurface'])}
ForegroundPositive=166,208,160
ForegroundVisited={rgb_csv(c['onSurfaceVariant'])}

[Colors:Complementary]
BackgroundAlternate={rgb_csv(c['surface'])}
BackgroundNormal={rgb_csv(c['surfaceContainer'])}
DecorationFocus={rgb_csv(c['primary'])}
DecorationHover={rgb_csv(c['primary'])}
ForegroundActive={rgb_csv(c['primary'])}
ForegroundInactive={rgb_csv(c['onSurfaceVariant'])}
ForegroundLink={rgb_csv(c['primary'])}
ForegroundNegative=255,180,171
ForegroundNeutral={rgb_csv(c['primary'])}
ForegroundNormal={rgb_csv(c['onSurface'])}
ForegroundPositive=166,208,160
ForegroundVisited={rgb_csv(c['onSurfaceVariant'])}

[Colors:Header]
BackgroundAlternate={rgb_csv(c['surface'])}
BackgroundNormal={rgb_csv(c['surface'])}
DecorationFocus={rgb_csv(c['primary'])}
DecorationHover={rgb_csv(c['primary'])}
ForegroundActive={rgb_csv(c['primary'])}
ForegroundInactive={rgb_csv(c['onSurfaceVariant'])}
ForegroundLink={rgb_csv(c['primary'])}
ForegroundNegative=255,180,171
ForegroundNeutral={rgb_csv(c['primary'])}
ForegroundNormal={rgb_csv(c['onSurface'])}
ForegroundPositive=166,208,160
ForegroundVisited={rgb_csv(c['onSurfaceVariant'])}

[Colors:Selection]
BackgroundAlternate={rgb_csv(c['primaryContainer'])}
BackgroundNormal={rgb_csv(c['primaryContainer'])}
DecorationFocus={rgb_csv(c['primary'])}
DecorationHover={rgb_csv(c['primary'])}
ForegroundActive={rgb_csv(c['onSurface'])}
ForegroundInactive={rgb_csv(c['onSurfaceVariant'])}
ForegroundLink={rgb_csv(c['primary'])}
ForegroundNegative=255,180,171
ForegroundNeutral={rgb_csv(c['primary'])}
ForegroundNormal={rgb_csv(c['onSurface'])}
ForegroundPositive=166,208,160
ForegroundVisited={rgb_csv(c['onSurfaceVariant'])}

[Colors:Tooltip]
BackgroundAlternate={rgb_csv(c['surfaceContainerHigh'])}
BackgroundNormal={rgb_csv(c['surfaceContainerHigh'])}
DecorationFocus={rgb_csv(c['primary'])}
DecorationHover={rgb_csv(c['primary'])}
ForegroundActive={rgb_csv(c['primary'])}
ForegroundInactive={rgb_csv(c['onSurfaceVariant'])}
ForegroundLink={rgb_csv(c['primary'])}
ForegroundNegative=255,180,171
ForegroundNeutral={rgb_csv(c['primary'])}
ForegroundNormal={rgb_csv(c['onSurface'])}
ForegroundPositive=166,208,160
ForegroundVisited={rgb_csv(c['onSurfaceVariant'])}

[Colors:View]
BackgroundAlternate={rgb_csv(c['surfaceContainer'])}
BackgroundNormal={rgb_csv(c['surfaceContainer'])}
DecorationFocus={rgb_csv(c['primary'])}
DecorationHover={rgb_csv(c['primary'])}
ForegroundActive={rgb_csv(c['primary'])}
ForegroundInactive={rgb_csv(c['onSurfaceVariant'])}
ForegroundLink={rgb_csv(c['primary'])}
ForegroundNegative=255,180,171
ForegroundNeutral={rgb_csv(c['primary'])}
ForegroundNormal={rgb_csv(c['onSurface'])}
ForegroundPositive=166,208,160
ForegroundVisited={rgb_csv(c['onSurfaceVariant'])}

[Colors:Window]
BackgroundAlternate={rgb_csv(c['surfaceContainer'])}
BackgroundNormal={rgb_csv(c['surface'])}
DecorationFocus={rgb_csv(c['primary'])}
DecorationHover={rgb_csv(c['primary'])}
ForegroundActive={rgb_csv(c['primary'])}
ForegroundInactive={rgb_csv(c['onSurfaceVariant'])}
ForegroundLink={rgb_csv(c['primary'])}
ForegroundNegative=255,180,171
ForegroundNeutral={rgb_csv(c['primary'])}
ForegroundNormal={rgb_csv(c['onSurface'])}
ForegroundPositive=166,208,160
ForegroundVisited={rgb_csv(c['onSurfaceVariant'])}
"""
        kdeglobals = kde_colors + f"""
[General]
AccentColor={rgb_csv(c['primary'])}
ColorScheme=ShellLive
fixed=Ioskeley Mono Term,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
font=Adwaita Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1

[Icons]
Theme=breeze-dark

[KDE]
LookAndFeelPackage=org.kde.breezedark.desktop
SingleClick=true
widgetStyle=Fusion

[UiSettings]
ColorScheme=ShellLive
"""
        shell_live_colors = kde_colors + f"""[General]
AccentColor={rgb_csv(c['primary'])}
ColorScheme=ShellLive
Name=Shell Live
shadeSortColumn=true
"""
        xdg_data = Path(os.environ.get("XDG_DATA_HOME", home / ".local/share"))
        update(home / ".config/kdeglobals", kdeglobals)
        update(xdg_data / "color-schemes/ShellLive.colors", shell_live_colors)

        qt6ct_conf = home / ".config/qt6ct/qt6ct.conf"
        if qt6ct_conf.is_file():
            conf_text = qt6ct_conf.read_text()
            new_conf = re.sub(r"(?m)^color_scheme_path=.*$", f"color_scheme_path={scheme_path}", conf_text)
            if re.search(r"(?m)^stylesheets=", new_conf):
                new_conf = re.sub(r"(?m)^stylesheets=.*$", f"stylesheets={qss_path}", new_conf)
            else:
                new_conf = new_conf.rstrip() + f"\nstylesheets={qss_path}\n"
            if new_conf != conf_text:
                update(qt6ct_conf, new_conf)

        gtk3_css = "\n".join([
            f"@define-color accent_bg_color {c['primary']};",
            f"@define-color accent_fg_color {c['onPrimary']};",
            f"@define-color accent_color {c['primary']};",
            f"@define-color destructive_bg_color #93000a;",
            f"@define-color destructive_fg_color #ffb4ab;",
            f"@define-color destructive_color #ffb4ab;",
            f"@define-color error_bg_color #93000a;",
            f"@define-color error_fg_color #ffb4ab;",
            f"@define-color error_color #ffb4ab;",
            f"@define-color success_bg_color #2d5530;",
            f"@define-color success_fg_color #c8e6c9;",
            f"@define-color success_color #a6d0a0;",
            f"@define-color warning_bg_color #5c4300;",
            f"@define-color warning_fg_color #ffe082;",
            f"@define-color warning_color #ffd54f;",
            f"@define-color theme_bg_color {c['surface']};",
            f"@define-color theme_fg_color {c['onSurface']};",
            f"@define-color theme_base_color {c['surfaceContainer']};",
            f"@define-color theme_text_color {c['onSurface']};",
            f"@define-color theme_selected_bg_color {c['primaryContainer']};",
            f"@define-color theme_selected_fg_color {c['onSurface']};",
            f"@define-color insensitive_bg_color {c['surface']};",
            f"@define-color insensitive_fg_color {c['onSurfaceVariant']};",
            f"@define-color insensitive_base_color {c['surfaceContainer']};",
            f"@define-color theme_unfocused_bg_color {c['surface']};",
            f"@define-color theme_unfocused_fg_color {c['onSurfaceVariant']};",
            f"@define-color theme_unfocused_base_color {c['surfaceContainer']};",
            f"@define-color theme_unfocused_text_color {c['onSurface']};",
            f"@define-color theme_unfocused_selected_bg_color {c['primaryContainer']};",
            f"@define-color theme_unfocused_selected_fg_color {c['onSurface']};",
            f"@define-color borders {c['outlineVariant']};",
            f"@define-color unfocused_borders {c['outlineVariant']};",
            f"@define-color content_view_bg {c['surfaceContainer']};",
            f"@define-color text_view_bg {c['surfaceContainer']};",
            f"@define-color headerbar_bg_color {c['surface']};",
            f"@define-color headerbar_fg_color {c['onSurface']};",
            f"@define-color headerbar_border_color {c['outlineVariant']};",
            f"@define-color headerbar_backdrop_color {c['surface']};",
            f"@define-color card_bg_color {c['surfaceContainer']};",
            f"@define-color card_fg_color {c['onSurface']};",
            f"@define-color dialog_bg_color {c['surfaceContainer']};",
            f"@define-color dialog_fg_color {c['onSurface']};",
            f"@define-color popover_bg_color {c['surfaceContainerHigh']};",
            f"@define-color popover_fg_color {c['onSurface']};",
        ]) + "\n"
        gtk4_css = "\n".join([
            f"@define-color accent_bg_color {c['primary']};",
            f"@define-color accent_fg_color {c['onPrimary']};",
            f"@define-color accent_color {c['primary']};",
            f"@define-color destructive_bg_color #93000a;",
            f"@define-color destructive_fg_color #ffb4ab;",
            f"@define-color destructive_color #ffb4ab;",
            f"@define-color window_bg_color {c['surface']};",
            f"@define-color window_fg_color {c['onSurface']};",
            f"@define-color view_bg_color {c['surfaceContainer']};",
            f"@define-color view_fg_color {c['onSurface']};",
            f"@define-color headerbar_bg_color {c['surface']};",
            f"@define-color headerbar_fg_color {c['onSurface']};",
            f"@define-color headerbar_border_color {c['outlineVariant']};",
            f"@define-color headerbar_backdrop_color {c['surface']};",
            "@define-color headerbar_shade_color rgba(0, 0, 0, 0.36);",
            f"@define-color card_bg_color {c['surfaceContainer']};",
            f"@define-color card_fg_color {c['onSurface']};",
            f"@define-color dialog_bg_color {c['surfaceContainer']};",
            f"@define-color dialog_fg_color {c['onSurface']};",
            f"@define-color popover_bg_color {c['surfaceContainerHigh']};",
            f"@define-color popover_fg_color {c['onSurface']};",
            f"@define-color sidebar_bg_color {c['surfaceContainer']};",
            f"@define-color sidebar_fg_color {c['onSurface']};",
            f"@define-color sidebar_backdrop_color {c['surface']};",
            f"@define-color secondary_sidebar_bg_color {c['surfaceContainer']};",
            f"@define-color secondary_sidebar_fg_color {c['onSurface']};",
            f"@define-color thumbnail_bg_color {c['surfaceContainerHigh']};",
            "@define-color shade_color rgba(0, 0, 0, 0.36);",
            f"@define-color scrollbar_outline_color {c['outlineVariant']};",
            ":root {",
            f"    --accent-bg-color: {c['primary']};",
            f"    --accent-fg-color: {c['onPrimary']};",
            f"    --accent-color: {c['primary']};",
            f"    --window-bg-color: {c['surface']};",
            f"    --window-fg-color: {c['onSurface']};",
            f"    --view-bg-color: {c['surfaceContainer']};",
            f"    --view-fg-color: {c['onSurface']};",
            f"    --headerbar-bg-color: {c['surface']};",
            f"    --headerbar-fg-color: {c['onSurface']};",
            f"    --headerbar-backdrop-color: {c['surface']};",
            f"    --card-bg-color: {c['surfaceContainer']};",
            f"    --card-fg-color: {c['onSurface']};",
            f"    --dialog-bg-color: {c['surfaceContainer']};",
            f"    --dialog-fg-color: {c['onSurface']};",
            f"    --popover-bg-color: {c['surfaceContainerHigh']};",
            f"    --popover-fg-color: {c['onSurface']};",
            f"    --sidebar-bg-color: {c['surfaceContainer']};",
            f"    --sidebar-fg-color: {c['onSurface']};",
            f"    --sidebar-backdrop-color: {c['surface']};",
            f"    --secondary-sidebar-bg-color: {c['surfaceContainer']};",
            f"    --secondary-sidebar-fg-color: {c['onSurface']};",
            "}",
        ]) + "\n"
        for version, css in (("gtk-3.0", gtk3_css), ("gtk-4.0", gtk4_css)):
            gtk_dir = home / ".config" / version
            update(gtk_dir / "shell-palette.css", css)
            gtk_main = gtk_dir / "gtk.css"
            if not gtk_main.exists():
                update(gtk_main, '@import url("shell-palette.css");\n')
        run("gsettings", "set", "org.gnome.desktop.interface", "color-scheme", "prefer-dark")
        run("gsettings", "set", "org.gnome.desktop.interface", "gtk-theme", "Adwaita")
        run("gsettings", "set", "org.gnome.desktop.interface", "icon-theme", "Adwaita")
        run("gsettings", "set", "org.gnome.desktop.interface", "cursor-theme", "Adwaita")
        run("gsettings", "set", "org.gnome.desktop.interface", "cursor-size", "24")
        run("gsettings", "set", "org.gnome.desktop.interface", "font-name", "Adwaita Sans 10")
        run("gsettings", "set", "org.gnome.desktop.interface", "document-font-name", "Adwaita Sans 11")
        run("gsettings", "set", "org.gnome.desktop.interface", "monospace-font-name", "Ioskeley Mono Term 10")
        run("gsettings", "set", "org.gnome.desktop.interface", "accent-color", adwaita_accent_name(c["primary"]))
    except OSError as error:
        print(error, file=sys.stderr)

print(json.dumps(colors))
