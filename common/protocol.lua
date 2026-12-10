-- common/protocol.lua
-- Shared message types and protocol constants for Radar, Turret, and MOC nodes.

local M = {}

M.PROTOCOL = "moc_radar_v1"
M.VERSION = 1

M.MSG = {
    RADAR_FRAME = "RADAR_FRAME",
    TURRET_STATUS = "TURRET_STATUS",
    MOC_CMD = "MOC_CMD",
    PING = "PING",
    PONG = "PONG",
}

M.ENTRY_CLASS = {
    PERIMETER = "PERIMETER",
    TELEPORT = "TELEPORT",
    PORTAL = "PORTAL",
    UNKNOWN = "UNKNOWN",
}

M.ROE_MODE = {
    SAFE = "SAFE",
    AUTO_PLAYERS = "AUTO_PLAYERS",
    AUTO_ALL = "AUTO_ALL",
    MANUAL = "MANUAL",
}

return M
