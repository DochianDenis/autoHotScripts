#Requires AutoHotkey v2.0
#SingleInstance Force
SendMode "Input"
SetWorkingDir A_ScriptDir
#WinActivateForce
SetWinDelay -1
SetControlDelay -1

; Force the low-level keyboard hook so hotkeys trigger reliably in fullscreen apps/games
; and intercept competing shortcuts (such as display driver screen-rotation bindings)
#UseHook true
InstallKeybdHook true

; Keep the keyboard hook responsive under heavy CPU/GPU load
try ProcessSetPriority "High"

; Prevent releasing Alt from focusing app menu bars without sending a stray Ctrl key
A_MenuMaskKey := "vkE8"

; Optional: uncomment the lines below to auto-elevate on launch (needed only if
; you want shortcuts to control windows running as Administrator).
; if !A_IsAdmin {
;     try Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
;     ExitApp
; }

#Include "%A_LineFile%\..\VD.ah2"

; =========================================================
; Configuration
; =========================================================
; Optional: uncomment the line below to automatically ensure 5 desktops exist at startup
; VD.createUntil(5)

; When true, moving past the leftmost/rightmost monitor wraps around to the opposite end.
; Set to false to stop at the edge monitor instead.
global WrapAround := true

; =========================================================
; Virtual Desktops (powered by VD.ah2)
; =========================================================
MaskAltIfHeld() {
    ; If Alt is still physically held, emit the mask key so releasing Shift
    ; before Alt cannot trigger Alt + Shift layout switching or focus app menu bars.
    if (GetKeyState("Alt", "P")) {
        Send "{Blind}{vkE8}"
    }
}

; Safe desktop switch (ignores non-existent desktops and redundant switches to current desktop)
GoToDesktopSafe(num) {
    MaskAltIfHeld()
    if (num >= 1 && num <= VD.getCount() && num != VD.getCurrentDesktopNum()) {
        VD.goToDesktopNum(num)
    }
}

GoToRelativeSafe(offset) {
    MaskAltIfHeld()
    if (VD.getCount() > 1) {
        VD.goToRelativeDesktopNum(offset)
    }
}

; Flash-free move + follow:
; Temporarily pins the active window before switching desktops so it stays continuously visible
; across the transition (avoiding VD.ah2's hide -> activate-desktop -> switch wallpaper flash),
; then unpins it once on the destination desktop.
MoveWindowAndFollowNoFlash(targetDesktopNum) {
    MaskAltIfHeld()
    if (targetDesktopNum < 1 || targetDesktopNum > VD.getCount()) {
        return
    }
    found := VD._tryGetValidWindow("A")
    if (!found) {
        return
    }
    theHwnd := found[1]
    thePView := found[2]
    currentDesktopNum := VD.getCurrentDesktopNum()
    if (currentDesktopNum == targetDesktopNum) {
        return
    }
    IVirtualDesktop := VD._GetDesktops_Obj().GetAt(targetDesktopNum)
    if (!IVirtualDesktop) {
        return
    }

    wasPinned := VD._dll_IsViewPinned(thePView)
    pinnedTemporarily := false
    if (!wasPinned) {
        hrPin := DllCall(VD.ptr_PinView, "Ptr", VD.IVirtualDesktopPinnedApps.Ptr, "Ptr", thePView, "Int")
        pinnedTemporarily := (hrPin == 0)
    }

    if (pinnedTemporarily || wasPinned) {
        VD._dll_SwitchDesktop(IVirtualDesktop)
        loop 30 {
            if (VD.getCurrentDesktopNum() == targetDesktopNum) {
                break
            }
            Sleep 5
        }
        if (pinnedTemporarily) {
            VD._dll_UnpinView(thePView)
            if (VD._desktopNum_from_pView(thePView) != targetDesktopNum) {
                VD._dll_MoveViewToDesktop(thePView, IVirtualDesktop)
            }
        }
    } else {
        ; Fallback if a window cannot be pinned: move & switch immediately back-to-back
        VD._dll_MoveViewToDesktop(thePView, IVirtualDesktop)
        VD._dll_SwitchDesktop(IVirtualDesktop)
        loop 30 {
            if (VD.getCurrentDesktopNum() == targetDesktopNum) {
                break
            }
            Sleep 5
        }
    }

    if (WinExist("ahk_id " theHwnd)) {
        DllCall("SetForegroundWindow", "Ptr", theHwnd)
    }
}

MoveWindowRelativeSafe(offset) {
    if (VD.getCount() < 2) {
        return
    }
    target := VD.getRelativeDesktopNum(VD.getCurrentDesktopNum(), offset)
    MoveWindowAndFollowNoFlash(target)
}

; =========================================================
; Multi-Monitor Window Movement — Win32 constants & helpers
; =========================================================
global GA_ROOT := 2
global MONITOR_DEFAULTTONEAREST := 2
global MDT_EFFECTIVE_DPI := 0

global GWL_STYLE := -16
global WS_CAPTION := 0x00C00000
global WS_THICKFRAME := 0x00040000

global SW_SHOWNORMAL := 1
global SW_MAXIMIZE := 3
global SW_RESTORE := 9

global SWP_NOSIZE := 0x0001
global SWP_NOZORDER := 0x0004
global SWP_NOACTIVATE := 0x0010

global DWMWA_TRANSITIONS_FORCEDISABLED := 3
global DWMWA_EXTENDED_FRAME_BOUNDS := 9

global SNAP_EDGE_TOLERANCE_PX := 12
global FULLSCREEN_EDGE_TOLERANCE_PX := 2
global TILE_FRACTION_TOLERANCE := 0.015
global TILE_FRACTIONS := [0.25, 1 / 3, 0.5, 2 / 3, 0.75]

; Optional Windows 10/11 API to detect Aero-Snapped / Snap-Layout arranged windows
global pIsWindowArranged := 0
try {
    hUser32 := DllCall("GetModuleHandleW", "Str", "user32.dll", "Ptr")
    if (hUser32) {
        pIsWindowArranged := DllCall("GetProcAddress", "Ptr", hUser32, "AStr", "IsWindowArranged", "Ptr")
    }
}

; Shell windows and system hosts that should never be moved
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
    "XamlExplorerHostIslandWindow", true,
)

