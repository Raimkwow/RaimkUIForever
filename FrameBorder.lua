-- Unit frame artwork tables. Third-party notice: licenses/THIRD-PARTY-NOTICES.txt.
-- Original atlas rectangles and media preserved. No Forever atlas substitution.
local R = RaimkUIForever
local SHEET, SW, SH = 4642466, 2048, 1024   -- interface/hud/uiunitframe2x.blp
local ART = {
	-- The player frame wears the target frame's art mirrored: a round portrait ring like the target's
	-- instead of the teardrop with its square corner.
	["ui-hud-unitframe-player-portraiton"] = { 1, 385, 451, 585, mirror = true, w = 192, h = 67 },
	["ui-hud-unitframe-player-portraiton-incombat"] = { 1, 377, 859, 993, mirror = true, w = 188, h = 67 },
	["ui-hud-unitframe-player-portraiton-status"] = { 1, 377, 859, 993, mirror = true, w = 188, h = 67 },
	["ui-hud-unitframe-player-portraiton-cornerembellishment"] = { hide = true },
	["ui-hud-unitframe-player-portraiton-classresource"] = { 1607, 2003, 1, 149 },
	["ui-hud-unitframe-player-portraiton-classresource-incombat"] = { 793, 1177, 171, 313 },
	-- Same explicit Retail size as the mirrored player art. Both FrameTextures are
	-- CENTER-anchored with useAtlasSize in Blizzard_UnitFrame/Mainline (70862), so
	-- without a size the target keeps Forever's slightly larger atlas size and its
	-- outline ends up about one unit outside the bars on the free (left) side.
	["ui-hud-unitframe-target-portraiton"] = { 1, 385, 451, 585, w = 192, h = 67 },
	["ui-hud-unitframe-target-portraiton-incombat"] = { 1, 377, 859, 993, w = 188, h = 67 },
	["ui-hud-unitframe-target-portraiton-type"] = { 887, 1157, 461, 497 },
	["ui-hud-unitframe-targetoftarget-portraiton"] = { 1113, 1353, 315, 413 },
	["ui-hud-unitframe-targetoftarget-portraiton-incombat"] = { 1597, 1825, 315, 409 },
	["ui-hud-unitframe-targetoftarget-portraiton-status"] = { 1355, 1595, 315, 413 },
}
-- the masks that cut the bars and the portrait to shape are whole files of their own (2x)
local MASKS = {
	["ui-hud-unitframe-player-portrait-mask"] = "circle",
	["ui-hud-unitframe-target-portraiton-bar-mana-mask"] = 5321221,
}

-- Bar fills: Forever's fill art has an empty margin round the green, which leaves gaps in the
-- Retail-style slots. A status bar cannot take part of a sheet, so every bar has one whole file
-- of its own in media/unitframes (drawn by RaimkUIForever).
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\unitframes\\"
local FILLS = {}
for unit, prefix in pairs({ player = "ui-hud-unitframe-player-portraiton-bar-",
		target = "ui-hud-unitframe-target-portraiton-bar-", tot = "ui-hud-unitframe-targetoftarget-portraiton-bar-" }) do
	for _, kind in ipairs({ "health", "mana", "rage", "energy", "focus", "runicpower" }) do
		FILLS[prefix .. kind] = MEDIA .. unit .. "-" .. kind .. ".tga"
	end
end

-- The player bars sit in the target's mirrored slots, so they take masks shaped like the
-- target's (files 5321212 and 5321221) mirrored: media/unitframes/player-*-mask.tga, drawn by
-- dev-docs tools/make_unitframe_textures.py. The bar ends then meet the ring.
MASKS["ui-hud-unitframe-player-portraiton-bar-health-mask"] = MEDIA .. "player-health-mask.tga"
-- Both health masks follow the portrait ring measured in game; since 0.11.2 they stop
-- at its outer edge (the fill draws above the ring), with no dark crescent.
-- The target's (and focus's) is the player's mirrored, in place of file 5321212.
MASKS["ui-hud-unitframe-target-portraiton-bar-health-mask"] = MEDIA .. "target-health-mask.tga"
MASKS["ui-hud-unitframe-player-portraiton-bar-mana-mask"] = MEDIA .. "player-mana-mask.tga"

-- Target/focus mana uses the player's mana fill, mirrored (media/unitframes/target-mana-mirror.tga),
-- so its free end has the same bright fill and soft edge as the player's.
FILLS["ui-hud-unitframe-target-portraiton-bar-mana"] = MEDIA .. "target-mana-mirror.tga"

-- Neutral (light grey) health fills, used while Class color or the NPC reaction
-- colour tints the bar. Tinting the green fill would make every colour dull.
local NEUTRAL = {}
for unit, prefix in pairs({ player = "ui-hud-unitframe-player-portraiton-bar-",
		target = "ui-hud-unitframe-target-portraiton-bar-", tot = "ui-hud-unitframe-targetoftarget-portraiton-bar-" }) do
	NEUTRAL[prefix .. "health"] = MEDIA .. unit .. "-health-neutral.tga"
end

-- Heal prediction (MyHealPredictionBar / OtherHealPredictionBar, StatusBarOverlaySegmentTemplate):
-- its Fill spans the whole health bar with the "-health-status" atlas, cut by the same health
-- mask, and Blizzard tints it (HEALTHBAR_*_HEAL_PREDICTION_COLOR). Forever's art has an empty
-- margin, so the incoming heal looked thinner than the health. It takes our neutral (grey)
-- health fill, which keeps Blizzard's tint and fills the slot like the health does.
for unit, prefix in pairs({ player = "ui-hud-unitframe-player-portraiton-bar-",
		target = "ui-hud-unitframe-target-portraiton-bar-", tot = "ui-hud-unitframe-targetoftarget-portraiton-bar-" }) do
	FILLS[prefix .. "health-status"] = MEDIA .. unit .. "-health-neutral.tga"
end

-- Temporary mask swaps by atlas, set by other modules (Modules/DruidMana.lua) and read before MASKS.
local OVERRIDE = {}

R.UnitFrameArt = { sheet = SHEET, width = SW, height = SH, art = ART, masks = MASKS, fills = FILLS, neutral = NEUTRAL,
	override = OVERRIDE }
