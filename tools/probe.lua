-- tools/probe.lua
-- Stage 0 Hardware & Peripheral Discovery Probe for CC: Tweaked (MC 1.21)
-- Scans all attached peripherals (local sides + wired modem network), lists their
-- types & methods, and safely samples read-only radar / player / inventory data.
--
-- Output is written to: probe_dump.json

local OUTPUT_FILE = "probe_dump.json"

-- Safe read-only methods to sample automatically if exposed by a peripheral
local SAFE_PROBES = {
    -- Create: Radars (radar & weapon controllers)
    { method = "getTracks", args = {} },
    { method = "getSelectedTrack", args = {} },
    { method = "getRange", args = {} },
    { method = "getRotation", args = {} },
    { method = "getYaw", args = {} },
    { method = "getPitch", args = {} },
    { method = "getAngle", args = {} },
    { method = "getInfo", args = {} },
    { method = "isRunning", args = {} },
    -- Advanced Peripherals (1.21)
    { method = "getOnlinePlayers", args = {} },
    { method = "getPlayersInRange", args = { 128 } },
    { method = "getBlockData", args = {} },
    -- Standard CC inventories (ammo containers)
    { method = "size", args = {} },
    { method = "list", args = {} },
}

local function hasMethod(methods, target)
    for _, m in ipairs(methods) do
        if m == target then
            return true
        end
    end
    return false
end

local function safeSerialize(val)
    local ok, json = pcall(textutils.serialiseJSON, val)
    if ok then
        return json
    end
    return textutils.serialise(val)
end

local function main()
    local names = peripheral.getNames()
    table.sort(names)

    local report = {
        computerId = os.getComputerID(),
        computerLabel = os.getComputerLabel(),
        timestampUtc = os.epoch("utc"),
        peripherals = {},
    }

    print("=== Stage 0 Peripheral Probe ===")
    print(string.format("Computer #%d (%s) | Found %d peripheral(s)",
        report.computerId, tostring(report.computerLabel or "unlabeled"), #names))
    print("")

    for _, name in ipairs(names) do
        local types = { peripheral.getType(name) }
        local methods = peripheral.getMethods(name) or {}
        table.sort(methods)

        local p = peripheral.wrap(name)
        local samples = {}

        if p then
            for _, probe in ipairs(SAFE_PROBES) do
                if hasMethod(methods, probe.method) and type(p[probe.method]) == "function" then
                    local ok, res1, res2 = pcall(p[probe.method], table.unpack(probe.args))
                    if ok then
                        if res2 ~= nil then
                            samples[probe.method] = { res1, res2 }
                        else
                            samples[probe.method] = res1
                        end
                    else
                        samples[probe.method] = { error = tostring(res1) }
                    end
                end
            end

            -- If player_detector found players, sample getPlayerPos on the first player
            if samples.getPlayersInRange and type(samples.getPlayersInRange) == "table"
                and samples.getPlayersInRange[1] and hasMethod(methods, "getPlayerPos") then
                local firstPlayer = samples.getPlayersInRange[1]
                local ok, pos = pcall(p.getPlayerPos, firstPlayer)
                samples.samplePlayerPos = ok and { player = firstPlayer, pos = pos } or { error = tostring(pos) }
            end
        end

        report.peripherals[name] = {
            types = types,
            methods = methods,
            samples = samples,
        }

        print(string.format("[%s] types=%s (%d methods)",
            name, table.concat(types, ", "), #methods))
        for k in pairs(samples) do
            print("   sampled: " .. k .. "()")
        end
    end

    local f = fs.open(OUTPUT_FILE, "w")
    if f then
        f.write(safeSerialize(report))
        f.close()
        print("")
        print("Saved full dump to: " .. OUTPUT_FILE)
        print("Paste probe_dump.json into docs/mods/create-radars-5.1.3.md (or share it here)!")
    else
        printError("Failed to write " .. OUTPUT_FILE)
    end
end

main()