global ProtectedProcesses := Map(
    "startmenuexperiencehost.exe", true,
    "shellexperiencehost.exe", true,
    "searchhost.exe", true,
    "searchapp.exe", true,
    "lockapp.exe", true,
)

; Enable Per-Monitor V2 DPI awareness so multi-monitor coordinates, work areas,
; and window sizes stay exact across displays with different scaling factors.
EnsurePerMonitorDpi() {
    ; DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
    ; Fallback to DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE = -3 on older Windows 10 builds
    try {
        if (DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")) {
            return
        }
    }
    try DllCall("SetThreadDpiAwarenessContext", "Ptr", -3, "Ptr")
}

EnsurePerMonitorDpi()

Clamp(val, minVal, maxVal) {
    if (val < minVal) {
        return minVal
    }
    if (val > maxVal) {
        return maxVal
    }
    return val
}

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

GetWindowStyle(hwnd) {
    if (A_PtrSize == 8) {
        return DllCall("GetWindowLongPtrW", "Ptr", hwnd, "Int", GWL_STYLE, "Ptr")
    }
    return DllCall("GetWindowLongW", "Ptr", hwnd, "Int", GWL_STYLE, "Int")
}

IsWindowArranged(hwnd) {
    if (!pIsWindowArranged) {
        return false
    }
    return DllCall(pIsWindowArranged, "Ptr", hwnd, "Int") != 0
}

SetDwmTransitionsDisabled(hwnd, disabled) {
    val := Buffer(4, 0)
    NumPut("Int", disabled ? 1 : 0, val, 0)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", DWMWA_TRANSITIONS_FORCEDISABLED, "Ptr", val, "UInt", 4, "Int")
}

GetWindowRectObj(hwnd) {
    rc := Buffer(16, 0)
    if (!DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rc, "Int")) {
        return ""
    }
    return {
        L: NumGet(rc, 0, "Int"),
        T: NumGet(rc, 4, "Int"),
        R: NumGet(rc, 8, "Int"),
        B: NumGet(rc, 12, "Int"),
    }
}

GetVisibleRectObj(hwnd, fallbackRect := "") {
    rc := Buffer(16, 0)
    if (DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", DWMWA_EXTENDED_FRAME_BOUNDS, "Ptr", rc, "UInt", 16, "Int") == 0) {
        l := NumGet(rc, 0, "Int")
        t := NumGet(rc, 4, "Int")
        r := NumGet(rc, 8, "Int")
        b := NumGet(rc, 12, "Int")
        if (r > l && b > t) {
            return {L: l, T: t, R: r, B: b}
        }
    }
    return fallbackRect != "" ? fallbackRect : GetWindowRectObj(hwnd)
}

