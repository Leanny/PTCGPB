class SpecialEvent{
    eventName := ""
    expiryDate := ""
    expiryTime := "055959"
    claimSteps := 1
    claimDays := ""
    giftDays := ""
    isEliteDeck := 0
    missionGroupId := ""
    masterGroupId := ""
    claimPolicy := "any"
    minClaimable := 1
    claimOnLastDay := 1
    hasGiftRewards := -1
    claimGiftBox := 1
    autoWonderPick := 0
    autoSendThanks := 0
    autoBattle := 0
    autoBattleMaxPerRun := 0
    autoWishlist := 0
    autoAccessories := 0
    isPermanent := 0
    titles := ""
    indexTitles := ""
    hasImageNeedles := false
    hasOcrTitles := false
    redBoxCoords := ""
    blueBoxCoords := ""
    redBoxImageData := ""
    blueBoxImageData := ""
    validate := false
    isValidateComplete := false
    validationFailedMessage := ""

    redBoxBitmap := -1
    blueBoxBitmap := -1

    __New(eventName, expiryDate, expiryTime, redBoxCoords, blueBoxCoords, redBoxImageData, blueBoxImageData, claimSteps := 1, claimDays := "", giftDays := "", isEliteDeck := 0, missionGroupId := "", titles := "", indexTitles := "", masterGroupId := "", claimPolicy := "any", minClaimable := 1, claimOnLastDay := 1, hasGiftRewards := -1, autoWonderPick := 0, autoSendThanks := 0, claimGiftBox := 1, autoBattle := 0, isPermanent := 0, autoWishlist := 0, autoAccessories := 0, autoBattleMaxPerRun := 0){
        this.eventName := eventName
        this.expiryDate := expiryDate
        this.expiryTime := expiryTime
        this.claimSteps := (claimSteps + 0) > 0 ? (claimSteps + 0) : 1
        this.claimDays := IsObject(claimDays) ? claimDays : []
        this.giftDays := IsObject(giftDays) ? giftDays : []
        this.isEliteDeck := (isEliteDeck + 0) ? 1 : 0
        this.missionGroupId := Trim(missionGroupId)
        this.masterGroupId := Trim(masterGroupId)
        this.claimPolicy := SpecialEvent_NormalizeClaimPolicy(claimPolicy)
        this.minClaimable := (minClaimable + 0) >= 1 ? (minClaimable + 0) : 1
        this.claimOnLastDay := (claimOnLastDay = "" || (claimOnLastDay + 0)) ? 1 : 0
        this.hasGiftRewards := (hasGiftRewards = 0 || hasGiftRewards = 1) ? (hasGiftRewards + 0) : -1
        this.claimGiftBox := (claimGiftBox = 0) ? 0 : 1
        this.autoWonderPick := (autoWonderPick + 0) ? 1 : 0
        this.autoSendThanks := (autoSendThanks + 0) ? 1 : 0
        this.autoBattle := (autoBattle + 0) ? 1 : 0
        this.autoBattleMaxPerRun := (this.autoBattle && (autoBattleMaxPerRun + 0) > 0) ? (autoBattleMaxPerRun + 0) : 0
        this.autoWishlist := (autoWishlist + 0) ? 1 : 0
        this.autoAccessories := (autoAccessories + 0) ? 1 : 0
        this.isPermanent := (isPermanent + 0) ? 1 : 0
        if (this.expiryTime = "")
            this.expiryTime := "055959"
        this.titles := IsObject(titles) ? titles : {}
        this.indexTitles := IsObject(indexTitles) ? indexTitles : {}
        this.redBoxCoords := redBoxCoords
        this.blueBoxCoords := blueBoxCoords
        this.redBoxImageData := redBoxImageData
        this.blueBoxImageData := blueBoxImageData
    }

    __Delete() {
        if (this.redBoxBitmap > 0) {
            Gdip_DisposeImage(this.redBoxBitmap)
            this.redBoxBitmap := -1
        }
        if (this.blueBoxBitmap > 0) {
            Gdip_DisposeImage(this.blueBoxBitmap)
            this.blueBoxBitmap := -1
        }
    }

    getRedBoxBitmap(){
        if(this.redBoxBitmap = -1)
            this.redBoxBitmap := Base64ToBitmap(this.redBoxImageData)
        return this.redBoxBitmap
    }

    getBlueBoxBitmap(){
        if(this.blueBoxBitmap = -1)
            this.blueBoxBitmap := Base64ToBitmap(this.blueBoxImageData)
        return this.blueBoxBitmap
    }

    disposeBitmapObject(){
        if (this.redBoxBitmap > 0) {
            Gdip_DisposeImage(this.redBoxBitmap)
            this.redBoxBitmap := -1
        }
        if (this.blueBoxBitmap > 0) {
            Gdip_DisposeImage(this.blueBoxBitmap)
            this.blueBoxBitmap := -1
        }
    }

    isExpiredSpecialEvent(){
        if (this.isPermanentEvent())
            return false
        if(this.expiryDate = "" || this.expiryTime = "")
            return true

        expireEventUtc := this.expiryDate . this.expiryTime
        expireEventUtc += -5, Minutes
        return (A_NowUTC > expireEventUtc)
    }

    getGameDayKey(timestamp := "") {
        return SpecialEvent_GetGameDayKey(timestamp, this.expiryTime)
    }

    getNextDailyResetLocal() {
        return SpecialEvent_GetNextDailyResetLocal(this.expiryTime)
    }

    isExistNeedleInScreen(winTitle){
        existResult := 0
        hwnd := getMuMuHwnd(winTitle . " ahk_class Qt5156QWindowIcon")

        Loop, 2{
            currentNeedleCoords := Object()
            tempNeedleObj := Object()
            loopIdx := A_Index

            needleBitmap := 0
            if(loopIdx = 1){
                needleBitmap := this.getRedBoxBitmap()
                currentNeedleCoords := this.redBoxCoords
            }
            else if(loopIdx = 2){
                needleBitmap := this.getBlueBoxBitmap()
                currentNeedleCoords := this.blueBoxCoords
            }

            tempNeedleObj.needle := needleBitmap
            vRet := ImageSearchClient(needleBitmap, currentNeedleCoords.startX, currentNeedleCoords.startY
                , currentNeedleCoords.endX, currentNeedleCoords.endY, 20, vPosXY, 0, 1, hwnd)

            existResult += vRet
        }

        if(existResult = 2)
            return 2
        else if(existResult < 0)
            return existResult
        else
            return false
    }

    getMasterGroupId() {
        if (this.masterGroupId != "")
            return this.masterGroupId
        if (this.missionGroupId != "") {
            cat := SpecialEvent_LoadMissionsLocaleCatalog()
            if (IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey(this.missionGroupId)) {
                grp := cat.byId[this.missionGroupId]
                if (IsObject(grp) && grp.masterGroupId != "")
                    return grp.masterGroupId
            }
        }
        return ""
    }

    isModernHelperEvent() {
        return (this.getMasterGroupId() != "" || this.missionGroupId != "")
    }

    getCatalogGroup() {
        if (this.missionGroupId = "")
            return ""
        cat := SpecialEvent_LoadMissionsLocaleCatalog()
        if (IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey(this.missionGroupId))
            return cat.byId[this.missionGroupId]
        return ""
    }

    getEffectiveHasGiftRewards() {
        if (this.hasGiftRewards = 0 || this.hasGiftRewards = 1)
            return this.hasGiftRewards
        grp := this.getCatalogGroup()
        if (IsObject(grp))
            return grp.hasGiftRewards ? 1 : 0
        return (IsObject(this.giftDays) && this.giftDays.Length() > 0) ? 1 : 0
    }

    mayAwardDirectCards() {
        if (this.isEliteDeck)
            return true
        if (!this.isModernHelperEvent())
            return true
        grp := this.getCatalogGroup()
        if (!IsObject(grp) || !IsObject(grp.summaryLines) || grp.summaryLines.Length() = 0)
            return true
        foundRewardsLine := false
        for _, line in grp.summaryLines {
            if (RegExMatch(line, "^Rewards:\s*(.+)$", m)) {
                foundRewardsLine := true
                if (RegExMatch(m1, "i)\b(Card|Deck)\b"))
                    return true
            }
        }
        return !foundRewardsLine
    }

    getWaveOpens() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && IsObject(grp.waveOpens))
            return grp.waveOpens
        return []
    }

    getOpenAtUtc() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && grp.openAt != "")
            return grp.openAt
        return ""
    }

    getNextFutureWaveUtc(utcNow := "") {
        if (utcNow = "")
            utcNow := A_NowUTC
        best := ""
        for _, w in this.getWaveOpens() {
            if (StrLen(w) = 14 && w > utcNow) {
                if (best = "" || w < best)
                    best := w
            }
        }
        return best
    }

    getValuableMissionIds() {
        valMap := {}
        grp := this.getCatalogGroup()
        if (IsObject(grp) && IsObject(grp.valuableMissionIds)) {
            for _, id in grp.valuableMissionIds {
                if (id != "")
                    valMap[id] := true
            }
        }
        return valMap
    }

    isPermanentEvent() {
        if (this.isPermanent)
            return true
        if (this.isModernHelperEvent() && this.expiryDate = "")
            return true
        grp := this.getCatalogGroup()
        return (IsObject(grp) && grp.isPermanent) ? true : false
    }

    isInLast24Hours(utcNow := "") {
        if (this.isPermanentEvent())
            return false
        if (this.expiryDate = "" || this.expiryTime = "")
            return false
        if (utcNow = "")
            utcNow := A_NowUTC
        diffSec := this.expiryDate . this.expiryTime
        EnvSub, diffSec, %utcNow%, Seconds
        return (diffSec > 0 && diffSec <= 86400)
    }

    getLast24StartUtc() {
        if (this.isPermanentEvent())
            return ""
        if (!RegExMatch(this.expiryDate, "^\d{8}$") || !RegExMatch(this.expiryTime, "^\d{6}$"))
            return ""
        ts := this.expiryDate . this.expiryTime
        ts += -24, Hours
        return ts
    }

    getMissionIdsByKind(kind) {
        idMap := {}
        grp := this.getCatalogGroup()
        if (IsObject(grp) && IsObject(grp.missionsByKind) && grp.missionsByKind.HasKey(kind)) {
            arr := grp.missionsByKind[kind]
            if (IsObject(arr)) {
                for _, id in arr {
                    if (id != "")
                        idMap[id] := true
                }
            }
        }
        return idMap
    }

    getGiftMissionIds() {
        giftMap := {}
        grp := this.getCatalogGroup()
        if (IsObject(grp) && IsObject(grp.giftMissionIds)) {
            for _, id in grp.giftMissionIds {
                if (id != "")
                    giftMap[id] := true
            }
        }
        return giftMap
    }

    claimItemsIncludeGift(claimItems) {
        if (!this.getEffectiveHasGiftRewards())
            return false
        if (!IsObject(claimItems) || claimItems.Length() = 0)
            return true
        giftMap := this.getGiftMissionIds()
        giftCount := 0
        for _, _ in giftMap {
            giftCount++
            break
        }
        if (giftCount = 0)
            return true
        for _, cid in claimItems {
            if (giftMap.HasKey(cid))
                return true
        }
        return false
    }

    hasWpMissions() {
        grp := this.getCatalogGroup()
        return (IsObject(grp) && grp.hasWpMissions) ? true : false
    }

    hasThanksMissions() {
        grp := this.getCatalogGroup()
        return (IsObject(grp) && grp.hasThanksMissions) ? true : false
    }

    hasBattleMissions() {
        grp := this.getCatalogGroup()
        return (IsObject(grp) && grp.hasBattleMissions) ? true : false
    }

    hasWishlistMissions() {
        grp := this.getCatalogGroup()
        return (IsObject(grp) && grp.hasWishlistMissions) ? true : false
    }

    hasAccessoriesMissions() {
        grp := this.getCatalogGroup()
        return (IsObject(grp) && grp.hasAccessoriesMissions) ? true : false
    }

    getThanksMaxCount() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && (grp.thanksMaxCount + 0) >= 1)
            return grp.thanksMaxCount + 0
        return 5
    }

    getBattlePlayMaxCount() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && (grp.battlePlayMaxCount + 0) >= 1)
            return grp.battlePlayMaxCount + 0
        return 0
    }

    getBattleWinMaxCount() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && (grp.battleWinMaxCount + 0) >= 1)
            return grp.battleWinMaxCount + 0
        return 0
    }

    getBattleRentalMaxCount() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && (grp.battleRentalMaxCount + 0) >= 1)
            return grp.battleRentalMaxCount + 0
        return 0
    }

    getBattleRentalWinMaxCount() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && (grp.battleRentalWinMaxCount + 0) >= 1)
            return grp.battleRentalWinMaxCount + 0
        return 0
    }

    getBattlePointsMaxCount() {
        grp := this.getCatalogGroup()
        if (IsObject(grp) && (grp.battlePointsMaxCount + 0) >= 1)
            return grp.battlePointsMaxCount + 0
        return 0
    }

    getCompletableMissionSet(botConfig := "", accountMeta := "") {
        set := {}
        hasCatalogKinds := false
        grp := this.getCatalogGroup()
        if (IsObject(grp) && IsObject(grp.missionsByKind)) {
            for k, arr in grp.missionsByKind {
                if (IsObject(arr) && arr.Length() > 0) {
                    hasCatalogKinds := true
                    break
                }
            }
            if (hasCatalogKinds) {
                method := IsObject(botConfig) ? botConfig.get("deleteMethod") : ""
                cfgWp := (IsObject(botConfig) && botConfig.get("wonderpickForEventMissions")) ? true : false
                wpEnabled := (method != "Create Bots (13P)" && (cfgWp || this.autoWonderPick))
                thanksEnabled := (method != "Create Bots (13P)" && this.autoSendThanks)
                hasBT := (IsObject(accountMeta) && IsObject(accountMeta["flags"]) && accountMeta["flags"].HasKey("BT") && IsObject(accountMeta["flags"]["BT"]) && (accountMeta["flags"]["BT"]["value"] + 0) = 1)
                battleEnabled := (method != "Create Bots (13P)" && this.autoBattle && hasBT)
                wishlistEnabled := (method != "Create Bots (13P)" && this.autoWishlist)
                accEnabled := (method != "Create Bots (13P)" && this.autoAccessories && hasBT)
                isPackMode := (method = "Inject 13P+" || method = "Inject Wonderpick 96P+")
                isFriendMode := (method = "Inject Wonderpick 96P+")

                if (grp.missionsByKind.HasKey("login") && IsObject(grp.missionsByKind["login"])) {
                    for _, id in grp.missionsByKind["login"]
                        set[id] := true
                }
                if (wpEnabled && grp.missionsByKind.HasKey("wp") && IsObject(grp.missionsByKind["wp"])) {
                    for _, id in grp.missionsByKind["wp"]
                        set[id] := true
                }
                if (thanksEnabled && grp.missionsByKind.HasKey("thanks") && IsObject(grp.missionsByKind["thanks"])) {
                    for _, id in grp.missionsByKind["thanks"]
                        set[id] := true
                }
                if (wishlistEnabled && grp.missionsByKind.HasKey("wishlist") && IsObject(grp.missionsByKind["wishlist"])) {
                    for _, id in grp.missionsByKind["wishlist"]
                        set[id] := true
                }
                if (accEnabled) {
                    for _, ak in ["sleeves", "playmat"] {
                        if (grp.missionsByKind.HasKey(ak) && IsObject(grp.missionsByKind[ak])) {
                            for _, id in grp.missionsByKind[ak]
                                set[id] := true
                        }
                    }
                }
                if (battleEnabled) {
                    for _, bk in ["battle_play", "battle_win", "battle_rental", "battle_rental_win", "battle_points"] {
                        if (grp.missionsByKind.HasKey(bk) && IsObject(grp.missionsByKind[bk])) {
                            for _, id in grp.missionsByKind[bk]
                                set[id] := true
                        }
                    }
                }
                if (isPackMode) {
                    if (grp.missionsByKind.HasKey("pack") && IsObject(grp.missionsByKind["pack"])) {
                        for _, id in grp.missionsByKind["pack"]
                            set[id] := true
                    }
                    if (grp.missionsByKind.HasKey("collect") && IsObject(grp.missionsByKind["collect"])) {
                        for _, id in grp.missionsByKind["collect"]
                            set[id] := true
                    }
                }
                if (isFriendMode && grp.missionsByKind.HasKey("friend") && IsObject(grp.missionsByKind["friend"])) {
                    for _, id in grp.missionsByKind["friend"]
                        set[id] := true
                }
            }
        }
        return {set: set, hasCatalogKinds: hasCatalogKinds}
    }

    getValidate(){
        if(!this.isValidateComplete)
            this.isValidate()

        return this.validate
    }

    getTitleForLocale(localeFile := "en_US") {
        if (this.titles.HasKey(localeFile) && Trim(this.titles[localeFile]) != "")
            return this.titles[localeFile]
        if (this.missionGroupId != "") {
            cat := SpecialEvent_LoadMissionsLocaleCatalog()
            if (IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey(this.missionGroupId)) {
                grp := cat.byId[this.missionGroupId]
                if (IsObject(grp.titles)) {
                    if (grp.titles.HasKey(localeFile) && Trim(grp.titles[localeFile]) != "")
                        return grp.titles[localeFile]
                    if (grp.titles.HasKey("en_US") && Trim(grp.titles["en_US"]) != "")
                        return grp.titles["en_US"]
                }
            }
        }
        if (this.titles.HasKey("en_US") && Trim(this.titles["en_US"]) != "")
            return this.titles["en_US"]
        for _, v in this.titles {
            if (Trim(v) != "")
                return v
        }
        return ""
    }

    getIndexTitleForLocale(localeFile := "en_US") {
        if (this.indexTitles.HasKey(localeFile) && Trim(this.indexTitles[localeFile]) != "")
            return this.indexTitles[localeFile]
        if (this.missionGroupId != "") {
            cat := SpecialEvent_LoadMissionsLocaleCatalog()
            if (IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey(this.missionGroupId)) {
                grp := cat.byId[this.missionGroupId]
                if (IsObject(grp.indexTitles)) {
                    if (grp.indexTitles.HasKey(localeFile) && Trim(grp.indexTitles[localeFile]) != "")
                        return grp.indexTitles[localeFile]
                }
            }
        }
        return this.getTitleForLocale(localeFile)
    }

    isValidate(){
        this.isValidateComplete := true
        this.hasOcrTitles := false
        this.hasImageNeedles := false
        if (this.eventName = "ERROR" || this.eventName = ""){
            this.validationFailedMessage := "Missing or invalid Name."
            return
        }
        if (this.expiryTime = "")
            this.expiryTime := "055959"
        isPerm := this.isPermanentEvent()
        if (!isPerm && !RegExMatch(this.expiryDate, "^\d{8}$")){
            this.validationFailedMessage := "Invalid ExpiryDate format."
            return
        }
        if (isPerm && this.expiryDate != "" && !RegExMatch(this.expiryDate, "^\d{8}$")){
            this.validationFailedMessage := "Invalid ExpiryDate format."
            return
        }
        if !RegExMatch(this.expiryTime, "^\d{6}$"){
            this.validationFailedMessage := "Invalid ExpiryTime format."
            return
        }

        hasOcr := (this.missionGroupId != "" || this.getTitleForLocale("en_US") != "")
        hasImg := false
        if (IsObject(this.redBoxCoords) && this.redBoxCoords.isValid
            && IsObject(this.blueBoxCoords) && this.blueBoxCoords.isValid
            && this.redBoxImageData != "" && this.blueBoxImageData != "") {
            pTestRed := Base64ToBitmap(this.redBoxImageData)
            pTestBlue := Base64ToBitmap(this.blueBoxImageData)
            if (pTestRed && pTestBlue) {
                hasImg := true
            } else {
                this.validationFailedMessage := !pTestRed
                    ? "RedBox image data is corrupted and cannot be converted to a Bitmap."
                    : "BlueBox image data is corrupted and cannot be converted to a Bitmap."
            }
            if (pTestRed)
                Gdip_DisposeImage(pTestRed)
            if (pTestBlue)
                Gdip_DisposeImage(pTestBlue)
        }

        this.hasOcrTitles := hasOcr
        this.hasImageNeedles := hasImg
        if (!hasOcr && !hasImg) {
            if (this.validationFailedMessage = "")
                this.validationFailedMessage := "Missing MissionGroupId/Titles and RedBox/BlueBox image needles."
            return
        }

        this.validate := true
    }
}

