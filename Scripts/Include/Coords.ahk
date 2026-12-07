class Coordinate{
    startX := 0
    startY := 0
    endX := 0
    endY := 0
    isValid := false

    __New(startX, startY, endX, endY)
    {
        this.startX := startX
        this.startY := startY
        this.endX := endX
        this.endY := endY

        if RegExMatch(this.startX, "^\d+$") && RegExMatch(this.startY, "^\d+$") && RegExMatch(this.endX, "^\d+$") && RegExMatch(this.endY, "^\d+$") {
            this.isValid := true
        }
    }
}

class Needle{
    needleName := ""
    imageName := ""
    coords := ""

    __New(needleName, imageName, coords)
    {
        this.needleName := needleName
        this.imageName := imageName
        this.coords := coords
    }
}

class NeedlesDict{
    needles := {}

    Add(needleObj)
    {
        this.needles[needleObj.needleName] := needleObj
    }

    Get(needleName){
        return this.needles[needleName]
    }
}

global needlesDict := new NeedlesDict()

;==============================================================================================================================

; Friend - Main
needlesDict.Add(new Needle("Friend_AddButtonInFriendList", "Add", new Coordinate(235, 104, 253, 124)))
needlesDict.Add(new Needle("Friend_FriendListSubmenu", "Friends", new Coordinate(84, 457, 100, 469)))
needlesDict.Add(new Needle("Friend_FriendRequestsSubMenu", "requests", new Coordinate(97, 447, 104, 471)))
needlesDict.Add(new Needle("Friend_BottomDarkHomeIcon", "Home", new Coordinate(28, 504, 42, 518)))
needlesDict.Add(new Needle("Friend_ActivatedClearAllButton", "clearAll", new Coordinate(191, 493, 200, 509)))
needlesDict.Add(new Needle("Friend_FriendListEmpty", "empty", new Coordinate(42, 163, 66, 185)))
needlesDict.Add(new Needle("Friend_HamburgerMenuButtonInIntro", "MainHamburgerMenuButton", new Coordinate(241, 68, 258, 84)))
needlesDict.Add(new Needle("Friend_SocialHubFriendButton", "Friend2", new Coordinate(20, 440, 70, 500)))

; Friend - Search
needlesDict.Add(new Needle("Friend_SearchFriendButton", "FriendSearchButton", new Coordinate(20, 435, 35, 450)))
needlesDict.Add(new Needle("Friend_SearchFriendWindowCancelButtonCorner", "CloseAlertWindow", new Coordinate(6, 375, 41, 400)))
needlesDict.Add(new Needle("Friend_FriendIDInputReady", "OK2", new Coordinate(0, 466, 35, 500)))
needlesDict.Add(new Needle("Friend_InputFormBlank", "Erase", new Coordinate(15, 495, 68, 515)))
needlesDict.Add(new Needle("Friend_RequestButtonInSearchResult", "Send", new Coordinate(170, 255, 184, 261)))
needlesDict.Add(new Needle("Friend_WithdrawButton", "Withdraw", new Coordinate(169, 250, 249, 256)))
needlesDict.Add(new Needle("Friend_AcceptedButtonInSearchResult", "Accepted", new Coordinate(170, 255, 183, 267)))
needlesDict.Add(new Needle("Friend_RemoveConfirmButtonInSearchResult", "Remove",new Coordinate(143, 357, 152, 374)))
needlesDict.Add(new Needle("Friend_CannotFriendRequest", "CannotFriendRequest", new Coordinate(14, 295, 39, 311)))

; Friend - Details
needlesDict.Add(new Needle("Friend_RemoveConfirmButtonInFriendDetails", "Remove", new Coordinate(143, 357, 152, 374)))
needlesDict.Add(new Needle("Friend_AcceptedButtonInFriendDetails", "Accepted2", new Coordinate(87, 420, 99, 431)))
needlesDict.Add(new Needle("Friend_ReqeustButtonInFriendDetails", "Send2", new Coordinate(80, 418, 94, 432)))
needlesDict.Add(new Needle("Friend_ReqeustButtonInFriendDetails2", "Send3", new Coordinate(80, 422, 94, 435)))