; Returns both the outer window rect and the visible DWM frame rect along with
; the invisible drop-shadow/resize border padding on each side.
GetFramePadding(hwnd) {
    win := GetWindowRectObj(hwnd)
    if (!win) {
        return ""
    }
    vis := GetVisibleRectObj(hwnd, win)
    padL := Max(0, vis.L - win.L)
    padT := Max(0, vis.T - win.T)
    padR := Max(0, win.R - vis.R)
    padB := Max(0, win.B - vis.B)
    ; Sanity guard: DWM invisible borders are small (typically 0-24px even at high DPI).
    if (padL > 64 || padT > 64 || padR > 64 || padB > 64) {
        padL := 0
        padT := 0
        padR := 0
        padB := 0
        vis := win
    }
    return {win: win, vis: vis, padL: padL, padT: padT, padR: padR, padB: padB}
}

GetMonitorDpi(hMon) {
    dpiX := 96
    dpiY := 96
    try {
        hr := DllCall("Shcore\GetDpiForMonitor", "Ptr", hMon, "Int", MDT_EFFECTIVE_DPI, "UInt*", &dpiX, "UInt*", &dpiY, "Int")
        if (hr != 0 || dpiX <= 0 || dpiY <= 0) {
            dpiX := 96
            dpiY := 96
        }
    } catch {
        dpiX := 96
        dpiY := 96
    }
    return {x: dpiX, y: dpiY}
}

CompareMonitors(a, b) {
    if (a.L != b.L) {
        return a.L < b.L ? -1 : 1
    }
    if (a.T != b.T) {
        return a.T < b.T ? -1 : 1
    }
    if (a.R != b.R) {
        return a.R < b.R ? -1 : 1
    }
    if (a.B != b.B) {
        return a.B < b.B ? -1 : 1
    }
    return a.hMon < b.hMon ? -1 : (a.hMon > b.hMon ? 1 : 0)
}

SortMonitors(monitors) {
    n := monitors.Length
    loop n - 1 {
        i := A_Index + 1
        key := monitors[i]
        j := i - 1
        while (j >= 1 && CompareMonitors(monitors[j], key) > 0) {
            monitors[j + 1] := monitors[j]
            j -= 1
        }
        monitors[j + 1] := key
    }
    return monitors
}

GetSortedMonitors() {
    monitors := []

    EnumProc(hMon, hdc, lprc, dwData) {
        mi := Buffer(40, 0)
        NumPut("UInt", 40, mi, 0)
        if (DllCall("GetMonitorInfoW", "Ptr", hMon, "Ptr", mi, "Int")) {
            l := NumGet(mi, 4, "Int")
            t := NumGet(mi, 8, "Int")
            r := NumGet(mi, 12, "Int")
            b := NumGet(mi, 16, "Int")
            wl := NumGet(mi, 20, "Int")
            wt := NumGet(mi, 24, "Int")
            wr := NumGet(mi, 28, "Int")
            wb := NumGet(mi, 32, "Int")
            dpi := GetMonitorDpi(hMon)
            monitors.Push({
                hMon: hMon,
                L: l, T: t, R: r, B: b,
                W: r - l, H: b - t,
                WL: wl, WT: wt, WR: wr, WB: wb,
                WW: wr - wl, WH: wb - wt,
                dpiX: dpi.x, dpiY: dpi.y,
            })
        }
        return 1
    }

    cb := CallbackCreate(EnumProc, "Fast", 4)
    try {
        DllCall("EnumDisplayMonitors", "Ptr", 0, "Ptr", 0, "Ptr", cb, "Ptr", 0, "Int")
    } finally {
        CallbackFree(cb)
    }

    if (monitors.Length > 1) {
        SortMonitors(monitors)
    }
    return monitors
}

FindMonitorIndexForWindow(hwnd, monitors) {
    hMon := DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", MONITOR_DEFAULTTONEAREST, "Ptr")
    if (!hMon) {
        return 0
    }
    for i, mon in monitors {
        if (mon.hMon == hMon) {
            return i
        }
    }
    return 0
}