MoveSevtToPastEvents(FilePath){
    PastRoot := getScriptBaseFolder() . "\SpecialEvents\PastEvents"
    FileCreateDir, %PastRoot%
    SplitPath, FilePath, fileNameOnly

    loop 512 {
        if (A_Index = 1){
            TrialPath := PastRoot . "\" . fileNameOnly
        }else{
            TrialPath := PastRoot . "\" . A_Now "_" . A_Index . "_" . fileNameOnly
        }
        if (FileExist(TrialPath)){
            continue
        }
        FileMove %FilePath%, %TrialPath%, 0

        If ErrorLevel
            continue

        return
    }
}

purgeExpiredSpecialEventFiles(){
    TargetPath := getScriptBaseFolder() . "\SpecialEvents\Events"

    Loop, Files, %TargetPath%\*.sevt, F
        LoadSevtFileCore(A_LoopFileFullPath, false)
}

LoadSevtFileCore(FilePath, addToSession){
    global session

    FileRead, FileContent, *P65001 %FilePath%

    vName := SpecialEvent_ReadSevtValue(FilePath, "TargetInfo", "EventName", "")

    if (vName = "ERROR" || vName = "")
        return

    IniRead, vDate, %FilePath%, TargetInfo, ExpiryDate, % ""
    if (vDate = "ERROR")
        vDate := ""
    IniRead, vTime, %FilePath%, TargetInfo, ExpiryTime, % "055959"
    if (vTime = "ERROR" || vTime = "")
        vTime := "055959"
    IniRead, vIsPermRaw, %FilePath%, TargetInfo, IsPermanent, 0
    vIsPermanent := (vIsPermRaw != "ERROR" && vIsPermRaw != "" && (vIsPermRaw + 0) != 0) ? 1 : 0
    IniRead, vMissionGroupId, %FilePath%, TargetInfo, MissionGroupId, % ""
    if (vMissionGroupId = "ERROR")
        vMissionGroupId := ""
    IniRead, vMasterGroupId, %FilePath%, TargetInfo, MasterGroupId, % ""
    if (vMasterGroupId = "ERROR")
        vMasterGroupId := ""
    vClaimSteps := SpecialEvent_ReadClaimSteps(FilePath)
    vClaimDays := SpecialEvent_ReadDayList(FilePath, "ClaimDays")
    vGiftDays := SpecialEvent_ReadDayList(FilePath, "GiftDays")
    vIsEliteDeck := SpecialEvent_ReadEliteDeck(FilePath)
    vClaimPolicy := SpecialEvent_ReadClaimPolicy(FilePath)
    vMinClaimable := SpecialEvent_ReadMinClaimable(FilePath)
    vClaimOnLastDay := SpecialEvent_ReadClaimOnLastDay(FilePath)
    vHasGiftRewards := SpecialEvent_ReadHasGiftRewards(FilePath)
    vClaimGiftBox := SpecialEvent_ReadClaimGiftBox(FilePath)
    vAutoWonderPick := SpecialEvent_ReadAutoWonderPick(FilePath)
    vAutoSendThanks := SpecialEvent_ReadAutoSendThanks(FilePath)
    vAutoBattle := SpecialEvent_ReadAutoBattle(FilePath)
    vAutoBattleMaxPerRun := vAutoBattle ? SpecialEvent_ReadAutoBattleMaxPerRun(FilePath) : 0
    vAutoWishlist := SpecialEvent_ReadAutoWishlist(FilePath)
    vAutoAccessories := SpecialEvent_ReadAutoAccessories(FilePath)

    titlesMap := SpecialEvent_ParseIniSectionUtf8(FileContent, "Titles")
    indexTitlesMap := SpecialEvent_ParseIniSectionUtf8(FileContent, "IndexTitles")

    IniRead, rCoords, %FilePath%, RedBox, Coords, % ""
    IniRead, bCoords, %FilePath%, BlueBox, Coords, % ""

    RegExMatch(FileContent, "i)\[RedBox\][^\[]*ImageData=([A-Za-z0-9+/=]+)", mRed)
    rImage := mRed1

    RegExMatch(FileContent, "i)\[BlueBox\][^\[]*ImageData=([A-Za-z0-9+/=]+)", mBlue)
    bImage := mBlue1

    rArr := (rCoords != "" && rCoords != "ERROR") ? StrSplit(rCoords, ",") : []
    bArr := (bCoords != "" && bCoords != "ERROR") ? StrSplit(bCoords, ",") : []

    redCoordObj := (rArr.Length() >= 4)
        ? new Coordinate(Trim(rArr[1]), Trim(rArr[2]), Trim(rArr[3]), Trim(rArr[4]))
        : new Coordinate("", "", "", "")
    blueCoordObj := (bArr.Length() >= 4)
        ? new Coordinate(Trim(bArr[1]), Trim(bArr[2]), Trim(bArr[3]), Trim(bArr[4]))
        : new Coordinate("", "", "", "")

    tempSpecialEventObj := new SpecialEvent(vName, vDate, vTime, redCoordObj, blueCoordObj
        , rImage, bImage, vClaimSteps, vClaimDays, vGiftDays, vIsEliteDeck
        , vMissionGroupId, titlesMap, indexTitlesMap, vMasterGroupId
        , vClaimPolicy, vMinClaimable, vClaimOnLastDay, vHasGiftRewards, vAutoWonderPick, vAutoSendThanks, vClaimGiftBox, vAutoBattle, vIsPermanent, vAutoWishlist, vAutoAccessories, vAutoBattleMaxPerRun)
    tempSpecialEventObj.isValidate()

    if (!tempSpecialEventObj.getValidate()) {
        tempSpecialEventObj.disposeBitmapObject()
        return
    }

    if (tempSpecialEventObj.isExpiredSpecialEvent()){
        if (session.get("specialEventList").HasKey(vName)) {
            session.get("specialEventList")[vName].disposeBitmapObject()
            session.get("specialEventList").Delete(vName)
        }
        MoveSevtToPastEvents(FilePath)
        tempSpecialEventObj.disposeBitmapObject()
        return
    }

    if (addToSession) {
        session.get("specialEventList")[vName] := tempSpecialEventObj
    } else {
        tempSpecialEventObj.disposeBitmapObject()
    }
}