; Friend - Showcase
needlesDict.Add(new Needle("Friend_FriendIDSearchWindow", "FriendIDSearch", new Coordinate(215, 247, 240, 272)))
needlesDict.Add(new Needle("Friend_ShowcaseIDInputFormBlank", "ShowcaseInput", new Coordinate(150, 490, 218, 514)))
needlesDict.Add(new Needle("Friend_CompleteClickShowcaseLike", "ShowcaseLiked", new Coordinate(98, 182, 125, 209)))
needlesDict.Add(new Needle("Friend_CommunityShowcaseMain", "CommunityShowcase", new Coordinate(174, 459, 189, 474)))

; Friend - Approve
needlesDict.Add(new Needle("Friend_AcceptButtonInApproveSubmenu", "Pending", new Coordinate(230, 201, 245, 211)))
needlesDict.Add(new Needle("Friend_DenyButtonInApproveSubmenu", "DeleteFriend", new Coordinate(196, 196, 210, 209)))
needlesDict.Add(new Needle("Friend_RequestAlreadyClosedInApproveSubmenu", "RequestAlreadyClosed", new Coordinate(3, 330, 70, 345)))
needlesDict.Add(new Needle("Friend_DisabledDenyAllRequestButtonInApproveSubmenu", "Accept", new Coordinate(190, 495, 202, 507)))
needlesDict.Add(new Needle("Friend_BlankFriendSlotAreaInApproveSubmenu", "Approve", new Coordinate(177, 450, 190, 468)))
needlesDict.Add(new Needle("FriendLimit", "FriendLimit", new Coordinate(221, 267, 228, 272)))

;==============================================================================================================================

; Wonderpick
needlesDict.Add(new Needle("WonderPick_NoEnergy", "noWPenergy", new Coordinate(40, 422, 50, 433)))
needlesDict.Add(new Needle("WonderPick_WonderPickButtonInHome", "WonderPick", new Coordinate(244, 79, 259, 92)))
needlesDict.Add(new Needle("WonderPick_EnergyStatusAfterSelect", "WonderPickRemainItems", new Coordinate(22, 439, 38, 474)))
needlesDict.Add(new Needle("WonderPick_SelectCards", "Card", new Coordinate(166, 331, 194, 359)))

;==============================================================================================================================

; Shinedust
needlesDict.Add(new Needle("ShinedustTrade", "ShinedustTrade", new Coordinate(47, 134, 59, 150)))
needlesDict.Add(new Needle("ShinedustFlair", "ShinedustFlair", new Coordinate(145, 83, 161, 96)))

;==============================================================================================================================

; Receive Gift
needlesDict.Add(new Needle("Gift_ClaimAllButton", "ClaimAll", new Coordinate(170, 434, 216, 447)))
needlesDict.Add(new Needle("Gift_ClaimTopButton", "ClaimTop", new Coordinate(175, 150, 205, 175)))
needlesDict.Add(new Needle("Gift_ReceivedWindowRightBorder", "GiftReceiveWindowBorder", new Coordinate(260, 200, 265, 205)))
needlesDict.Add(new Needle("Gift_ResultAfterOpenPack", "OpeningMultiple", new Coordinate(167, 494, 178, 505)))
needlesDict.Add(new Needle("Gift_Claimable", "ClaimTop", new Coordinate(175, 150, 205, 175)))
needlesDict.Add(new Needle("Gift_ClaimedAll", "ClaimedAll", new Coordinate(257, 410, 267, 435)))

;==============================================================================================================================

