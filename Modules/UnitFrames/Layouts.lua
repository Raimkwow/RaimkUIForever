-- Unit frames, part 2 of 7: measurements. Each plan below is a list of anchors and sizes
-- (data only); the engine writes and restores them. Every number is either Blizzard's own
-- (Blizzard_UnitFrame, client 1.60.1.70862: Mainline = the Retail layout, Camelot = Forever's)
-- or RaimkUIForever's fit of the player to the mirrored target art; the source is cited.
local R = RaimkUIForever
local UF = R.UF
local Path, Put, Point, Size = UF.Path, UF.Put, UF.Point, UF.Size
-- Native baselines (1.1.3 target art, 1.1.4 player bars). In dungeons the client keeps some
-- geometry of the unit frames secret even out of combat ("GetPoint restricted", "Cannot snapshot
-- width"), and the frame went back to native for good. Each piece now carries Blizzard's own
-- value (Layout.lua, item[4]): when it cannot be read, the addon's value is written anyway
-- (only out of combat; protected pieces are never written in combat) and turning the style off
-- writes Blizzard's value back. When it can be read, the live value is still what is saved and
-- restored. Source: Blizzard_UnitFrame, Forever 1.60.1.70938 (Gethe/wow-ui-source, branch forever).
local function Native(point, relative, relativePoint, x, y)
    if R.Safe(relative) then return {{point, relative, relativePoint, x, y, n = 5}} end
end
-- Size of an atlas drawn with its own size (useAtlasSize / UseAtlasSize), from the public
-- C_Texture.GetAtlasInfo; nil if unavailable or not a plain number (then no baseline).
local function AtlasSize(atlas)
    local get = C_Texture and C_Texture.GetAtlasInfo
    if type(get) ~= "function" then return end
    local ok, info = pcall(get, atlas)
    if not ok or R.Secret(info) or type(info) ~= "table" then return end
    local w, h = info.width, info.height
    if R.Secret(w) or R.Secret(h) or type(w) ~= "number" or type(h) ~= "number" then return end
    return w, h
end
-- Player name and level as in Retail. Mainline/PlayerFrame.xml:73-76 (PlayerName LEFT, 96 wide,
-- TOPLEFT 88,-27) and Mainline/PlayerFrameTemplates.xml:4-6 (PlayerLevelText: GameNormalNumberFont,
-- RIGHT, TOPRIGHT -24.5,-28). Camelot/PlayerFrame.lua centres the name and puts the level in a circle.
-- 1.2.0 native baselines: Camelot/PlayerFrame.lua (PlayerFrame_OnLoad: PlayerName CENTER, 116
-- wide; PlayerLevelText CENTER of LevelBackgroundCircle 0,-0.5; UpdatePlayerNameTextAnchor:
-- PlayerName CENTER of ContentMain TOPLEFT 149,-37) and Camelot/PlayerFrameTemplates.xml
-- (PlayerLevelTextTemplate: WhiteLargeNumberFont, RIGHT). Parents come from the known frame
-- paths, not GetParent (the Hierarchy aspect can be secret, and the line was then dropped).
local function PlayerText(r)
    local p = {}
    Put(p, r.name, "justify", {"LEFT"}, {"CENTER"}); Put(p, r.name, "width", 96, 116)
    Point(p, r.name, "TOPLEFT", r.main, "TOPLEFT", 88, -27, Native("CENTER", r.main, "TOPLEFT", 149, -37))
    if GameNormalNumberFont then
        Put(p, r.level, "font", {GameNormalNumberFont}, WhiteLargeNumberFont and {WhiteLargeNumberFont} or nil)
    end
    Put(p, r.level, "justify", {"RIGHT"}, {"RIGHT"})
    Point(p, r.level, "TOPRIGHT", r.main, "TOPRIGHT", -24.5, -28, Native("CENTER", r.circle, "CENTER", 0, -0.5))
    return p
end
local function PlayerBars(r)
    -- The player wears the target art mirrored (RaimkUIForever's design), so the
    -- bars take the target's sizes and masks from Mainline/TargetFrame.xml, mirrored left-right:
    -- health 126x20, mana 134x10, HealthBarMask TOPLEFT -1,6 -> TOPRIGHT 1,6, ManaBarMask
    -- TOPLEFT -61,3 -> TOPRIGHT 61,3, Portrait 58x58 TOPRIGHT -26,-19 -> TOPLEFT 26,-19. Rows
    -- -40 (health) and -61 (mana) are the player's own in Mainline/PlayerFrame.xml; columns 83
    -- and 75 are our fit to the mirrored outline. Masks are 2x files: 256x64 and 512x32 pixels.
    -- 1.5.0: both bars are half a unit wider (126.5, 134.5) so their fills reach the outline's
    -- last glass column instead of leaving a black line before the right border; the masks keep
    -- their place (TOPRIGHT 0.5 and 60.5 from the wider bars).
    -- Native baselines (1.1.4), last argument of each line:
    --   Camelot/PlayerFrame.lua PlayerFrame_UpdateHealthBarVisuals: container 124x15 TOPLEFT
    --     87,-46; HealthBar height 20, TOPLEFT 0,3 of the container; HealthBarMask height 32,
    --     TOPLEFT -2,6 of the HealthBar, width = atlas size (XML useAtlasSize).
    --   Camelot PlayerFrame_UpdateManaBarVisuals: ManaBar 124x10 TOPLEFT 87,-61; ManaBarMask
    --     atlas size (Unit_BarMask with an alternate power bar), XML anchor TOPLEFT -2,2.
    --   Mainline/PlayerFrame.xml: HealthBar width 124; PlayerPortrait 60x60 TOPLEFT 24,-19;
    --     PlayerPortraitMask TOPLEFT 24,-19 (its own 60x60 size).
    local p, hmask, mmask = {}, Path(r.health, "HealthBarMask"), Path(r.mana, "ManaBarMask")
    local main, area = r.main, Path(r.main, "ManaBarArea") -- known parents (not GetParent)
    Size(p, r.health, 126.5, 20, 124, 15)
    Point(p, r.health, "TOPLEFT", main, "TOPLEFT", 83, -40, Native("TOPLEFT", main, "TOPLEFT", 87, -46))
    -- The bar fills the whole slot (Mainline's own player bar is 124 wide).
    Size(p, r.bar, 126.5, 20, 124, 20)
    Point(p, r.bar, "TOPLEFT", r.health, "TOPLEFT", 0, 0, Native("TOPLEFT", r.health, "TOPLEFT", 0, 3))
    local hw = AtlasSize("UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health-Mask")
    Size(p, hmask, 128, 32, hw, hw and 32)
    Point(p, hmask, "TOPRIGHT", r.health, "TOPRIGHT", 0.5, 6, Native("TOPLEFT", r.bar, "TOPLEFT", -2, 6))
    Size(p, r.mana, 134.5, 10, 124, 10)
    Point(p, r.mana, "TOPLEFT", area, "TOPLEFT", 75, -61, Native("TOPLEFT", area, "TOPLEFT", 87, -61))
    local alternate = false
    if type(PlayerFrame_GetAlternatePowerBar) == "function" then
        local ok, bar = pcall(PlayerFrame_GetAlternatePowerBar)
        alternate = ok and not R.Secret(bar) and bar ~= nil
    end
    local mw, mh = AtlasSize(alternate and "Unit_BarMask" or "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Mask")
    Size(p, mmask, 256, 16, mw, mh)
    Point(p, mmask, "TOPRIGHT", r.mana, "TOPRIGHT", 60.5, 3, Native("TOPLEFT", r.mana, "TOPLEFT", -2, 2))
    Size(p, r.portrait, 58, 58, 60, 60)
    Point(p, r.portrait, "TOPLEFT", r.container, "TOPLEFT", 26, -19, Native("TOPLEFT", r.container, "TOPLEFT", 24, -19))
    Put(p, r.portraitMask, "points", {{"TOPLEFT", r.portrait, "TOPLEFT", 0, 0, n = 5},
        {"BOTTOMRIGHT", r.portrait, "BOTTOMRIGHT", 0, 0, n = 5}}, Native("TOPLEFT", r.container, "TOPLEFT", 24, -19))
    return p
end
-- Mainline/PetFrame.xml geometry: Camelot OnLoad moves these bars for its own art.
-- 1.2.0 native baselines: Camelot/PetFrame.lua OnLoad (health BOTTOMLEFT of PetPortrait RIGHT
-- 3,-5, height 11; its mask TOPLEFT -28,3; mana TOPLEFT of the health BOTTOMLEFT -3,-1, width 77)
-- and Mainline/PetFrame.xml (health width 70, mana height 7, mana mask TOPLEFT -27,4).
local function PetBars(r)
    local p = {}
    local portrait = r.portrait or PetPortrait
    Size(p, r.bar, 70, 10, 70, 11)
    Point(p, r.bar, "BOTTOMLEFT", r.portrait, "RIGHT", 2, -3.5, Native("BOTTOMLEFT", portrait, "RIGHT", 3, -5))
    Point(p, PetFrameHealthBarMask or Path(r.bar, "HealthBarMask"), "TOPLEFT", r.bar, "TOPLEFT", -29, 3,
        Native("TOPLEFT", r.bar, "TOPLEFT", -28, 3))
    Size(p, r.mana, 74, 7, 77, 7)
    Point(p, r.mana, "TOPLEFT", r.bar, "BOTTOMLEFT", -4, -1, Native("TOPLEFT", r.bar, "BOTTOMLEFT", -3, -1))
    Point(p, PetFrameManaBarMask or Path(r.mana, "ManaBarMask"), "TOPLEFT", r.mana, "TOPLEFT", -27, 4,
        Native("TOPLEFT", r.mana, "TOPLEFT", -27, 4))
    return p
end
-- 1.2.3: target of target and focus target. They wear the same small Retail-style outline as
-- the pet (small-no-shadow.tga) but kept Forever's own bars (Camelot/TargetFrame.lua
-- TargetOfTargetMixin:OnLoad: health BOTTOMRIGHT of the frame's RIGHT -5,-4, height 11, mask
-- TOPLEFT -28,3; mana 78x7 at the health BOTTOMLEFT -3,-1), taller and wider than the outline's
-- slots, so health and mana spilled out of the frame. Retail draws that same art with the
-- Mainline/TargetFrame.xml geometry (TargetofTargetFrameTemplate): health 70x10 at BOTTOMRIGHT
-- of RIGHT -6,-2.5, mask TOPLEFT -29,3; mana 74x7 at the health BOTTOMLEFT -4,-1, mask -27,4.
-- The pet already uses the matching Mainline/PetFrame.xml values. Camelot's are the baselines.
local function ToTBars(r)
    local p = {}
    Size(p, r.bar, 70, 10, 70, 11)
    Point(p, r.bar, "BOTTOMRIGHT", r.root, "RIGHT", -6, -2.5, Native("BOTTOMRIGHT", r.root, "RIGHT", -5, -4))
    Point(p, Path(r.bar, "HealthBarMask"), "TOPLEFT", r.bar, "TOPLEFT", -29, 3,
        Native("TOPLEFT", r.bar, "TOPLEFT", -28, 3))
    Size(p, r.mana, 74, 7, 78, 7)
    Point(p, r.mana, "TOPLEFT", r.bar, "BOTTOMLEFT", -4, -1, Native("TOPLEFT", r.bar, "BOTTOMLEFT", -3, -1))
    Point(p, Path(r.mana, "ManaBarMask"), "TOPLEFT", r.mana, "TOPLEFT", -27, 4,
        Native("TOPLEFT", r.mana, "TOPLEFT", -27, 4))
    return p
end
-- The bars stay where Forever puts them, so the Retail-style art
-- moves to them instead. Native health bar top-left (Camelot UpdateHealthBarVisuals:
-- container BOTTOMRIGHT at LEFT 147,-9, 126x15, bar 0,3 => 21,+9 from LEFT) is the
-- Retail-style slot (23,+10) moved by -2,-1. Every piece below is a texture or font string,
-- never protected, so it can be re-applied in combat.
local ART_DX, ART_DY = -2, -1
-- The native mana bar (TOPRIGHT 151,-10 from LEFT, 134x10) sits 4 left and
-- 2 up from the moved Retail-style mana slot (TOPRIGHT 155,-12): bar + (4,-2) = slot.
local MANA_DX, MANA_DY = 4, -2
local function TargetText(r)
    local p = {}
    -- The strip anchor lives in TargetArt; name, level and the
    -- high-level icon hang from the strip, so they follow it.
    -- Mainline/TargetFrame.xml (Name 90 wide, TOPLEFT of the strip's TOPRIGHT -106,-1;
    -- HighLevelTexture TOPLEFT 4,2 of the level) and Mainline/TargetFrameTemplates.xml:4-6
    -- (LevelText: GameNormalNumberFont, CENTER, TOPLEFT of the strip's TOPRIGHT -133,-2).
    -- 1.2.0 native baselines: Camelot/TargetFrame.lua OnLoad (Name CENTER, 117 wide, TOPLEFT of
    -- the strip's TOPRIGHT -126,-4; LevelText CENTER of LevelBackgroundCircle 0,-0.5;
    -- HighLevelTexture CENTER of the circle) and Camelot/TargetFrameTemplates.xml
    -- (LevelTextTemplate: WhiteLargeNumberFont, RIGHT).
    Put(p, r.name, "justify", {"LEFT"}, {"CENTER"}); Put(p, r.name, "width", 90, 117)
    Point(p, r.name, "TOPLEFT", r.strip, "TOPRIGHT", -106, -1, Native("TOPLEFT", r.strip, "TOPRIGHT", -126, -4))
    if GameNormalNumberFont then
        Put(p, r.level, "font", {GameNormalNumberFont}, WhiteLargeNumberFont and {WhiteLargeNumberFont} or nil)
    end
    Put(p, r.level, "justify", {"CENTER"}, {"RIGHT"})
    Point(p, r.level, "TOPLEFT", r.strip, "TOPRIGHT", -133, -2, Native("CENTER", r.circle, "CENTER", 0, -0.5))
    Point(p, Path(r.root, "TargetFrameContent", "TargetFrameContentContextual", "HighLevelTexture"),
        "TOPLEFT", r.level, "TOPLEFT", 4, 2, Native("CENTER", r.circle, "CENTER", 0, 0))
    return p
end
-- The target/focus mana bar keeps Forever's native
-- geometry (Camelot TargetFrameMixin:OnLoad 70862: width 134, TOPRIGHT on the
-- health container BOTTOMRIGHT 4,-1). It is protected in combat, so the addon no
-- longer sizes or anchors it; ApplyUnit only restores what older builds set.
local function TargetBars(r)
    local p = {}
    -- HealthBarsContainer and HealthBar keep Forever's
    -- native geometry (Camelot UpdateHealthBarVisuals 70862: bar TOPLEFT 0,3 of a
    -- 126x15 container at LEFT 147,-9; XML bar 126x20). Both are protected in combat
    -- and Blizzard resets them on every target change, so they are no longer moved.
    -- The mask is a texture (never protected). Its native anchor (TOPLEFT -1,9 of the
    -- container) is already -1,+6 from the bar's top-left, the same relation as the Retail style,
    -- so only the Retail-style 128x32 size is kept; the frame art is moved to the bars in step 2.
    -- 1.2.0 native baseline: the atlas size (Camelot UpdateHealthBarVisuals, UseAtlasSize).
    local w, h = AtlasSize("UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health-Mask")
    Size(p, Path(r.health, "HealthBarMask"), 128, 32, w, h)
    return p
end
-- Step 2: every anchor that depends on the outline shown, in one plan (all textures,
-- so it can also be switched in combat). shift = Retail-style outline; otherwise (native minus
-- art) the pieces sit at the unshifted values. Native anchors: Mainline/TargetFrame.xml
-- FrameTexture CENTER 0,0, Portrait TOPRIGHT -26,-19, ManaBarMask TOPLEFT -61,3.
-- Strip -75,-25 and Flash 0,2 are the Retail-style/XML values RaimkUI already used.
-- PortraitMask and the raid/boss/quest icons hang from the Portrait; the threat
-- split pieces from the Flash CENTER.
-- Target art baselines (1.1.3):
--   Mainline/TargetFrame.xml: FrameTexture CENTER 0,0 and Portrait TOPRIGHT -26,-19 of the
--     container; ManaBarMask TOPLEFT -61,3 of the mana bar.
--   Camelot/TargetFrame.lua (TargetFrameMixin:OnLoad, also run by the focus): ReputationColor
--     TOPRIGHT -82,-26 of ContentMain; Flash CENTER -1,1 of TargetFrame.TargetFrameContainer
--     (Blizzard anchors the focus glow there too); ManaBarText CENTER 0,0, LeftText LEFT 6,0,
--     RightText RIGHT -7,0 of the mana bar.
local function TargetArt(r, shift)
    local p = {}
    local dx, dy = shift and ART_DX or 0, shift and ART_DY or 0
    Point(p, Path(r.container, "FrameTexture"), "CENTER", r.container, "CENTER", dx, dy,
        Native("CENTER", r.container, "CENTER", 0, 0))
    Point(p, r.portrait, "TOPRIGHT", r.container, "TOPRIGHT", -26 + dx, -19 + dy,
        Native("TOPRIGHT", r.container, "TOPRIGHT", -26, -19))
    Point(p, r.strip, "TOPRIGHT", r.main, "TOPRIGHT", -75 + dx, -25 + dy,
        Native("TOPRIGHT", r.main, "TOPRIGHT", -82, -26))
    Point(p, Path(r.container, "Flash"), "CENTER", r.container, "CENTER", dx, 2 + dy,
        Native("CENTER", Path(TargetFrame, "TargetFrameContainer"), "CENTER", -1, 1))
    -- The mana mask moves onto the slot, so nothing of the bar shows outside the
    -- slot's shape (never over the health/mana line). The slot is filled by ManaFill.
    local mx, my = shift and MANA_DX or 0, shift and MANA_DY or 0
    Point(p, Path(r.mana, "ManaBarMask"), "TOPLEFT", r.mana, "TOPLEFT", -61 + mx, 3 + my,
        Native("TOPLEFT", r.mana, "TOPLEFT", -61, 3))
    -- The bar's numbers are centred on the slot too (moved values keep the XML offsets
    -- RaimkUI already used: ManaBarText CENTER 0,0; LeftText LEFT 2,0; RightText RIGHT -13,0).
    Point(p, Path(r.mana, "ManaBarText"), "CENTER", r.mana, "CENTER", mx, my,
        Native("CENTER", r.mana, "CENTER", 0, 0))
    Point(p, Path(r.mana, "LeftText"), "LEFT", r.mana, "LEFT", 2 + mx, my,
        Native("LEFT", r.mana, "LEFT", 6, 0))
    Point(p, Path(r.mana, "RightText"), "RIGHT", r.mana, "RIGHT", -13 + mx, my,
        Native("RIGHT", r.mana, "RIGHT", -7, 0))
    return p
end
UF.AtlasSize = AtlasSize
UF.PlayerText = PlayerText
UF.PlayerBars = PlayerBars
UF.PetBars = PetBars
UF.ToTBars = ToTBars
UF.TargetText = TargetText
UF.TargetBars = TargetBars
UF.TargetArt = TargetArt
UF.ART_DX, UF.ART_DY, UF.MANA_DX, UF.MANA_DY = ART_DX, ART_DY, MANA_DX, MANA_DY
