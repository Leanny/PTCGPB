; In-game account deletion and injected god pack finalization

FinalizeInjectedGodPackAccount(testing := True) {
    global botConfig, session, DeadCheck

    if (!session.get("injectMethod") || !session.get("loadedAccount"))
        return

    if(testing) {
        session.get("missionDoneList")["accountHasPackInTesting"] := 1
    }
    setMetaData()
    IniWrite, 0, % session.get("scriptIniFile"), UserSettings, DeadCheck

    if (botConfig.get("deleteMethod") = "Inject 13P+" || botConfig.get("deleteMethod") = "Inject Wonderpick 96P+") {
        MarkAccountAsUsed()
        session.set("loadedAccount", false)
    }
}

menuDeleteStart() {
    prof := Prof_Scope(A_ThisFunc)
    global botConfig, session

    if(session.get("keepAccount")) {
        return session.get("keepAccount")
    }
    if(session.get("friended")) {
        SetConfiguredGameSpeed()
    }
    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    Loop {
        if(!session.get("friended"))
            break
        adbClick_wbb(255, 83)
        if(FindOrLoseImage("Create_CountryComboBoxButton", 0, failSafeTime)) { ;if at country continue
            break
        }
        else if(FindOrLoseImage("Menu_AgreementIconInIntroMenu", 0, failSafeTime)) { ; if the clicks in the top right open up the game settings menu then continue to delete account
            Delay(1)
            FindImageAndClick("Menu_RemoveAccountNintendoButtonInMenu", 79, 256, , 1000) ;wait for account menu
            Delay(1)
            session.set("failSafe", A_TickCount)
            failSafeTime := 0
            Loop {
                clickButton := FindOrLoseImage("Common_ColorChangeButton", 0, failSafeTime, 80)
                if(!clickButton) {
                    clickImage := FindOrLoseImage("Menu_DeleteConfimButtonStep1", 0, failSafeTime, 60)
                    if(clickImage) {
                        StringSplit, pos, clickImage, `,  ; Split at ", "
                        adbClick_wbb(pos1, pos2)
                    }
                    else {
                        adbClick_wbb(230, 506)
                    }
                    Delay(1)
                    failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
                    CreateStatusMessage("Waiting to click delete`n(" . failSafeTime . "/45 seconds)")
                }
                else {
                    break
                }
                Delay(1)
            }
            StringSplit, pos, clickButton, `,  ; Split at ", "
            adbClick_wbb(pos1, pos2)
            break
            failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
            CreateStatusMessage("Waiting to click delete`n(" . failSafeTime . "/45 seconds)")
        }
        CreateStatusMessage("Looking for Country/Menu")
        Delay(1)
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
        CreateStatusMessage("Waiting for Country/Menu`n(" . failSafeTime . "/45 seconds)")
    }
    if(session.get("loadedAccount")) {
        ;    FileDelete, % session.get("loadedAccount")
    }
}