; Common
needlesDict.Add(new Needle("Common_ActivatedSocialInMainMenu", "Social", new Coordinate(128, 509, 141, 520)))
needlesDict.Add(new Needle("Common_InactiveSocialInMainMenu", "SocialWhite", new Coordinate(127, 511, 136, 520)))
needlesDict.Add(new Needle("Common_CloseAlertWindowInMain", "CloseAlertWindow", new Coordinate(5, 375, 40, 400)))
needlesDict.Add(new Needle("Common_ActivatedHomeInMainMenu", "FogHomeIcon", new Coordinate(24, 499, 44, 522)))
needlesDict.Add(new Needle("Common_PopupXButtonInMain", "Privacy", new Coordinate(130, 473, 145, 488)))
needlesDict.Add(new Needle("Common_ShopButtonInMain", "Shop", new Coordinate(190, 390, 215, 404)))
needlesDict.Add(new Needle("Common_ColorChangeButton", "Button", new Coordinate(95, 350, 195, 530)))
needlesDict.Add(new Needle("Common_ColorChangeButton2", "Button3", new Coordinate(123, 466, 139, 471)))
needlesDict.Add(new Needle("Common_LevelUpBackground", "LevelUp", new Coordinate(100, 86, 167, 116)))
needlesDict.Add(new Needle("Common_UnknownButton2", "Button2", new Coordinate(95, 350, 195, 530)))
needlesDict.Add(new Needle("StartupErrorX", "StartupErrorX", new Coordinate(124, 423, 155, 455))) ; ------------------------------ Finding
needlesDict.Add(new Needle("Common_AlertForAppCrachDuringOpenPack", "closeduringpack", new Coordinate(241, 372, 269, 402)))
needlesDict.Add(new Needle("TradeUnlocked", "TradeUnlocked", new Coordinate(114, 146, 163, 197)))
needlesDict.Add(new Needle("Common_ActivatedMyCardsInMainMenu", "MyCards", new Coordinate(78, 502, 94, 520)))
needlesDict.Add(new Needle("Common_BlurryMyCards", "BlurryMyCards", new Coordinate(77, 502, 94, 522)))
needlesDict.Add(new Needle("Common_MyCardsFlair", "MyCardsFlair", new Coordinate(200, 118, 229, 141)))

; Common - Error
needlesDict.Add(new Needle("Common_Error", "Error", new Coordinate(12, 160, 52, 180)))
needlesDict.Add(new Needle("Common_Error_Cache", "Error_Cache", new Coordinate(30, 320, 60, 395)))
needlesDict.Add(new Needle("Common_Error_NoResponse", "NoResponse", new Coordinate(38, 281, 57, 308)))
needlesDict.Add(new Needle("Common_Error_NoResponseDark", "NoResponseDark", new Coordinate(38, 281, 57, 308)))
needlesDict.Add(new Needle("Common_Error_NoBackground_1Button", "Error_NBOneButton", new Coordinate(70, 350, 80, 370)))
needlesDict.Add(new Needle("Common_Error_3ButtonError_Nodata", "Error_3Button", new Coordinate(35, 330, 50, 440)))

; Common - Menu for Speed Mod
needlesDict.Add(new Needle("Common_SpeedModMenuButton", "speedmodMenu", new Coordinate(22, 240, 29, 245)))
needlesDict.Add(new Needle("Common_SpeedMod1x", "One", new Coordinate(18, 159, 23, 166)))
needlesDict.Add(new Needle("Common_SpeedMod2x", "Two", new Coordinate(102, 159, 107, 164)))
needlesDict.Add(new Needle("Common_SpeedMod3x", "Three", new Coordinate(183, 157, 191, 167)))
needlesDict.Add(new Needle("Common_SpeedMod1x_15", "One-15", new Coordinate(14, 162, 21, 170)))
needlesDict.Add(new Needle("Common_SpeedMod2x_15", "Two-15", new Coordinate(97, 160, 105, 171)))
needlesDict.Add(new Needle("Common_SpeedMod3x_15", "Three-15", new Coordinate(180, 161, 188, 170)))

;==============================================================================================================================

; Profile(for OCR - FindPackStat)
needlesDict.Add(new Needle("Profile_UserNameArrowInSettingMenu", "UserProfile", new Coordinate(239, 124, 248, 138)))
needlesDict.Add(new Needle("Profile_EditNameButtonIcon", "Profile", new Coordinate(209, 272, 225, 287)))
needlesDict.Add(new Needle("Profile_UsernamePencil", "UsernamePencil", new Coordinate(209, 271, 224, 286)))
needlesDict.Add(new Needle("Profile_PreRename", "PreRename", new Coordinate(140, 346, 153, 386)))
needlesDict.Add(new Needle("Profile_AlreadyRenamed", "AlreadyRenamed", new Coordinate(34, 292, 236, 314)))
needlesDict.Add(new Needle("Profile_TrophyStandIconInProfile", "trophy", new Coordinate(13, 420, 40, 500)))
needlesDict.Add(new Needle("Profile_ShinedustIconInTrophyDetails", "trophyPage", new Coordinate(122, 370, 161, 385)))