FindMonitorForWindow(hwnd, monitors, fallbackMon) {
    idx := FindMonitorIndexForWindow(hwnd, monitors)
    return idx ? monitors[idx] : fallbackMon
}

GetAdjacentMonitorIndex(curIdx, direction, count, wrap := true) {
    if (count < 2 || curIdx < 1 || curIdx > count) {
        return 0
    }
    if (wrap) {
        zeroBased := Mod(curIdx - 1 + direction, count)
        if (zeroBased < 0) {
            zeroBased += count
        }
        return zeroBased + 1
    }
    target := curIdx + direction
    if (target < 1 || target > count) {
        return 0
    }
    return target
}

; =========================================================
; Geometry mapping across monitors (mixed resolution & DPI)
; =========================================================
IsTileFraction(ratio) {
    for frac in TILE_FRACTIONS {
        if (Abs(ratio - frac) <= TILE_FRACTION_TOLERANCE) {
            return true
        }
    }
    return false
}

IsBorderlessFullscreen(vis, mon, style) {
    coversFullMon := (vis.L <= mon.L + FULLSCREEN_EDGE_TOLERANCE_PX
        && vis.T <= mon.T + FULLSCREEN_EDGE_TOLERANCE_PX
        && vis.R >= mon.R - FULLSCREEN_EDGE_TOLERANCE_PX
        && vis.B >= mon.B - FULLSCREEN_EDGE_TOLERANCE_PX)
    if (!coversFullMon) {
        return false
    }

    ; If the monitor has a taskbar (work area smaller than full monitor) and the window
    ; still covers the full monitor rect, it is definitely fullscreen.
    workDiffersFromMon := (mon.WL != mon.L || mon.WT != mon.T || mon.WR != mon.R || mon.WB != mon.B)
    if (workDiffersFromMon) {
        return true
    }

    ; On a taskbar-less monitor where work area == monitor rect, distinguish true borderless/F11
    ; fullscreen (no WS_CAPTION) from a regular maximized or full-work-area titled window.
    hasCaption := (style & WS_CAPTION) == WS_CAPTION
    return !hasCaption
}

ComputeAxisMapping(visStart, visEnd, srcStart, srcEnd, dstStart, dstEnd, dpiScale, isResizable, scaleProportionally) {
    visLen := visEnd - visStart
    srcLen := srcEnd - srcStart
    dstLen := dstEnd - dstStart

    if (srcLen <= 0 || dstLen <= 0 || visLen <= 0) {
        return {start: dstStart, len: Max(1, Min(visLen, dstLen)), frac: 0.0}
    }

    slackSrc := srcLen - visLen
    if (slackSrc > 0) {
        frac := Clamp((visStart - srcStart) / slackSrc, 0.0, 1.0)
    } else {
        frac := 0.5
    }

    if (!isResizable) {
        projLen := Min(Max(1, Round(visLen * dpiScale)), dstLen)
        newStart := dstStart + Round(frac * (dstLen - projLen))
        return {start: newStart, len: visLen, frac: frac}
    }

    if (scaleProportionally) {
        touchesStart := Abs(visStart - srcStart) <= SNAP_EDGE_TOLERANCE_PX
        touchesEnd := Abs(visEnd - srcEnd) <= SNAP_EDGE_TOLERANCE_PX

        if (touchesStart && touchesEnd) {
            return {start: dstStart, len: dstLen, frac: 0.0}
        }
        if (touchesStart) {
            newLen := Clamp(Round(visLen * dstLen / srcLen), 1, dstLen)
            return {start: dstStart, len: newLen, frac: 0.0}
        }
        if (touchesEnd) {
            newLen := Clamp(Round(visLen * dstLen / srcLen), 1, dstLen)
            return {start: dstEnd - newLen, len: newLen, frac: 1.0}
        }

        newStart := dstStart + Round((visStart - srcStart) * dstLen / srcLen)
        newEnd := dstStart + Round((visEnd - srcStart) * dstLen / srcLen)
        newLen := Clamp(newEnd - newStart, 1, dstLen)
        newStart := Clamp(newStart, dstStart, dstEnd - newLen)
        return {start: newStart, len: newLen, frac: frac}
    }

    newLen := Clamp(Round(visLen * dpiScale), 1, dstLen)
    newStart := dstStart + Round(frac * (dstLen - newLen))
    return {start: newStart, len: newLen, frac: frac}
}

