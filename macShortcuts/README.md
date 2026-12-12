# Mac Shortcuts (`mac-shortcuts.ahk`)

An [AutoHotkey v2](https://www.autohotkey.com/) script that brings macOS-style window closing (`Alt + Q`) to Windows, designed to work reliably in desktop apps, browsers, and fullscreen games.

## Requirements

- Windows 10 / 11
- AutoHotkey v2.0+

## Hotkeys

| Shortcut | Action |
| --- | --- |
| `Alt + Q` | Close the currently active window |

## Features

- **Fullscreen & game friendly**: Forces the low-level keyboard hook (`#UseHook true`, `InstallKeybdHook true`) and sets the script process priority to `High` so `Alt + Q` stays responsive under load.
- **Asynchronous close with fallback**: Normalizes the active window to its top-level owner (`GA_ROOT`) and sends `WM_CLOSE` via `PostMessageW`, falling back to `Alt + F4` if rejected.
- **Layout-independent binding**: Binds to virtual key `vk51` (`Q`) with `$!vk51` so it works consistently across keyboard layouts and avoids firing on `AltGr + Q` (`Ctrl + Alt + Q`).
- **Auto-repeat protection**: Waits for key release (`KeyWait`) so holding `Alt + Q` does not accidentally close windows behind the active one.
- **Shell protection**: Refuses to close core Windows shell windows and host processes (desktop, taskbar, Start menu, Search, Lock screen, etc.).
- **Clean `Alt` handling**: Uses `A_MenuMaskKey := "vkE8"` to prevent releasing `Alt` from focusing application menu bars.

## Optional: Closing Elevated (Admin) Windows

If you want `Alt + Q` to also close apps or fullscreen games running as Administrator, uncomment the auto-elevation block near the top of [`mac-shortcuts.ahk`](./mac-shortcuts.ahk):

```ahk
if !A_IsAdmin {
    try Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
    ExitApp
}
```

## Usage

1. Install AutoHotkey v2.0+.
2. Run [`mac-shortcuts.ahk`](./mac-shortcuts.ahk) directly, or add a shortcut to `shell:startup` to start it automatically with Windows.
