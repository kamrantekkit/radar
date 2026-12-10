-- moc/view_radar.lua
-- Ultra-wide 2D Top-Down Military Tactical Radar Renderer.
-- Supports:
--   - True-circle aspect ratio correction (ASPECT_X = 1.6 for CC monitor cells)
--   - Single full-screen view OR Split-Pane multi-radar view (2-pane / 2x2 quad) with one-tap [EXP]
--   - Tap any entity blip or stored entry 'X' marker directly on the map
--   - Collapsible right-hand Tactical Inspector strip on wide monitors (>= 76 chars)
--   - Flashing outpost/teleport Alert Banner with [JUMP] + toggleable [AUTO-JMP]

local UI = require("moc.ui_util")
local P = UI.PALETTE

local M = {}

local ASPECT_X = 1.6 -- CC chars are ~1.6x taller than wide; keeps range rings circular

--- Project world (wx, wz) to screen (sx, sy) inside rect [rx1..rx2, ry1..ry2].
function M.worldToScreen(wx, wz, pane, rx1, ry1, rx2, ry2)
    local cx = (rx1 + rx2) / 2
    local cy = (ry1 + ry2) / 2
    local bpc = pane.blocksPerCell or 4.0
    local dx = (wx - pane.centerX) / bpc * ASPECT_X
    local dz = (wz - pane.centerZ) / bpc
    local sx = math.floor(cx + dx + 0.5)
    local sy = math.floor(cy + dz + 0.5)
    return sx, sy
end

local function inRect(x, y, x1, y1, x2, y2)
    return x >= x1 and x <= x2 and y >= y1 and y <= y2
end

local function drawCircle(win, pane, wx, wz, radius, rx1, ry1, rx2, ry2, fg, ch)
    local steps = math.max(24, math.min(96, math.floor(radius / 2)))
    for i = 0, steps - 1 do
        local a = (i / steps) * math.pi * 2
        local px = wx + math.cos(a) * radius
        local pz = wz + math.sin(a) * radius
        local sx, sy = M.worldToScreen(px, pz, pane, rx1, ry1, rx2, ry2)
        if inRect(sx, sy, rx1, ry1, rx2, ry2) then
            UI.writeAt(win, sx, sy, ch or ".", fg, P.bg)
        end
    end
end

local function drawDottedLine(win, x1, y1, x2, y2, rx1, ry1, rx2, ry2, fg)
    local dx = x2 - x1
    local dy = y2 - y1
    local steps = math.max(math.abs(dx), math.abs(dy))
    if steps < 2 then return end
    for i = 1, steps - 1 do
        if i % 2 == 0 then
            local sx = math.floor(x1 + (dx * i) / steps + 0.5)
            local sy = math.floor(y1 + (dy * i) / steps + 0.5)
            if inRect(sx, sy, rx1, ry1, rx2, ry2) then
                UI.writeAt(win, sx, sy, ".", fg, P.bg)
            end
        end
    end
end

local function drawCrosshair(win, sx, sy, rx1, ry1, rx2, ry2, fg)
    local pts = {
        { sx - 2, sy, "-" }, { sx - 1, sy, "-" }, { sx + 1, sy, "-" }, { sx + 2, sy, "-" },
        { sx, sy - 1, "|" }, { sx, sy + 1, "|" },
    }
    for _, pt in ipairs(pts) do
        if inRect(pt[1], pt[2], rx1, ry1, rx2, ry2) then
            UI.writeAt(win, pt[1], pt[2], pt[3], fg, P.bg)
        end
    end
end

