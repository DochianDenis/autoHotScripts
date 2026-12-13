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
    "kitty.exe", true,
    "hyper.exe", true,
    "tabby.exe", true,
    "rio.exe", true,
)

GetActiveProcessName() {
    try return StrLower(WinGetProcessName("A"))
    return ""
}

GetCopyPasteStyleForWindow(proc, winClass) {
    if (CtrlShiftTerminals.Has(proc)) {
        return "ctrl_shift"
    }
    if (InsertCopyPasteTerminals.Has(proc) || winClass == "ConsoleWindowClass") {
        return "insert"
    }
    return "standard"
}

GetActiveCopyPasteStyle() {
    hwnd := WinExist("A")
    if (!hwnd) {
        return "standard"
    }
    proc := ""
    winClass := ""
    try proc := StrLower(WinGetProcessName("ahk_id " hwnd))
    try winClass := WinGetClass("ahk_id " hwnd)
    return GetCopyPasteStyleForWindow(proc, winClass)
}

MaskAltIfHeld() {
    ; If Alt is still physically held, emit the mask key so releasing Shift
    ; before Alt cannot trigger Alt + Shift layout switching or focus app menu bars.
    if (GetKeyState("Alt", "P")) {
        Send "{Blind}{vkE8}"
    }
}

SendMapped(keys) {
    Send keys
    MaskAltIfHeld()
}

; =========================================================
; Plain-text paste helpers (Alt + Shift + V)
; Works across apps (including Office, WordPad, Outlook, etc.)
; by temporarily placing only CF_UNICODETEXT on the clipboard,
; sending standard Paste, and restoring the original clipboard
; asynchronously — marking both the temporary write and the
; restoration excluded from Windows Clipboard History & monitors.
; =========================================================
global CF_TEXT := 1
global CF_OEMTEXT := 7
global CF_UNICODETEXT := 13
global CF_LOCALE := 16

global CF_EXCLUDE_MONITOR := DllCall("RegisterClipboardFormatW", "Str", "ExcludeClipboardContentFromMonitorProcessing", "UInt")
global CF_CAN_INCLUDE_HISTORY := DllCall("RegisterClipboardFormatW", "Str", "CanIncludeInClipboardHistory", "UInt")
global CF_CAN_UPLOAD_CLOUD := DllCall("RegisterClipboardFormatW", "Str", "CanUploadToCloudClipboard", "UInt")

global CLIPBOARD_RESTORE_DELAY_MS := 500
global CLIPBOARD_RESTORE_RETRY_MS := 200
global CLIPBOARD_RESTORE_MAX_RETRIES := 3

global PendingRestoreSaved := ""
global PendingRestoreSeq := 0
global PendingRestoreRetries := 0
global RestoreClipTimerFn := RestorePendingClipboard.Bind(false)

; Always return 0 so OnExit never blocks script exit or reload
OnExit((*) => (RestorePendingClipboard(true), 0))

GetClipboardSeq() {
    return DllCall("GetClipboardSequenceNumber", "UInt")
}

OpenClipboardWithRetry(retries := 20, delayMs := 10) {
    loop retries {
        if (DllCall("OpenClipboard", "Ptr", A_ScriptHwnd, "Int")) {
            return true
        }
        if (A_Index < retries) {
            Sleep delayMs
        }
    }
    return false
}

IsQuietFlagFormat(fmt) {
    return ((CF_EXCLUDE_MONITOR && fmt == CF_EXCLUDE_MONITOR)
        || (CF_CAN_INCLUDE_HISTORY && fmt == CF_CAN_INCLUDE_HISTORY)
        || (CF_CAN_UPLOAD_CLOUD && fmt == CF_CAN_UPLOAD_CLOUD))
}

