; Toggle handlers for stop, GP test, dev mode and bounding-box debugging

; ToggleStop - For GUI button clicks (stops only THIS instance)
ToggleStop() {
    global botConfig, session, dictionaryData

    ; Check if user has a saved preference for single instance stop
    botConfig.loadIniSectionFromSettingsFile("Extra")
    savedStopPreferenceSingle := (botConfig.get("stopPreferenceSingle") = "") ? "none" : botConfig.get("stopPreferenceSingle")

    if (savedStopPreferenceSingle != "none" && savedStopPreferenceSingle != "ERROR" && savedStopPreferenceSingle != "") {
        LogUserAction("Stop this instance", "saved preference=" . savedStopPreferenceSingle)
        ; Execute the saved preference directly without showing popup
        if (savedStopPreferenceSingle = "immediate") {
            CleanupBeforeExit()
            ExitApp
        } else if (savedStopPreferenceSingle = "wait_end") {
            session.set("stopToggle", true)
            CreateStatusMessage("Stopping script at the end of the run...",,,, false)
        }
        return
    }

    ; Get localized strings
    title := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_confirm_title"]
    btnImmediate := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_immediately"]
    btnWaitEnd := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_wait_end"]
    chkRemember := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_remember_preference"]

    ; Create confirmation GUI with checkbox
    Gui, StopConfirm:New, +AlwaysOnTop +Owner
    Gui, StopConfirm:Color, 0B0C0E, 15171B
    Gui, StopConfirm:Font, s9 Norm cWhite, Segoe UI
    Gui, StopConfirm:Add, Text, x20 y15 w260 Center cE5E9F0, % title
    Gui, StopConfirm:Add, Button, x20 y45 w130 h30 gStopImmediatelySingle BackgroundTrans, % btnImmediate
    Gui, StopConfirm:Add, Button, x160 y45 w130 h30 gStopWaitEndSingle BackgroundTrans, % btnWaitEnd
    Gui, StopConfirm:Add, Checkbox, x20 y85 w260 vRememberStopPreferenceSingle hwndhRememberStopPreferenceSingle cD8DEE9, % chkRemember
    if (IsFunc("Ui_ApplyDarkTheme"))
        Ui_ApplyDarkTheme("StopConfirm")
    Gui, StopConfirm:Show, w310 h115, % title

    session.set("RememberStopPreferenceSingleHwnd", hRememberStopPreferenceSingle)
    return
}

; ToggleStopAll - For Shift+F7 hotkey (stops ALL instances, only called from instance 1)
ToggleStopAll() {
    global botConfig, session, dictionaryData

    ; Check if user has a saved preference
    botConfig.loadIniSectionFromSettingsFile("Extra")
    savedStopPreference := (botConfig.get("stopPreference") = "") ? "none" : botConfig.get("stopPreference")

    if (savedStopPreference != "none" && savedStopPreference != "ERROR" && savedStopPreference != "") {
        LogUserAction("Stop all instances", "saved preference=" . savedStopPreference)
        ; Execute the saved preference directly without showing popup
        if (savedStopPreference = "immediate") {
            StopAllInstances()
        } else if (savedStopPreference = "wait_end") {
            SignalStopAfterRun()
            session.set("stopToggle", true)
            CreateStatusMessage("Stopping script at the end of the run...",,,, false)
        } else if (savedStopPreference = "kill_mumu") {
            Loop, % botConfig.get("Instances") {
                killInstance(A_Index)
                Sleep, 500
            }
            Sleep, 1000
            StopAllInstances()
        }
        return
    }

    ; Get localized strings
    title := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_confirm_title"]
    btnImmediate := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_immediately"]
    btnWaitEnd := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_wait_end"]
    btnKillMumu := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_kill_mumu"]
    chkRemember := dictionaryData[botConfig.get("defaultBotLanguage")]["stop_remember_preference"]

    ; Create confirmation GUI with checkbox
    Gui, StopConfirmAll:New, +AlwaysOnTop +Owner
    Gui, StopConfirmAll:Color, 0B0C0E, 15171B
    Gui, StopConfirmAll:Font, s9 Norm cWhite, Segoe UI
    Gui, StopConfirmAll:Add, Text, x20 y15 w400 Center cE5E9F0, % title
    Gui, StopConfirmAll:Add, Button, x20 y45 w130 h30 gStopImmediatelyAll BackgroundTrans, % btnImmediate
    Gui, StopConfirmAll:Add, Button, x160 y45 w130 h30 gStopWaitEndAll BackgroundTrans, % btnWaitEnd
    Gui, StopConfirmAll:Add, Button, x300 y45 w130 h30 gStopAndKillMuMuAll BackgroundTrans, % btnKillMumu
    Gui, StopConfirmAll:Add, Checkbox, x20 y85 w400 vRememberStopPreference hwndhRememberStopPreference cD8DEE9, % chkRemember
    if (IsFunc("Ui_ApplyDarkTheme"))
        Ui_ApplyDarkTheme("StopConfirmAll")
    Gui, StopConfirmAll:Show, w450 h115, % title

    session.set("RememberStopPreferenceHwnd", hRememberStopPreference)
    return
}