ComputeTargetVisibleRect(vis, srcMon, dstMon, isResizable, isArranged, allowSnapScaling := true) {
    visW := vis.R - vis.L
    visH := vis.B - vis.T

    scaleH := false
    scaleV := false
    if (isResizable && allowSnapScaling && srcMon.WW > 0 && srcMon.WH > 0) {
        touchesL := Abs(vis.L - srcMon.WL) <= SNAP_EDGE_TOLERANCE_PX
        touchesR := Abs(vis.R - srcMon.WR) <= SNAP_EDGE_TOLERANCE_PX
        touchesT := Abs(vis.T - srcMon.WT) <= SNAP_EDGE_TOLERANCE_PX
        touchesB := Abs(vis.B - srcMon.WB) <= SNAP_EDGE_TOLERANCE_PX

        fullW := touchesL && touchesR
        fullH := touchesT && touchesB
        touchesH := touchesL || touchesR
        touchesV := touchesT || touchesB

        ratioW := visW / srcMon.WW
        ratioH := visH / srcMon.WH

        scaleH := isArranged || fullW || (fullH && IsTileFraction(ratioW)) || (touchesH && touchesV && IsTileFraction(ratioW))
        scaleV := isArranged || fullH || (fullW && IsTileFraction(ratioH)) || (touchesH && touchesV && IsTileFraction(ratioH))
    }

    dpiScaleX := srcMon.dpiX > 0 ? (dstMon.dpiX / srcMon.dpiX) : 1.0
    dpiScaleY := srcMon.dpiY > 0 ? (dstMon.dpiY / srcMon.dpiY) : 1.0

    mapX := ComputeAxisMapping(vis.L, vis.R, srcMon.WL, srcMon.WR, dstMon.WL, dstMon.WR, dpiScaleX, isResizable, scaleH)
    mapY := ComputeAxisMapping(vis.T, vis.B, srcMon.WT, srcMon.WB, dstMon.WT, dstMon.WB, dpiScaleY, isResizable, scaleV)

    return {
        L: mapX.start,
        T: mapY.start,
        W: mapX.len,
        H: mapY.len,
        fracX: mapX.frac,
        fracY: mapY.frac,
    }
}

; =========================================================
; Window movement routines (fullscreen, maximized, normal)
; =========================================================
MoveFullscreenWindow(hwnd, srcMon, dstMon, isZoomed) {
    ApplyFullscreenPos(targetHwnd, mon) {
        metrics := GetFramePadding(targetHwnd)
        padL := metrics ? metrics.padL : 0
        padT := metrics ? metrics.padT : 0
        padR := metrics ? metrics.padR : 0
        padB := metrics ? metrics.padB : 0
        return DllCall("SetWindowPos",
            "Ptr", targetHwnd,
            "Ptr", 0,
            "Int", mon.L - padL,
            "Int", mon.T - padT,
            "Int", mon.W + padL + padR,
            "Int", mon.H + padT + padB,
            "UInt", SWP_NOZORDER | SWP_NOACTIVATE,
            "Int") != 0
    }

    if (!ApplyFullscreenPos(hwnd, dstMon)) {
        return false
    }

    if (srcMon.dpiX != dstMon.dpiX || srcMon.dpiY != dstMon.dpiY) {
        ApplyFullscreenPos(hwnd, dstMon)
    }

    ; Fallback for fullscreen windows that also carry WS_MAXIMIZE and clamp SetWindowPos
    if (isZoomed) {
        after := GetFramePadding(hwnd)
        if (after && (Abs(after.vis.L - dstMon.L) > 4 || Abs(after.vis.T - dstMon.T) > 4
            || Abs((after.vis.R - after.vis.L) - dstMon.W) > 4 || Abs((after.vis.B - after.vis.T) - dstMon.H) > 4)) {
            SetDwmTransitionsDisabled(hwnd, true)
            try {
                DllCall("ShowWindow", "Ptr", hwnd, "Int", SW_RESTORE)
                ApplyFullscreenPos(hwnd, dstMon)
                DllCall("ShowWindow", "Ptr", hwnd, "Int", SW_MAXIMIZE)
                afterMax := GetFramePadding(hwnd)
                if (afterMax && (Abs((afterMax.vis.R - afterMax.vis.L) - dstMon.W) > 4
                    || Abs((afterMax.vis.B - afterMax.vis.T) - dstMon.H) > 4)) {
                    ApplyFullscreenPos(hwnd, dstMon)
                }
            } finally {
                SetDwmTransitionsDisabled(hwnd, false)
            }
        }
    }

    return true
}