loadSevtFile(FilePath){
    LoadSevtFileCore(FilePath, true)
}

loadAllSevtFiles() {
    purgeExpiredSpecialEventFiles()
    TargetPath := getScriptBaseFolder() . "\SpecialEvents\Events"

    Loop, Files, %TargetPath%\*.sevt, F
    {
        FilePath := A_LoopFileFullPath
        loadSevtFile(FilePath)
    }
}

allSpecialEventDispose(){
    global session
    for specialEventName, specialEventObj in session.get("specialEventList") {
        specialEventObj.disposeBitmapObject()
    }
}

initEventResult(){
    global session

    eventResult := {}
    for eventName, value in session.get("specialEventList") {
        eventResult[eventName] := false
    }

    return eventResult
}

isAllEventGotReward(eventResult) {
    totalResult := true
    for eventName, result in eventResult {
        if(!eventResult[eventName]){
            totalResult := false
            break
        }
    }
    return totalResult
}

syncSpecialEvents() {
    global session
    purgeExpiredSpecialEventFiles()

    TargetPath := getScriptBaseFolder() . "\SpecialEvents\Events"

    CurrentFileNames := {}

    Loop, Files, %TargetPath%\*.sevt, F
    {
        FilePath := A_LoopFileFullPath
        vName := SpecialEvent_ReadSevtValue(FilePath, "TargetInfo", "EventName", "")
        if (vName = "ERROR" || vName = "")
            continue

        CurrentFileNames[vName] := true

        if (!session.get("specialEventList").HasKey(vName)) {
            loadSevtFile(FilePath)
        } else {
            session.get("specialEventList")[vName].disposeBitmapObject()
            loadSevtFile(FilePath)
        }
    }

    toRemove := []
    For vName, oMission in session.get("specialEventList")
    {
        if (!CurrentFileNames.HasKey(vName))
            toRemove.Push(vName)
    }
    For _, vName in toRemove {
        session.get("specialEventList")[vName].disposeBitmapObject()
        session.get("specialEventList").Delete(vName)
    }
}

