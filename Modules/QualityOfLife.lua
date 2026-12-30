local R = RaimkUIForever
local module = {}
local events = CreateFrame("Frame")
local visit, merchantOpen = 0, false
local errorFrame, errorRegistered
local function DB() return R.GetDB().qualityOfLife end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value, extra = pcall(fn, ...)
    if not ok or R.Secret(value) or R.Secret(extra) then return nil end
    return value, extra
end
local function Number(value) return not R.Secret(value) and type(value) == "number" and value == value end
local function Invoke(fn, ...)
    if type(fn) ~= "function" or R.MutationsLocked() then return false end
    return pcall(fn, ...)
end
local function Merchant()
    if not R.ready or not R.compatible or R.MutationsLocked() then return end
    local db = DB()
    if db.autoSellJunk and C_MerchantFrame then
        local count = Call(C_MerchantFrame.GetNumJunkItems)
        if Call(C_MerchantFrame.IsSellAllJunkEnabled) == true and Number(count) and count > 0 then
            Invoke(C_MerchantFrame.SellAllJunkItems)
        end
    end
    if not (db.autoRepairPersonal or db.autoRepairGuild) or Call(CanMerchantRepair) ~= true then return end
    local cost, canRepair = Call(GetRepairAllCost)
    if canRepair ~= true or not Number(cost) or cost <= 0 then return end
    if db.autoRepairGuild and Call(CanGuildBankRepair) == true then
        local allowance, balance = Call(GetGuildBankWithdrawMoney), Call(GetGuildBankMoney)
        if Number(allowance) and Number(balance) and balance >= cost and (allowance == -1 or allowance >= cost) then
            -- A successful API invocation is one attempt, not proof of a completed purchase.
            -- Do not issue a second repair against personal funds after this attempt.
            if Invoke(RepairAllItems, true) then return end
        end
    end
    if db.autoRepairPersonal then
        local money = Call(GetMoney)
        if Number(money) and money >= cost then Invoke(RepairAllItems, false) end
    end
end
-- Quest automation mirrors the native QuestFrame buttons (Mainline QuestFrame.lua 70862):
-- never a PvP-flagged accept (needs a confirm), never a quest that takes gold, never
-- a reward choice. Holding Shift when the window opens skips automation for it.
local questEvents = CreateFrame("Frame")
local function QuestPaused() return R.MutationsLocked() or Call(IsShiftKeyDown) == true end
local function TakesGold() local money = Call(GetQuestMoneyToGet); return Number(money) and money > 0 end
local function GossipQuests(db)
    if db.autoTurnInQuests and C_GossipInfo then
        for _, quest in ipairs(Call(C_GossipInfo.GetActiveQuests) or {}) do
            if type(quest) == "table" and quest.isComplete == true and Number(quest.questID) then
                Invoke(C_GossipInfo.SelectActiveQuest, quest.questID); return
            end
        end
    end
    if db.autoAcceptQuests and C_GossipInfo then
        for _, quest in ipairs(Call(C_GossipInfo.GetAvailableQuests) or {}) do
            if type(quest) == "table" and quest.isTrivial ~= true and quest.isIgnored ~= true and Number(quest.questID) then
                Invoke(C_GossipInfo.SelectAvailableQuest, quest.questID); return
            end
        end
    end
end
local function GreetingQuests(db)
    if db.autoTurnInQuests then
        local active = Call(GetNumActiveQuests)
        for i = 1, Number(active) and active or 0 do
            local _, isComplete = Call(GetActiveTitle, i)
            if isComplete == true then Invoke(SelectActiveQuest, i); return end
        end
    end
    if db.autoAcceptQuests then
        local available = Call(GetNumAvailableQuests)
        for i = 1, Number(available) and available or 0 do
            local isTrivial = Call(GetAvailableQuestInfo, i)
            if isTrivial ~= true then Invoke(SelectAvailableQuest, i); return end
        end
    end
end
questEvents:SetScript("OnEvent", function(_, event)
    if not R.ready or not R.compatible or QuestPaused() then return end
    local db = DB()
    if event == "QUEST_DETAIL" then
        if not db.autoAcceptQuests or Call(QuestFlagsPVP) == true then return end
        if Call(QuestGetAutoAccept) == true then Invoke(AcknowledgeAutoAcceptQuest) else Invoke(AcceptQuest) end
    elseif event == "QUEST_PROGRESS" then
        if db.autoTurnInQuests and Call(IsQuestCompletable) == true and not TakesGold() then Invoke(CompleteQuest) end
    elseif event == "QUEST_COMPLETE" then
        if not db.autoTurnInQuests or TakesGold() then return end
        local choices = Call(GetNumQuestChoices)
        if not Number(choices) or choices > 1 then return end
        Invoke(GetQuestReward, choices == 1 and 1 or 0)
    elseif event == "GOSSIP_SHOW" then GossipQuests(db)
    elseif event == "QUEST_GREETING" then GreetingQuests(db) end
end)
local QUEST_EVENTS = { "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "GOSSIP_SHOW", "QUEST_GREETING" }
local function Errors(enabled)
    local frame = UIErrorsFrame
    if not R.Safe(frame) then return end
    if errorFrame ~= frame then errorFrame, errorRegistered = frame, nil end
    local registered = Call(frame.IsEventRegistered, frame, "UI_ERROR_MESSAGE")
    if R.Secret(registered) or type(registered) ~= "boolean" then return end
    if enabled then
        if errorRegistered == nil then errorRegistered = registered end
        if registered then R.Write(frame, "UnregisterEvent", "UI_ERROR_MESSAGE") end
    elseif errorRegistered ~= nil then
        -- Restore only a registration we removed. Other message events are untouched.
        if not errorRegistered or registered or R.Write(frame, "RegisterEvent", "UI_ERROR_MESSAGE") then
            errorRegistered = nil
        end
    end
end
function module:Apply()
    if not R.ready or not R.compatible then return end
    if R.MutationsLocked() then R.Defer("qualityOfLife"); return end
    local db = DB()
    local enabled = db.autoSellJunk or db.autoRepairPersonal or db.autoRepairGuild
    if enabled ~= self.listening then
        self.listening = enabled
        if enabled then
            events:RegisterEvent("MERCHANT_SHOW"); events:RegisterEvent("MERCHANT_CLOSED")
        else
            events:UnregisterEvent("MERCHANT_SHOW"); events:UnregisterEvent("MERCHANT_CLOSED")
            visit, merchantOpen = visit + 1, false
        end
    end
    Errors(db.hideErrors)
    local quests = db.autoAcceptQuests or db.autoTurnInQuests
    if quests ~= self.questing then
        self.questing = quests
        for _, event in ipairs(QUEST_EVENTS) do
            if quests then questEvents:RegisterEvent(event) else questEvents:UnregisterEvent(event) end
        end
    end
end
function module:OnLogin()
    for key in pairs(R.defaults.qualityOfLife) do DB()[key] = DB()[key] == true end
end
events:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_CLOSED" then visit, merchantOpen = visit + 1, false; return end
    if merchantOpen then return end
    visit, merchantOpen = visit + 1, true
    local current = visit
    -- One deferred callback lets the native merchant update first. Closing the
    -- merchant cancels it; combat skips this visit instead of queuing a sale.
    C_Timer.After(0, function()
        if merchantOpen and current == visit then Merchant() end
    end)
end)
R.RegisterModule("qualityOfLife", module)
