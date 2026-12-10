-- pocket/startup.lua
-- Stage 5: Wireless Ender-Modem Pocket Computer C2 Remote.
-- Shares the exact same signed network password (.net_secret.json / netKey) via common/net.lua.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local MocState = require("moc.state")
local UI = require("moc.ui_util")
local PocketUI = require("pocket.ui")

local CONFIG_PATH = "pocket_config.json"

local DEFAULT_CONFIG = {
    netKey = "", -- optional local override (blank = use .net_secret.json)
    refreshInterval = 0.25,
    radarTimeoutMs = 4000,
    turretTimeoutMs = 4000,
}

local function main()
    local cfg = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
    Net.openAllModems()
    Net.configureSecret(cfg.netKey)

    local state = MocState.new({
        radarTimeoutMs = cfg.radarTimeoutMs,
        turretTimeoutMs = cfg.turretTimeoutMs,
        maxHistory = 50,
    })
    state.lockdownActive = false

    local w, h = term.getSize()
    local win = window.create(term.current(), 1, 1, w, h, false)
    local hitboxes = UI.Hitboxes.new()

    local function sendCmd(cmd, args, targetId, groupId)
        Net.broadcast(Protocol.makeMocCmd(cmd, args, targetId, { groupId = groupId }))
    end

    local function render()
        local tsMs = os.epoch("utc")
        win.setVisible(false)
        PocketUI.render(win, hitboxes, state, tsMs)
        win.setVisible(true)
    end

    local function networkLoop()
        while true do
            local _, pkt = Net.receive(1)
            if pkt then
                local tsMs = os.epoch("utc")
                if pkt.type == Protocol.MSG.RADAR_FRAME then
                    state:ingestRadarFrame(pkt.data, tsMs)
                elseif pkt.type == Protocol.MSG.ENTRY_EVENT then
                    state:ingestEntryEvent(pkt.data, tsMs)
                elseif pkt.type == Protocol.MSG.TURRET_STATUS then
                    state:ingestTurretStatus(pkt.data, tsMs)
                end
            end
        end
    end

    local function inputLoop()
        while true do
            local ev, _, x, y = os.pullEvent("mouse_click")
            if ev == "mouse_click" then
                local action, payload = hitboxes:hit(x, y)
                if action == "CMD_ARM" then
                    sendCmd(Protocol.CMD.MASTER_ARM, { armed = payload.armed == true })
                elseif action == "CMD_ROE" then
                    sendCmd(Protocol.CMD.SET_ROE, { roe = payload.roe })
                elseif action == "CMD_ESTOP" then
                    sendCmd(Protocol.CMD.EMERGENCY_STOP, {})
                elseif action == "TOGGLE_LOCKDOWN" then
                    state.lockdownActive = not state.lockdownActive
                    sendCmd(Protocol.CMD.SET_LOCKDOWN, { enabled = state.lockdownActive })
                elseif action == "CLEAR_ALERT" then
                    state.activeAlert = nil
                elseif action == "PROMPT_TRUST" then
                    term.setBackgroundColor(colors.black)
                    term.setTextColor(colors.cyan)
                    term.clear()
                    term.setCursorPos(1, 2)
                    print("Trust player username:")
                    write("> ")
                    local name = read()
                    if name and name ~= "" then
                        sendCmd(Protocol.CMD.TRUST_ADD, { name = name })
                    end
                end
                render()
            end
        end
    end

    local function renderLoop()
        while true do
            render()
            sleep(cfg.refreshInterval or 0.25)
        end
    end

    parallel.waitForAny(networkLoop, inputLoop, renderLoop)
end

main()
