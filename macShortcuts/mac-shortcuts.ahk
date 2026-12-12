#Requires AutoHotkey v2.0
#SingleInstance Force
SendMode "Input"
SetWorkingDir A_ScriptDir
SetWinDelay -1
SetControlDelay -1

; Force the low-level keyboard hook so hotkeys trigger reliably in fullscreen apps/games
#UseHook true
InstallKeybdHook true

; Keep the keyboard hook responsive under heavy CPU/GPU load in fullscreen apps/games
try ProcessSetPriority "High"

; Prevent releasing Alt from focusing app menu bars without sending a stray Ctrl key
A_MenuMaskKey := "vkE8"

; Optional: uncomment the lines below to auto-elevate on launch (needed only if
; you want Alt + Q to close fullscreen games/apps running as Administrator).
; if !A_IsAdmin {
;     try Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
;     ExitApp
; }

; Shell windows and system hosts that should never be closed with Alt + Q
global ProtectedClasses := Map(
    "Progman", true,
    "WorkerW", true,
    "Shell_TrayWnd", true,
    "Shell_SecondaryTrayWnd", true,
    "NotifyIconOverflowWindow", true,
    "TopLevelWindowForOverflowXamlIsland", true,
    "Shell_InputSwitchTopLevelWindow", true,
    "TaskListThumbnailWnd", true,
    "MultitaskingViewFrame", true,
    "XamlExplorerHostIslandWindow", true
)

global ProtectedProcesses := Map(
    "startmenuexperiencehost.exe", true,
    "shellexperiencehost.exe", true,
    "searchhost.exe", true,
    "searchapp.exe", true,
    "lockapp.exe", true
)

IsProtectedWindow(hwnd) {
    winClass := ""
    try winClass := WinGetClass("ahk_id " hwnd)
    if (winClass != "" && ProtectedClasses.Has(winClass)) {
        return true
    }

    procName := ""
    try procName := StrLower(WinGetProcessName("ahk_id " hwnd))
    if (procName != "" && ProtectedProcesses.Has(procName)) {
        return true
    }

    return false
}

CloseWindow(hwnd) {
    if (!hwnd) {
        return false
    }

    ; Normalize to top-level window (GA_ROOT = 2) so dialogs/popups still close themselves
    rootHwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")
    if (rootHwnd) {
        hwnd := rootHwnd
    }

    if (IsProtectedWindow(hwnd)) {
        return false
    }

    ; Post WM_CLOSE (0x0010) asynchronously: works on normal, UWP, F11 browser,
    ; borderless fullscreen, and exclusive fullscreen windows without blocking the hook.
    WM_CLOSE := 0x0010
    if (DllCall("PostMessageW", "Ptr", hwnd, "UInt", WM_CLOSE, "UPtr", 0, "Ptr", 0, "Int")) {
        return true
    }

    ; Fallback if PostMessageW is rejected (e.g., UIAccess targeting an elevated window)
    try {
        Send "!{F4}"
        return true
    }
    return false
}

CloseActiveWindow() {
    hwnd := WinExist("A")
    if (!hwnd) {
        return false
    }
    return CloseWindow(hwnd)
}

; =========================================================
; Close active window (Alt + Q) — works in fullscreen too
; Uses vk51 (Q) so it stays consistent across keyboard layouts
; and avoids accidentally firing on AltGr + Q (Ctrl + Alt + Q).
; =========================================================
$!vk51:: {
    CloseActiveWindow()
    ; Prevent key auto-repeat from closing additional windows behind the active one
    KeyWait "vk51", "T1.5"
}
