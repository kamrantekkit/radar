-- common/protocol.lua
-- Versioned message types, enums, and packet constructors/validators
-- shared by Radar Ingest, Turret Controller, and MOC nodes.

local M = {}

M.PROTOCOL = "moc_radar_v1"
M.VERSION = 1

M.MSG = {
    RADAR_FRAME = "RADAR_FRAME",
    ENTRY_EVENT = "ENTRY_EVENT",
    TURRET_STATUS = "TURRET_STATUS",
    MOC_CMD = "MOC_CMD",
    PING = "PING",
    PONG = "PONG",
}

M.ENTRY_CLASS = {
    PERIMETER = "PERIMETER",
    PORTAL = "PORTAL",
    TELEPORT = "TELEPORT",
    UNKNOWN = "UNKNOWN",
}

M.ROE_MODE = {
    SAFE = "SAFE",
    AUTO_PLAYERS = "AUTO_PLAYERS",
    AUTO_ALL = "AUTO_ALL",
    MANUAL = "MANUAL",
}

M.TURRET_STATE = {
    IDLE = "IDLE",
    TRACKING = "TRACKING",
    FIRING = "FIRING",
    HOLD_FIRE = "HOLD_FIRE",
    LOW_AMMO = "LOW_AMMO",
    EMPTY = "EMPTY",
    KILL_SWITCH = "KILL_SWITCH",
    OFFLINE = "OFFLINE",
}

M.CMD = {
    SET_ROE = "SET_ROE",
    MASTER_ARM = "MASTER_ARM",
    TRUST_ADD = "TRUST_ADD",
    TRUST_REMOVE = "TRUST_REMOVE",
    LOCK_TARGET = "LOCK_TARGET",
    CLEAR_ENTRIES = "CLEAR_ENTRIES",
    DISMISS_ENTRY = "DISMISS_ENTRY",
    EMERGENCY_STOP = "EMERGENCY_STOP",
    SET_LOCKDOWN = "SET_LOCKDOWN",
    REQUEST_HISTORY = "REQUEST_HISTORY",
}

local function nowMs()
    if os and os.epoch then
        return os.epoch("utc")
    end
    return 0
end

local function localId()
    if os and os.getComputerID then
        return os.getComputerID()
    end
    return -1
end

local function basePacket(msgType, payload, opts)
    opts = opts or {}
    return {
        v = M.VERSION,
        type = msgType,
        ts = opts.ts or nowMs(),
        seq = opts.seq or 0,
        senderId = opts.senderId or localId(),
        data = payload or {},
    }
end

--- Build a RADAR_FRAME packet containing normalized active tracks.
function M.makeRadarFrame(radarId, radarPos, maxRange, tracks, meta, opts)
    meta = meta or {}
    return basePacket(M.MSG.RADAR_FRAME, {
        radarId = radarId or "radar_main",
        radarLabel = meta.radarLabel or radarId or "radar_main",
        radarType = meta.radarType or "GROUND", -- GROUND | SKY | SONAR | OUTPOST
        groupId = meta.groupId or "main_base",
        dimension = meta.dimension or "minecraft:overworld",
        radarPos = radarPos,
        maxRange = maxRange or 150,
        tracks = tracks or {},
        meta = meta,
    }, opts)
end

--- Build a discrete ENTRY_EVENT packet for persistent entry-point storage & MOC inspection.
function M.makeEntryEvent(entry, opts)
    return basePacket(M.MSG.ENTRY_EVENT, {
        entryId = entry.entryId,
        trackId = entry.trackId,
        radarId = entry.radarId or "radar_main",
        groupId = entry.groupId or "main_base",
        name = entry.name,
        entityType = entry.entityType,
        category = entry.category,
        pos = entry.pos,
        dist = entry.dist,
        time = entry.time or nowMs(),
        entryClass = entry.entryClass or M.ENTRY_CLASS.UNKNOWN,
        portalName = entry.portalName,
        trusted = entry.trusted == true,
    }, opts)
end

--- Build a TURRET_STATUS heartbeat packet from a Turret Controller node.
function M.makeTurretStatus(status, opts)
    return basePacket(M.MSG.TURRET_STATUS, {
        turretId = status.turretId or ("turret_" .. tostring(localId())),
        groupId = status.groupId or "main_base",
        label = status.label or status.turretId or "Turret",
        pos = status.pos,
        state = status.state or M.TURRET_STATE.IDLE,
        roe = status.roe or M.ROE_MODE.SAFE,
        armed = status.armed == true,
        killSwitch = status.killSwitch == true,
        yaw = status.yaw or 0,
        pitch = status.pitch or 0,
        running = status.running == true,
        selectedTrackId = status.selectedTrackId,
        ammoCount = status.ammoCount or 0,
        ammoMax = status.ammoMax or 128,
        ammoItem = status.ammoItem,
        holdReason = status.holdReason,
    }, opts)
end

--- Build a MOC_CMD operator command packet.
function M.makeMocCmd(cmd, args, targetId, opts)
    opts = opts or {}
    return basePacket(M.MSG.MOC_CMD, {
        cmd = cmd,
        args = args or {},
        targetId = targetId,     -- optional specific computer/node ID
        groupId = opts.groupId,  -- optional group scope (nil = all groups)
    }, opts)
end

function M.makePing(opts)
    return basePacket(M.MSG.PING, {}, opts)
end

function M.makePong(pingSeq, opts)
    return basePacket(M.MSG.PONG, { replyTo = pingSeq }, opts)
end

--- Validate an incoming packet table. Returns (ok, errReason).
function M.validate(pkt, expectedType)
    if type(pkt) ~= "table" then
        return false, "packet is not a table"
    end
    if pkt.v ~= M.VERSION then
        return false, "version mismatch: " .. tostring(pkt.v)
    end
    if type(pkt.type) ~= "string" then
        return false, "missing packet type"
    end
    if expectedType and pkt.type ~= expectedType then
        return false, "unexpected type: " .. pkt.type
    end
    if type(pkt.data) ~= "table" then
        return false, "missing data table"
    end
    return true, nil
end

return M