IsPlainTextOnlyFormat(fmt) {
    return (fmt == CF_TEXT
        || fmt == CF_OEMTEXT
        || fmt == CF_UNICODETEXT
        || fmt == CF_LOCALE
        || IsQuietFlagFormat(fmt))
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

QuietFlagsByteSize() {
    total := 0
    if (CF_EXCLUDE_MONITOR) {
        total += 12
    }
    if (CF_CAN_INCLUDE_HISTORY) {
        total += 12
    }
    if (CF_CAN_UPLOAD_CLOUD) {
        total += 12
    }
    return total
}

AppendQuietFlags(buf, offset) {
    if (CF_EXCLUDE_MONITOR) {
        NumPut("UInt", CF_EXCLUDE_MONITOR, "UInt", 4, "UInt", 1, buf, offset)
        offset += 12
    }
    if (CF_CAN_INCLUDE_HISTORY) {
        NumPut("UInt", CF_CAN_INCLUDE_HISTORY, "UInt", 4, "UInt", 0, buf, offset)
        offset += 12
    }
    if (CF_CAN_UPLOAD_CLOUD) {
        NumPut("UInt", CF_CAN_UPLOAD_CLOUD, "UInt", 4, "UInt", 0, buf, offset)
        offset += 12
    }
    return offset
}

BuildQuietPlainTextClip(text) {
    textBytes := StrPut(text, "UTF-16")
    buf := Buffer(8 + textBytes + QuietFlagsByteSize() + 4, 0)
    offset := 0
    NumPut("UInt", CF_UNICODETEXT, "UInt", textBytes, buf, offset)
    offset += 8
    StrPut(text, buf.Ptr + offset, "UTF-16")
    offset += textBytes
    offset := AppendQuietFlags(buf, offset)
    NumPut("UInt", 0, buf, offset)
    return ClipboardAll(buf)
}

; Wraps a ClipboardAll snapshot with monitor/history/cloud exclusion flags so
; restoring the original clipboard never pollutes Windows Clipboard History.
; Reuses the original object with zero copy when all quiet flags are already set.
MakeQuietClipboardAll(saved) {
    if (!(saved is ClipboardAll) || saved.Size < 4) {
        return saved
    }

    hasExcl := !CF_EXCLUDE_MONITOR
    hasHist := !CF_CAN_INCLUDE_HISTORY
    hasCloud := !CF_CAN_UPLOAD_CLOUD
    contentBytes := 0
    offset := 0

    while (offset + 4 <= saved.Size) {
        fmt := NumGet(saved, offset, "UInt")
        offset += 4
        if (fmt == 0) {
            break
        }
        if (offset + 4 > saved.Size) {
            return saved
        }
        sz := NumGet(saved, offset, "UInt")
        offset += 4
        if (offset + sz > saved.Size) {
            return saved
        }

        if (CF_EXCLUDE_MONITOR && fmt == CF_EXCLUDE_MONITOR) {
            if (sz == 4 && NumGet(saved, offset, "UInt") == 1) {
                hasExcl := true
            }
        } else if (CF_CAN_INCLUDE_HISTORY && fmt == CF_CAN_INCLUDE_HISTORY) {
            if (sz == 4 && NumGet(saved, offset, "UInt") == 0) {
                hasHist := true
            }
        } else if (CF_CAN_UPLOAD_CLOUD && fmt == CF_CAN_UPLOAD_CLOUD) {
            if (sz == 4 && NumGet(saved, offset, "UInt") == 0) {
                hasCloud := true
            }
        } else {
            contentBytes += 8 + sz
        }
        offset += sz
    }

    if (contentBytes == 0 || (hasExcl && hasHist && hasCloud)) {
        return saved
    }

    buf := Buffer(contentBytes + QuietFlagsByteSize() + 4, 0)
    writeOff := 0
    offset := 0

    while (offset + 4 <= saved.Size) {
        fmt := NumGet(saved, offset, "UInt")
        offset += 4
        if (fmt == 0) {
            break
        }
        sz := NumGet(saved, offset, "UInt")
        offset += 4
        if (!IsQuietFlagFormat(fmt)) {
            NumPut("UInt", fmt, "UInt", sz, buf, writeOff)
            writeOff += 8
            if (sz > 0) {
                DllCall("RtlMoveMemory", "Ptr", buf.Ptr + writeOff, "Ptr", saved.Ptr + offset, "UPtr", sz)
                writeOff += sz
            }
        }
        offset += sz
    }

    writeOff := AppendQuietFlags(buf, writeOff)
    NumPut("UInt", 0, buf, writeOff)
    return ClipboardAll(buf)
}

ClearPendingRestoreState() {
    global PendingRestoreSaved, PendingRestoreSeq, PendingRestoreRetries
    PendingRestoreSaved := ""
    PendingRestoreSeq := 0
    PendingRestoreRetries := 0
}

CancelPendingClipboardRestore() {
    prevCritical := Critical("On")
    try {
        global RestoreClipTimerFn
        SetTimer RestoreClipTimerFn, 0
        ClearPendingRestoreState()
    } finally {
        Critical(prevCritical)
    }
}

RestorePendingClipboard(isFinal := false) {
    prevCritical := Critical("On")
    try {
        global PendingRestoreSaved, PendingRestoreSeq, PendingRestoreRetries, RestoreClipTimerFn
        SetTimer RestoreClipTimerFn, 0
        if (!(PendingRestoreSaved is ClipboardAll) || GetClipboardSeq() != PendingRestoreSeq) {
            ClearPendingRestoreState()
            return
        }

        try {
            A_Clipboard := PendingRestoreSaved
            ClearPendingRestoreState()
        } catch {
            if (!isFinal && PendingRestoreRetries < CLIPBOARD_RESTORE_MAX_RETRIES) {
                PendingRestoreRetries += 1
                SetTimer RestoreClipTimerFn, -CLIPBOARD_RESTORE_RETRY_MS
            } else {
                ClearPendingRestoreState()
            }
        }
    } finally {
        Critical(prevCritical)
    }
}

SendCopy() {
    prevCritical := Critical("On")
    try {
        CancelPendingClipboardRestore()
        style := GetActiveCopyPasteStyle()
        if (style == "ctrl_shift") {
            SendMapped("^+{vk43}")
        } else if (style == "insert") {
            SendMapped("^{Insert}")
        } else {
            SendMapped("^{vk43}")
        }
    } finally {
        Critical(prevCritical)
    }
}

SendPasteKeys(style := "") {
    if (style == "") {
        style := GetActiveCopyPasteStyle()
    }
    if (style == "ctrl_shift") {
        SendMapped("^+{vk56}")
    } else if (style == "insert") {
        SendMapped("+{Insert}")
    } else {
        SendMapped("^{vk56}")
    }
}

SendPaste() {
    prevCritical := Critical("On")
    try {
        ; If a plain-text paste temporarily stripped the clipboard, restore
        ; the original rich clipboard immediately before a normal paste.
        RestorePendingClipboard(false)
        SendPasteKeys()
    } finally {
        Critical(prevCritical)
    }
}

PasteWithoutFormatting() {
    prevCritical := Critical("On")
    try {
        global PendingRestoreSaved, PendingRestoreSeq, PendingRestoreRetries, RestoreClipTimerFn

        ; Mask Alt + Shift immediately before any slow clipboard reads or early
        ; returns so releasing Shift/Alt never switches keyboard layout or focuses menus.
        MaskAltIfHeld()

        style := GetActiveCopyPasteStyle()

        ; If the clipboard is currently in our temporary stripped plain-text state
        ; (rapid repeated Alt + Shift + V), keep the original saved snapshot and
        ; extend the restore window.
        if ((PendingRestoreSaved is ClipboardAll) && GetClipboardSeq() == PendingRestoreSeq) {
            PendingRestoreRetries := 0
            SetTimer RestoreClipTimerFn, -CLIPBOARD_RESTORE_DELAY_MS
            SendPasteKeys(style)
            return
        }

        CancelPendingClipboardRestore()

        ; Only operate on text clipboards; leave images and copied files untouched.
        hasUnicode := DllCall("IsClipboardFormatAvailable", "UInt", CF_UNICODETEXT, "Int")
        hasAnsi := DllCall("IsClipboardFormatAvailable", "UInt", CF_TEXT, "Int")
        if (!hasUnicode && !hasAnsi) {
            return
        }

        ; Fast path: terminals only paste plain text, or clipboard already has no rich formats.
        if (style != "standard" || !ClipboardHasRichFormats()) {
            SendPasteKeys(style)
            return
        }

        plainText := ""
        try plainText := A_Clipboard
        if (plainText == "") {
            return
        }

        saved := ""
        try saved := ClipboardAll()
        if (!(saved is ClipboardAll) || saved.Size == 0) {
            return
        }

        quietSaved := MakeQuietClipboardAll(saved)
        saved := ""

        try {
            A_Clipboard := BuildQuietPlainTextClip(plainText)
        } catch {
            return
        }

        PendingRestoreSaved := quietSaved
        PendingRestoreSeq := GetClipboardSeq()
        PendingRestoreRetries := 0
        SetTimer RestoreClipTimerFn, -CLIPBOARD_RESTORE_DELAY_MS

        SendPasteKeys(style)
    } finally {
        Critical(prevCritical)
    }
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
    GA_ROOT := 2
    rootHwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", GA_ROOT, "Ptr")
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
        SendMapped("!{F4}")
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
