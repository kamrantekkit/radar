-- moc/chat_alerts.lua
-- Advanced Peripherals 1.21 `chat_box` integration:
--   1. Sends native Minecraft Toast popups (`sendToastToPlayer`) + optional chat alerts
--      to authorized players on high-priority intrusion/teleport events (with cooldown).
--   2. Handles hidden `$moc` chat commands from authorized players only.

local Protocol = require("common.protocol")

local M = {}

local function buildAuthMap(list)
    local map = {}
    for _, name in ipairs(list or {}) do
        if type(name) == "string" and name ~= "" then
            map[string.lower(name)] = name
        end
    end
    return map
end

local function splitWords(str)
    local out = {}
    for w in tostring(str or ""):gmatch("%S+") do
        table.insert(out, w)
    end
    return out
end

function M.new(cfg, injectedChatBox)
    cfg = cfg or {}
    local self = {
        prefix = cfg.chatPrefix or "MOC",
        cooldownMs = cfg.alertCooldownMs or 10000,
        authPlayers = buildAuthMap(cfg.alertPlayers or { "kamrantekkit" }),
        lastAlertByTrack = {}, -- trackId -> tsMs
        injected = injectedChatBox,
    }

    function self:getChatBox()
        if self.injected then return self.injected end
        if not peripheral then return nil end
        for _, name in ipairs(peripheral.getNames()) do
            if peripheral.hasType(name, "chat_box") then
                return peripheral.wrap(name)
            end
        end
        return nil
    end

    function self:isAuthorized(username)
        if type(username) ~= "string" then return false end
        return self.authPlayers[string.lower(username)] ~= nil
    end

    function self:addAuthorized(username)
        if type(username) == "string" and username ~= "" then
            self.authPlayers[string.lower(username)] = username
        end
    end

    function self:removeAuthorized(username)
        if type(username) == "string" then
            self.authPlayers[string.lower(username)] = nil
        end
    end

    function self:reply(username, message)
        local cb = self:getChatBox()
        if not cb then return false end
        if cb.sendMessageToPlayer then
            local ok = pcall(cb.sendMessageToPlayer, message, username, self.prefix, "[]", "&a")
            return ok
        end
        return false
    end

    --- Send a native Toast popup (and chat line) to all authorized players on intrusion/teleport.
    function self:notifyIntrusion(entry, nowMs)
        if not entry or entry.handoff or entry.trusted then
            return 0
        end
        nowMs = nowMs or (os and os.epoch and os.epoch("utc") or 0)
        local key = entry.trackId or entry.entryId or "unknown"
        local prev = self.lastAlertByTrack[key]
        if prev and (nowMs - prev) < self.cooldownMs then
            return 0
        end
        self.lastAlertByTrack[key] = nowMs

        local cb = self:getChatBox()
        if not cb then return 0 end

        local title = (entry.entryClass == Protocol.ENTRY_CLASS.TELEPORT)
            and "TELEPORT DETECTED!"
            or "INTRUDER ALERT"
        local body = string.format("%s @ %s (%.0f, %.0f, %.0f)",
            tostring(entry.name or "Unknown"),
            tostring(entry.groupId or "main_base"),
            entry.pos.x, entry.pos.y, entry.pos.z)

        local sent = 0
        for _, playerName in pairs(self.authPlayers) do
            if cb.sendToastToPlayer then
                local ok = pcall(cb.sendToastToPlayer, body, title, playerName, self.prefix, "[]", "&c")
                if ok then sent = sent + 1 end
            elseif cb.sendMessageToPlayer then
                local ok = pcall(cb.sendMessageToPlayer, title .. ": " .. body, playerName, self.prefix, "[]", "&c")
                if ok then sent = sent + 1 end
            end
        end
        return sent
    end

    --- Parse and execute hidden `$moc` commands from the Advanced Peripherals `chat` event.
    --- @param username string Sender username
    --- @param message string Raw chat message (e.g. "$moc status", "$moc safe main_base")
    --- @param callbacks table { getStatusText, sendCmd, setLockdown }
    --- @return boolean handled, string|nil replyText
    function self:handleChatCommand(username, message, callbacks)
        if type(message) ~= "string" then
            return false, nil
        end
        local trimmed = message:match("^%s*(.-)%s*$")
        if not trimmed:match("^%$moc%f[%s%z]") then
            return false, nil
        end

        if not self:isAuthorized(username) then
            return false, "UNAUTHORIZED"
        end

        local parts = splitWords(trimmed)
        local sub = string.lower(parts[2] or "help")
        local arg1 = parts[3]
        local arg2 = parts[4]
        local reply = nil

        if sub == "status" then
            reply = callbacks.getStatusText and callbacks.getStatusText() or "MOC Online"
        elseif sub == "estop" or sub == "stop" then
            if callbacks.sendCmd then
                callbacks.sendCmd(Protocol.CMD.EMERGENCY_STOP, {})
            end
            reply = "EMERGENCY STOP broadcast to ALL turrets."
        elseif sub == "safe" then
            if callbacks.sendCmd then
                callbacks.sendCmd(Protocol.CMD.MASTER_ARM, { armed = false }, nil, arg1)
            end
            reply = "MASTER SAFE sent (" .. tostring(arg1 or "ALL") .. ")."
        elseif sub == "arm" then
            if callbacks.sendCmd then
                callbacks.sendCmd(Protocol.CMD.MASTER_ARM, { armed = true }, nil, arg1)
            end
            reply = "MASTER ARM sent (" .. tostring(arg1 or "ALL") .. ")."
        elseif sub == "roe" and arg1 then
            local modeMap = {
                safe = Protocol.ROE_MODE.SAFE,
                players = Protocol.ROE_MODE.AUTO_PLAYERS,
                all = Protocol.ROE_MODE.AUTO_ALL,
            }
            local roe = modeMap[string.lower(arg1)]
            if roe then
                if callbacks.sendCmd then
                    callbacks.sendCmd(Protocol.CMD.SET_ROE, { roe = roe }, nil, arg2)
                end
                reply = "ROE set to " .. roe .. " (" .. tostring(arg2 or "ALL") .. ")."
            else
                reply = "Usage: $moc roe <safe|players|all> [groupId]"
            end
        elseif sub == "trust" and arg1 then
            self:addAuthorized(arg1)
            if callbacks.sendCmd then
                callbacks.sendCmd(Protocol.CMD.TRUST_ADD, { name = arg1 })
            end
            reply = "Added trusted player: " .. arg1
        elseif sub == "untrust" and arg1 then
            self:removeAuthorized(arg1)
            if callbacks.sendCmd then
                callbacks.sendCmd(Protocol.CMD.TRUST_REMOVE, { name = arg1 })
            end
            reply = "Removed trusted player: " .. arg1
        elseif sub == "lockdown" and arg1 then
            local on = (string.lower(arg1) == "on" or string.lower(arg1) == "true")
            if callbacks.setLockdown then
                callbacks.setLockdown(on)
            end
            reply = "Base lockdown: " .. (on and "ENGAGED" or "CLEARED")
        else
            reply = "Commands: $moc status | safe [grp] | arm [grp] | estop | roe <safe|players|all> | trust/untrust <name> | lockdown <on|off>"
        end

        if reply then
            self:reply(username, reply)
        end
        return true, reply
    end

    return self
end

return M