local function renderPane(win, hitboxes, state, paneIdx, rx1, ry1, rx2, ry2, isSplit, tsMs)
    local pane = state.panes[paneIdx]
    if not pane then return end

    -- Clear pane background
    UI.fillRect(win, rx1, ry1, rx2, ry2, P.bg)

    local mapY1 = ry1
    if isSplit then
        -- Pane mini-header with [EXP] expand button & click-to-activate pane
        local isActive = (state.activePane == paneIdx)
        local hBg = isActive and colors.green or colors.gray
        local hFg = isActive and colors.black or colors.white
        UI.fillRect(win, rx1, ry1, rx2, ry1, hBg, " ", hFg)
        local title = pane.scopeMode == "ALL" and "ALL RADARS"
            or (pane.scopeMode .. ": " .. tostring(pane.scopeId or "?"))
        UI.writeAt(win, rx1 + 1, ry1, UI.fit(title, math.max(1, rx2 - rx1 - 6)), hFg, hBg)
        hitboxes:add(rx1, ry1, rx2 - 6, ry1, "SELECT_PANE", { paneIdx = paneIdx })
        UI.drawButton(win, hitboxes, math.max(rx1, rx2 - 4), ry1, "[EXP]", "EXPAND_PANE",
            { paneIdx = paneIdx }, colors.black, colors.lime)
        mapY1 = ry1 + 1
    end

    if mapY1 > ry2 then return end

    -- Subtle grid cross at viewport center + compass North tag
    local midX = math.floor((rx1 + rx2) / 2)
    local midY = math.floor((mapY1 + ry2) / 2)
    if inRect(midX, midY, rx1, mapY1, rx2, ry2) then
        UI.writeAt(win, midX, midY, "+", P.grid, P.bg)
    end
    UI.writeAt(win, midX, mapY1, "N", P.accent, P.bg)

    -- 1. Draw radar station coverage rings & centers
    local radars = (pane.scopeMode == "GROUP") and state:getRadars(pane.scopeId, tsMs)
        or (pane.scopeMode == "RADAR" and state.radars[pane.scopeId] and { state.radars[pane.scopeId] })
        or state:getRadars(nil, tsMs)

    for _, r in ipairs(radars or {}) do
        if r.radarPos then
            local online = state.radarWatchdog:isAlive(r.radarId, tsMs)
            local ringColor = online and P.grid or colors.red
            drawCircle(win, pane, r.radarPos.x, r.radarPos.z, r.maxRange or 150, rx1, mapY1, rx2, ry2, ringColor, ".")
            local sx, sy = M.worldToScreen(r.radarPos.x, r.radarPos.z, pane, rx1, mapY1, rx2, ry2)
            if inRect(sx, sy, rx1, mapY1, rx2, ry2) then
                UI.writeAt(win, sx, sy, "+", online and P.accent or P.hostile, P.bg)
            end
        end
    end

    -- 2. Draw turrets in scope
    local turrets = (pane.scopeMode == "GROUP") and state:getTurrets(pane.scopeId, tsMs) or state:getTurrets(nil, tsMs)
    for _, t in ipairs(turrets) do
        if t.pos then
            local sx, sy = M.worldToScreen(t.pos.x, t.pos.z, pane, rx1, mapY1, rx2, ry2)
            if inRect(sx, sy, rx1, mapY1, rx2, ry2) then
                local col = P.muted
                if not t.online then col = P.hostile
                elseif t.state == "FIRING" then col = P.hostile
                elseif t.state == "IDLE" then col = P.accent
                elseif t.state == "LOW_AMMO" or t.state == "HOLD_FIRE" then col = P.caution end
                UI.writeAt(win, sx, sy, "T", col, P.bg)
            end
        end
    end

    -- 3. Draw stored entry-point 'X' markers (filtered by pane scope if GROUP/RADAR)
    for _, e in ipairs(state.entries) do
        local scopeMatch = (pane.scopeMode == "ALL")
            or (pane.scopeMode == "GROUP" and e.groupId == pane.scopeId)
            or (pane.scopeMode == "RADAR" and e.radarId == pane.scopeId)
        if scopeMatch and e.pos and not e.handoff then
            local sx, sy = M.worldToScreen(e.pos.x, e.pos.z, pane, rx1, mapY1, rx2, ry2)
            if inRect(sx, sy, rx1, mapY1, rx2, ry2) then
                local isSel = (state.selectedEntryId == e.entryId)
                local col = P.muted
                if e.entryClass == "TELEPORT" then col = P.teleport
                elseif e.entryClass == "PORTAL" then col = P.portal end
                if isSel then
                    drawCrosshair(win, sx, sy, rx1, mapY1, rx2, ry2, col)
                end
                UI.writeAt(win, sx, sy, "X", isSel and colors.white or col, isSel and col or P.bg)
                hitboxes:add(sx, sy, sx, sy, "SELECT_ENTRY", { entryId = e.entryId })
            end
        end
    end

    -- 4. Draw fused active tracks + optional Entry -> Current vector trails
    local tracks = state:getFusedTracks(pane.scopeMode, pane.scopeId, tsMs)
    for _, tr in ipairs(tracks) do
        if tr.pos then
            local sx, sy = M.worldToScreen(tr.pos.x, tr.pos.z, pane, rx1, mapY1, rx2, ry2)

            if state.showTrails and tr.firstSeenPos then
                local ex, ey = M.worldToScreen(tr.firstSeenPos.x, tr.firstSeenPos.z, pane, rx1, mapY1, rx2, ry2)
                local trailCol = (tr.entryClass == "TELEPORT") and P.teleport or P.grid
                drawDottedLine(win, ex, ey, sx, sy, rx1, mapY1, rx2, ry2, trailCol)
            end

            if inRect(sx, sy, rx1, mapY1, rx2, ry2) then
                local isSel = (state.selectedTrackId == tr.id)
                local isLocked = (state.lockedTrackId == tr.id)
                local ch = "*"
                local fg = P.mob
                if tr.category == "PLAYER" then
                    ch = tr.trusted and "O" or "!"
                    fg = tr.trusted and P.trusted or P.hostile
                elseif tr.category == "CONTRAPTION" then
                    ch = "#"
                    fg = P.caution
                end

                if isLocked then
                    drawCrosshair(win, sx, sy, rx1, mapY1, rx2, ry2, P.hostile)
                elseif isSel then
                    drawCrosshair(win, sx, sy, rx1, mapY1, rx2, ry2, P.accent)
                end

                UI.writeAt(win, sx, sy, ch, isSel and colors.black or fg, isSel and fg or P.bg)
                hitboxes:add(math.max(rx1, sx - 1), sy, math.min(rx2, sx + 1), sy, "SELECT_TRACK", { trackId = tr.id })

                -- Compact callsign tag next to player blips
                if tr.category == "PLAYER" and tr.name and (sx + 2) < rx2 then
                    local tag = tr.name:sub(1, math.min(8, rx2 - sx - 1))
                    UI.writeAt(win, sx + 1, sy, tag, fg, P.bg)
                end
            end
        end
    end