Base64ToBitmap(sBase64) {
    if !DllCall("Crypt32.dll\CryptStringToBinary", "ptr", &sBase64, "uint", 0, "uint", 0x01, "ptr", 0, "uint*", nSize, "ptr", 0, "ptr", 0)
        return 0

    hData := DllCall("GlobalAlloc", "uint", 0x2, "ptr", nSize, "ptr")
    pData := DllCall("GlobalLock", "ptr", hData, "ptr")

    if !DllCall("Crypt32.dll\CryptStringToBinary", "ptr", &sBase64, "uint", 0, "uint", 0x01, "ptr", pData, "uint*", nSize, "ptr", 0, "ptr", 0) {
        DllCall("GlobalUnlock", "ptr", hData)
        DllCall("GlobalFree", "ptr", hData)
        return 0
    }

    DllCall("GlobalUnlock", "ptr", hData)

    DllCall("ole32\CreateStreamOnHGlobal", "ptr", hData, "int", 1, "ptr*", pStream)

    DllCall("gdiplus\GdipCreateBitmapFromStream", "ptr", pStream, "ptr*", pTempBitmap)

    if (pTempBitmap) {
        hBitmap := Gdip_CreateHBITMAPFromBitmap(pTempBitmap)
        pCleanBitmap := Gdip_CreateBitmapFromHBITMAP(hBitmap)

        DeleteObject(hBitmap)
        Gdip_DisposeImage(pTempBitmap)
    } else {
        pCleanBitmap := 0
    }

    ObjRelease(pStream)

    return pCleanBitmap
}

