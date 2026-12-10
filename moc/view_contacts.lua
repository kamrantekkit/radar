-- moc/view_contacts.lua
-- Military C2 Contacts Roster + Persistent Stored Entry-Point Inspector.
-- Tapping any live contact or stored entry point immediately jumps the Radar screen to it.

local UI = require("moc.ui_util")
local P = UI.PALETTE

local M = {}

local function renderLiveSection(win, hitboxes, state, y1, y2, w, tsMs)
    UI.fillRect(win, 1, y1, w, y1, colors.gray, " ", P.accent)
    UI.writeAt(win, 2, y1, "LIVE CONTACTS (TAP TO JUMP)", P.accent, colors.gray)

    local y = y1 + 1
    if y > y2 then return end

    -- Column headers
    UI.writeAt(win, 2, y, UI.fit("CALLSIGN", 12) .. " " .. UI.fit("GRP", 8) .. " "
        .. UI.fit("DST", 4) .. " " .. UI.fit("HP", 5) .. " " .. UI.fit("ENTRY", 6) .. " IFF",
        P.muted, P.bg)
    y = y + 1

    local tracks = state:getFusedTracks("ALL", nil, tsMs)
    if #tracks == 0 then
        if y <= y2 then
            UI.writeAt(win, 2, y, "(no active contacts)", P.muted, P.bg)
        end
        return
    end

    for _, tr in ipairs(tracks) do
        if y > y2 then break end
        local isSel = (state.selectedTrackId == tr.id)
        local bg = isSel and colors.gray or P.bg
        local fg = P.mob
        local iff = tr.category:sub(1, 4)
        if tr.category == "PLAYER" then
            fg = tr.trusted and P.trusted or P.hostile
            iff = tr.trusted and "FRND" or "HOST"
        end

        local hpStr = tr.health and string.format("%2.0f/%2.0f", tr.health, tr.maxHealth or 20) or "  -  "
        local entStr = (tr.entryClass or "?"):sub(1, 6)
        local line = string.format("%s %s %4.0f %s %s %s",
            UI.fit(tr.name or "?", 12),
            UI.fit(tr.groupId or "?", 8),
            tr.dist or 0,
            hpStr,
            UI.fit(entStr, 6),
            iff)

        UI.fillRect(win, 1, y, w, y, bg)
        UI.writeAt(win, 2, y, UI.fit(line, w - 2), fg, bg)
        hitboxes:add(1, y, w, y, "CONTACT_JUMP", { trackId = tr.id })
        y = y + 1
    end
end

local function renderEntriesSection(win, hitboxes, state, y1, y2, w, tsMs)
    UI.fillRect(win, 1, y1, w, y1, colors.gray, " ", P.teleport)
    UI.writeAt(win, 2, y1, string.format("STORED ENTRY POINTS (%d)", #state.entries), P.teleport, colors.gray)
    if w >= 36 then
        UI.drawButton(win, hitboxes, w - 7, y1, "[CLEAR]", "CLEAR_ENTRIES", {}, P.btnDangerFg, P.btnDangerBg)
    end

    local y = y1 + 1
    if y > y2 then return end

    if #state.entries == 0 then
        UI.writeAt(win, 2, y, "(no stored entry points)", P.muted, P.bg)
        return
    end

    for _, e in ipairs(state.entries) do
        if y > y2 then break end
        local isSel = (state.selectedEntryId == e.entryId)
        local bg = isSel and colors.gray or P.bg
        local badgeCol = P.muted
        local badge = "[EDGE]"
        if e.entryClass == "TELEPORT" then
            badge = "[TP!!]"
            badgeCol = P.teleport
        elseif e.entryClass == "PORTAL" then
            badge = "[PRTL]"
            badgeCol = P.portal
        elseif e.entryClass == "HANDOFF" then
            badge = "[HNDF]"
            badgeCol = P.muted
        end

        local active = state:findTrackById(e.trackId, tsMs) ~= nil
        local coords = string.format("%.0f,%.0f,%.0f", e.pos.x, e.pos.y, e.pos.z)
        local line = string.format("%s %s %s (%s)%s",
            badge,
            UI.fit(e.name or "?", 10),
            UI.fit(e.groupId or "?", 7),
            coords,
            active and " *" or "")

        UI.fillRect(win, 1, y, w, y, bg)
        UI.writeAt(win, 2, y, UI.fit(line, w - 2), badgeCol, bg)
        hitboxes:add(1, y, w, y, "SELECT_ENTRY", { entryId = e.entryId })
        y = y + 1
    end
end

function M.render(win, hitboxes, state, tsMs)
    hitboxes:clear()
    local w, h = win.getSize()
    UI.fillRect(win, 1, 1, w, h, P.bg)

    UI.drawHeader(win, "MOC // CONTACTS & ENTRIES", state:getThreatLevel(tsMs), nil)

    -- Row 2: Layout mode selector
    local x = 2
    for _, mode in ipairs({ "BOTH", "LIVE", "ENTRIES" }) do
        local active = (state.contactsMode == mode)
        x = UI.drawButton(win, hitboxes, x, 2, "[" .. mode .. "]", "SET_CONTACTS_MODE", { mode = mode },
            active and P.btnActiveFg or P.btnFg, active and P.btnActiveBg or P.btnBg) + 1
    end

    local topY = 3
    local botY = h - 1

    if state.contactsMode == "LIVE" then
        renderLiveSection(win, hitboxes, state, topY, botY, w, tsMs)
    elseif state.contactsMode == "ENTRIES" then
        renderEntriesSection(win, hitboxes, state, topY, botY, w, tsMs)
    else
        local splitY = math.floor((topY + botY) / 2)
        renderLiveSection(win, hitboxes, state, topY, splitY - 1, w, tsMs)
        renderEntriesSection(win, hitboxes, state, splitY, botY, w, tsMs)
    end

    -- Bottom action bar for selected track or entry
    UI.fillRect(win, 1, h, w, h, P.headerBg, " ", P.text)
    local bx = 2
    if state.selectedTrackId then
        local tr = state:findTrackById(state.selectedTrackId, tsMs)
        if tr then
            bx = UI.drawButton(win, hitboxes, bx, h, "[FOLLOW]", "TOGGLE_FOLLOW",
                { trackId = tr.id }, P.btnActiveFg, state.followTrackId == tr.id and P.btnActiveBg or colors.black) + 1
            bx = UI.drawButton(win, hitboxes, bx, h, "[LOCK]", "TOGGLE_LOCK",
                { trackId = tr.id, groupId = tr.groupId }, P.btnDangerFg, P.btnDangerBg) + 1
            if tr.category == "PLAYER" and tr.name then
                UI.drawButton(win, hitboxes, bx, h, tr.trusted and "[UNTRUST]" or "[TRUST]",
                    tr.trusted and "TRUST_REMOVE" or "TRUST_ADD", { name = tr.name },
                    colors.black, tr.trusted and colors.orange or P.trusted)
            end
        end
    elseif state.selectedEntryId then
        UI.drawButton(win, hitboxes, bx, h, "[DISMISS SELECTED]", "DISMISS_ENTRY",
            { entryId = state.selectedEntryId }, P.btnDangerFg, P.btnDangerBg)
    else
        UI.writeAt(win, 2, h, "Tap a contact or entry to jump Radar", P.muted, P.headerBg)
    end
end

return M
