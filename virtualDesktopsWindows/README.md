# Virtual Desktops for Windows (`virtual-desktops.ahk`)

An [AutoHotkey v2](https://www.autohotkey.com/) script for fast keyboard-driven virtual desktop switching and flash-free window movement on Windows, powered by [`VD.ah2`](./VD.ah2).

## Requirements

- Windows 10 / 11
- AutoHotkey v2.0+
- [`VD.ah2`](./VD.ah2) kept in the same folder as [`virtual-desktops.ahk`](./virtual-desktops.ahk)

## Hotkeys

| Shortcut | Action |
| --- | --- |
| `Alt + Left` / `Alt + Right` | Switch to the previous / next virtual desktop |
| `Alt + 1` – `Alt + 5` | Jump directly to virtual desktop 1–5 |
| `Alt + Shift + Left` / `Alt + Shift + Right` | Move the active window to the previous / next desktop and follow it |
| `Alt + Shift + 1` – `Alt + Shift + 5` | Move the active window to virtual desktop 1–5 and follow it |

## Features

- **Flash-free move & follow**: Temporarily pins the active window before switching desktops so it stays continuously visible across the transition (avoiding the brief hide/wallpaper flash), then unpins and focuses it on the destination desktop. Falls back to move-then-switch if a window cannot be pinned.
- **Safe bounds checking**: Ignores switches to non-existent desktops and no-op switches to the current desktop.
- **Clean `Alt` handling**: Uses `A_MenuMaskKey := "vkE8"` to avoid focusing app menu bars when releasing `Alt`.

## Optional: Auto-Create 5 Desktops on Startup

To ensure at least 5 virtual desktops exist whenever the script starts, uncomment this line near the top of [`virtual-desktops.ahk`](./virtual-desktops.ahk):

```ahk
VD.createUntil(5)
```

## Usage

1. Install AutoHotkey v2.0+.
2. Keep `virtual-desktops.ahk` and `VD.ah2` together in this folder.
3. Run [`virtual-desktops.ahk`](./virtual-desktops.ahk) directly, or add a shortcut to `shell:startup` to start it automatically with Windows.

## Third-Party Library & License

This folder includes [`VD.ah2`](./VD.ah2) by [Fu Pei Jiang](https://github.com/FuPeiJiang), distributed under the MIT License — see [`VD_LICENSE.txt`](./VD_LICENSE.txt).