SpecialEvent_LocaleOrder() {
    return ["en_US", "it_IT", "de_DE", "fr_FR", "es_ES", "pt_BR", "ja_JP", "ko_KR", "zh_TW"]
}

SpecialEvent_DefaultDailyTitles() {
    return { "en_US": "Daily Missions"
        , "it_IT": "Missioni giornaliere"
        , "de_DE": "Tages-Missionen"
        , "fr_FR": "Missions quotidiennes"
        , "es_ES": "Misiones diarias"
        , "pt_BR": "Missões Diárias"
        , "ja_JP": "デイリーミッション"
        , "ko_KR": "일일 미션"
        , "zh_TW": "每日任務" }
}

SpecialEvent_ParseIniSectionUtf8(ByRef content, sectionName) {
    res := {}
    inSection := false
    targetHeader := "[" . sectionName . "]"
    Loop, Parse, content, `n, `r
    {
        line := A_LoopField
        if (A_Index = 1 && SubStr(line, 1, 1) = Chr(0xFEFF))
            line := SubStr(line, 2)
        trimmed := Trim(line)
        if (trimmed = "" || SubStr(trimmed, 1, 1) = ";" || SubStr(trimmed, 1, 1) = "#")
            continue
        if (SubStr(trimmed, 1, 1) = "[" && SubStr(trimmed, 0) = "]") {
            inSection := (trimmed = targetHeader)
            continue
        }
        if (inSection) {
            eq := InStr(line, "=")
            if (eq > 1) {
                k := Trim(SubStr(line, 1, eq - 1))
                v := Trim(SubStr(line, eq + 1))
                if (k != "" && v != "")
                    res[k] := v
            }
        }
    }
    return res
}