end

local function renderInspector(win, hitboxes, state, ix1, iy1, ix2, iy2, tsMs)
    local iw = ix2 - ix1 + 1
    UI.drawVLine(win, ix1, iy1, iy2, "|", P.border, P.bg)
    local x = ix1 + 1
    local w = iw - 1
    if w < 10 then return end

    UI.fillRect(win, x, iy1, ix2, iy2, P.bg)
    UI.writeAt(win, x, iy1, UI.fit(" TACTICAL INSPECTOR", w), colors.black, P.accent)

    local y = iy1 + 2
    local tr = state.selectedTrackId and state:findTrackById(state.selectedTrackId, tsMs) or nil
    local entry = state.selectedEntryId and state.entryById[state.selectedEntryId] or nil

    if tr then
        local iff = tr.trusted and "FRIEND" or (tr.category == "PLAYER" and "HOSTILE" or tr.category)
        local iffCol = tr.trusted and P.trusted or (tr.category == "PLAYER" and P.hostile or P.mob)
        UI.writeAt(win, x, y, UI.fit(tr.name or "Unknown", w), iffCol, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit("IFF: " .. iff, w), iffCol, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit(string.format("X:%.0f Y:%.0f Z:%.0f", tr.pos.x, tr.pos.y, tr.pos.z), w), P.text, P.bg); y = y + 1
        if tr.health then
            UI.writeAt(win, x, y, UI.fit(string.format("HP: %.0f/%.0f", tr.health, tr.maxHealth or 20), w), P.accent, P.bg); y = y + 1
        end
        UI.writeAt(win, x, y, UI.fit("ENT: " .. tostring(tr.entryClass or "?"), w),
            tr.entryClass == "TELEPORT" and P.teleport or P.muted, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit("GRP: " .. tostring(tr.groupId or "?"), w), P.muted, P.bg); y = y + 2

        if y <= iy2 - 4 then
            local flw = (state.followTrackId == tr.id)
            UI.drawButton(win, hitboxes, x, y, flw and "[FOLLOW: ON ]" or "[FOLLOW: OFF]",
                "TOGGLE_FOLLOW", { trackId = tr.id },
                flw and P.btnActiveFg or P.btnFg, flw and P.btnActiveBg or P.btnBg)
            y = y + 2

            local locked = (state.lockedTrackId == tr.id)
            UI.drawButton(win, hitboxes, x, y, locked and "[UNLOCK TGT ]" or "[LOCK TARGET]",
                "TOGGLE_LOCK", { trackId = tr.id, groupId = tr.groupId },
                P.btnDangerFg, locked and colors.orange or P.btnDangerBg)
            y = y + 2

            if tr.category == "PLAYER" and tr.name and y <= iy2 then
                UI.drawButton(win, hitboxes, x, y, tr.trusted and "[ UNTRUST  ]" or "[  TRUST   ]",
                    tr.trusted and "TRUST_REMOVE" or "TRUST_ADD", { name = tr.name },
                    colors.black, tr.trusted and colors.orange or P.trusted)
            end
        end
    elseif entry then
        local eCol = entry.entryClass == "TELEPORT" and P.teleport
            or (entry.entryClass == "PORTAL" and P.portal or P.text)
        UI.writeAt(win, x, y, UI.fit("ENTRY: " .. tostring(entry.entryClass), w), eCol, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit(entry.name or "Unknown", w), P.text, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit(string.format("X:%.0f Y:%.0f Z:%.0f", entry.pos.x, entry.pos.y, entry.pos.z), w), P.text, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit("GRP: " .. tostring(entry.groupId), w), P.muted, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit("RDR: " .. tostring(entry.radarId), w), P.muted, P.bg); y = y + 1
        local active = state:findTrackById(entry.trackId, tsMs) ~= nil
        UI.writeAt(win, x, y, UI.fit(active and "STATUS: ACTIVE" or "STATUS: DEPARTED", w),
            active and P.hostile or P.muted, P.bg); y = y + 2

        if y <= iy2 - 2 then
            UI.drawButton(win, hitboxes, x, y, "[  DISMISS  ]", "DISMISS_ENTRY",
                { entryId = entry.entryId }, P.btnDangerFg, P.btnDangerBg)
        end
    else
        UI.writeAt(win, x, y, UI.fit("Tap any blip", w), P.muted, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit("or 'X' entry", w), P.muted, P.bg); y = y + 1
        UI.writeAt(win, x, y, UI.fit("on the map.", w), P.muted, P.bg)
    end