;==============================================================================================================================

; Menu(Working...)
needlesDict.Add(new Needle("Menu_InventoryIconInMenu", "Settings", new Coordinate(97, 265, 115, 282)))
needlesDict.Add(new Needle("Menu_AgreementIconInIntroMenu", "Menu", new Coordinate(29, 132, 43, 139)))
needlesDict.Add(new Needle("Menu_SettingButtonInMenu", "Account", new Coordinate(25, 140, 45, 153)))
needlesDict.Add(new Needle("Menu_RemoveAccountNintendoButtonInMenu", "Account2", new Coordinate(61, 439, 95, 448)))
needlesDict.Add(new Needle("Menu_DeleteConfimButtonStep1", "DeleteAll", new Coordinate(160, 350, 191, 353)))
needlesDict.Add(new Needle("Menu_GoToTitleButton_Up", "GoToTitle", new Coordinate(30, 425, 40, 435)))
needlesDict.Add(new Needle("Menu_GoToTitleButton_Down", "GoToTitle", new Coordinate(30, 466, 40, 476)))
needlesDict.Add(new Needle("Menu_MiscMenuLeftTop", "InSubMenu", new Coordinate(0, 70, 30, 90)))

;==============================================================================================================================

; Pack
needlesDict.Add(new Needle("Pack_PackPointButton", "Points", new Coordinate(238, 406, 247, 416)))
needlesDict.Add(new Needle("Pack_NewHG", "NewHG", new Coordinate(222, 59, 242, 76)))
needlesDict.Add(new Needle("Pack_CannotOpenMoreFreePacks", "CannotOpenMoreFreePacks", new Coordinate(110, 395, 162, 442)))
needlesDict.Add(new Needle("Pack_OpenButton", "PackOpenButton", new Coordinate(75, 410, 82, 428)))
needlesDict.Add(new Needle("Pack_ScrollInSelectExpansion", "SelectExpansion", new Coordinate(119, 138, 157, 146)))
needlesDict.Add(new Needle("Pack_ASeries", "ExpansionSeries", new Coordinate(248, 447, 264, 467)))
needlesDict.Add(new Needle("Pack_SkipButtonAfterOpenPack", "Skip", new Coordinate(245, 495, 256, 507)))
needlesDict.Add(new Needle("Mission_SkipEventReveal", "SkipEvent", new Coordinate(243, 498, 263, 509)))
needlesDict.Add(new Needle("Pack_SkipButtonAfterOpenPack2", "SkipClaim", new Coordinate(247, 497, 261, 515)))
needlesDict.Add(new Needle("Pack_ResultAfterOpenPack", "Opening", new Coordinate(54, 96, 73, 115)))
needlesDict.Add(new Needle("Pack_ReadyForOpenPack", "Pack", new Coordinate(198, 271, 202, 282)))
needlesDict.Add(new Needle("Pack_ReadyForOpenPack2", "Trace", new Coordinate(127, 276, 140, 284)))
needlesDict.Add(new Needle("Pack_NextButtonAfterOpenPack", "Next", new Coordinate(131, 74, 140, 84)))
needlesDict.Add(new Needle("Next2", "Next2", new Coordinate(131, 74, 140, 84)))  ; ------------------------------ Finding
needlesDict.Add(new Needle("Pack_BackButtonInSelectPackScreen", "ConfirmPack", new Coordinate(127, 462, 137, 475)))
needlesDict.Add(new Needle("Pack_AnimationToReadyOpenPack", "Skip2", new Coordinate(235, 492, 250, 510)))
needlesDict.Add(new Needle("Pack_NotEnoughItemsForOpenPack", "notenoughitems", new Coordinate(92, 294, 115, 312)))
needlesDict.Add(new Needle("Pack_PokeGoldImageAfterOpenPackClick", "PokeGoldPack", new Coordinate(75, 448, 83, 456)))
needlesDict.Add(new Needle("Pack_PokeGoldNoHourglassesImageAfterOpenPackClick", "PokeGoldPackNoHourglasses", new Coordinate(66, 447, 84, 465)))
needlesDict.Add(new Needle("Pack_HourglassImageAfterOpenPackClick", "HourglassPack", new Coordinate(70, 446, 83, 465)))
needlesDict.Add(new Needle("Pack_Hourglass10ImageAfterOpenPackClick", "HourglassPack10", new Coordinate(67, 446, 83, 468)))
needlesDict.Add(new Needle("Pack_HourglassAndPokeGoldImageAfterOpenPackClick", "HourGlassAndPokeGoldPack", new Coordinate(49, 444, 65, 469)))
needlesDict.Add(new Needle("Pack_HourglassAndPokeGold10ImageAfterOpenPackClick", "HourGlassAndPokeGoldPack10", new Coordinate(45, 446, 60, 465)))
needlesDict.Add(new Needle("Pack_PackImageBlankAreaForLunala", "PackNotExistInSelectPackScreen", new Coordinate(205, 320, 220, 335)))
needlesDict.Add(new Needle("Pack_GetItemDialogAfterOpenPack", "GetItemDialogAfterOpenPackLeftSide", new Coordinate(0, 335, 20, 350)))