SpecialEvent_JsonUnescape(s, preserveLead := false) {
    out := "", i := 1, len := StrLen(s)
    While (i <= len) {
        ch := SubStr(s, i, 1)
        if (ch = "\" && i < len) {
            nxt := SubStr(s, i + 1, 1)
            if (nxt = """" || nxt = "\" || nxt = "/") {
                out .= nxt, i += 2
                continue
            } else if (nxt = "n" || nxt = "r") {
                out .= " ", i += 2
                continue
            } else if (nxt = "t") {
                out .= " ", i += 2
                continue
            } else if (nxt = "u" && i + 5 <= len) {
                hex := SubStr(s, i + 2, 4)
                if (RegExMatch(hex, "i)^[0-9a-f]{4}$")) {
                    out .= Chr("0x" . hex), i += 6
                    continue
                }
            }
        }
        out .= ch, i += 1
    }
    if (preserveLead) {
        if (RegExMatch(out, "^([ \t]+)(.*)$", lm))
            return lm1 . Trim(RegExReplace(lm2, "\s+", " "))
        return Trim(RegExReplace(out, "\s+", " "))
    }
    return Trim(RegExReplace(out, "\s+", " "))
}

SpecialEvent_FindMatchingBrace(ByRef text, openPos) {
    len := StrLen(text), depth := 0, inStr := false, i := openPos
    While (i <= len) {
        ch := SubStr(text, i, 1)
        if (inStr) {
            if (ch = "\") {
                i += 2
                continue
            }
            if (ch = """")
                inStr := false
        } else {
            if (ch = """") {
                inStr := true
            } else if (ch = "{") {
                depth++
            } else if (ch = "}") {
                depth--
                if (depth = 0)
                    return i
            }
        }
        i++
    }
    return 0
}

SpecialEvent_ReadJsonString(ByRef text, quoteStartPos, ByRef outVal, ByRef nextPos, preserveLead := false) {
    len := StrLen(text), i := quoteStartPos + 1
    raw := ""
    While (i <= len) {
        ch := SubStr(text, i, 1)
        if (ch = "\" && i < len) {
            raw .= ch . SubStr(text, i + 1, 1)
            i += 2
            continue
        }
        if (ch = """") {
            outVal := SpecialEvent_JsonUnescape(raw, preserveLead)
            nextPos := i + 1
            return true
        }
        raw .= ch
        i++
    }
    outVal := ""
    nextPos := len + 1
    return false
}

SpecialEvent_ParseFlatStringObject(ByRef objText) {
    res := {}, len := StrLen(objText), i := 1
    While (i <= len) {
        q := InStr(objText, """", , i)
        if (!q)
            break
        if (!SpecialEvent_ReadJsonString(objText, q, k, afterKey))
            break
        colon := RegExMatch(objText, "A)\s*:\s*", cm, afterKey)
        if (!colon) {
            i := afterKey
            continue
        }
        valPos := afterKey + StrLen(cm)
        if (SubStr(objText, valPos, 1) = """") {
            if (SpecialEvent_ReadJsonString(objText, valPos, v, afterVal)) {
                if (k != "" && v != "")
                    res[k] := v
                i := afterVal
                continue
            }
        }
        i := valPos + 1
    }
    return res
}

SpecialEvent_ReadJsonFieldStr(ByRef body, fieldName) {
    pat := """" . fieldName . """\s*:\s*"""
    p := RegExMatch(body, pat, m)
    if (!p)
        return ""
    quotePos := p + StrLen(m) - 1
    if (SpecialEvent_ReadJsonString(body, quotePos, val, nextPos))
        return val
    return ""
}

SpecialEvent_ReadJsonFieldInt(ByRef body, fieldName, defaultVal := 0) {
    pat := """" . fieldName . """\s*:\s*(-?\d+)"
    if (RegExMatch(body, pat, m))
        return m1 + 0
    return defaultVal
}

SpecialEvent_ReadJsonStringArray(ByRef body, fieldName, preserveLead := false) {
    arr := []
    pat := """" . fieldName . """\s*:\s*\["
    p := RegExMatch(body, pat, m)
    if (!p)
        return arr
    len := StrLen(body)
    i := p + StrLen(m)
    While (i <= len) {
        ch := SubStr(body, i, 1)
        if (ch = "]")
            break
        if (ch = """") {
            if (SpecialEvent_ReadJsonString(body, i, val, nextPos, preserveLead)) {
                arr.Push(val)
                i := nextPos
                continue
            }
        }
        i++
    }
    return arr
}

SpecialEvent_GetCatalogStatus(grp, utcNow := "") {
    if (!IsObject(grp) || (grp.category + 0) = 0)
        return "UNKNOWN"
    if (grp.isPermanent)
        return "PERMANENT"
    if (utcNow = "")
        utcNow := A_NowUTC
    if (grp.closeAt != "" && utcNow >= grp.closeAt)
        return "EXPIRED"
    if (grp.openAt != "" && utcNow < grp.openAt)
        return "UPCOMING"
    return "ACTIVE"
}

SpecialEvent_LoadMissionsLocaleCatalog(forceReload := false) {
    static cached := "", cachedMtime := ""
    path := getScriptBaseFolder() . "\Helper\missions_locale.json"
    curMtime := ""
    if (FileExist(path))
        FileGetTime, curMtime, %path%, M
    if (!forceReload && IsObject(cached) && curMtime = cachedMtime)
        return cached

    empty := {byId: {}, sorted: [], extractedAt: "", hasMasterData: false}
    if (!FileExist(path)) {
        cached := empty
        cachedMtime := curMtime
        return cached
    }

    FileRead, jsonText, *P65001 %path%
    if (jsonText = "") {
        cached := empty
        cachedMtime := curMtime
        return cached
    }

    extractedAt := ""
    if (RegExMatch(jsonText, """extractedAt""\s*:\s*""([^""]+)""", em))
        extractedAt := em1

    gPos := RegExMatch(jsonText, """groups""\s*:\s*\{", gm)
    if (!gPos) {
        cached := empty
        cachedMtime := curMtime
        return cached
    }
    groupsStart := gPos + StrLen(gm) - 1
    groupsEnd := SpecialEvent_FindMatchingBrace(jsonText, groupsStart)
    if (!groupsEnd) {
        cached := empty
        cachedMtime := curMtime
        return cached
    }

    byId := {}, sortKeys := "", pos := groupsStart + 1, hasMasterData := false
    While (pos < groupsEnd) {
        nextPos := RegExMatch(jsonText, """(MISSION_DESC_GROUP_\d+)""\s*:\s*\{", m, pos)
        if (!nextPos || nextPos >= groupsEnd)
            break
        gid := m1
        objStart := nextPos + StrLen(m) - 1
        objEnd := SpecialEvent_FindMatchingBrace(jsonText, objStart)
        if (!objEnd || objEnd > groupsEnd)
            break
        body := SubStr(jsonText, objStart + 1, objEnd - objStart - 1)

        num := 0
        if (RegExMatch(gid, "_(\d+)$", nm))
            num := nm1 + 0

        titlesMap := {}, indexTitlesMap := {}
        tPos := RegExMatch(body, """titles""\s*:\s*\{", tm)
        if (tPos) {
            tStart := tPos + StrLen(tm) - 1
            tEnd := SpecialEvent_FindMatchingBrace(body, tStart)
            if (tEnd)
                titlesMap := SpecialEvent_ParseFlatStringObject(SubStr(body, tStart, tEnd - tStart + 1))
        }
        iPos := RegExMatch(body, """indexTitles""\s*:\s*\{", im)
        if (iPos) {
            iStart := iPos + StrLen(im) - 1
            iEnd := SpecialEvent_FindMatchingBrace(body, iStart)
            if (iEnd)
                indexTitlesMap := SpecialEvent_ParseFlatStringObject(SubStr(body, iStart, iEnd - iStart + 1))
        }

        enTitle := titlesMap.HasKey("en_US") ? titlesMap["en_US"] : ""
        itTitle := titlesMap.HasKey("it_IT") ? titlesMap["it_IT"] : ""
        if (enTitle = "" && indexTitlesMap.HasKey("en_US"))
            enTitle := indexTitlesMap["en_US"]

        category := SpecialEvent_ReadJsonFieldInt(body, "category", 0)
        if (category > 0)
            hasMasterData := true

        if (enTitle != "" || itTitle != "") {
            hasGiftFlag := SpecialEvent_ReadJsonFieldInt(body, "hasGiftRewards", 0) ? 1 : 0
            kindsMap := {}
            hasWpFlag := 0
            hasThanksFlag := 0
            hasBattleFlag := 0
            hasWishlistFlag := 0
            hasAccessoriesFlag := 0
            kPos := RegExMatch(body, """missionsByKind""\s*:\s*\{", km)
            if (kPos) {
                kStart := kPos + StrLen(km) - 1
                kEnd := SpecialEvent_FindMatchingBrace(body, kStart)
                if (kEnd) {
                    kindsBody := SubStr(body, kStart + 1, kEnd - kStart - 1)
                    for _, kindKey in ["login", "wp", "thanks", "battle_play", "battle_win", "battle_rental", "battle_rental_win", "battle_points", "wishlist", "edit_deck", "sleeves", "playmat", "flair", "pack", "friend", "collect", "passive", "manual"] {
                        arr := SpecialEvent_ReadJsonStringArray(kindsBody, kindKey)
                        kindsMap[kindKey] := arr
                        if (kindKey = "wp" && arr.Length() > 0)
                            hasWpFlag := 1
                        else if (kindKey = "thanks" && arr.Length() > 0)
                            hasThanksFlag := 1
                        else if ((kindKey = "battle_play" || kindKey = "battle_win" || kindKey = "battle_rental" || kindKey = "battle_rental_win" || kindKey = "battle_points") && arr.Length() > 0)
                            hasBattleFlag := 1
                        else if (kindKey = "wishlist" && arr.Length() > 0)
                            hasWishlistFlag := 1
                        else if ((kindKey = "sleeves" || kindKey = "playmat") && arr.Length() > 0)
                            hasAccessoriesFlag := 1
                    }
                }
            }
            grpObj := {id: gid
                , num: num
                , enTitle: enTitle
                , itTitle: itTitle
                , titles: titlesMap
                , indexTitles: indexTitlesMap
                , masterGroupId: SpecialEvent_ReadJsonFieldStr(body, "masterGroupId")
                , category: category
                , isPermanent: SpecialEvent_ReadJsonFieldInt(body, "isPermanent", 0)
                , openAt: SpecialEvent_ReadJsonFieldStr(body, "openAt")
                , closeAt: SpecialEvent_ReadJsonFieldStr(body, "closeAt")
                , expiryDate: SpecialEvent_ReadJsonFieldStr(body, "expiryDate")
                , expiryTime: SpecialEvent_ReadJsonFieldStr(body, "expiryTime")
                , isEliteDeck: SpecialEvent_ReadJsonFieldInt(body, "isEliteDeck", 0)
                , summaryLines: SpecialEvent_ReadJsonStringArray(body, "summaryLines", true)
                , hasGiftRewards: hasGiftFlag
                , waveOpens: SpecialEvent_ReadJsonStringArray(body, "waveOpens")
                , valuableMissionIds: SpecialEvent_ReadJsonStringArray(body, "valuableMissionIds")
                , giftMissionIds: SpecialEvent_ReadJsonStringArray(body, "giftMissionIds")
                , missionsByKind: kindsMap
                , hasWpMissions: hasWpFlag
                , hasThanksMissions: hasThanksFlag
                , hasBattleMissions: hasBattleFlag
                , hasWishlistMissions: hasWishlistFlag
                , hasAccessoriesMissions: hasAccessoriesFlag
                , thanksMaxCount: SpecialEvent_ReadJsonFieldInt(body, "thanksMaxCount", 0)
                , battlePlayMaxCount: SpecialEvent_ReadJsonFieldInt(body, "battlePlayMaxCount", 0)
                , battleWinMaxCount: SpecialEvent_ReadJsonFieldInt(body, "battleWinMaxCount", 0)
                , battleRentalMaxCount: SpecialEvent_ReadJsonFieldInt(body, "battleRentalMaxCount", 0)
                , battleRentalWinMaxCount: SpecialEvent_ReadJsonFieldInt(body, "battleRentalWinMaxCount", 0)
                , battlePointsMaxCount: SpecialEvent_ReadJsonFieldInt(body, "battlePointsMaxCount", 0)}
            byId[gid] := grpObj
            sortKeys .= Format("{:06d}", 999999 - num) . "|" . gid . "`n"
        }
        pos := objEnd + 1
    }

    Sort, sortKeys
    sorted := []
    Loop, Parse, sortKeys, `n, `r
    {
        if (p := InStr(A_LoopField, "|")) {
            gid := SubStr(A_LoopField, p + 1)
            if (byId.HasKey(gid))
                sorted.Push(byId[gid])
        }
    }

    cached := {byId: byId, sorted: sorted, extractedAt: extractedAt, hasMasterData: hasMasterData}
    cachedMtime := curMtime
    return cached
}

SpecialEvent_SanitizeEventName(rawTitle) {
    cleaned := RegExReplace(rawTitle, "[^A-Za-z0-9]+", " ")
    out := ""
    Loop, Parse, cleaned, %A_Space%
    {
        word := Trim(A_LoopField)
        if (word = "")
            continue
        out .= Format("{:U}", SubStr(word, 1, 1)) . SubStr(word, 2)
    }
    if (out = "")
        out := "SpecialEvent"
    return SubStr(out, 1, 36)
}

SpecialEvent_NormalizeClaimPolicy(raw) {
    v := Trim(raw)
    StringLower, v, v
    if (v = "valuable" || v = "all_ready")
        return v
    if (v = "min_ready" || v = "last_day")
        return "all_ready"
    return "any"
}

SpecialEvent_ReadClaimPolicy(filePath) {
    IniRead, raw, %filePath%, TargetInfo, ClaimPolicy, any
    if (raw = "ERROR" || raw = "")
        return "any"
    return SpecialEvent_NormalizeClaimPolicy(raw)
}

SpecialEvent_ReadMinClaimable(filePath) {
    IniRead, raw, %filePath%, TargetInfo, MinClaimable, 1
    if (raw = "ERROR" || raw = "" || (raw + 0) < 1)
        return 1
    return raw + 0
}

SpecialEvent_ReadClaimOnLastDay(filePath) {
    IniRead, raw, %filePath%, TargetInfo, ClaimOnLastDay, 1
    if (raw = "ERROR" || raw = "")
        return 1
    return (raw + 0) ? 1 : 0
}

SpecialEvent_ReadHasGiftRewards(filePath) {
    IniRead, raw, %filePath%, TargetInfo, HasGiftRewards, -1
    if (raw = "ERROR" || raw = "")
        return -1
    if (raw = "0" || raw = "1")
        return raw + 0
    return -1
}

SpecialEvent_ReadClaimGiftBox(filePath) {
    IniRead, raw, %filePath%, TargetInfo, ClaimGiftBox, % ""
    if (raw = "ERROR" || raw = "")
        return 1
    return (raw + 0) ? 1 : 0
}

SpecialEvent_ReadAutoWonderPick(filePath) {
    IniRead, raw, %filePath%, TargetInfo, AutoWonderPick, 0
    if (raw = "ERROR" || raw = "" || raw = "0")
        return 0
    return (raw + 0) ? 1 : 0
}

SpecialEvent_ReadAutoSendThanks(filePath) {
    IniRead, raw, %filePath%, TargetInfo, AutoSendThanks, 0
    if (raw = "ERROR" || raw = "" || raw = "0")
        return 0
    return (raw + 0) ? 1 : 0
}

SpecialEvent_ReadAutoBattle(filePath) {
    IniRead, raw, %filePath%, TargetInfo, AutoBattle, 0
    if (raw = "ERROR" || raw = "" || raw = "0")
        return 0
    return (raw + 0) ? 1 : 0
}

SpecialEvent_ReadAutoBattleMaxPerRun(filePath) {
    IniRead, raw, %filePath%, TargetInfo, AutoBattleMaxPerRun, 0
    raw := Trim(raw)
    if (raw = "ERROR" || !RegExMatch(raw, "^\d+$"))
        return 0
    return ((raw + 0) > 0) ? (raw + 0) : 0
}

SpecialEvent_ComputeBattleCapCeiling(grp) {
    if (!IsObject(grp))
        return 0
    pPlay := (grp.battlePlayMaxCount + 0 > 0) ? (grp.battlePlayMaxCount + 0) : 0
    pRental := (grp.battleRentalMaxCount + 0 > 0) ? (grp.battleRentalMaxCount + 0) : 0
    plays := (pPlay > pRental) ? pPlay : pRental
    wWin := (grp.battleWinMaxCount + 0 > 0) ? (grp.battleWinMaxCount + 0) : 0
    wRentalWin := (grp.battleRentalWinMaxCount + 0 > 0) ? (grp.battleRentalWinMaxCount + 0) : 0
    wins := (wWin > wRentalWin) ? wWin : wRentalWin
    pts := (grp.battlePointsMaxCount + 0 > 0) ? (grp.battlePointsMaxCount + 0) : 0
    ptsWins := (pts > 0) ? Ceil(pts / 3) : 0
    winTarget := (wins > ptsWins) ? wins : ptsWins
    baseTarget := (plays > winTarget) ? plays : winTarget
    if (baseTarget <= 1)
        return 0
    ceil := (winTarget >= plays) ? winTarget : (plays - 1)
    if (ceil > 25)
        ceil := 25
    return ceil
}

SpecialEvent_BuildBattleCapOptions(grp, savedCap := 0) {
    ceil := SpecialEvent_ComputeBattleCapCeiling(grp)
    savedCap := (savedCap + 0 > 0) ? (savedCap + 0) : 0
    if (ceil <= 0 && savedCap <= 0)
        return []
    opts := ["All"]
    insertedSaved := (savedCap <= 0)
    for _, v in [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25] {
        if (v > ceil)
            break
        if (!insertedSaved && savedCap < v) {
            opts.Push(savedCap)
            insertedSaved := true
        } else if (!insertedSaved && savedCap = v) {
            insertedSaved := true
        }
        opts.Push(v)
    }
    if (!insertedSaved)
        opts.Push(savedCap)
    return opts
}

SpecialEvent_ReadAutoWishlist(filePath) {
    IniRead, raw, %filePath%, TargetInfo, AutoWishlist, 0
    if (raw = "ERROR" || raw = "" || raw = "0")
        return 0
    return (raw + 0) ? 1 : 0
}

SpecialEvent_ReadAutoAccessories(filePath) {
    IniRead, raw, %filePath%, TargetInfo, AutoAccessories, 0
    if (raw = "ERROR" || raw = "" || raw = "0")
        return 0
    return (raw + 0) ? 1 : 0
}

SpecialEvent_ReadIsPermanent(filePath) {
    IniRead, raw, %filePath%, TargetInfo, IsPermanent, 0
    if (raw = "ERROR" || raw = "" || raw = "0")
        return 0
    return (raw + 0) ? 1 : 0
}

SpecialEvent_SaveOcrSevt(filePath, eventName, expiryDate, expiryTime, claimSteps := "", claimDays := "", giftDays := "", isEliteDeck := 0, missionGroupId := "", titlesMap := "", indexTitlesMap := "", masterGroupId := "", claimPolicy := "any", minClaimable := 1, claimOnLastDay := 1, hasGiftRewards := -1, autoWonderPick := 0, autoSendThanks := 0, claimGiftBox := -1, autoBattle := 0, isPermanent := 0, autoWishlist := 0, autoAccessories := 0, autoBattleMaxPerRun := 0) {
    content := "; PTCGPB Special Event`r`n"
    content .= "[TargetInfo]`r`n"
    content .= "EventName=" . Trim(eventName) . "`r`n"
    content .= "ExpiryDate=" . Trim(expiryDate) . "`r`n"
    content .= "ExpiryTime=" . Trim(expiryTime) . "`r`n"
    if (isPermanent + 0)
        content .= "IsPermanent=1`r`n"
    content .= "ClaimPolicy=" . SpecialEvent_NormalizeClaimPolicy(claimPolicy) . "`r`n"
    if (hasGiftRewards = 0 || hasGiftRewards = 1)
        content .= "HasGiftRewards=" . (hasGiftRewards + 0) . "`r`n"
    if (claimGiftBox = 0 || claimGiftBox = 1)
        content .= "ClaimGiftBox=" . (claimGiftBox + 0) . "`r`n"
    if (autoWonderPick + 0)
        content .= "AutoWonderPick=1`r`n"
    if (autoSendThanks + 0)
        content .= "AutoSendThanks=1`r`n"
    if (autoBattle + 0) {
        content .= "AutoBattle=1`r`n"
        if ((autoBattleMaxPerRun + 0) > 0)
            content .= "AutoBattleMaxPerRun=" . (autoBattleMaxPerRun + 0) . "`r`n"
    }
    if (autoWishlist + 0)
        content .= "AutoWishlist=1`r`n"
    if (autoAccessories + 0)
        content .= "AutoAccessories=1`r`n"
    if (Trim(claimSteps) != "" && (claimSteps + 0) > 0)
        content .= "ClaimSteps=" . (claimSteps + 0) . "`r`n"
    if (Trim(claimDays) != "")
        content .= "ClaimDays=" . Trim(claimDays) . "`r`n"
    if (Trim(giftDays) != "")
        content .= "GiftDays=" . Trim(giftDays) . "`r`n"
    content .= "EliteDeck=" . ((isEliteDeck + 0) ? 1 : 0) . "`r`n"
    content .= "MissionGroupId=" . Trim(missionGroupId) . "`r`n"
    if (Trim(masterGroupId) != "")
        content .= "MasterGroupId=" . Trim(masterGroupId) . "`r`n"

    locales := SpecialEvent_LocaleOrder()
    content .= "`r`n[Titles]`r`n"
    if (IsObject(titlesMap)) {
        for _, loc in locales {
            if (titlesMap.HasKey(loc) && Trim(titlesMap[loc]) != "")
                content .= loc . "=" . RegExReplace(titlesMap[loc], "[\r\n]+", " ") . "`r`n"
        }
    }
    content .= "`r`n[IndexTitles]`r`n"
    if (IsObject(indexTitlesMap)) {
        for _, loc in locales {
            if (indexTitlesMap.HasKey(loc) && Trim(indexTitlesMap[loc]) != "")
                content .= loc . "=" . RegExReplace(indexTitlesMap[loc], "[\r\n]+", " ") . "`r`n"
        }
    }

    SplitPath, filePath, , parentDir
    if (parentDir != "" && !FileExist(parentDir))
        FileCreateDir, %parentDir%

    f := FileOpen(filePath, "w", "UTF-8")
    if (!IsObject(f))
        return false
    f.Write(content)
    f.Close()
    return true
}

SpecialEvent_MapLangToLocale(lang) {
    raw := Trim(lang)
    if (raw = "")
        return ""
    StringLower, low, raw
    norm := RegExReplace(low, "[^a-z]", "")
    if (InStr(norm, "english") || SubStr(norm, 1, 2) = "en")
        return "en_US"
    if (InStr(norm, "italian") || SubStr(norm, 1, 2) = "it")
        return "it_IT"
    if (InStr(norm, "german") || InStr(norm, "deutsch") || SubStr(norm, 1, 2) = "de")
        return "de_DE"
    if (InStr(norm, "french") || InStr(norm, "francais") || SubStr(norm, 1, 2) = "fr")
        return "fr_FR"
    if (InStr(norm, "spanish") || InStr(norm, "espanol") || SubStr(norm, 1, 2) = "es")
        return "es_ES"
    if (InStr(norm, "portug") || SubStr(norm, 1, 2) = "pt")
        return "pt_BR"
    if (InStr(norm, "japan") || SubStr(norm, 1, 2) = "ja" || SubStr(norm, 1, 2) = "jp")
        return "ja_JP"
    if (InStr(norm, "korean") || SubStr(norm, 1, 2) = "ko")
        return "ko_KR"
    if (InStr(norm, "chinese") || InStr(norm, "chines") || SubStr(norm, 1, 2) = "zh" || SubStr(norm, 1, 2) = "cn")
        return "zh_TW"
    return ""
}

SpecialEvent_FoldLatinDiacritics(s) {
    static table := "ß>ss`nẞ>ss`nœ>oe`nŒ>oe`næ>ae`nÆ>ae`n"
        . "à>a`ná>a`nâ>a`nã>a`nä>a`nå>a`nā>a`nă>a`ną>a`n"
        . "À>a`nÁ>a`nÂ>a`nÃ>a`nÄ>a`nÅ>a`nĀ>a`nĂ>a`nĄ>a`n"
        . "ç>c`nć>c`nč>c`nÇ>c`nĆ>c`nČ>c`n"
        . "è>e`né>e`nê>e`në>e`nē>e`nĕ>e`nė>e`nę>e`ně>e`n"
        . "È>e`nÉ>e`nÊ>e`nË>e`nĒ>e`nĔ>e`nĖ>e`nĘ>e`nĚ>e`n"
        . "ì>i`ní>i`nî>i`nï>i`nī>i`nĭ>i`nį>i`nı>i`n"
        . "Ì>i`nÍ>i`nÎ>i`nÏ>i`nĪ>i`nĬ>i`nĮ>i`nİ>i`n"
        . "ñ>n`nń>n`nň>n`nÑ>n`nŃ>n`nŇ>n`n"
        . "ò>o`nó>o`nô>o`nõ>o`nö>o`nø>o`nō>o`nŏ>o`nő>o`n"
        . "Ò>o`nÓ>o`nÔ>o`nÕ>o`nÖ>o`nØ>o`nŌ>o`nŎ>o`nŐ>o`n"
        . "ù>u`nú>u`nû>u`nü>u`nū>u`nŭ>u`nů>u`nű>u`nų>u`n"
        . "Ù>u`nÚ>u`nÛ>u`nÜ>u`nŪ>u`nŬ>u`nŮ>u`nŰ>u`nŲ>u`n"
        . "ý>y`nÿ>y`nÝ>y`nŸ>y`n"
        . "š>s`nŠ>s`nž>z`nŽ>z`nď>d`nĎ>d`nť>t`nŤ>t`nĺ>l`nĹ>l`nŕ>r`nŔ>r"
    Loop, Parse, table, `n
        s := StrReplace(s, SubStr(A_LoopField, 1, 1), SubStr(A_LoopField, 3))
    return s
}

SpecialEvent_FormatDateEu(ymd) {
    s := Trim(ymd)
    if (!RegExMatch(s, "^(\d{4})(\d{2})(\d{2})", m))
        return ""
    return m3 . "/" . m2 . "/" . m1
}
