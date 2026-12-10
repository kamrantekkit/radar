-- common/net.lua
-- Rednet wrapper with modem auto-discovery, sequence numbering, and heartbeat watchdog.

local Protocol = require("common.protocol")

local M = {}

local seqCounter = 0

local function nextSeq()
    seqCounter = seqCounter + 1
    return seqCounter
end

local function nowMs()
    if os and os.epoch then
        return os.epoch("utc")
    end
    return 0
end

--- Open all attached modems (wired and wireless/ender) for rednet.
--- Returns list of opened peripheral names.
function M.openAllModems()
    local opened = {}
    if not peripheral or not rednet then
        return opened
    end
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, "modem") then
            if not rednet.isOpen(name) then
                pcall(rednet.open, name)
            end
            if rednet.isOpen(name) then
                table.insert(opened, name)
            end
        end
    end
    return opened
end

--- Broadcast a protocol packet over rednet.
function M.broadcast(pkt)
    if type(pkt) ~= "table" then
        return false, "packet must be a table"
    end
    pkt.seq = nextSeq()
    pkt.ts = pkt.ts or nowMs()
    local ok, err = pcall(rednet.broadcast, pkt, Protocol.PROTOCOL)
    return ok, err
end

--- Send a protocol packet to a specific computer ID.
function M.send(targetId, pkt)
    if type(pkt) ~= "table" then
        return false, "packet must be a table"
    end
    pkt.seq = nextSeq()
    pkt.ts = pkt.ts or nowMs()
    local ok, err = pcall(rednet.send, targetId, pkt, Protocol.PROTOCOL)
    return ok, err
end

--- Receive and validate the next protocol packet (returns senderId, pkt or nil).
function M.receive(timeout)
    local senderId, msg = rednet.receive(Protocol.PROTOCOL, timeout)
    if not senderId then
        return nil, nil
    end
    local ok = Protocol.validate(msg)
    if not ok then
        return nil, nil
    end
    return senderId, msg
end

--- Heartbeat Watchdog for fail-safe timeout detection (e.g., >2000ms radar loss -> HOLD_FIRE).
M.Watchdog = {}

function M.Watchdog.new(timeoutMs)
    local self = {
        timeoutMs = timeoutMs or 2000,
        peers = {}, -- peerId -> lastSeenMs
    }

    function self:touch(peerId, tsMs)
        self.peers[peerId] = tsMs or nowMs()
    end

    function self:isAlive(peerId, tsMs)
        local last = self.peers[peerId]
        if not last then
            return false
        end
        local current = tsMs or nowMs()
        return (current - last) <= self.timeoutMs
    end

    function self:isAnyAlive(tsMs)
        local current = tsMs or nowMs()
        for _, last in pairs(self.peers) do
            if (current - last) <= self.timeoutMs then
                return true
            end
        end
        return false
    end

    function self:getStaleIds(tsMs)
        local current = tsMs or nowMs()
        local stale = {}
        for id, last in pairs(self.peers) do
            if (current - last) > self.timeoutMs then
                table.insert(stale, id)
            end
        end
        table.sort(stale)
        return stale
    end

    function self:remove(peerId)
        self.peers[peerId] = nil
    end

    return self
end

return M
