local R = RaimkUIForever
local module, state = {}, R.NewState()
function module:Apply()
    if R.MutationsLocked() then R.Defer("minimap"); return end
    local db = R.GetDB().minimap
    state:Begin()
    -- Apply to the map widget itself; do not multiply opacity on its ancestors.
    -- Scale and dimensions are owned entirely by the native UI.
    if db.enabled and R.Safe(Minimap) then
        state:Set(Minimap, "alpha", db.alpha)
    end
    if db.hideZoneText and R.Safe(MinimapCluster) and R.Safe(MinimapCluster.ZoneTextButton) then
        state:Set(MinimapCluster.ZoneTextButton, "alpha", 0)
        state:Set(MinimapCluster.ZoneTextButton, "mouse", false)
    end
    state:Finish()
end
function module:OnLogin()
    if R.Safe(EditModeManagerFrame) and EditModeManagerFrame.HookScript then
        EditModeManagerFrame:HookScript("OnHide", R.QueueApply)
    end
end
R.RegisterModule("minimap", module)