;==============================================================================================================================

; Missions
needlesDict.Add(new Needle("Mission_PremiumLockImage", "PremiumLock", new Coordinate(250, 452, 258, 459)))
needlesDict.Add(new Needle("Mission_FirstWonderpickMissionIconInDetails", "FirstMission", new Coordinate(130, 169, 145, 187)))
needlesDict.Add(new Needle("Mission_ActivatedBeginnerMissionTabButton", "List", new Coordinate(22, 492, 40, 499)))
needlesDict.Add(new Needle("Mission_ActivatedListTabButton", "ListActivated", new Coordinate(22, 491, 38, 501)))
needlesDict.Add(new Needle("Mission_WelcomeBackMissions", "WelcomeBackMissions", new Coordinate(1, 453, 7, 466)))
needlesDict.Add(new Needle("Mission_WelcomeBackPreClaim", "WelcomeBackPreClaim", new Coordinate(105, 180, 173, 200)))
needlesDict.Add(new Needle("Mission_ThemeCollectionButtonIcon", "Mission_dino1", new Coordinate(180, 493, 190, 503)))
needlesDict.Add(new Needle("Mission_MissionIconTopAreaInDetails", "Mission_dino2", new Coordinate(130, 160, 150, 180)))
needlesDict.Add(new Needle("Mission_MissionIconTopAreaInDetailsAlt", "Mission_dino3", new Coordinate(52, 159, 69, 171)))
needlesDict.Add(new Needle("Mission_GoToDexButtonIcon", "DexMissions", new Coordinate(18, 210, 30, 222)))
needlesDict.Add(new Needle("Mission_DailyMissionImage", "DailyMissions", new Coordinate(204, 190, 223, 197)))
needlesDict.Add(new Needle("Mission_CompleteGotAllClaims", "GotAllMissions", new Coordinate(257, 417, 271, 428)))
needlesDict.Add(new Needle("MissionDeck", "MissionDeck", new Coordinate(158, 104, 170, 117)))
needlesDict.Add(new Needle("Mission_WelcomebackScreen", "WelcomebackScreen", new Coordinate(39, 127, 62, 147)))

;==============================================================================================================================

