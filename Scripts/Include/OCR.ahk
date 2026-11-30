;===============================================================================
; OCR helpers for PTCGPB (RapidOCR backend)
;===============================================================================
; Feature wrappers:
;   - FindPackStats - OCR pack count from profile
;   - CountShinedust - OCR shinedust value from items
;   - RefinedOCRText - Crop + RapidOCR + pattern validation
;===============================================================================

;-------------------------------------------------------------------------------
; FindPackStats - Navigate to profile and OCR pack count
;-------------------------------------------------------------------------------
FindPackStats() {
    prof := Prof_Scope(A_ThisFunc)
    global session

    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    ; Click for hamburger menu and wait for profile
    Loop {
        adbClick(240, 494)
        if(FindOrLoseImage("Profile_UserNameArrowInSettingMenu", 0, failSafeTime)) {
            break
        } else {
            clickButton := FindOrLoseImage("Common_ColorChangeButton", 0, , 80)
            if(clickButton) {
                StringSplit, pos, clickButton, `,  ; Split at ", "
                adbClick(pos1, pos2)
            }
        }
        Delay(1)
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
    }

    FindImageAndClick("Profile_EditNameButtonIcon", 210, 140, , 200) ; Open profile/stats page and wait

    ; Swipe until you get to trophy
    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    Loop {
        adbSwipe("266 770 266 555 300")
        trophyPos := FindOrLoseImage("Profile_TrophyStandIconInProfile", 0, failSafeTime)
        if(trophyPos){
            StringSplit, pos, trophyPos, `,  ; Split at ", "
            FindImageAndClick("Profile_ShinedustIconInTrophyDetails", (pos1+18), pos2, 30, 200) ; Open pack trophy page and wait
            break
        }
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000

    }

    ; Take screenshot and prepare for OCR
    Sleep, 100

    tempDir := A_ScriptDir . "\temp"
    if !FileExist(tempDir)
        FileCreateDir, %tempDir%

    fullScreenshotFile := tempDir . "\" .  session.get("scriptName") . "_AccountPacks.png"
    adbTakeScreenshot(fullScreenshotFile)

    Sleep, 100

    packValue := 0
    trophyOCR := ""

    ;214, 438, 111x30
    ;214, 434, 111x38
    ;214, 441, 111x24
    session.set("ocrSuccess", 0)
    if(RefinedOCRText(fullScreenshotFile, 214, 438, 111, 30, "0123456789,/", "^\d{1,3}(,\d{3})?\/\d{1,3}(,\d{3})?$", trophyOCR)) {
        ;MsgBox, %trophyOCR%
        ocrParts := StrSplit(trophyOCR, "/")
        session.set("accountOpenPacks", ocrParts[1])
        ;MsgBox, %accountOpenPacks%
        session.get("ocrSuccess", 1)

        UpdateAccount()
    }

    if (FileExist(fullScreenshotFile))
        FileDelete, %fullScreenshotFile%

    FindImageAndClick("Profile_UserNameArrowInSettingMenu", 140, 496, , 200) ; go back to hamburger menu

    Loop {
        adbClick(34,65)
        Delay(1)
        adbClick(34,65)
        Delay(1)
        adbClick(34,65)
        Delay(1)
        if(FindOrLoseImage("Pack_PackPointButton", 0, failSafeTime)) {
            break
        } else {
            adbClick_wbb(141, 480)
            Delay(1)
        }
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
    }
}

;-------------------------------------------------------------------------------
; RefinedOCRText - RapidOCR a screenshot region and validate against a pattern.
; Optional ocrTag selects a CJK recognizer (ja/ko/zh); leave blank for digits/Latin.
;-------------------------------------------------------------------------------
RefinedOCRText(screenshotFile, x, y, w, h, allowedChars, validPattern, ByRef output, ocrTag := "") {
    prof := Prof_Scope(A_ThisFunc)
    success := False
    global session

    scriptName := IsObject(session) ? session.get("scriptName") : "ocr"
    scales := [100, 200]
    for _, scalePercent in scales {
        if (scalePercent = 100) {
            words := RapidOcr_Run(screenshotFile, ocrTag, x, y, w, h)
        } else {
            cropFile := A_Temp . "\rapidocr_refined_crop_" . scriptName . ".png"
            scaleFile := A_Temp . "\rapidocr_refined_scale_" . scriptName . ".png"
            if (!RapidOcr_CropImage(screenshotFile, cropFile, x, y, w, h))
                continue
            if (!RapidOcr_ScalePng(cropFile, scaleFile, scalePercent))
                continue
            words := RapidOcr_Run(scaleFile, ocrTag)
        }
        output := RapidOcr_JoinWords(words, allowedChars)
        if (RegExMatch(output, validPattern)) {
            success := True
            break
        }
    }
    return success
}

;-------------------------------------------------------------------------------
; RegExEscape - Escapes special characters for use in regex
;-------------------------------------------------------------------------------
RegExEscape(str) {
    return RegExReplace(str, "([-[\]{}()*+?.,\^$|#\s])", "\$1")
}

;-------------------------------------------------------------------------------
; CountShinedust - Navigate to Social > Trade and OCR shinedust value
;-------------------------------------------------------------------------------
CountShinedust() {
    prof := Prof_Scope(A_ThisFunc)
    global session

    shineDustValue := GetShinedust()
    if (shineDustValue > 0) {
        CreateStatusMessage("Account has " . shineDustValue . " shinedust.")
        return
    }

    GoToMain()

    accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), session.get("loadedAccount"))
    createdAt := AccountMetadata_NormalizeCreatedAt(accountMeta["createdAt"])
    if (createdAt != "" && (createdAt = "0" || AccountEligibility_DaysSince(createdAt) < 15)) {
        ; OCR coordinates in screenshot pixels (540x960):
        ; bot coords (161, 81) converted to pixel (307, 81)
        ocrX := 307
        ocrY := 81

        ; new accounts dont have access to trade yet, so we go through My Cards > Flair
        session.set("failSafe", A_TickCount)
        Loop {
            failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
            if (failSafeTime > 30) {
                if (session.get("injectMethod") && session.get("loadedAccount")) {
                    IniWrite, 1, % session.get("scriptIniFile"), UserSettings, DeadCheck
                }
                restartGameInstance("Stuck navigating to Flair for Shinedust")
                return
            }
            if (IsMyCardTabActiveOnHub(failSafeTime))
                break
            adbClick_wbb(90, 518)
            Delay(1)
            TryDismisMyCardsTutorial(failSafeTime)
            Delay(1)

        }

        ; Click Flair button and wait for ShinedustFlare needle
        session.set("failSafe", A_TickCount)
        confirmedStart := 0
        lastTradeClick := A_TickCount
        Loop {
            failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
            if (failSafeTime > 30) {
                if (session.get("injectMethod") && session.get("loadedAccount") && session.get("friended")) {
                    IniWrite, 1, % session.get("scriptIniFile"), UserSettings, DeadCheck
                }
                restartGameInstance("Stuck at Flair screen for Shinedust")
                return
            }
            if (FindOrLoseImage("ShinedustFlair", 0, failSafeTime)) {
                break
            } else {
                adbClick(203, 143)
                Delay(0.5)
                adbClick(166, 434)
            }
            Delay(0.5)
            TryDismisMyCardsTutorial(failSafeTime)
            Delay(1)
        }

    } else {
        ; OCR coordinates in screenshot pixels (540x960):
        ; bot coords (64, 132) -> (110, 151) converted to pixel (122, 181) -> (210, 218)
        ocrX := 122
        ocrY := 181

        ; Navigate to Social tab
        session.set("failSafe", A_TickCount)
        Loop {
            failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
            if (failSafeTime > 30) {
                if (session.get("injectMethod") && session.get("loadedAccount") && session.get("friended")) {
                    IniWrite, 1, % session.get("scriptIniFile"), UserSettings, DeadCheck
                }
                restartGameInstance("Stuck navigating to Social for Shinedust")
                return
            }
            if (IsSocialTabActiveOnHub(failSafeTime))
                break
            adbClick_wbb(143, 518)
            Delay(1)
            if (TryDismissSocialFirstTutorial(failSafeTime))
                continue
            if (TryHandleTradeTutorial(failSafeTime))
                continue
        }

        ; Click Trade button and wait for ShinedustTrade needle
        session.set("failSafe", A_TickCount)
        confirmedStart := 0
        lastTradeClick := A_TickCount
        Loop {
            failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
            if (failSafeTime > 30) {
                if (session.get("injectMethod") && session.get("loadedAccount") && session.get("friended")) {
                    IniWrite, 1, % session.get("scriptIniFile"), UserSettings, DeadCheck
                }
                restartGameInstance("Stuck at Trade screen for Shinedust")
                return
            }
            if (FindOrLoseImage("ShinedustTrade", 0, failSafeTime)) {
                if (confirmedStart = 0)
                    confirmedStart := A_TickCount
                else if (A_TickCount - confirmedStart >= 3000)
                    break
            } else {
                confirmedStart := 0
                TryHandleTradeTutorial(failSafeTime, False)
                ; Re-click Trade button every 5 seconds if needle not found
                if (A_TickCount - lastTradeClick >= 5000) {
                    adbClick_wbb(196, 408)
                    lastTradeClick := A_TickCount
                }
            }
            Delay(0.5)
        }
    }
    tempDir := A_ScriptDir . "\..\Screenshots\temp"
    if !FileExist(tempDir)
        FileCreateDir, %tempDir%

    Sleep, 500
    shinedustScreenshotFile := tempDir . "\" . session.get("scriptName") . "_Shinedust.png"
    adbTakeScreenshot(shinedustScreenshotFile)
    Sleep, 500

    ocrW := 88
    ocrH := 37

    try {
        shineDustValue := ""
        allowedChars := "0123456789,. "
        ; Accept plain digits or consistently grouped thousands using the
        ; separators used by supported locales (for example 63,380 or 63.380).
        validPattern := "^\d+$|^\d{1,3}([,. ])\d{3}(\1\d{3})*$"

        if (RefinedOCRText(shinedustScreenshotFile, ocrX, ocrY, ocrW, ocrH, allowedChars, validPattern, shineDustValue)) {
            shineDustValue := RegExReplace(shineDustValue, "\D", "")
            if (shineDustValue != "") {
                global shinedustValueGlobal
                shinedustValueGlobal := shineDustValue
                LogShinedustToDatabase(shineDustValue)
                CreateStatusMessage("Account has " . shineDustValue . " shinedust.")
                Sleep, 2000
            } else {
                CreateStatusMessage("Failed to OCR shinedust.")
                Sleep, 2000
            }
        } else {
            CreateStatusMessage("Failed to OCR shinedust - got: " . shineDustValue)
            Sleep, 2000
        }
    } catch e {
        LogWarn("Failed to OCR shinedust: " . e.message, "OCR.txt")
        CreateStatusMessage("Failed to OCR shinedust.")
        Sleep, 2000
    }

    if (FileExist(shinedustScreenshotFile)) {
        FileDelete, %shinedustScreenshotFile%
    }
}
