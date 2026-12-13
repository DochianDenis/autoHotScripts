# Mac Shortcuts (`mac-shortcuts.ahk`)

An [AutoHotkey v2](https://www.autohotkey.com/) script that brings macOS-style `Alt` shortcuts to Windows (window closing, browser/app tab management, clipboard operations, select all, and save) without overwriting any original `Ctrl + ...` shortcuts.

## Requirements

- Windows 10 / 11
- AutoHotkey v2.0+

## Hotkeys

| Shortcut | Action | Notes |
| --- | --- | --- |
| `Alt + Q` | Close the currently active window | Works in desktop apps, browsers, and fullscreen games |
| `Alt + W` | Close active tab / document (`Ctrl + W`) | Uses `Ctrl + Shift + W` in modern terminals (Windows Terminal, WezTerm, Kitty, Hyper, Tabby, Rio) |
| `Alt + T` | Open a new tab (`Ctrl + T`) | Uses `Ctrl + Shift + T` in modern terminals |
| `Alt + Shift + T` | Reopen last closed tab (`Ctrl + Shift + T`) | Works across browsers, File Explorer, and tabbed editors |
| `Alt + A` | Select all (`Ctrl + A`) | Uses `Ctrl + Shift + A` in Windows Terminal |
| `Alt + C` | Copy to clipboard (`Ctrl + C`) | Uses `Ctrl + Shift + C` (Windows Terminal / WezTerm / Alacritty / Kitty / Hyper / Tabby / Rio) or `Ctrl + Insert` (mintty / PuTTY / classic Windows Console `cmd.exe` & `powershell.exe`) so `Ctrl + C` still sends `SIGINT` |
| `Alt + V` | Paste (`Ctrl + V`) | Uses `Ctrl + Shift + V` or `Shift + Insert` in terminals |
| `Alt + Shift + V` | Paste without formatting | Temporarily strips rich clipboard formats, pastes plain text via standard Paste, and quietly restores the original clipboard without polluting Windows Clipboard History |
| `Alt + S` | Save (`Ctrl + S`) | Works across standard Windows apps and editors |

All original Windows shortcuts (`Ctrl + C`, `Ctrl + V`, `Ctrl + Shift + V`, `Ctrl + A`, `Ctrl + S`, `Ctrl + W`, `Ctrl + T`, `Ctrl + Shift + T`, etc.) remain completely untouched and continue to work normally.

## Features

- **Fullscreen & game friendly**: Forces the low-level keyboard hook (`#UseHook true`, `InstallKeybdHook true`) and sets the script process priority to `High` so hotkeys stay responsive under load.
- **Asynchronous close with fallback (`Alt + Q`)**: Normalizes the active window to its top-level owner (`GA_ROOT`) and sends `WM_CLOSE` via `PostMessageW`, falling back to `Alt + F4` if rejected.
- **Universal plain-text paste (`Alt + Shift + V`)**: Works even in apps that do not support `Ctrl + Shift + V` (such as classic Microsoft Office, Outlook, WordPad, or RichEdit controls) by stripping HTML/RTF formatting on the clipboard, pasting plain text, and restoring the original clipboard asynchronously (with lock-contention retries) while marking both the temporary write and the restoration excluded from Windows Clipboard History and Cloud Clipboard. Takes a fast path in terminals without touching the clipboard.
- **Terminal-aware mappings**: Automatically uses terminal-native copy/paste/tab shortcuts in Windows Terminal, WezTerm, Alacritty, Kitty, Hyper, Tabby, Rio, mintty (Git Bash), PuTTY, and classic Windows Console (`ConsoleWindowClass`: `cmd.exe` / `powershell.exe`) while keeping `Ctrl + C` untouched for `SIGINT`.
- **Layout-independent & `AltGr`-safe bindings**: Binds to virtual key codes (`$!vkXX` / `$!+vkXX`) so shortcuts work consistently across keyboard layouts and never fire on `AltGr` (`Ctrl + Alt`) combinations.
- **Auto-repeat protection (`Alt + Q`)**: Waits for key release (`KeyWait`) so holding `Alt + Q` does not accidentally close windows behind the active one.
- **Shell protection (`Alt + Q`)**: Refuses to close core Windows shell windows and host processes (desktop, taskbar, Start menu, Search, Lock screen, etc.).
- **Clean `Alt` & `Alt + Shift` handling**: Uses `A_MenuMaskKey := "vkE8"` and post-send masking so releasing `Alt` or `Alt + Shift` does not focus app menu bars or toggle keyboard layouts.

## Optional: Working Inside Elevated (Admin) Windows

If you want these shortcuts to also work inside apps or fullscreen games running as Administrator, uncomment the auto-elevation block near the top of [`mac-shortcuts.ahk`](./mac-shortcuts.ahk):

```ahk
if !A_IsAdmin {
    try Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
    ExitApp
}
```

## Usage

1. Install AutoHotkey v2.0+.
2. Run [`mac-shortcuts.ahk`](./mac-shortcuts.ahk) directly, or add a shortcut to `shell:startup` to start it automatically with Windows.
