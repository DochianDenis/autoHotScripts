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
; you want shortcuts to work inside apps or fullscreen games running as Administrator).
; if !A_IsAdmin {
;     try Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
;     ExitApp
; }

; =========================================================
; App-aware terminal maps (so Alt + C/V/W/T/A work in terminals
; too without overwriting Ctrl + C / W / A / T in shells)
; =========================================================
; Terminals where Ctrl + Shift + C / V are standard Copy / Paste
global CtrlShiftTerminals := Map(
    "windowsterminal.exe", true,
    "wezterm-gui.exe", true,
    "alacritty.exe", true,
    "kitty.exe", true,
    "hyper.exe", true,
    "tabby.exe", true,
    "rio.exe", true,
)

; Terminals where Ctrl + Insert / Shift + Insert are standard Copy / Paste
global InsertCopyPasteTerminals := Map(
    "mintty.exe", true,
    "putty.exe", true,
)

; Terminals where Ctrl + Shift + W / T close / open tabs or panes
global CtrlShiftTabTerminals := Map(
    "windowsterminal.exe", true,
    "wezterm-gui.exe", true,
    "hyper.exe", true,
    "tabby.exe", true,
)

GetActiveProcessName() {
    try return StrLower(WinGetProcessName("A"))
    return ""
}

SendMapped(keys) {
    Send keys
    ; If Alt is still physically held after Send restores modifiers, emit the
    ; mask key so releasing Shift before Alt cannot trigger Alt + Shift layout
    ; switching or focus app menu bars.
    if (GetKeyState("Alt", "P")) {
        Send "{Blind}{vkE8}"
    }
}

; =========================================================
; Plain-text paste helpers (Alt + Shift + V)
; Works across apps (including Office, WordPad, Outlook, etc.)
; by temporarily placing only CF_UNICODETEXT on the clipboard,
; sending standard Paste, and restoring the original clipboard
; asynchronously without polluting Windows Clipboard History.
; =========================================================
global CF_TEXT := 1
global CF_OEMTEXT := 7
global CF_UNICODETEXT := 13
global CF_LOCALE := 16

global CF_EXCLUDE_MONITOR := DllCall("RegisterClipboardFormatW", "Str", "ExcludeClipboardContentFromMonitorProcessing", "UInt")
global CF_CAN_INCLUDE_HISTORY := DllCall("RegisterClipboardFormatW", "Str", "CanIncludeInClipboardHistory", "UInt")
global CF_CAN_UPLOAD_CLOUD := DllCall("RegisterClipboardFormatW", "Str", "CanUploadToCloudClipboard", "UInt")

global PendingRestoreSaved := ""
global PendingRestoreSeq := 0
global RestoreClipTimerFn := RestorePendingClipboard

OnExit((*) => RestorePendingClipboard())

GetClipboardSeq() {
    return DllCall("GetClipboardSequenceNumber", "UInt")
}

OpenClipboardWithRetry(retries := 20, delayMs := 10) {
    loop retries {
        if (DllCall("OpenClipboard", "Ptr", A_ScriptHwnd, "Int")) {
            return true
        }
        Sleep delayMs
    }
    return false
}

IsPlainTextOnlyFormat(fmt) {
    return (fmt == CF_TEXT
        || fmt == CF_OEMTEXT
        || fmt == CF_UNICODETEXT
        || fmt == CF_LOCALE
        || (CF_EXCLUDE_MONITOR && fmt == CF_EXCLUDE_MONITOR)
        || (CF_CAN_INCLUDE_HISTORY && fmt == CF_CAN_INCLUDE_HISTORY)
        || (CF_CAN_UPLOAD_CLOUD && fmt == CF_CAN_UPLOAD_CLOUD))
}

ClipboardHasRichFormats() {
    if (!OpenClipboardWithRetry()) {
        return true
    }
    hasRich := false
    try {
        fmt := 0
        loop {
            fmt := DllCall("EnumClipboardFormats", "UInt", fmt, "UInt")
            if (!fmt) {
                break
            }
            if (!IsPlainTextOnlyFormat(fmt)) {
                hasRich := true
                break
            }
        }
    } finally {
        DllCall("CloseClipboard")
    }
    return hasRich
}

