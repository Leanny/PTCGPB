; In-game update data download (dialogs shown by Pokemon TCG Pocket after an update)

; Folder the game downloads its update data into (on the emulator).
global DOWNLOAD_DATA_FOLDER := "/data/media/0/Android/data/jp.pokemon.pokemontcgp/"

DownloadUpdate(notShowFinding := false, stallTimeoutSeconds := 3, declineResumeBattle := true) {
    progressSeen := false
    if (FindOrLoseImage("Create_DownloadAlertWindow", 0, 0, 20, notShowFinding)) {
        ; The interrupted-battle prompt (and the quit-app prompt) share this
        ; pale needle and light/cyan two-button layout, where (203,364) lands
        ; on Yes/End. Decline it unless the caller handles non-download modals
        ; itself (e.g. GoToMain / Welcome quit dialog).
        isResume := DownloadUpdate_IsResumeBattle()
        if (!isResume) {
            Sleep, 350
            if (FindOrLoseImage("Create_DownloadAlertWindow", 0, 0, 20, true))
                isResume := DownloadUpdate_IsResumeBattle()
        }
        if (isResume) {
            if (!declineResumeBattle)
                return false
            LogInfo("DownloadUpdate: interrupted battle prompt, declining")
            adbClick_wbb(80, 364) ; No
            Sleep, 800
            return true
        }
        LogInfo("DownloadUpdate: download alert found, starting download")
        adbClick_wbb(203, 364) ; start the download
    } else if (FindOrLoseImage("Create_DownloadingData", 0, 0, 30, notShowFinding)) {
        LogInfo("DownloadUpdate: download already in progress")
        progressSeen := true
    } else {
        if (FindOrLoseImage("Create_DownloadComplete", 0, 0, 20, notShowFinding)) {
            adbClick_wbb(140, 370)
            return true
        }
        return false
    }

    lastSize := GetDownloadFolderSizeKB()
    lastChange := A_TickCount
    grew := false
    progressGoneSince := 0
    Loop {
        Sleep, 1000

        if (FindOrLoseImage("Create_DownloadComplete", 0, 0, 20, true)) {
            adbClick_wbb(140, 370)
            LogInfo("DownloadUpdate: download complete")
            return true
        }

        ; Progress screen seen and gone for a few seconds: the game moved on.
        if (FindOrLoseImage("Create_DownloadingData", 0, 0, 30, true)) {
            progressSeen := true
            progressGoneSince := 0
        } else if (progressSeen) {
            if (progressGoneSince = 0)
                progressGoneSince := A_TickCount
            else if (A_TickCount - progressGoneSince >= 3000) {
                LogInfo("DownloadUpdate: download finished (" . Round(lastSize / 1024) . " MB)")
                return true
            }
        }

        size := GetDownloadFolderSizeKB()
        if (size > lastSize) {
            lastSize := size
            lastChange := A_TickCount
            grew := true
        }

        stalledSeconds := (A_TickCount - lastChange) // 1000
        CreateStatusMessage("Downloading update... " . Round(lastSize / 1024) . " MB`n(no change for " . stalledSeconds . "/" . stallTimeoutSeconds . " seconds)",,,, false)
        if (stalledSeconds >= stallTimeoutSeconds) {
            if (grew) {
                LogInfo("DownloadUpdate: download size stopped changing at " . Round(lastSize / 1024) . " MB, treating as finished")
                return true
            }
            LogWarn("DownloadUpdate: download size did not change for " . stallTimeoutSeconds . "s (" . Round(lastSize / 1024) . " MB), giving up")
            return false
        }
    }
}

; Size of the game's download folder in KB, or -1 if it could not be read.
GetDownloadFolderSizeKB() {
    global DOWNLOAD_DATA_FOLDER

    output := adbWriteRaw("du -sk " . DOWNLOAD_DATA_FOLDER . " 2>/dev/null", true, 10000)
    if (RegExMatch(Trim(output, "`r`n`t "), "^(\d+)", match))
        return match1 + 0
    return -1
}

; "Your battle was interrupted. Do you want to resume it?"
; Light No at (50,365) and (105,365), cyan Yes at (165,365) and (230,365).
; The "Additional data will be downloaded" prompt shares the exact same light/cyan
; button layout (Cancel/OK), so when the two buttons match, run RapidOCR on the
; dialog text box to distinguish a download notice (MB/GB/KB or download terms)
; from an interrupted-battle prompt across all client languages.
DownloadUpdate_IsResumeBattle() {
    global session, botConfig
    pBitmap := from_window(getMuMuHwnd(session.get("winTitle")))
    if (!pBitmap)
        return false
    yBias := MuMuBias()
    btnY := 365 + yBias
    buttonsMatch := DownloadUpdate_IsLight(pBitmap, 50, btnY)
        && DownloadUpdate_IsLight(pBitmap, 105, btnY)
        && DownloadUpdate_IsCyan(pBitmap, 165, btnY)
        && DownloadUpdate_IsCyan(pBitmap, 230, btnY)
    if (!buttonsMatch) {
        Gdip_DisposeImage(pBitmap)
        return false
    }

    scriptName := IsObject(session) ? session.get("scriptName") : "dl"
    tmpPng := A_Temp . "\ptcgpb_dlprompt_" . scriptName . ".png"
    Gdip_SaveBitmapToFile(pBitmap, tmpPng)
    Gdip_DisposeImage(pBitmap)

    ocrTag := IsObject(botConfig) ? RapidOcr_TagFromClientLang(botConfig.get("clientLanguage")) : ""
    words := RapidOcr_Run(tmpPng, ocrTag, 15, 200 + yBias, 253, 140)
    FileDelete, %tmpPng%

    text := RapidOcr_JoinWords(words)
    if (text = "")
        return false
    ; Every language's download notice includes a numeric download size (e.g. "3,649 MB"),
    ; whereas the interrupted-battle prompt contains no digits.
    if (RegExMatch(text, "\d"))
        return false
    return true
}

DownloadUpdate_IsCyan(pBitmap, x, y) {
    DownloadUpdate_Pixel(pBitmap, x, y, r, g, b)
    return (b >= 225 && g >= 180 && r <= 190 && (b - r) >= 55)
}

DownloadUpdate_IsLight(pBitmap, x, y) {
    DownloadUpdate_Pixel(pBitmap, x, y, r, g, b)
    mx := (r > g) ? ((r > b) ? r : b) : ((g > b) ? g : b)
    mn := (r < g) ? ((r < b) ? r : b) : ((g < b) ? g : b)
    return (r >= 205 && g >= 205 && b >= 205 && (mx - mn) <= 40)
}

DownloadUpdate_Pixel(pBitmap, x, y, ByRef r, ByRef g, ByRef b) {
    ARGB := Gdip_GetPixel(pBitmap, x, y)
    r := (ARGB >> 16) & 0xFF
    g := (ARGB >> 8) & 0xFF
    b := ARGB & 0xFF
}
