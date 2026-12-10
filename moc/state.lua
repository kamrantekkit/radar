-- moc/state.lua
-- Central MOC state, multi-radar group/collective fusion, cross-radar HANDOFF suppression,
-- persistent entry-point history, split-pane camera model, and alert banner manager.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")

local M = {}

local function nowMs()
    if os and os.epoch then
        return os.epoch("utc")
    end
    return 0
end

function M.new(opts)
    opts = opts or {}
    local self = {
        historyPath = opts.historyPath or "moc_entry_history.json",
        maxHistory = opts.maxHistory or 200,
        radarWatchdog = Net.Watchdog.new(opts.radarTimeoutMs or 4000),
        turretWatchdog = Net.Watchdog.new(opts.turretTimeoutMs or 4000),

        -- Live telemetry tables
        radars = {},  -- radarId -> station info + tracks
        turrets = {}, -- turretId -> turret status

        -- Persistent entry-point history (newest first)
        entries = {},
        entryById = {},

        -- Active alert banner (e.g., outpost teleport / untrusted intruder)
        activeAlert = nil,

        -- UI & camera state
        cameraInitialized = false,
        radarLayout = "single", -- "single" | "split"
        activePane = 1,
        panes = {
            { scopeMode = "ALL", scopeId = nil, centerX = 0, centerZ = 0, blocksPerCell = 4.0 },
            { scopeMode = "ALL", scopeId = nil, centerX = 0, centerZ = 0, blocksPerCell = 4.0 },
            { scopeMode = "ALL", scopeId = nil, centerX = 0, centerZ = 0, blocksPerCell = 4.0 },
            { scopeMode = "ALL", scopeId = nil, centerX = 0, centerZ = 0, blocksPerCell = 4.0 },
        },

        autoJump = opts.autoJump == true, -- toggleable auto-jump on high-priority alert
        showTrails = true,
        showItems = false,

        selectedTrackId = nil,
        selectedEntryId = nil,
        lockedTrackId = nil,
        followTrackId = nil,

        contactsMode = "BOTH", -- "BOTH" | "LIVE" | "ENTRIES"
        contactsScroll = 0,
        entriesScroll = 0,

        weaponsScopeType = "ALL", -- "ALL" | "GROUP" | "TURRET"
        weaponsScopeId = nil,
    }

    function self:loadHistory()
        local data, existed = Config.load(self.historyPath, { entries = {} })
        self.entries = {}
        self.entryById = {}
        if existed and type(data.entries) == "table" then
            for _, e in ipairs(data.entries) do
                if e.entryId and not self.entryById[e.entryId] then
                    table.insert(self.entries, e)
                    self.entryById[e.entryId] = e
                end
            end
        end
    end

    function self:saveHistory()
        return Config.save(self.historyPath, { entries = self.entries })
    end

    --- Ingest a RADAR_FRAME packet from any radar station (base or distant outpost).
    function self:ingestRadarFrame(data, tsMs)
        tsMs = tsMs or nowMs()
        local rid = data.radarId or "radar_main"
        local isFirst = (self.radars[rid] == nil)

        self.radars[rid] = {
            radarId = rid,
            radarLabel = data.radarLabel or rid,
            radarType = data.radarType or "GROUND",
            groupId = data.groupId or "main_base",
            dimension = data.dimension or "minecraft:overworld",
            radarPos = data.radarPos or { x = 0, y = 64, z = 0 },
            maxRange = data.maxRange or 150,
            tracks = data.tracks or {},
            meta = data.meta or {},
            lastSeenMs = tsMs,
        }
        self.radarWatchdog:touch(rid, tsMs)

        -- Center default pane 1 on the very first radar that reports in
        if isFirst and not self.cameraInitialized and data.radarPos then
            self.panes[1].centerX = data.radarPos.x
            self.panes[1].centerZ = data.radarPos.z
            self.cameraInitialized = true
        end

        -- Update FOLLOW camera if following a live track
        if self.followTrackId then
            local tr = self:findTrackById(self.followTrackId, tsMs)
            if tr and tr.pos then
                local p = self.panes[self.activePane]
                p.centerX = tr.pos.x
                p.centerZ = tr.pos.z
            end
        end
    end

    --- Check if trackId is currently seen by any OTHER online radar (for HANDOFF suppression).
    function self:isTrackedByOtherRadar(trackId, excludeRadarId, tsMs)
        tsMs = tsMs or nowMs()
        for rid, st in pairs(self.radars) do
            if rid ~= excludeRadarId and self.radarWatchdog:isAlive(rid, tsMs) then
                for _, tr in ipairs(st.tracks or {}) do
                    if tr.id == trackId then
                        return true, rid
                    end
                end
            end
        end
        return false, nil
    end

    --- Ingest a discrete ENTRY_EVENT packet, suppress cross-radar HANDOFF false alarms,
    --- persist to moc_entry_history.json, and raise alert/auto-jump if high-priority.
    function self:ingestEntryEvent(entry, tsMs)
        tsMs = tsMs or nowMs()
        if not entry or not entry.entryId then
            return nil, false
        end
        if self.entryById[entry.entryId] then
            return self.entryById[entry.entryId], false
        end

        local copy = {
            entryId = entry.entryId,
            trackId = entry.trackId,
            radarId = entry.radarId or "radar_main",
            groupId = entry.groupId or "main_base",
            name = entry.name or "Unknown",
            entityType = entry.entityType,
            category = entry.category or "UNKNOWN",
            pos = entry.pos and { x = entry.pos.x, y = entry.pos.y, z = entry.pos.z } or { x = 0, y = 64, z = 0 },
            dist = entry.dist or 0,
            time = entry.time or tsMs,
            entryClass = entry.entryClass or Protocol.ENTRY_CLASS.UNKNOWN,
            portalName = entry.portalName,
            trusted = entry.trusted == true,
            handoff = false,
        }

        -- Cross-radar HANDOFF suppression: if another online radar already tracks this UUID,
        -- do not trigger a false TELEPORT alarm!
        if self:isTrackedByOtherRadar(copy.trackId, copy.radarId, tsMs) then
            copy.handoff = true
            copy.entryClass = "HANDOFF"
        end

        table.insert(self.entries, 1, copy)
        self.entryById[copy.entryId] = copy
        while #self.entries > self.maxHistory do
            local removed = table.remove(self.entries)
            if removed then self.entryById[removed.entryId] = nil end
        end
        self:saveHistory()

        -- High-priority alert: untrusted player or interior TELEPORT (non-handoff)
        local isHighPriority = (not copy.handoff)
            and (not copy.trusted)
            and (copy.category == "PLAYER" or copy.entryClass == Protocol.ENTRY_CLASS.TELEPORT)

        if isHighPriority then
            self.activeAlert = {
                entryId = copy.entryId,
                trackId = copy.trackId,
                name = copy.name,
                groupId = copy.groupId,
                radarId = copy.radarId,
                entryClass = copy.entryClass,
                pos = copy.pos,
                time = tsMs,
            }
            if self.autoJump then
                self:jumpTo(copy.pos.x, copy.pos.z, self.activePane)
                self.selectedEntryId = copy.entryId
            end
        end

        return copy, isHighPriority
    end

    --- Ingest a TURRET_STATUS heartbeat packet.
    function self:ingestTurretStatus(status, tsMs)
        tsMs = tsMs or nowMs()
        local tid = status.turretId or "turret_unknown"
        local copy = {}
        for k, v in pairs(status) do
            copy[k] = v
        end
        copy.lastSeenMs = tsMs
        self.turrets[tid] = copy
        self.turretWatchdog:touch(tid, tsMs)
    end

    --- Return sorted list of all discovered groupIds (across radars & turrets).
    function self:getGroups()
        local set = {}
        for _, r in pairs(self.radars) do
            set[r.groupId or "main_base"] = true
        end
        for _, t in pairs(self.turrets) do
            set[t.groupId or "main_base"] = true
        end
        local list = {}
        for gid in pairs(set) do
            table.insert(list, gid)
        end
        table.sort(list)
        return list
    end

    --- Return sorted list of radar stations (optionally filtered by groupId).
    function self:getRadars(groupId, tsMs)
        tsMs = tsMs or nowMs()
        local list = {}
        for rid, r in pairs(self.radars) do
            if not groupId or r.groupId == groupId then
                local item = {}
                for k, v in pairs(r) do item[k] = v end
                item.online = self.radarWatchdog:isAlive(rid, tsMs)
                table.insert(list, item)
            end
        end
        table.sort(list, function(a, b) return a.radarId < b.radarId end)
        return list
    end

    --- Return sorted list of turrets (optionally filtered by groupId).
    function self:getTurrets(groupId, tsMs)
        tsMs = tsMs or nowMs()
        local list = {}
        for tid, t in pairs(self.turrets) do
            if not groupId or t.groupId == groupId then
                local item = {}
                for k, v in pairs(t) do item[k] = v end
                item.online = self.turretWatchdog:isAlive(tid, tsMs)
                if not item.online then
                    item.state = Protocol.TURRET_STATE.OFFLINE
                end
                table.insert(list, item)
            end
        end
        table.sort(list, function(a, b)
            if a.groupId ~= b.groupId then return a.groupId < b.groupId end
            return a.turretId < b.turretId
        end)
        return list
    end

    --- Fuse tracks across ALL, a specific GROUP, or a single RADAR, deduplicating by UUID.
    function self:getFusedTracks(scopeMode, scopeId, tsMs)
        tsMs = tsMs or nowMs()
        scopeMode = scopeMode or "ALL"
        local byId = {}
        local list = {}

        for rid, st in pairs(self.radars) do
            local match = (scopeMode == "ALL")
                or (scopeMode == "GROUP" and st.groupId == scopeId)
                or (scopeMode == "RADAR" and st.radarId == scopeId)

            if match and self.radarWatchdog:isAlive(rid, tsMs) then
                for _, tr in ipairs(st.tracks or {}) do
                    if tr.id and (self.showItems or tr.category ~= "ITEM") then
                        local existing = byId[tr.id]
                        if not existing then
                            local merged = {}
                            for k, v in pairs(tr) do merged[k] = v end
                            merged.groupId = st.groupId
                            merged.radarId = rid
                            merged.seenBy = { rid }
                            byId[tr.id] = merged
                            table.insert(list, merged)
                        else
                            table.insert(existing.seenBy, rid)
                            -- Prefer fresher scannedTime or player-fused metadata
                            if (tr.scannedTime or 0) > (existing.scannedTime or 0) then
                                existing.pos = tr.pos
                                existing.vel = tr.vel
                                existing.scannedTime = tr.scannedTime
                            end
                            if tr.health and not existing.health then
                                existing.health = tr.health
                                existing.maxHealth = tr.maxHealth
                                existing.name = tr.name
                                existing.trusted = tr.trusted
                            end
                        end
                    end
                end
            end
        end

        table.sort(list, function(a, b)
            local aPrio = (a.category == "PLAYER" and not a.trusted) and 0 or 1
            local bPrio = (b.category == "PLAYER" and not b.trusted) and 0 or 1
            if aPrio ~= bPrio then return aPrio < bPrio end
            return (a.dist or 9999) < (b.dist or 9999)
        end)
        return list
    end

    function self:findTrackById(trackId, tsMs)
        if not trackId then return nil end
        local all = self:getFusedTracks("ALL", nil, tsMs)
        for _, tr in ipairs(all) do
            if tr.id == trackId then
                return tr
            end
        end
        return nil
    end

    --- Compute overall military threat condition: "CLEAR" | "AMBER" | "RED"
    function self:getThreatLevel(tsMs)
        local tracks = self:getFusedTracks("ALL", nil, tsMs)
        local level = "CLEAR"
        for _, tr in ipairs(tracks) do
            if tr.category == "PLAYER" and not tr.trusted then
                return "RED"
            elseif tr.category == "MOB" or tr.category == "HOSTILE" or tr.category == "CONTRAPTION" then
                level = "AMBER"
            end
        end
        if self.activeAlert then
            return "RED"
        end
        return level
    end

    -- Camera & selection helpers
    function self:jumpTo(x, z, paneIdx)
        local p = self.panes[paneIdx or self.activePane]
        if not p then return end
        p.centerX = x or 0
        p.centerZ = z or 0
    end

    function self:pan(dxBlocks, dzBlocks, paneIdx)
        local p = self.panes[paneIdx or self.activePane]
        if not p then return end
        self.followTrackId = nil -- manual pan releases follow lock
        p.centerX = p.centerX + dxBlocks
        p.centerZ = p.centerZ + dzBlocks
    end

    function self:zoom(factor, paneIdx)
        local p = self.panes[paneIdx or self.activePane]
        if not p then return end
        p.blocksPerCell = math.max(0.5, math.min(20.0, p.blocksPerCell * factor))
    end

    function self:setPaneScope(paneIdx, scopeMode, scopeId)
        local p = self.panes[paneIdx or self.activePane]
        if not p then return end
        p.scopeMode = scopeMode
        p.scopeId = scopeId
        self.followTrackId = nil
        -- Snap camera to first matching radar's center
        local list = (scopeMode == "GROUP") and self:getRadars(scopeId)
            or (scopeMode == "RADAR" and self.radars[scopeId] and { self.radars[scopeId] })
            or self:getRadars(nil)
        if list and list[1] and list[1].radarPos then
            p.centerX = list[1].radarPos.x
            p.centerZ = list[1].radarPos.z
        end
    end

    function self:toggleSplit()
        if self.radarLayout == "single" then
            self.radarLayout = "split"
            -- Auto-populate split panes with distinct groups (or individual radars)
            local groups = self:getGroups()
            if #groups >= 2 then
                for i = 1, math.min(4, #groups) do
                    self:setPaneScope(i, "GROUP", groups[i])
                end
            else
                local radars = self:getRadars(nil)
                for i = 1, math.min(4, #radars) do
                    self:setPaneScope(i, "RADAR", radars[i].radarId)
                end
            end
        else
            self.radarLayout = "single"
        end
    end

    function self:expandPane(paneIdx)
        local src = self.panes[paneIdx]
        if src then
            self.panes[1].scopeMode = src.scopeMode
            self.panes[1].scopeId = src.scopeId
            self.panes[1].centerX = src.centerX
            self.panes[1].centerZ = src.centerZ
            self.panes[1].blocksPerCell = src.blocksPerCell
        end
        self.activePane = 1
        self.radarLayout = "single"
    end

    function self:selectEntry(entryId)
        local e = self.entryById[entryId]
        if not e then return false end
        self.selectedEntryId = entryId
        self.selectedTrackId = nil
        self.followTrackId = nil
        self:jumpTo(e.pos.x, e.pos.z, self.activePane)
        return true
    end

    function self:selectTrack(trackId, jump)
        self.selectedTrackId = trackId
        self.selectedEntryId = nil
        if jump then
            local tr = self:findTrackById(trackId)
            if tr and tr.pos then
                self:jumpTo(tr.pos.x, tr.pos.z, self.activePane)
            end
        end
    end

    function self:dismissEntry(entryId)
        for i, e in ipairs(self.entries) do
            if e.entryId == entryId then
                table.remove(self.entries, i)
                self.entryById[entryId] = nil
                if self.selectedEntryId == entryId then
                    self.selectedEntryId = nil
                end
                if self.activeAlert and self.activeAlert.entryId == entryId then
                    self.activeAlert = nil
                end
                self:saveHistory()
                return true
            end
        end
        return false
    end

    function self:clearEntries()
        self.entries = {}
        self.entryById = {}
        self.selectedEntryId = nil
        self.activeAlert = nil
        self:saveHistory()
    end

    self:loadHistory()
    return self
end

return M
