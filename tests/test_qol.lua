-- Usage: texlua test_qol.lua <addon dir>
-- Quality of Life: all off by default; sell junk and repair (guild first, never twice, never
-- in combat, cancelled if the vendor closes); quest accept / turn-in (never PvP, never gold,
-- never a reward choice, Shift skips); hiding red errors gives back only what it took.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")

local calls = {}
local function Count(name) return calls[name] or 0 end
local function Track(name, result) return function(...) calls[name] = Count(name) + 1; return result end end
local junk, cost, money, guildMoney, allowance, guildRepair = 3, 500, 10000, 100000, -1, true
_G.C_MerchantFrame = { GetNumJunkItems = function() return junk end, IsSellAllJunkEnabled = function() return true end,
    SellAllJunkItems = Track("sell") }
_G.CanMerchantRepair = function() return true end
_G.GetRepairAllCost = function() return cost, cost > 0 end
_G.CanGuildBankRepair = function() return guildRepair end
_G.GetGuildBankWithdrawMoney = function() return allowance end
_G.GetGuildBankMoney = function() return guildMoney end
_G.GetMoney = function() return money end
local repairs = {}
_G.RepairAllItems = function(guild) repairs[#repairs + 1] = guild and "guild" or "personal" end
local shift, pvpQuest, questGold, choices = false, false, 0, 1
_G.IsShiftKeyDown = function() return shift end
_G.QuestFlagsPVP = function() return pvpQuest end
_G.QuestGetAutoAccept = function() return false end
_G.AcceptQuest = Track("accept"); _G.AcknowledgeAutoAcceptQuest = Track("ack")
_G.IsQuestCompletable = function() return true end
_G.CompleteQuest = Track("complete")
_G.GetQuestMoneyToGet = function() return questGold end
_G.GetNumQuestChoices = function() return choices end
local rewards = {}
_G.GetQuestReward = function(index) rewards[#rewards + 1] = index end
_G.C_GossipInfo = { GetActiveQuests = function() return { { questID = 10, isComplete = true } } end,
    GetAvailableQuests = function() return { { questID = 11, isTrivial = false } } end,
    SelectActiveQuest = Track("gossipTurnIn"), SelectAvailableQuest = Track("gossipAccept") }
local errors = M.New("Frame", "UIErrorsFrame", nil); _G.UIErrorsFrame = errors
errors:RegisterEvent("UI_ERROR_MESSAGE")
function errors:IsEventRegistered(e) return M.events[e] ~= nil and M.events[e][self] == true end

M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
M.Fire("PLAYER_LOGIN"); M.Flush()
local db = R.GetDB().qualityOfLife
local all = true
for _, value in pairs(db) do if value ~= false then all = false end end
ok(all, "every Quality of Life option off by default")
M.Fire("MERCHANT_SHOW"); M.Flush()
ok(Count("sell") == 0 and #repairs == 0, "off: the vendor is left alone")

-- Sell junk + repair with guild funds first, a single repair attempt.
db.autoSellJunk, db.autoRepairGuild, db.autoRepairPersonal = true, true, true
R.ApplySection("qualityOfLife"); M.Flush()
M.Fire("MERCHANT_SHOW"); M.Flush()
ok(Count("sell") == 1, "junk sold once")
ok(#repairs == 1 and repairs[1] == "guild", "repaired with guild money, and only once")
M.Fire("MERCHANT_SHOW"); M.Flush()
ok(Count("sell") == 1, "a second MERCHANT_SHOW in the same visit does nothing")
M.Fire("MERCHANT_CLOSED")

-- Guild cannot pay: personal gold.
guildMoney = 100; repairs = {}
M.Fire("MERCHANT_SHOW"); M.Flush(); M.Fire("MERCHANT_CLOSED")
ok(#repairs == 1 and repairs[1] == "personal", "guild bank short: your own gold")
-- Not enough gold at all: nothing.
money, repairs = 100, {}
M.Fire("MERCHANT_SHOW"); M.Flush(); M.Fire("MERCHANT_CLOSED")
ok(#repairs == 0, "not enough gold: no repair attempt")
money = 10000

-- Closed before the deferred step: cancelled. Combat: skipped.
repairs = {}
M.Fire("MERCHANT_SHOW"); M.Fire("MERCHANT_CLOSED"); M.Flush()
ok(#repairs == 0, "vendor closed at once: nothing happens")
M.combat = true
M.Fire("MERCHANT_SHOW"); M.Flush(); M.Fire("MERCHANT_CLOSED")
M.combat = false
ok(#repairs == 0, "in combat: nothing happens")

-- Quests.
db.autoAcceptQuests, db.autoTurnInQuests = true, true
R.ApplySection("qualityOfLife"); M.Flush()
M.Fire("QUEST_DETAIL")
ok(Count("accept") == 1, "quest accepted")
pvpQuest = true; M.Fire("QUEST_DETAIL"); pvpQuest = false
ok(Count("accept") == 1, "a PvP quest is never auto-accepted")
shift = true; M.Fire("QUEST_DETAIL"); shift = false
ok(Count("accept") == 1, "holding Shift skips it")
M.Fire("QUEST_PROGRESS")
ok(Count("complete") == 1, "a completable quest is handed in")
questGold = 100; M.Fire("QUEST_PROGRESS"); questGold = 0
ok(Count("complete") == 1, "never a quest that takes gold")
M.Fire("QUEST_COMPLETE")
ok(#rewards == 1 and rewards[1] == 1, "single reward taken")
choices = 3; M.Fire("QUEST_COMPLETE"); choices = 1
ok(#rewards == 1, "never a reward choice")
M.Fire("GOSSIP_SHOW")
ok(Count("gossipTurnIn") == 1 and Count("gossipAccept") == 0, "gossip: hand in first, one action per window")

-- Red errors: hidden while on, given back when off.
db.hideErrors = true
R.ApplySection("qualityOfLife"); M.Flush()
ok(not errors:IsEventRegistered("UI_ERROR_MESSAGE"), "errors hidden")
db.hideErrors = false
R.ApplySection("qualityOfLife"); M.Flush()
ok(errors:IsEventRegistered("UI_ERROR_MESSAGE"), "errors back when the option is off")

-- Turning everything off stops listening.
for key in pairs(db) do db[key] = false end
R.ApplySection("qualityOfLife"); M.Flush()
local before = Count("accept")
M.Fire("QUEST_DETAIL")
ok(Count("accept") == before, "off again: quests left alone")

io.write(string.format("\n%d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