; Create account
needlesDict.Add(new Needle("Create_CountryComboBoxButton", "Country", new Coordinate(107, 392, 119, 400)))
needlesDict.Add(new Needle("Create_SelectedMonth", "Month", new Coordinate(158, 390, 172, 394)))
needlesDict.Add(new Needle("Create_SelectedYear", "Year", new Coordinate(39, 390, 55, 391)))
needlesDict.Add(new Needle("Create_BirthConfirmCancelButton", "Birth", new Coordinate(118, 348, 136, 383)))
needlesDict.Add(new Needle("Create_TosOpenButton", "TosScreen", new Coordinate(226, 281, 239, 309)))
needlesDict.Add(new Needle("Create_TosCloseButton", "Tos", new Coordinate(130, 473, 145, 488)))
needlesDict.Add(new Needle("Create_BeginNewAccountButton", "Save", new Coordinate(36, 332, 41, 353)))
needlesDict.Add(new Needle("Create_NintendoLink", "Link", new Coordinate(65, 340, 91, 347)))
needlesDict.Add(new Needle("Create_NintendoLink2", "Link2", new Coordinate(64, 320, 92, 326)))
needlesDict.Add(new Needle("Create_DownloadAlertWindow", "Confirm", new Coordinate(118, 347, 135, 384)))
needlesDict.Add(new Needle("Create_DownloadAlertWindowTutorial", "Confirm", new Coordinate(75, 383, 77, 385)))
needlesDict.Add(new Needle("Create_DownloadComplete", "Complete", new Coordinate(215, 369, 233, 397)))
needlesDict.Add(new Needle("Create_DownloadingData", "DownloadingData", new Coordinate(240, 478, 260, 496)))
needlesDict.Add(new Needle("Create_CinematicBackground", "Cinematic", new Coordinate(0, 40, 7, 47)))
needlesDict.Add(new Needle("Create_WelcomePopup", "Welcome", new Coordinate(72, 234, 125, 239)))
needlesDict.Add(new Needle("Boot_Welcome", "Welcome", new Coordinate(70, 278, 140, 295)))
needlesDict.Add(new Needle("Boot_Welcome2", "Welcome2", new Coordinate(70, 278, 140, 295)))
needlesDict.Add(new Needle("Boot_WelcomeBack", "WelcomeBack", new Coordinate(236, 123, 248, 133)))
needlesDict.Add(new Needle("Create_NameInputIcon", "Name", new Coordinate(190, 241, 209, 257)))
needlesDict.Add(new Needle("Create_DeactivatedOKButton", "OK", new Coordinate(0, 455, 30, 500)))
needlesDict.Add(new Needle("Create_PackReturnButtonIcon", "Return", new Coordinate(127, 501, 147, 509)))
needlesDict.Add(new Needle("Create_SwipeForRegisterDexIcon", "Swipe", new Coordinate(45, 100, 55, 107)))
needlesDict.Add(new Needle("Create_ConfirmRegisteredCard", "SwipeUp", new Coordinate(126, 69, 146, 89)))
needlesDict.Add(new Needle("Create_MustClickMissionBackground", "Gray", new Coordinate(56, 374, 86, 382)))
needlesDict.Add(new Needle("Create_TutorialDexMission", "Pokeball", new Coordinate(122, 97, 146, 128)))
needlesDict.Add(new Needle("Create_TutorialDexMissionComplete", "Register", new Coordinate(124, 167, 151, 201)))
needlesDict.Add(new Needle("Create_ConfirmDexMissionComplete", "Mission", new Coordinate(117, 260, 151, 284)))
needlesDict.Add(new Needle("Create_TutorialPackOpenNotifyIcon", "Notifications", new Coordinate(187, 162, 210, 181)))
needlesDict.Add(new Needle("Create_TutorialPackOpenButton", "OpenPackTutorial", new Coordinate(174, 388, 200, 403)))
needlesDict.Add(new Needle("Create_UnlockedWonerPickIconInLevelUp", "Wonder", new Coordinate(55, 278, 71, 296)))
needlesDict.Add(new Needle("Create_CardImageInTutorialWPFirstScreen", "Wonder2", new Coordinate(75, 151, 83, 162)))
needlesDict.Add(new Needle("Create_WPItemBottomBorder", "Wonder3", new Coordinate(120, 428, 156, 434)))
needlesDict.Add(new Needle("Create_SelectedWPItem", "Wonder4", new Coordinate(166, 295, 179, 309)))
needlesDict.Add(new Needle("Create_TutorialUseResourceForOpenPack", "Hourglass", new Coordinate(188, 200, 225, 270)))
needlesDict.Add(new Needle("Create_TutorialPremiumPass", "Hourglass1", new Coordinate(99, 181, 139, 215)))
needlesDict.Add(new Needle("Create_InfoIconInStandByOpenPack", "Hourglass2", new Coordinate(240, 197, 262, 218)))
needlesDict.Add(new Needle("Create_TitleBottomBorderInWPSelectCard", "Pick", new Coordinate(65, 128, 198, 133)))
needlesDict.Add(new Needle("Create_SoloBattleMissionIconInDetail", "1solobattlemission", new Coordinate(108, 135, 177, 163)))
needlesDict.Add(new Needle("Battle_Activated", "BattleActivated", new Coordinate(180, 503, 198, 520)))
needlesDict.Add(new Needle("Create_FullFreepackInMainCenter", "Main", new Coordinate(123, 314, 135, 323)))
needlesDict.Add(new Needle("Create_SignupNotification", "SignupNotification", new Coordinate(218, 117, 253, 153)))
needlesDict.Add(new Needle("Create_SignupsDataSharing", "SignupsDataSharing", new Coordinate(8, 488, 34, 512)))

