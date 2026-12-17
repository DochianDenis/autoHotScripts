# Window Manager (`window-manager.ahk`)

An [AutoHotkey v2](https://www.autohotkey.com/) script for fast keyboard-driven virtual desktop management (powered by [`VD.ah2`](./VD.ah2)) and multi-monitor window movement on Windows.

## Requirements

- Windows 10 / 11
- AutoHotkey v2.0+
- [`VD.ah2`](./VD.ah2) kept in the same folder as [`window-manager.ahk`](./window-manager.ahk)

## Hotkeys

### Virtual Desktops

| Shortcut | Action |
| --- | --- |
| `Alt + Left` / `Alt + Right` | Switch to the previous / next virtual desktop |
| `Alt + 1` – `Alt + 5` | Jump directly to virtual desktop 1–5 |
| `Alt + Shift + Left` / `Alt + Shift + Right` | Move the active window to the previous / next desktop and follow it |
| `Alt + Shift + 1` – `Alt + Shift + 5` | Move the active window to virtual desktop 1–5 and follow it |

### Multi-Monitor Window Movement

| Shortcut | Action |
| --- | --- |
| `Ctrl + Alt + Left` | Move the active window to the monitor to the left (wraps around by default) |
| `Ctrl + Alt + Right` | Move the active window to the monitor to the right (wraps around by default) |

## Features

### Virtual Desktops
- **Flash-free move & follow**: Temporarily pins the active window before switching desktops so it stays continuously visible across the transition (avoiding the brief hide/wallpaper flash), then unpins and focuses it on the destination desktop. Falls back to move-then-switch if a window cannot be pinned.
- **Safe bounds checking**: Ignores switches to non-existent desktops and no-op switches to the current desktop.

### Multi-Monitor Movement
- **Spatial monitor ordering**: Enumerates monitors dynamically and sorts them left-to-right (breaking ties top-to-bottom), so directions match your physical display layout regardless of Windows monitor numbering and stay accurate after hot-plugging displays or moving the taskbar.
- **Per-Monitor V2 DPI aware**: Uses Per-Monitor V2 DPI coordinates (`SetThreadDpiAwarenessContext`) and performs a cross-DPI second pass when moving between displays with different scaling factors so `WM_DPICHANGED` does not leave windows mispositioned or mis-sized.
- **Pixel-perfect DWM frame handling**: Compensates for invisible Windows 10/11 drop-shadow/resize borders (`DWMWA_EXTENDED_FRAME_BOUNDS`) so snapped and edge-aligned windows sit flush against monitor edges with no 7px gaps.
- **State-aware movement**:
  - **Maximized windows**: Moves directly to the destination monitor's maximized work area in a single `SetWindowPos` step while staying maximized (avoiding intermediate unmaximize/shrink/re-maximize flicker) and updates `WINDOWPLACEMENT.rcNormalPosition` onto the new display so unmaximizing later stays there; falls back to a full-size `SetWindowPlacement` transition only for apps that clamp maximized `SetWindowPos`.
  - **Snapped / tiled windows**: Detects Windows Aero Snap / Snap Layouts (`IsWindowArranged`) as well as edge-aligned standard tile fractions (halves, thirds, quarters) and scales them proportionally to the target monitor's work area.
  - **Borderless / F11 fullscreen windows**: Detects fullscreen windows and resizes them to fill the full destination monitor bounds (`rcMonitor`).
  - **Floating & fixed-size windows**: Preserves visual (DPI-adjusted) size and relative position, clamps oversized windows to fit the destination work area, never resizes non-resizable dialogs, and nudges windows back in-bounds if a minimum size constraint pushes them over an edge.
- **Shell, hung-window & auto-repeat protection**: Ignores Windows shell hosts (desktop, taskbar, Start menu, Search, Lock screen), minimized windows, and hung apps; waits for key release (`KeyWait`) so holding `Ctrl + Alt + Left/Right` does not bounce a window back and forth.
- **Hook-based & clean `Alt` handling**: Uses `#UseHook true`, `InstallKeybdHook true`, and `A_MenuMaskKey := "vkE8"` so hotkeys work reliably in fullscreen apps, intercept competing display-driver shortcuts, and do not focus menu bars on `Alt` release.

## Configuration

### Auto-Create 5 Desktops on Startup

To ensure at least 5 virtual desktops exist whenever the script starts, uncomment this line near the top of [`window-manager.ahk`](./window-manager.ahk):

```ahk
VD.createUntil(5)
```

### Monitor Edge Behavior

By default, moving past the leftmost or rightmost monitor wraps around to the opposite end. To stop at the edge monitor instead, change `WrapAround` near the top of [`window-manager.ahk`](./window-manager.ahk):

```ahk
global WrapAround := false
```

### Optional: Working With Elevated (Admin) Windows

If you want shortcuts to also control windows running as Administrator, uncomment the auto-elevation block near the top of [`window-manager.ahk`](./window-manager.ahk):

```ahk
if !A_IsAdmin {
    try Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
    ExitApp
}
```

## Usage

1. Install AutoHotkey v2.0+.
2. Keep `window-manager.ahk` and `VD.ah2` together in this folder.
3. Run [`window-manager.ahk`](./window-manager.ahk) directly from Windows File Explorer, or add/update your shortcut in `shell:startup` to start it automatically with Windows.

## Third-Party Library & License

This folder includes [`VD.ah2`](./VD.ah2) by [Fu Pei Jiang](https://github.com/FuPeiJiang), distributed under the MIT License — see [`VD_LICENSE.txt`](./VD_LICENSE.txt).