SetClipboardDwordFlag(fmt, value) {
    if (!fmt) {
        return false
    }
    GMEM_MOVEABLE := 0x0002
    hMem := DllCall("GlobalAlloc", "UInt", GMEM_MOVEABLE, "UPtr", 4, "Ptr")
    if (!hMem) {
        return false
    }
    pMem := DllCall("GlobalLock", "Ptr", hMem, "Ptr")
    if (!pMem) {
        DllCall("GlobalFree", "Ptr", hMem)
        return false
    }
    NumPut("UInt", value, pMem)
    DllCall("GlobalUnlock", "Ptr", hMem)
    if (!DllCall("SetClipboardData", "UInt", fmt, "Ptr", hMem, "Ptr")) {
        DllCall("GlobalFree", "Ptr", hMem)
        return false
    }
    return true
}

SetPlainTextClipboardQuiet(text) {
    GMEM_MOVEABLE := 0x0002
    byteSize := StrPut(text, "UTF-16")
    hMem := DllCall("GlobalAlloc", "UInt", GMEM_MOVEABLE, "UPtr", byteSize, "Ptr")
    if (!hMem) {
        return false
    }
    pMem := DllCall("GlobalLock", "Ptr", hMem, "Ptr")
    if (!pMem) {
        DllCall("GlobalFree", "Ptr", hMem)
        return false
    }
    StrPut(text, pMem, "UTF-16")
    DllCall("GlobalUnlock", "Ptr", hMem)

    if (!OpenClipboardWithRetry()) {
        DllCall("GlobalFree", "Ptr", hMem)
        return false
    }

    ok := false
    try {
        if (!DllCall("EmptyClipboard", "Int")) {
            DllCall("GlobalFree", "Ptr", hMem)
            return false
        }
        if (!DllCall("SetClipboardData", "UInt", CF_UNICODETEXT, "Ptr", hMem, "Ptr")) {
            DllCall("GlobalFree", "Ptr", hMem)
            return false
        }
        ; Ownership of hMem transferred to Windows; do not free it after this point.
        SetClipboardDwordFlag(CF_EXCLUDE_MONITOR, 1)
        SetClipboardDwordFlag(CF_CAN_INCLUDE_HISTORY, 0)
        SetClipboardDwordFlag(CF_CAN_UPLOAD_CLOUD, 0)
        ok := true
    } finally {
        DllCall("CloseClipboard")
    }
    return ok
}

CancelPendingClipboardRestore() {
    global PendingRestoreSaved, PendingRestoreSeq, RestoreClipTimerFn
    SetTimer RestoreClipTimerFn, 0
    PendingRestoreSaved := ""
    PendingRestoreSeq := 0
}

RestorePendingClipboard() {
    global PendingRestoreSaved, PendingRestoreSeq, RestoreClipTimerFn
    SetTimer RestoreClipTimerFn, 0
    if (!(PendingRestoreSaved is ClipboardAll)) {
        PendingRestoreSaved := ""
        PendingRestoreSeq := 0
        return
    }
    saved := PendingRestoreSaved
    expectedSeq := PendingRestoreSeq
    PendingRestoreSaved := ""
    PendingRestoreSeq := 0

    ; Only restore if nothing else modified the clipboard in the meantime
    if (GetClipboardSeq() == expectedSeq) {
        try A_Clipboard := saved
    }
}

SendCopy() {
    CancelPendingClipboardRestore()
    proc := GetActiveProcessName()
    if (CtrlShiftTerminals.Has(proc)) {
        SendMapped("^+{vk43}")
    } else if (InsertCopyPasteTerminals.Has(proc)) {
        SendMapped("^{Insert}")
    } else {
        SendMapped("^{vk43}")
    }
}