MoveNormalWindow(hwnd, srcMon, dstMon, allowSnapScaling := true) {
    metrics := GetFramePadding(hwnd)
    if (!metrics) {
        return false
    }

    style := GetWindowStyle(hwnd)
    isResizable := (style & WS_THICKFRAME) != 0
    isArranged := allowSnapScaling && IsWindowArranged(hwnd)

    target := ComputeTargetVisibleRect(metrics.vis, srcMon, dstMon, isResizable, isArranged, allowSnapScaling)
    flags := SWP_NOZORDER | SWP_NOACTIVATE | (isResizable ? 0 : SWP_NOSIZE)

    winX := target.L - metrics.padL
    winY := target.T - metrics.padT
    winW := target.W + metrics.padL + metrics.padR
    winH := target.H + metrics.padT + metrics.padB

    if (!DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", winX, "Int", winY, "Int", winW, "Int", winH, "UInt", flags, "Int")) {
        return false
    }

    ; Cross-DPI second pass: moving across monitors with different scaling triggers WM_DPICHANGED,
    ; which can change invisible DWM border thickness and cause apps to apply Windows' suggested size.
    if (srcMon.dpiX != dstMon.dpiX || srcMon.dpiY != dstMon.dpiY) {
        metrics2 := GetFramePadding(hwnd)
        if (metrics2) {
            if (isResizable) {
                winX2 := target.L - metrics2.padL
                winY2 := target.T - metrics2.padT
                winW2 := target.W + metrics2.padL + metrics2.padR
                winH2 := target.H + metrics2.padT + metrics2.padB
                DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", winX2, "Int", winY2, "Int", winW2, "Int", winH2, "UInt", SWP_NOZORDER | SWP_NOACTIVATE, "Int")
            } else {
                actualVisW := metrics2.vis.R - metrics2.vis.L
                actualVisH := metrics2.vis.B - metrics2.vis.T
                newVisL := dstMon.WL + Round(target.fracX * Max(0, dstMon.WW - actualVisW))
                newVisT := dstMon.WT + Round(target.fracY * Max(0, dstMon.WH - actualVisH))
                DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0,
                    "Int", newVisL - metrics2.padL,
                    "Int", newVisT - metrics2.padT,
                    "Int", 0, "Int", 0,
                    "UInt", SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOSIZE, "Int")
            }
        }
    }

    ; Post-move bounds safeguard: if the window enforced a minimum size or custom aspect ratio
    ; that pushed its right/bottom edge past the target work area, nudge position back inside.
    after := GetFramePadding(hwnd)
    if (after) {
        afterW := after.vis.R - after.vis.L
        afterH := after.vis.B - after.vis.T
        clampedL := Clamp(after.vis.L, dstMon.WL, Max(dstMon.WL, dstMon.WR - afterW))
        clampedT := Clamp(after.vis.T, dstMon.WT, Max(dstMon.WT, dstMon.WB - afterH))
        if (clampedL != after.vis.L || clampedT != after.vis.T) {
            DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0,
                "Int", clampedL - after.padL,
                "Int", clampedT - after.padT,
                "Int", 0, "Int", 0,
                "UInt", SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOSIZE, "Int")
        }
    }

    return true
}

MoveMaximizedWindow(hwnd, srcMon, dstMon, monitors) {
    SetDwmTransitionsDisabled(hwnd, true)
    try {
        DllCall("ShowWindow", "Ptr", hwnd, "Int", SW_RESTORE)
        if (DllCall("IsZoomed", "Ptr", hwnd, "Int")) {
            DllCall("ShowWindow", "Ptr", hwnd, "Int", SW_SHOWNORMAL)
        }
        if (DllCall("IsZoomed", "Ptr", hwnd, "Int")) {
            return false
        }

        ; Map restored bounds onto the destination monitor so unmaximizing later stays there
        restoredMon := FindMonitorForWindow(hwnd, monitors, srcMon)
        moved := MoveNormalWindow(hwnd, restoredMon, dstMon, true)

        DllCall("ShowWindow", "Ptr", hwnd, "Int", SW_MAXIMIZE)
        return moved
    } finally {
        SetDwmTransitionsDisabled(hwnd, false)
    }
}

