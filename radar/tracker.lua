-- radar/tracker.lua
-- Pure track lifecycle, exact UUID player fusion, hysteresis, and entry-point classifier.
-- Designed to run identically on live in-game peripherals and in CraftOS-PC simulation.

local Math3d = require("common.math3d")

local M = {}

local function cleanEntityName(entityType)
    if type(entityType) ~= "string" then
        return "Unknown"
    end
    -- Convert "entity.minecraft.phantom" -> "phantom"
    local short = entityType:match("[^%.]+$") or entityType
    return short
end

local function buildTrustedLookup(list)
    local map = {}
    if type(list) == "table" then
        for _, name in ipairs(list) do
            if type(name) == "string" and name ~= "" then
                map[string.lower(name)] = true
            end
        end
    end
    return map
end

function M.new(cfg, entryStore)
    cfg = cfg or {}
    local self = {
        radarId = cfg.radarId or "radar_main",
        radarLabel = cfg.radarLabel or cfg.radarId or "Main Radar",
        radarType = cfg.radarType or "GROUND",
        groupId = cfg.groupId or "main_base",
        dimension = cfg.dimension or "minecraft:overworld",
        radarPos = cfg.radarPos or { x = 0, y = 64, z = 0 },
        maxRange = cfg.maxRange or 150,
        edgeBuffer = cfg.edgeBuffer or 15,
        lostGraceMs = cfg.lostGraceMs or 4000,
        ignoreCategories = cfg.ignoreCategories or { ITEM = true },
        knownPortals = cfg.knownPortals or {},
        trustedMap = buildTrustedLookup(cfg.trusted),
        entryStore = entryStore,

        -- Active tracks: id -> state
        active = {},
        -- Recently lost tracks (for hysteresis): id -> { state = ..., lostAt = ms }
        lost = {},
    }

    function self:setTrusted(list)
        self.trustedMap = buildTrustedLookup(list)
    end

    function self:addTrusted(username)
        if type(username) == "string" and username ~= "" then
            self.trustedMap[string.lower(username)] = true
        end
    end

    function self:removeTrusted(username)
        if type(username) == "string" and username ~= "" then
            self.trustedMap[string.lower(username)] = nil
        end
    end

    function self:isTrusted(username)
        if type(username) ~= "string" then
            return false
        end
        return self.trustedMap[string.lower(username)] == true
    end

    --- Process one radar poll frame.
    --- @param rawTracks table Array from create_radar:monitor.getTracks()
    --- @param playerByUuid table Map of uuid -> player_detector.getPlayerPos() table
    --- @param nowMs number Current UTC timestamp in ms
    --- @return table normalizedTracks, table newEntries
    function self:processPoll(rawTracks, playerByUuid, nowMs)
        rawTracks = rawTracks or {}
        playerByUuid = playerByUuid or {}
        nowMs = nowMs or (os and os.epoch and os.epoch("utc") or 0)

        local seenThisPoll = {}
        local normalized = {}
        local newEntries = {}

        for _, raw in ipairs(rawTracks) do
            local id = raw.id
            local pos = raw.position
            local category = raw.category or "UNKNOWN"

            if id and pos and not self.ignoreCategories[category] then
                local distXZ = Math3d.dist2XZ(pos, self.radarPos)
                if distXZ <= self.maxRange then
                    seenThisPoll[id] = true

                    -- Exact UUID player fusion
                    local pinfo = playerByUuid[id]
                    local name = (pinfo and pinfo.name) or cleanEntityName(raw.entityType)
                    local isPlayer = (category == "PLAYER") or (pinfo ~= nil)
                    if isPlayer then
                        category = "PLAYER"
                    end
                    local trusted = isPlayer and self:isTrusted(name) or false

                    -- Check existing active track or hysteresis cache
                    local state = self.active[id]
                    if not state and self.lost[id] then
                        if (nowMs - self.lost[id].lostAt) <= self.lostGraceMs then
                            state = self.lost[id].state
                        end
                        self.lost[id] = nil
                    end

                    -- Brand-new track: classify initial entry point & persist
                    if not state then
                        local entryClass, portalName = Math3d.classifyEntry(
                            pos, self.radarPos, self.maxRange, self.edgeBuffer, self.knownPortals
                        )
                        local entryRecord = {
                            trackId = id,
                            radarId = self.radarId,
                            groupId = self.groupId,
                            name = name,
                            entityType = raw.entityType,
                            category = category,
                            pos = { x = pos.x, y = pos.y, z = pos.z },
                            dist = distXZ,
                            time = nowMs,
                            entryClass = entryClass,
                            portalName = portalName,
                            trusted = trusted,
                        }
                        if self.entryStore then
                            entryRecord = self.entryStore:add(entryRecord)
                        end
                        table.insert(newEntries, entryRecord)

                        state = {
                            entryId = entryRecord.entryId,
                            firstSeenPos = { x = pos.x, y = pos.y, z = pos.z },
                            firstSeenTime = nowMs,
                            entryClass = entryClass,
                            portalName = portalName,
                        }
                    end

                    self.active[id] = state

                    local vel = raw.velocity or { x = 0, y = 0, z = 0 }
                    table.insert(normalized, {
                        id = id,
                        name = name,
                        entityType = raw.entityType,
                        category = category,
                        pos = { x = pos.x, y = pos.y, z = pos.z },
                        vel = { x = vel.x or 0, y = vel.y or 0, z = vel.z or 0 },
                        dist = distXZ,
                        dist3 = Math3d.dist3(pos, self.radarPos),
                        bearing = Math3d.bearingDeg(self.radarPos, pos),
                        scannedTime = raw.scannedTime,
                        trusted = trusted,
                        health = pinfo and pinfo.health or nil,
                        maxHealth = pinfo and pinfo.maxHealth or nil,
                        entryId = state.entryId,
                        firstSeenPos = state.firstSeenPos,
                        firstSeenTime = state.firstSeenTime,
                        entryClass = state.entryClass,
                        portalName = state.portalName,
                    })
                end
            end
        end

        -- Move disappeared tracks into hysteresis cache
        for id, state in pairs(self.active) do
            if not seenThisPoll[id] then
                self.lost[id] = { state = state, lostAt = nowMs }
                self.active[id] = nil
            end
        end

        -- Evict expired tracks from hysteresis cache
        for id, item in pairs(self.lost) do
            if (nowMs - item.lostAt) > self.lostGraceMs then
                self.lost[id] = nil
            end
        end

        -- Sort deterministically: untrusted players first, then by distance
        table.sort(normalized, function(a, b)
            local aPrio = (a.category == "PLAYER" and not a.trusted) and 0 or 1
            local bPrio = (b.category == "PLAYER" and not b.trusted) and 0 or 1
            if aPrio ~= bPrio then
                return aPrio < bPrio
            end
            return a.dist < b.dist
        end)

        return normalized, newEntries
    end

    return self
end

return M