end

function M.render(win, hitboxes, state, tsMs)
    hitboxes:clear()
    local w, h = win.getSize()
    UI.fillRect(win, 1, 1, w, h, P.bg)

    local threat = state:getThreatLevel(tsMs)
    local pane = state.panes[state.activePane]
    local rightHdr = string.format("CTR:%.0f,%.0f Z:%.1f", pane.centerX, pane.centerZ, pane.blocksPerCell)
    UI.drawHeader(win, "MOC // TACTICAL RADAR", threat, rightHdr)

    -- Row 2: Scope pills & mode toggles
    local y = 2
    local x = 1
    local isAll = (state.radarLayout == "single" and pane.scopeMode == "ALL")
    x = UI.drawButton(win, hitboxes, x, y, "[ALL]", "SCOPE_ALL", {},
        isAll and P.btnActiveFg or P.btnFg, isAll and P.btnActiveBg or P.btnBg) + 1

    for _, gid in ipairs(state:getGroups()) do
        if x + #gid + 4 < w - 26 then
            local active = (pane.scopeMode == "GROUP" and pane.scopeId == gid)
            x = UI.drawButton(win, hitboxes, x, y, "[" .. gid:sub(1, 10) .. "]", "SCOPE_GROUP", { groupId = gid },
                active and P.btnActiveFg or P.btnFg, active and P.btnActiveBg or P.btnBg) + 1
        end
    end

    -- Right-aligned toggles on row 2
    local rx = w
    local itmLbl = state.showItems and "[ITM:ON]" or "[ITM:OF]"
    rx = rx - #itmLbl + 1
    UI.drawButton(win, hitboxes, rx, y, itmLbl, "TOGGLE_ITEMS", {}, P.btnFg, P.btnBg)

    local trlLbl = state.showTrails and "[TRL:ON]" or "[TRL:OF]"
    rx = rx - #trlLbl - 1
    if rx > x then
        UI.drawButton(win, hitboxes, rx, y, trlLbl, "TOGGLE_TRAILS", {},
            state.showTrails and P.btnActiveFg or P.btnFg, state.showTrails and P.btnActiveBg or P.btnBg)
    end

    local ajLbl = state.autoJump and "[AJMP:ON]" or "[AJMP:OF]"
    rx = rx - #ajLbl - 1
    if rx > x then
        UI.drawButton(win, hitboxes, rx, y, ajLbl, "TOGGLE_AUTOJUMP", {},
            state.autoJump and P.btnActiveFg or P.btnFg, state.autoJump and P.btnActiveBg or P.btnBg)
    end

    local spLbl = state.radarLayout == "split" and "[SINGLE]" or "[SPLIT]"
    rx = rx - #spLbl - 1
    if rx > x then
        UI.drawButton(win, hitboxes, rx, y, spLbl, "TOGGLE_SPLIT", {},
            state.radarLayout == "split" and P.btnActiveFg or P.btnFg,
            state.radarLayout == "split" and P.btnActiveBg or P.btnBg)
    end

    -- Row 3: Optional flashing Alert Banner
    local mapTop = 3
    if state.activeAlert then
        local a = state.activeAlert
        UI.fillRect(win, 1, 3, w, 3, colors.red, " ", colors.white)
        local msg = string.format(" ! %s: %s @ %s (%.0f,%.0f,%.0f)",
            tostring(a.entryClass), tostring(a.name), tostring(a.groupId),
            a.pos.x, a.pos.y, a.pos.z)
        UI.writeAt(win, 1, 3, UI.fit(msg, math.max(1, w - 12)), colors.white, colors.red)
        UI.drawButton(win, hitboxes, math.max(1, w - 10), 3, "[JUMP]", "JUMP_ALERT", {}, colors.black, colors.yellow)
        UI.drawButton(win, hitboxes, math.max(1, w - 3), 3, "[X]", "CLEAR_ALERT", {}, colors.white, colors.gray)
        mapTop = 4
    end

    local mapBottom = h - 1
    local showInspector = (w >= 76)
    local inspectorW = showInspector and 24 or 0
    local mapRight = w - inspectorW

    -- Main Map Area (Single OR Split-Pane)
    if state.radarLayout == "split" and mapRight >= 40 then
        local groups = state:getGroups()
        local quad = (mapRight >= 96 and (mapBottom - mapTop) >= 26 and #groups >= 3)
        local midX = math.floor(mapRight / 2)
        if quad then
            local midY = math.floor((mapTop + mapBottom) / 2)
            renderPane(win, hitboxes, state, 1, 1, mapTop, midX - 1, midY - 1, true, tsMs)
            renderPane(win, hitboxes, state, 2, midX + 1, mapTop, mapRight, midY - 1, true, tsMs)
            renderPane(win, hitboxes, state, 3, 1, midY + 1, midX - 1, mapBottom, true, tsMs)
            renderPane(win, hitboxes, state, 4, midX + 1, midY + 1, mapRight, mapBottom, true, tsMs)
            UI.drawVLine(win, midX, mapTop, mapBottom, "|", P.border, P.bg)
            UI.drawHLine(win, 1, mapRight, midY, "-", P.border, P.bg)
        else
            renderPane(win, hitboxes, state, 1, 1, mapTop, midX - 1, mapBottom, true, tsMs)
            renderPane(win, hitboxes, state, 2, midX + 1, mapTop, mapRight, mapBottom, true, tsMs)
            UI.drawVLine(win, midX, mapTop, mapBottom, "|", P.border, P.bg)
        end
    else
        renderPane(win, hitboxes, state, 1, 1, mapTop, mapRight, mapBottom, false, tsMs)
    end

    if showInspector then
        renderInspector(win, hitboxes, state, mapRight + 1, mapTop, w, mapBottom, tsMs)
    end

    -- Bottom Row: Arrow Pan, Zoom, Center, Follow
    UI.fillRect(win, 1, h, w, h, P.headerBg, " ", P.text)
    local bx = 2
    bx = UI.drawButton(win, hitboxes, bx, h, "[<]", "PAN", { dx = -1, dz = 0 }, P.btnFg, colors.black) + 1
    bx = UI.drawButton(win, hitboxes, bx, h, "[^]", "PAN", { dx = 0, dz = -1 }, P.btnFg, colors.black) + 1
    bx = UI.drawButton(win, hitboxes, bx, h, "[v]", "PAN", { dx = 0, dz = 1 }, P.btnFg, colors.black) + 1
    bx = UI.drawButton(win, hitboxes, bx, h, "[>]", "PAN", { dx = 1, dz = 0 }, P.btnFg, colors.black) + 2
    bx = UI.drawButton(win, hitboxes, bx, h, "[-]", "ZOOM", { factor = 1.4 }, P.btnFg, colors.black) + 1
    bx = UI.drawButton(win, hitboxes, bx, h, "[+]", "ZOOM", { factor = 0.7 }, P.btnFg, colors.black) + 2
    bx = UI.drawButton(win, hitboxes, bx, h, "[CTR]", "CENTER_PANE", {}, P.accent, colors.black) + 1

    if state.followTrackId then
        UI.drawButton(win, hitboxes, bx, h, "[FLW:ON]", "STOP_FOLLOW", {}, colors.black, P.accent)
    end
end

return M