MoveWindowToAdjacentMonitor(hwnd, direction) {
    prevCritical := Critical("On")
    try {
        EnsurePerMonitorDpi()

        if (!hwnd) {
            return false
        }

        ; Normalize to top-level window (GA_ROOT = 2) so dialogs/popups move themselves
        rootHwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", GA_ROOT, "Ptr")
        if (rootHwnd) {
            hwnd := rootHwnd
        }

        if (!WinExist("ahk_id " hwnd)) {
            return false
        }
        if (!DllCall("IsWindowVisible", "Ptr", hwnd, "Int")) {
            return false
        }
        if (DllCall("IsIconic", "Ptr", hwnd, "Int")) {
            return false
        }
        if (DllCall("IsHungAppWindow", "Ptr", hwnd, "Int")) {
            return false
        }
        if (IsProtectedWindow(hwnd)) {
            return false
        }

        monitors := GetSortedMonitors()
        if (monitors.Length < 2) {
            return false
        }

        curIdx := FindMonitorIndexForWindow(hwnd, monitors)
        if (!curIdx) {
            return false
        }

        targetIdx := GetAdjacentMonitorIndex(curIdx, direction, monitors.Length, WrapAround)
        if (!targetIdx || targetIdx == curIdx) {
            return false
        }

        srcMon := monitors[curIdx]
        dstMon := monitors[targetIdx]

        metrics := GetFramePadding(hwnd)
        if (!metrics) {
            return false
        }

        style := GetWindowStyle(hwnd)
        wasActive := (WinExist("A") == hwnd)
        isZoomed := DllCall("IsZoomed", "Ptr", hwnd, "Int") != 0
        isFullscreen := IsBorderlessFullscreen(metrics.vis, srcMon, style)

        if (isFullscreen) {
            moved := MoveFullscreenWindow(hwnd, srcMon, dstMon, isZoomed)
        } else if (isZoomed) {
            moved := MoveMaximizedWindow(hwnd, srcMon, dstMon, monitors)
        } else {
            moved := MoveNormalWindow(hwnd, srcMon, dstMon, true)
        }

        if (moved && wasActive && WinExist("ahk_id " hwnd) && WinExist("A") != hwnd) {
            DllCall("SetForegroundWindow", "Ptr", hwnd)
        }
        return moved
    } finally {
        Critical(prevCritical)
    }
}

MoveActiveWindowToAdjacentMonitor(direction) {
    MaskAltIfHeld()
    hwnd := WinExist("A")
    if (!hwnd) {
        return false
    }
    return MoveWindowToAdjacentMonitor(hwnd, direction)
}

; =========================================================
; Hotkeys — Virtual Desktops
; =========================================================
; Switch virtual desktop Left / Right (Alt + Left / Right)
$!Left::GoToRelativeSafe(-1)
$!Right::GoToRelativeSafe(+1)

; Jump directly to Virtual Desktop 1–5 (Alt + 1/2/3/4/5)
$!1::GoToDesktopSafe(1)
$!2::GoToDesktopSafe(2)
$!3::GoToDesktopSafe(3)
$!4::GoToDesktopSafe(4)
$!5::GoToDesktopSafe(5)

; Move active window Left / Right across virtual desktops and follow (Alt + Shift + Left / Right)
$!+Left::MoveWindowRelativeSafe(-1)
$!+Right::MoveWindowRelativeSafe(+1)

; Move active window to Virtual Desktop 1–5 and follow (Alt + Shift + 1/2/3/4/5)
$!+1::MoveWindowAndFollowNoFlash(1)
$!+2::MoveWindowAndFollowNoFlash(2)
$!+3::MoveWindowAndFollowNoFlash(3)
$!+4::MoveWindowAndFollowNoFlash(4)
$!+5::MoveWindowAndFollowNoFlash(5)

; =========================================================
; Hotkeys — Multi-Monitor Window Movement
; =========================================================
; Move active window Left / Right between monitors (Ctrl + Alt + Left / Right)
$^!Left:: {
    MoveActiveWindowToAdjacentMonitor(-1)
    ; Prevent key auto-repeat from bouncing the window back and forth
    KeyWait "Left", "T1.5"
}

$^!Right:: {
    MoveActiveWindowToAdjacentMonitor(+1)
    ; Prevent key auto-repeat from bouncing the window back and forth
    KeyWait "Right", "T1.5"
}
