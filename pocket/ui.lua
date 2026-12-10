-- pocket/ui.lua
-- Compact 26x20 Military C2 Handheld UI for CC: Tweaked Pocket Computer + Ender Modem.

local Protocol = require("common.protocol")
local UI = require("moc.ui_util")
local P = UI.PALETTE

local M = {}

function M.render(win, hitboxes, state, tsMs)
    hitboxes:clear()
    local w, h = win.getSize()
    UI.fillRect(win, 1, 1, w, h, P.bg)

    UI.drawHeader(win, "POCKET C2", state:getThreatLevel(tsMs), nil)

    local y = 2
    -- Alert Banner if active
    if state.activeAlert then
        local a = state.activeAlert
        UI.fillRect(win, 1, y, w, y, colors.red)
        local msg = string.format("!%s %s@%s",
            tostring(a.entryClass):sub(1, 2),
            tostring(a.name):sub(1, 8),
            tostring(a.groupId):sub(1, 6))
        UI.writeAt(win, 1, y, UI.fit(msg, w - 3), colors.white, colors.red)
        UI.drawButton(win, hitboxes, w - 2, y, "[X]", "CLEAR_ALERT", {}, colors.white, colors.gray)
        y = y + 1
        UI.writeAt(win, 1, y, UI.fit(string.format("  (%.0f, %.0f, %.0f)", a.pos.x, a.pos.y, a.pos.z), w),
            P.teleport, P.bg)
        y = y + 1
    end

    -- Fleet Summary
    local radars = state:getRadars(nil, tsMs)
    local turrets = state:getTurrets(nil, tsMs)
    local onlineR, onlineT, totalAmmo = 0, 0, 0
    for _, r in ipairs(radars) do if r.online then onlineR = onlineR + 1 end end
    for _, t in ipairs(turrets) do
        if t.online then onlineT = onlineT + 1 end
        totalAmmo = totalAmmo + (t.ammoCount or 0)
    end

    UI.writeAt(win, 1, y, UI.fit(string.format("RDR:%d/%d GUN:%d/%d AM:%d",
        onlineR, #radars, onlineT, #turrets, totalAmmo), w), P.accent, P.bg)
    y = y + 1
    UI.drawHLine(win, 1, w, y, "-", P.border, P.bg)
    y = y + 1

    -- Compact Hostile / Active Contacts List
    local listEnd = h - 6
    local tracks = state:getFusedTracks("ALL", nil, tsMs)
    if #tracks == 0 then
        if y <= listEnd then
            UI.writeAt(win, 1, y, "Area clear.", P.muted, P.bg)
        end
    else
        for _, tr in ipairs(tracks) do
            if y > listEnd then break end
            local fg = P.mob
            if tr.category == "PLAYER" then
                fg = tr.trusted and P.trusted or P.hostile
            end
            local line = string.format("%s %.0fm %s",
                UI.fit(tr.name or "?", 11),
                tr.dist or 0,
                tostring(tr.entryClass or "?"):sub(1, 4))
            UI.writeAt(win, 1, y, UI.fit(line, w), fg, P.bg)
            y = y + 1
        end
    end

    -- Handheld Command Controls
    local cy = math.max(y + 1, h - 5)
    UI.drawHLine(win, 1, w, cy, "-", P.border, P.bg)
    cy = cy + 1

    local bx = 1
    bx = UI.drawButton(win, hitboxes, bx, cy, "[ARM ALL]", "CMD_ARM", { armed = true }, P.btnDangerFg, P.btnDangerBg) + 1
    UI.drawButton(win, hitboxes, bx, cy, "[SAFE ALL]", "CMD_ARM", { armed = false }, P.btnSafeFg, P.btnSafeBg)
    cy = cy + 1

    bx = 1
    bx = UI.drawButton(win, hitboxes, bx, cy, "[PLY]", "CMD_ROE", { roe = Protocol.ROE_MODE.AUTO_PLAYERS }, colors.black, colors.yellow) + 1
    bx = UI.drawButton(win, hitboxes, bx, cy, "[ALL]", "CMD_ROE", { roe = Protocol.ROE_MODE.AUTO_ALL }, P.btnDangerFg, colors.orange) + 1
    local lOn = state.lockdownActive == true
    UI.drawButton(win, hitboxes, bx, cy, lOn and "[LCK:ON]" or "[LCK:OF]", "TOGGLE_LOCKDOWN", {},
        lOn and colors.white or colors.black, lOn and colors.magenta or colors.yellow)
    cy = cy + 1

    UI.drawButton(win, hitboxes, 1, cy, "[+ TRUST PLAYER]", "PROMPT_TRUST", {}, colors.black, P.trusted)
    cy = cy + 1

    if cy <= h then
        UI.fillRect(win, 1, h, w, h, P.btnDangerBg)
        UI.writeAt(win, 1, h, UI.fit("   !! E-STOP ALL !!   ", w), P.btnDangerFg, P.btnDangerBg)
        hitboxes:add(1, h, w, h, "CMD_ESTOP", {})
    end
end

return M
