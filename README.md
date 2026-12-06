# Omarchy Font & Scale

A sleek bar widget for the [Omarchy](https://omarchy.org/) shell that puts **live monospace font switching** and **independent text size controls** for your shell, terminals, and GTK apps right in your status bar.

No more digging through config files or scaling everything up when you only want a bigger terminal or a crisper bar.

## Features

- **Live System Font Picker** — Lists your installed monospace fonts via `omarchy font list`, renders each entry in its own typeface so you can preview before switching, and applies your choice via `omarchy font set` without clobbering your terminal font size.
- **Omarchy Shell (`9–20 px`)** — Adjusts `[font] base-size` in `~/.config/omarchy/shell.toml` with instant live updates.
- **Terminal (`8–20 pt`)** — Keeps your terminal font size in sync across `foot`, Alacritty, Kitty, and Ghostty (hot-reloading Kitty & Ghostty automatically, and nudging you when `foot` needs a restart).
- **Apps / GTK (`80–150 %`)** — Updates `org.gnome.desktop.interface text-scaling-factor`, quantized to whole GTK font point sizes so GTK4 menus stay sharp and never clip on `scale = 1` monitors.
- **Quick Resets** — Reset any single slider via its reset button or by **right-clicking the slider track**, or hit **Reset sizes** in the footer (`12 px` / `9 pt` / `100 %`) without touching your chosen font family.
- **Native Omarchy Feel** — Follows your active Omarchy theme, animations toggle, and display language live (includes English and German translations).

## Installation

### From Git (recommended)

```bash
omarchy plugin add https://github.com/fuellner/omarchy-font-scale.git --enable
```

### Local copy for development

```bash
git clone https://github.com/fuellner/omarchy-font-scale.git ~/dev/omarchy-font-scale
cp -r ~/dev/omarchy-font-scale ~/.config/omarchy/plugins/fred.font-scale
omarchy restart shell
omarchy bar put fred.font-scale --section right
```

## Usage

- **Left-click** the bar icon (`󰉿`) to open the Font & Scale popup.
- Click the **Font** dropdown to preview and switch your system monospace font.
- Drag any slider (or click a tick) to resize **Omarchy shell**, **Terminal**, or **Apps (GTK)** independently.
- **Right-click** any slider track (or click its `󰦛` button) to reset just that control to Omarchy's default.
- Click **Reset sizes** at the bottom to restore all three sizes (`12 px` / `9 pt` / `100 %`) while keeping your current font family.

## What It Touches

| Control | Target |
| --- | --- |
| **Font** | `omarchy-font-set` / `omarchy-font-list` / `omarchy-font-current` |
| **Omarchy Shell** | `~/.config/omarchy/shell.toml` (`[font] base-size`) |
| **Terminal** | `~/.config/foot/foot.ini`, `~/.config/alacritty/alacritty.toml`, `~/.config/kitty/kitty.conf`, `~/.config/ghostty/config` |
| **Apps (GTK)** | `gsettings` (`org.gnome.desktop.interface text-scaling-factor`) |

## Development & Preview

```bash
omarchy plugin validate ~/dev/omarchy-font-scale
omarchy agent look plugin ~/dev/omarchy-font-scale
omarchy agent look plugin ~/dev/omarchy-font-scale --set popupOpen=true --set fontPickerOpen=true
```

## License

Released under the [MIT License](LICENSE).