ToggleTestScript() {
    global session

    if(!session.get("GPTest")) {
        LogUserAction("Enter GP Test mode")
        CreateStatusMessage("In GP Test Mode",,,, false)
        session.set("GPTest", true)
    }
    else {
        LogUserAction("Exit GP Test mode")
        CreateStatusMessage("Exiting GP Test Mode",,,, false)
        session.set("GPTest", false)
    }
}

ToggleDevMode() {
    global session, DevBtnBBox, DevBtnBBoxP, DevBtnGrab, DevBtnLogout

    try {
        Gui, DevMode%guiID%:+LastFoundExist
        if (WinExist()) {
            Gui, DevMode%guiID%:Destroy
            if (IsFunc("Ui_ClearButtonAccent"))
                Ui_ClearButtonAccent("1", "ToolbarBtnDev")
            return
        }

        OwnerWND := getMuMuHwnd(session.get("winTitle"))
        if (!OwnerWND) {
            CreateStatusMessage("Failed to create button GUI. Emulator window not found.",,,, false)
            return
        }

        WinGetPos, x, y, Width, Height, ahk_id %OwnerWND%
        x4 := x + 4
        y4 := y + 44

        guiSuffix := session.get("winTitle")
        Gui, DevMode%guiID%:Destroy
        Gui, DevMode%guiID%:New, +Owner%OwnerWND% -AlwaysOnTop +ToolWindow -Caption +LastFound -DPIScale
        Gui, DevMode%guiID%:Margin, 0, 0
        Gui, DevMode%guiID%:Color, 0B0C0E, 15171B
        Gui, DevMode%guiID%:Add, Progress, x0 y0 w275 h1 Background2D323E c2D323E Disabled, 100
        Gui, DevMode%guiID%:Add, Progress, x0 y37 w275 h1 Background2D323E c2D323E Disabled, 100
        Gui, DevMode%guiID%:Font, s8 Bold cWhite, Segoe UI
        Gui, DevMode%guiID%:Add, Button, x3   y6 w65 h26 vDevBtnBBox gbboxScript BackgroundTrans, BBox
        Gui, DevMode%guiID%:Add, Button, x71  y6 w65 h26 vDevBtnBBoxP gbboxNpauseScript BackgroundTrans, BBox+P
        Gui, DevMode%guiID%:Add, Button, x139 y6 w65 h26 vDevBtnGrab gscreenshotscript BackgroundTrans, Grab
        Gui, DevMode%guiID%:Add, Button, x207 y6 w65 h26 vDevBtnLogout gLogout BackgroundTrans, Logout
        if (IsFunc("Ui_ApplyDarkTheme"))
            Ui_ApplyDarkTheme("DevMode" . guiID)
        if (IsFunc("Ui_SetButtonAccent"))
            Ui_SetButtonAccent("DevMode" . guiID, "DevBtnLogout", 0x531F22, 0x6E2A2A, 0x3D1619, 0x8F383D, 0xC45858)
        Gui, DevMode%guiID%:Show, NoActivate x%x4% y%y4% w275 h38, % "Dev Mode" session.get("winTitle")
        if (IsFunc("Ui_SetButtonAccent"))
            Ui_SetButtonAccent("1", "ToolbarBtnDev", 0x20509B, 0x2A63BC, 0x193E7A, 0x4680D9, 0x669BEB)

    }
    catch e {
        CreateStatusMessage("Failed to create button GUI. " . e.Message,,,, false)
    }
}

ToggleBBox() {
    session.set("dbg_bbox", !session.get("dbg_bbox"))
}

TogglebboxNpause() {
    session.set("dbg_bboxNpause", !session.get("dbg_bboxNpause"))
}
