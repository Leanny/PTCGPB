; Shared RapidOCR-json helpers (PP-OCR ONNX). Callers search rapidocr\ for the exe.
; Returns word arrays as [{text, x, y, w, h}] in screenshot/device space.

RapidOcr_LangArgs(ocrTag) {
    ; Default ch_PP-OCRv3 recognizer covers digits and Latin. CJK locales get
    ; their dedicated rec model + keyset shipped inside rapidocr\models.
    if (ocrTag = "ja")
        return " --rec rec_japan_PP-OCRv3_infer.onnx --keys dict_japan.txt"
    if (ocrTag = "ko")
        return " --rec rec_korean_PP-OCRv3_infer.onnx --keys dict_korean.txt"
    if (ocrTag ~= "^zh")
        return " --rec rec_chinese_cht_PP-OCRv3_infer.onnx --keys dict_chinese_cht.txt"
    return ""
}

; Map client/game language codes to a RapidOCR model tag. Latin locales use "".
RapidOcr_TagFromClientLang(lang := "") {
    global session, botConfig

    lang := Trim(lang)
    if (lang = "" && IsObject(session))
        lang := Trim(session.get("language"))
    ; Call via Func() so /iLib load-checks do not require AccountMetadata.ahk.
    metaFn := Func("AccountMetadata_Get")
    if (lang = "" && IsObject(session) && metaFn) {
        accountMeta := metaFn.Call(session.get("scriptName"), session.get("accountFileName"), session.get("loadedAccount"))
        if (IsObject(accountMeta))
            lang := Trim(accountMeta["language"])
    }
    if (lang = "" && IsObject(botConfig))
        lang := Trim(botConfig.get("clientLanguage"))

    if (RegExMatch(lang, "i)^(ja|jp)"))
        return "ja"
    if (RegExMatch(lang, "i)^ko"))
        return "ko"
    if (RegExMatch(lang, "i)^(zh|cn)"))
        return "zh"
    return ""
}

RapidOcr_CropImage(srcFile, dstFile, x, y, w, h) {
    pBmp := Gdip_CreateBitmapFromFile(srcFile)
    if (!pBmp)
        return false
    pCrop := Gdip_CloneBitmapArea(pBmp, x, y, w, h)
    Gdip_DisposeImage(pBmp)
    if (!pCrop)
        return false
    ok := (Gdip_SaveBitmapToFile(pCrop, dstFile) = 0)
    Gdip_DisposeImage(pCrop)
    return ok
}

RapidOcr_ScalePng(srcFile, dstFile, scalePercent) {
    pBmp := Gdip_CreateBitmapFromFile(srcFile)
    if (!pBmp)
        return false
    pScaled := Gdip_ResizeBitmap(pBmp, scalePercent, 1)
    if (!pScaled)
        return false
    ok := (Gdip_SaveBitmapToFile(pScaled, dstFile) = 0)
    Gdip_DisposeImage(pScaled)
    return ok
}

RapidOcr_FindExe(ByRef exeDir := "") {
    static cachedExe := ""
    static cachedDir := ""
    if (cachedExe != "") {
        exeDir := cachedDir
        return cachedExe
    }

    base := ""
    if (IsFunc("getScriptBaseFolder"))
        base := getScriptBaseFolder()
    if (base = "")
        base := A_ScriptDir . "\.."

    exeDir := base . "\rapidocr"
    exe := ""
    Loop, Files, %exeDir%\*RapidOCR*.exe
        exe := A_LoopFileFullPath
    if (exe = "") {
        exeDir := base . "\rapidocr\RapidOCR-json_v0.2.0"
        Loop, Files, %exeDir%\*.exe
        {
            if (InStr(A_LoopFileName, "RapidOCR")) {
                exe := A_LoopFileFullPath
                exeDir := A_LoopFileDir
                break
            }
        }
    }
    if (exe = "")
        return ""

    cachedExe := exe
    cachedDir := exeDir
    return exe
}

; OCR a PNG. Optional (cX,cY,cW,cH) crops first; returned word coords stay absolute.
RapidOcr_Run(shotFile, ocrTag := "", cX := 0, cY := 0, cW := 0, cH := 0) {
    global session

    exeDir := ""
    exe := RapidOcr_FindExe(exeDir)
    if (exe = "")
        return ""

    ocrFile := shotFile
    if (cW > 0 && cH > 0) {
        scriptName := IsObject(session) ? session.get("scriptName") : "ocr"
        cropFile := A_Temp . "\rapidocr_crop_" . scriptName . ".png"
        if (RapidOcr_CropImage(shotFile, cropFile, cX, cY, cW, cH))
            ocrFile := cropFile
        else
            cX := 0, cY := 0
    }

    cmd := """" . exe . """ --image_path """ . ocrFile . """ --ensureLogger 0 --doAngle 0 --mostAngle 0" . RapidOcr_LangArgs(ocrTag)
    scriptName := IsObject(session) ? session.get("scriptName") : "ocr"
    outFile := A_Temp . "\rapidocr_" . scriptName . ".json"
    RunWait, %ComSpec% /c cd /d "%exeDir%" && %cmd% > "%outFile%", , Hide
    if (!FileExist(outFile))
        return ""
    FileRead, json, *P65001 %outFile%
    FileDelete, %outFile%

    return RapidOcr_ParseJson(json, cX, cY)
}

; Parse RapidOCR-json output into [{text, x, y, w, h}] in screenshot/device space.
; DBNet polygon unclipping can emit negative vertex coordinates near tight crop
; edges (e.g. [-1, 28]); accept signed integers so edge-hugging words are kept.
RapidOcr_ParseJson(json, cX := 0, cY := 0) {
    words := []
    pos := 1
    re := """box"":\[\[(-?\d+),(-?\d+)\],\[(-?\d+),(-?\d+)\],\[(-?\d+),(-?\d+)\],\[(-?\d+),(-?\d+)\]\],""score"":[\d\.eE+-]+,""text"":""([^""]*)"""
    While (p := RegExMatch(json, re, m, pos)) {
        if (m9 = "") {
            pos := p + StrLen(m)
            continue
        }
        xs := [m1 + 0, m3 + 0, m5 + 0, m7 + 0], ys := [m2 + 0, m4 + 0, m6 + 0, m8 + 0]
        minX := xs[1], maxX := xs[1], minY := ys[1], maxY := ys[1]
        for _, v in xs {
            if (v < minX)
                minX := v
            if (v > maxX)
                maxX := v
        }
        for _, v in ys {
            if (v < minY)
                minY := v
            if (v > maxY)
                maxY := v
        }
        boxX := Max(0, minX + cX)
        boxY := Max(0, minY + cY)
        boxW := Max(0, (maxX + cX) - boxX)
        boxH := Max(0, (maxY + cY) - boxY)
        words.Push({text: m9, x: boxX, y: boxY, w: boxW, h: boxH})
        pos := p + StrLen(m)
    }
    return words
}

RapidOcr_JoinWords(words, allowedChars := "") {
    text := ""
    if (!IsObject(words))
        return ""
    for _, w in words
        text .= w.text
    if (allowedChars != "") {
        allowedPattern := "[^" RapidOcr_RegExEscape(allowedChars) "]"
        text := RegExReplace(text, allowedPattern)
    }
    return Trim(text, " `t`r`n")
}

RapidOcr_RegExEscape(str) {
    return RegExReplace(str, "([-[\]{}()*+?.,\^$|#\s])", "\$1")
}
