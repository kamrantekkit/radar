-- radar/startup.lua
-- Stage 2: Radar Ingest, Exact UUID Player Fusion & Entry-Point Detection Node.
-- Polls `create_radar:monitor` + `player_detector`, persists initial entry points to
-- `entry_history.json`, and broadcasts RADAR_FRAME + ENTRY_EVENT packets over rednet.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local EntryStore = require("radar.entry_store")
local Tracker = require("radar.tracker")

local CONFIG_PATH = "radar_config.json"

local DEFAULT_CONFIG = {
    netKey = "", -- optional local override (blank = use .net_secret.json)
    groupId = "main_base",
    radarId = "radar_main",
    radarLabel = "Main Radar",
    radarType = "GROUND", -- GROUND | SKY | SONAR | OUTPOST
    dimension = "minecraft:overworld",
    radarPos = { x = 0, y = 64, z = 0 },
    maxRange = 150,
    edgeBuffer = 15,
    pollInterval = 0.2,
    lostGraceMs = 4000,
    maxHistory = 200,
    ignoreCategories = { ITEM = true },
    trusted = { "kamrantekkit" },
    knownPortals = {},
}

local function findPeripheralByType(targetType)
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, targetType) then
            return peripheral.wrap(name), name
        end
    end
    return nil, nil
end

local function pollPlayersByUuid(detector, range)
    local byUuid = {}
    if not detector then
        return byUuid
    end
    local okList, names = pcall(detector.getPlayersInRange, range)
    if not okList or type(names) ~= "table" then
        return byUuid
    end
    for _, pname in ipairs(names) do
        local okPos, pinfo = pcall(detector.getPlayerPos, pname)
        if okPos and type(pinfo) == "table" and pinfo.uuid then
            byUuid[pinfo.uuid] = pinfo
        end
    end
    return byUuid
end

local function drawStatus(cfg, monName, detName, tracks, lastEntry, modems)
    term.clear()
    term.setCursorPos(1, 1)
    print(string.format("=== RADAR INGEST: %s (%s) ===", cfg.radarLabel, cfg.groupId))
    print(string.format("ID: %s | Type: %s | Range: %d", cfg.radarId, cfg.radarType, cfg.maxRange))
    print(string.format("Pos: (%.0f, %.0f, %.0f) | Modems: %d",
        cfg.radarPos.x, cfg.radarPos.y, cfg.radarPos.z, #modems))
    print(string.format("Monitor: %s", monName or "MISSING"))
    print(string.format("PlayerDet: %s", detName or "OPTIONAL/MISSING"))
    print("----------------------------------------")

    local hostileCount = 0
    local trustedCount = 0
    for _, tr in ipairs(tracks) do
        if tr.category == "PLAYER" then
            if tr.trusted then
                trustedCount = trustedCount + 1
            else
                hostileCount = hostileCount + 1
            end
        end
    end

    print(string.format("Tracks: %d | Hostile Players: %d | Trusted: %d",
        #tracks, hostileCount, trustedCount))

    if lastEntry then
        print(string.format("Last Entry: [%s] %s @ (%.0f,%.0f,%.0f)",
            tostring(lastEntry.entryClass),
            tostring(lastEntry.name),
            lastEntry.pos.x, lastEntry.pos.y, lastEntry.pos.z))
    else
        print("Last Entry: (none yet)")
    end
end

local function main()
    local cfg = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
    Net.configureSecret(cfg.netKey)
    local modems = Net.openAllModems()
    local store = EntryStore.new({ path = "entry_history.json", maxEntries = cfg.maxHistory })
    local tracker = Tracker.new(cfg, store)

    local lastEntry = store:getRecent(1)[1]

    local function pollLoop()
        while true do
            local radarMon, monName = findPeripheralByType("create_radar:monitor")
            local detector, detName = findPeripheralByType("player_detector")

            local rawTracks = {}
            local selectedTrackId = nil
            if radarMon then
                local okT, resT = pcall(radarMon.getTracks)
                if okT and type(resT) == "table" then
                    rawTracks = resT
                end
                if radarMon.getSelectedTrackId then
                    local okS, resS = pcall(radarMon.getSelectedTrackId)
                    if okS then
                        selectedTrackId = resS
                    end
                end
            end

            local playerByUuid = pollPlayersByUuid(detector, cfg.maxRange + 32)
            local nowMs = os.epoch("utc")
            local tracks, newEntries = tracker:processPoll(rawTracks, playerByUuid, nowMs)

            -- Emit discrete ENTRY_EVENT packets immediately for newly detected contacts
            for _, entry in ipairs(newEntries) do
                lastEntry = entry
                Net.broadcast(Protocol.makeEntryEvent(entry))
            end

            -- Broadcast live RADAR_FRAME
            local frame = Protocol.makeRadarFrame(cfg.radarId, cfg.radarPos, cfg.maxRange, tracks, {
                radarLabel = cfg.radarLabel,
                radarType = cfg.radarType,
                groupId = cfg.groupId,
                dimension = cfg.dimension,
                selectedTrackId = selectedTrackId,
                monitorConnected = radarMon ~= nil,
                detectorConnected = detector ~= nil,
            })
            Net.broadcast(frame)

            drawStatus(cfg, monName, detName, tracks, lastEntry, modems)
            sleep(cfg.pollInterval or 0.2)
        end
    end

    local function commandLoop()
        while true do
            local senderId, pkt = Net.receive(1)
            if pkt then
                if pkt.type == Protocol.MSG.PING then
                    Net.send(senderId, Protocol.makePong(pkt.seq))
                elseif pkt.type == Protocol.MSG.MOC_CMD then
                    local d = pkt.data
                    local scopeOk = (not d.groupId or d.groupId == cfg.groupId)
                        and (not d.targetId or d.targetId == cfg.radarId or d.targetId == os.getComputerID())
                    if scopeOk then
                        if d.cmd == Protocol.CMD.TRUST_ADD and d.args.name then
                            tracker:addTrusted(d.args.name)
                            table.insert(cfg.trusted, d.args.name)
                            Config.save(CONFIG_PATH, cfg)
                        elseif d.cmd == Protocol.CMD.TRUST_REMOVE and d.args.name then
                            tracker:removeTrusted(d.args.name)
                            local lower = string.lower(d.args.name)
                            local kept = {}
                            for _, n in ipairs(cfg.trusted) do
                                if string.lower(n) ~= lower then
                                    table.insert(kept, n)
                                end
                            end
                            cfg.trusted = kept
                            Config.save(CONFIG_PATH, cfg)
                        elseif d.cmd == Protocol.CMD.CLEAR_ENTRIES then
                            store:clear()
                            lastEntry = nil
                        elseif d.cmd == Protocol.CMD.DISMISS_ENTRY and d.args.entryId then
                            store:dismiss(d.args.entryId)
                        elseif d.cmd == Protocol.CMD.REQUEST_HISTORY then
                            local recent = store:getRecent(d.args.limit or 50)
                            for i = #recent, 1, -1 do
                                Net.send(senderId, Protocol.makeEntryEvent(recent[i]))
                            end
                        end
                    end
                end
            end
        end
    end

    parallel.waitForAny(pollLoop, commandLoop)
end

main()
