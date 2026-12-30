-- Unit frames, part 7 of 7: status and diagnostics (/ruif status), then registration.
local R = RaimkUIForever
local UF = R.UF
local module = UF.module

-- The one-line status of a frame after an apply pass.
function UF.SetStatus(record, deferred, nativeBars, notes)
    local key = record.key
    if #deferred > 0 then
        R.Defer("frames")
        module.pendingUnits[key] = "Retail active; deferred " .. table.concat(deferred, "; ")
        module.status[key] = module.pendingUnits[key]
    else
        module.pendingUnits[key] = nil
        local unverified = (record.bars.unverified or 0) + (record.power.unverified or 0) + (record.direction.unverified or 0)
            + (record.art.unverified or 0)
        module.status[key] = nativeBars and "Retail artwork; native minus bars" or
            (unverified > 0 and ("Frame Retail Style applied (" .. unverified .. " values hidden by the game; Blizzard's known values used)")
                or "Frame Retail Style applied")
        if record.tintNote then module.status[key] = module.status[key] .. "; Dark Mode shade waiting: " .. record.tintNote end
    end
    -- Permanent facts (no API for it on this client): shown, never retried.
    if notes and #notes > 0 then module.status[key] = module.status[key] .. "; note: " .. table.concat(notes, "; ") end
end

local function Show(ok, v) return (ok and not R.Secret(v)) and tostring(v) or "restricted" end

-- Unit frame lines of /ruif status; report holds the per-unit status Core collected.
function module:PrintStatus(report)
    if report.unitFrameBlocked then R.Print(report.unitFrameBlocked) end
    for _, unit in ipairs({"player", "target", "targettarget", "focus", "focustarget", "pet"}) do
        if report.unitFrameStatus[unit] then R.Print(unit .. ": " .. report.unitFrameStatus[unit])
        elseif report.unitArtwork[unit] then R.Print(unit .. " artwork: " .. report.unitArtwork[unit]) end
    end
    for _, unit in ipairs({"player", "target", "focus", "targettarget", "focustarget", "pet"}) do
        local record = self.units[unit]
        if record and record.classColor then R.Print(unit .. " Health color: " .. record.classColor.status) end
    end
    -- Threat glow: whether the native Flash is ours to hide, and what it really shows now.
    local target = self.units.target
    local flash = target and target.maskedFlash
    if flash then
        local okA, alpha = pcall(flash.GetAlpha, flash)
        local okS, shown = pcall(flash.IsShown, flash)
        R.Print("target glow: native " .. (target.suppressFlash and "suppressed" or "native")
            .. ", alpha " .. Show(okA, alpha) .. ", shown " .. Show(okS, shown)
            .. ", split " .. (target.glowSplit and "on" or "off"))
    end
    if target and target.combatReassert then R.Print("target combat layout: " .. target.combatReassert) end
    local strip = target and target.stripRegion
    if strip then
        local okA, alpha = pcall(strip.GetAlpha, strip)
        local okS, shown = pcall(strip.IsShown, strip)
        R.Print("target name strip: " .. (target.suppressStrip and "suppressed" or "native")
            .. ", alpha " .. Show(okA, alpha) .. ", shown " .. Show(okS, shown))
    end
end

R.RegisterModule("frames", module)
