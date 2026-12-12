#Requires AutoHotkey v2.0
#SingleInstance Force
SendMode "Input"
SetWorkingDir A_ScriptDir
#WinActivateForce
SetWinDelay -1
SetControlDelay -1

; Prevent releasing Alt from focusing app menu bars without sending a stray Ctrl key
A_MenuMaskKey := "vkE8"

#Include "%A_LineFile%\..\VD.ah2"

; Optional: uncomment the line below to automatically ensure 5 desktops exist at startup
; VD.createUntil(5)

; Safe desktop switch (ignores non-existent desktops and redundant switches to current desktop)
GoToDesktopSafe(num) {
    if (num >= 1 && num <= VD.getCount() && num != VD.getCurrentDesktopNum()) {
        VD.goToDesktopNum(num)
    }
}

GoToRelativeSafe(offset) {
    if (VD.getCount() > 1) {
        VD.goToRelativeDesktopNum(offset)
    }
}

; Flash-free move + follow:
; Temporarily pins the active window before switching desktops so it stays continuously visible
; across the transition (avoiding VD.ah2's hide -> activate-desktop -> switch wallpaper flash),
; then unpins it once on the destination desktop.
MoveWindowAndFollowNoFlash(targetDesktopNum) {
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
; Switch virtual desktop Left / Right (Alt + Left / Right)
; =========================================================
!Left::GoToRelativeSafe(-1)
!Right::GoToRelativeSafe(+1)

; =========================================================
; Jump directly to Virtual Desktop 1–5 (Alt + 1/2/3/4/5)
; =========================================================
!1::GoToDesktopSafe(1)
!2::GoToDesktopSafe(2)
!3::GoToDesktopSafe(3)
!4::GoToDesktopSafe(4)
!5::GoToDesktopSafe(5)

; =========================================================
; Move active window Left / Right and follow (Alt + Shift + Left / Right)
; =========================================================
!+Left::MoveWindowRelativeSafe(-1)
!+Right::MoveWindowRelativeSafe(+1)

; =========================================================
; Move active window to Desktop 1–5 and follow (Alt + Shift + 1/2/3/4/5)
; =========================================================
!+1::MoveWindowAndFollowNoFlash(1)
!+2::MoveWindowAndFollowNoFlash(2)
!+3::MoveWindowAndFollowNoFlash(3)
!+4::MoveWindowAndFollowNoFlash(4)
!+5::MoveWindowAndFollowNoFlash(5)