;==============================================================================================================================

; GP Test
needlesDict.Add(new Needle("GPTest_FriendedInSearcResult", "Accepted", new Coordinate(170, 255, 183, 267)))
needlesDict.Add(new Needle("GPTest_NotFavouriteInDetails", "FavouriteN", new Coordinate(245, 68, 260, 84)))
needlesDict.Add(new Needle("GPTest_FavouritedInDetails", "FavouriteY", new Coordinate(244, 68, 262, 83)))
needlesDict.Add(new Needle("GPTest_AccountNotFound", "GPTest_NotFound", new Coordinate(211, 320, 245, 344)))
needlesDict.Add(new Needle("GPTest_ReqeustCancelButtonInSearchResult", "PendingFriendRequest", new Coordinate(189, 244, 217, 274)))
needlesDict.Add(new Needle("GPTest_FriendRequestButtonInUserDetails", "FavouriteFriend", new Coordinate(79, 418, 95, 433)))

; privacy popup
needlesDict.Add(new Needle("Privacy_Box", "Privacy1", new Coordinate(11, 140, 28, 167)))
needlesDict.Add(new Needle("Privacy_Box2", "Privacy2", new Coordinate(30, 355, 44, 376)))
needlesDict.Add(new Needle("Privacy_Cross", "Privacy", new Coordinate(130, 473, 145, 488)))
needlesDict.Add(new Needle("Privacy_Green", "Privacy3", new Coordinate(31, 353, 44, 377)))

; Shop
needlesDict.Add(new Needle("Shop_TicketIcon", "ShopTicketIcon", new Coordinate(150, 60, 180, 90)))
needlesDict.Add(new Needle("Shop_DailyGiftDot", "ShopDailyGiftDot", new Coordinate(250, 178, 274, 202)))
needlesDict.Add(new Needle("Shop_PurchaseOKButton", "ShopPurchaseOK", new Coordinate(83, 349, 193, 380)))
needlesDict.Add(new Needle("Shop_ExchangeDoneButton", "ShopExchangeDone", new Coordinate(83, 349, 193, 380)))
needlesDict.Add(new Needle("Shop_PackDialogOK", "ShopPackDialogOK", new Coordinate(150, 372, 250, 404)))
needlesDict.Add(new Needle("Shop_NoTickets", "ShopNoTickets", new Coordinate(182, 68, 206, 81)))
needlesDict.Add(new Needle("Shop_SpecialTicket", "SpecialTicket", new Coordinate(153, 68, 167, 81)))
needlesDict.Add(new Needle("Shop_ShopTicketLoaded", "ShopTicketLoaded", new Coordinate(72, 166, 86, 182)))
needlesDict.Add(new Needle("Shop_TileBadge", "ShopTileBadge", new Coordinate(60, 98, 96, 420)))