SendPasteKeys() {
    proc := GetActiveProcessName()
    if (CtrlShiftTerminals.Has(proc)) {
        SendMapped("^+{vk56}")
    } else if (InsertCopyPasteTerminals.Has(proc)) {
        SendMapped("+{Insert}")
    } else {
        SendMapped("^{vk56}")
    }
}

SendPaste() {
    ; If a plain-text paste temporarily stripped the clipboard, restore
    ; the original rich clipboard immediately before a normal paste.
    RestorePendingClipboard()
    SendPasteKeys()
}

PasteWithoutFormatting() {
    global PendingRestoreSaved, PendingRestoreSeq, RestoreClipTimerFn

    ; If the clipboard is currently in our temporary stripped plain-text state
    ; (rapid repeated Alt + Shift + V), keep the original saved snapshot and
    ; extend the restore window.
    if ((PendingRestoreSaved is ClipboardAll) && GetClipboardSeq() == PendingRestoreSeq) {
        SetTimer RestoreClipTimerFn, -350
        SendPasteKeys()
        return
    }

    CancelPendingClipboardRestore()

    ; Only operate on text clipboards; leave images and copied files untouched.
    hasUnicode := DllCall("IsClipboardFormatAvailable", "UInt", CF_UNICODETEXT, "Int")
    hasAnsi := DllCall("IsClipboardFormatAvailable", "UInt", CF_TEXT, "Int")
    if (!hasUnicode && !hasAnsi) {
        return
    }

    ; Fast path: clipboard already contains only plain text.
    if (!ClipboardHasRichFormats()) {
        SendPasteKeys()
        return
    }

    plainText := ""
    try plainText := A_Clipboard
    if (plainText == "") {
        return
    }

    saved := ""
    try saved := ClipboardAll()
    if (!(saved is ClipboardAll)) {
        return
    }

    if (!SetPlainTextClipboardQuiet(plainText)) {
        return
    }

    PendingRestoreSaved := saved
    PendingRestoreSeq := GetClipboardSeq()
    SetTimer RestoreClipTimerFn, -350

    SendPasteKeys()
}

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

; =========================================================
; Tab shortcuts — work in all browsers, File Explorer, editors,
; and modern terminals without overwriting Ctrl + W / T / Shift+T.
; All bindings use virtual key codes ($!vkXX / $!+vkXX) so they stay
; layout-independent and never trigger on AltGr (Ctrl + Alt) chords.
; =========================================================
; Alt + W -> Close tab (Ctrl + W; Ctrl + Shift + W in modern terminals)
$!vk57:: {
    if (CtrlShiftTabTerminals.Has(GetActiveProcessName())) {
        SendMapped("^+{vk57}")
    } else {
        SendMapped("^{vk57}")
    }
}

; Alt + T -> Open new tab (Ctrl + T; Ctrl + Shift + T in modern terminals)
$!vk54:: {
    if (CtrlShiftTabTerminals.Has(GetActiveProcessName())) {
        SendMapped("^+{vk54}")
    } else {
        SendMapped("^{vk54}")
    }
}

; Alt + Shift + T -> Reopen last closed tab (Ctrl + Shift + T)
$!+vk54::SendMapped("^+{vk54}")

; =========================================================
; Universal editing & file shortcuts — original Ctrl shortcuts
; are untouched and continue working normally.
; =========================================================
; Alt + A -> Select all (Ctrl + A; Ctrl + Shift + A in Windows Terminal)
$!vk41:: {
    if (GetActiveProcessName() == "windowsterminal.exe") {
        SendMapped("^+{vk41}")
    } else {
        SendMapped("^{vk41}")
    }
}

; Alt + C -> Copy to clipboard (Ctrl + C; terminal-safe copy in terminals)
$!vk43::SendCopy()

; Alt + V -> Paste (Ctrl + V; terminal-safe paste in terminals)
$!vk56::SendPaste()

; Alt + Shift + V -> Paste without formatting (universal across apps)
$!+vk56::PasteWithoutFormatting()

; Alt + S -> Save (Ctrl + S)
$!vk53::SendMapped("^{vk53}")