; Do not use
;needlesDict.Add(new Needle("CountrySelect", )
;needlesDict.Add(new Needle("CountrySelect2", )

; Unknown
;Proceed

GetSpeedModNeedle(speed) {
    global session

    if (speed = 1)
        base := "Common_SpeedMod1x"
    else if (speed = 2)
        base := "Common_SpeedMod2x"
    else
        base := "Common_SpeedMod3x"

    if (session.get("muMuAndroid15"))
        return base . "_15"
    return base
}

GetSpeedModClickX(speed) {
    global session

    if (session.get("muMuAndroid15")) {
        if (speed = 1)
            return 18
        if (speed = 2)
            return 101
        return 184
    }

    if (speed = 1)
        return 21
    if (speed = 2)
        return 106
    return 187
}

GetSpeedModClickY(speed) {
    global session
    return session.get("muMuAndroid15") ? 166 : 172
}

; Opens the SpeedMod menu and selects the given speed (1, 2 or 3).
SetGameSpeed(speed) {
    global session
    if(session.get("setSpeed") > 1) {
        if (!session.get("speedMenuUsed")) {
            SetGameSpeedByMenu(1)
            session.set("speedMenuUsed", 1)
            if (speed = 1)
                return
        }
        if (SetGameSpeedByShortcut(speed)) {
            session.set("currentGameSpeed", speed)
            return
        }
        SetGameSpeedByMenu(speed)
    }
}

; Ctrl+1/2/3 reaches the SpeedMod only through MuMu's Qt input window
; (Qt5156QWindowIcon1). Sending it to the top-level window or to the render
; control (nemuwin1) does nothing, and adb key events are ignored.
; Post WM_KEYDOWN/WM_KEYUP directly to the control HWND instead of ControlSend,
; because ControlSend's {Ctrl down}/{Ctrl up} mutates keyboard modifier state
; and interferes with other apps (e.g. fullscreen video players / games) and
; non-QWERTY layouts (AZERTY).
SetGameSpeedByShortcut(speed) {
    global session
    if (speed < 1 || speed > 3)
        return false

    win := session.get("winTitle") . " ahk_class Qt5156QWindowIcon"
    hwndMain := WinExist(win)
    if (!hwndMain)
        return false

    ControlGet, hwndCtrl, Hwnd,, Qt5156QWindowIcon1, ahk_id %hwndMain%
    if (!hwndCtrl) {
        LogWarn("SetGameSpeed: Qt5156QWindowIcon1 not found, using SpeedMod menu", "ADB.txt")
        return false
    }

    vk := 0x30 + speed
    sc := speed + 1
    lParamDown := (sc << 16) | 1
    lParamUp := 0xC0000001 | (sc << 16)

    ; Scan codes: Ctrl = 0x1D, '1'..'3' = 0x02..0x04
    PostMessage, 0x100, 0x11, 0x001D0001,, ahk_id %hwndCtrl% ; WM_KEYDOWN VK_CONTROL
    sent := !ErrorLevel
    Sleep, 25
    PostMessage, 0x100, %vk%, %lParamDown%,, ahk_id %hwndCtrl% ; WM_KEYDOWN '1'..'3'
    sent := sent && !ErrorLevel
    Sleep, 25
    PostMessage, 0x101, %vk%, %lParamUp%,, ahk_id %hwndCtrl% ; WM_KEYUP '1'..'3'
    sent := sent && !ErrorLevel
    Sleep, 25
    PostMessage, 0x101, 0x11, 0xC01D0001,, ahk_id %hwndCtrl% ; WM_KEYUP VK_CONTROL
    sent := sent && !ErrorLevel

    if (!sent)
        LogWarn("SetGameSpeed: shortcut Ctrl+" . speed . " could not be sent, using SpeedMod menu", "ADB.txt")
    return sent
}

; Opens the SpeedMod menu and selects the given speed (1, 2 or 3).
SetGameSpeedByMenu(speed) {
    global session
    if(session.get("setSpeed") > 1) {
        FindImageAndClick("Common_SpeedModMenuButton", 18, 109, , 2000)
        FindImageAndClick(GetSpeedModNeedle(speed), GetSpeedModClickX(speed), GetSpeedModClickY(speed))
        Delay(1)
        adbClick_wbb(51, 297)
        Delay(1)
        session.set("currentGameSpeed", speed)
    }
}

; Opens the SpeedMod menu and selects the configured speed (3x, otherwise 2x).
SetConfiguredGameSpeed() {
    global session
    target := session.get("setSpeed") = 3 ? 3 : 2
    if (session.get("currentGameSpeed") = target)
        return
    SetGameSpeed(target)
}

IsSpeedModImageName(imageName) {
    return (imageName = "speedmodMenu"
        || imageName = "One" || imageName = "Two" || imageName = "Three"
        || imageName = "One-15" || imageName = "Two-15" || imageName = "Three-15")
}
