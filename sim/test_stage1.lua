-- sim/test_stage1.lua
-- Unit tests for Stage 1 common/ libraries (protocol, config, math3d, net) in CraftOS-PC.

if package and fs and fs.exists("/repo/common/protocol.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local Protocol = require("common.protocol")
local Config = require("common.config")
local Math3d = require("common.math3d")
local Net = require("common.net")

local function assertTrue(cond, msg)
    if not cond then
        error("STAGE 1 ASSERTION FAILED: " .. tostring(msg), 2)
    end
end

local function assertNear(a, b, eps, msg)
    eps = eps or 0.01
    if math.abs(a - b) > eps then
        error(string.format("STAGE 1 ASSERTION FAILED: %s (expected %.4f, got %.4f)",
            tostring(msg), b, a), 2)
    end
end

local function testProtocol()
    print("  [1/4] Testing common/protocol.lua ...")
    local frame = Protocol.makeRadarFrame("radar_1", { x = 0, y = 64, z = 0 }, 150, {
        { id = "u1", category = "PLAYER", pos = { x = 10, y = 64, z = 0 } },
    })
    local ok, err = Protocol.validate(frame, Protocol.MSG.RADAR_FRAME)
    assertTrue(ok, "RADAR_FRAME should validate: " .. tostring(err))
    assertTrue(frame.v == Protocol.VERSION, "version mismatch")

    local entry = Protocol.makeEntryEvent({
        entryId = "e_001",
        trackId = "u1",
        name = "Bandit_TP",
        category = "PLAYER",
        pos = { x = -20, y = 64, z = 15 },
        dist = 25,
        entryClass = Protocol.ENTRY_CLASS.TELEPORT,
        trusted = false,
    })
    assertTrue(Protocol.validate(entry, Protocol.MSG.ENTRY_EVENT), "ENTRY_EVENT should validate")
    assertTrue(entry.data.entryClass == "TELEPORT", "entryClass should be TELEPORT")

    local turret = Protocol.makeTurretStatus({
        turretId = "north_1",
        state = Protocol.TURRET_STATE.TRACKING,
        ammoCount = 42,
        ammoMax = 128,
        armed = true,
    })
    assertTrue(Protocol.validate(turret, Protocol.MSG.TURRET_STATUS), "TURRET_STATUS should validate")

    local cmd = Protocol.makeMocCmd(Protocol.CMD.MASTER_ARM, { armed = false })
    assertTrue(Protocol.validate(cmd, Protocol.MSG.MOC_CMD), "MOC_CMD should validate")

    -- Reject bad packets
    local badOk = Protocol.validate({ v = 999, type = "RADAR_FRAME", data = {} })
    assertTrue(not badOk, "Mismatched version must fail validation")
end

local function testConfig()
    print("  [2/4] Testing common/config.lua ...")
    local testPath = "tmp_stage1_cfg.json"
    if fs.exists(testPath) then fs.delete(testPath) end

    local defaults = {
        radarPos = { x = 0, y = 64, z = 0 },
        maxRange = 150,
        trusted = { "kamrantekkit" },
        nested = { a = 1, b = 2 },
    }

    local cfg, existed = Config.loadOrCreate(testPath, defaults)
    assertTrue(not existed, "First loadOrCreate should report existed=false")
    assertTrue(fs.exists(testPath), "Config file should be created on disk")
    assertTrue(cfg.maxRange == 150, "Default maxRange mismatch")

    -- Modify and save partial config, then verify new defaults merge in cleanly
    cfg.maxRange = 200
    cfg.nested.a = 99
    cfg.nested.b = nil
    local saved = Config.save(testPath, cfg)
    assertTrue(saved, "Config.save should succeed")

    local reloaded, existed2 = Config.load(testPath, {
        radarPos = { x = 0, y = 64, z = 0 },
        maxRange = 150,
        newKey = "added_later",
        nested = { a = 1, b = 2, c = 3 },
    })
    assertTrue(existed2, "Second load should report existed=true")
    assertTrue(reloaded.maxRange == 200, "Saved value should be preserved")
    assertTrue(reloaded.newKey == "added_later", "Missing top-level default should be merged")
    assertTrue(reloaded.nested.a == 99, "Saved nested value should be preserved")
    assertTrue(reloaded.nested.b == 2 and reloaded.nested.c == 3, "Missing nested defaults should be merged")

    fs.delete(testPath)
end

local function testMath3d()
    print("  [3/4] Testing common/math3d.lua ...")
    assertNear(Math3d.dist3({ x = 0, y = 0, z = 0 }, { x = 3, y = 4, z = 12 }), 13.0, 0.001, "3D distance")
    assertNear(Math3d.dist2XZ({ x = 0, y = 100, z = 0 }, { x = 3, y = 0, z = 4 }), 5.0, 0.001, "2D XZ distance")
    assertNear(Math3d.speed3({ x = 3, y = 0, z = 4 }), 5.0, 0.001, "speed3")

    -- Bearings: North (-Z)=0, East (+X)=90, South (+Z)=180, West (-X)=270
    local o = { x = 0, y = 64, z = 0 }
    assertNear(Math3d.bearingDeg(o, { x = 0, y = 64, z = -10 }), 0, 0.01, "North bearing")
    assertNear(Math3d.bearingDeg(o, { x = 10, y = 64, z = 0 }), 90, 0.01, "East bearing")
    assertNear(Math3d.bearingDeg(o, { x = 0, y = 64, z = 10 }), 180, 0.01, "South bearing")
    assertNear(Math3d.bearingDeg(o, { x = -10, y = 64, z = 0 }), 270, 0.01, "West bearing")

    -- Entry classification
    local portals = { { name = "Nether Portal", pos = { x = 15, y = 64, z = -20 }, radius = 6 } }
    local c1 = Math3d.classifyEntry({ x = 145, y = 64, z = 0 }, o, 150, 15, portals)
    assertTrue(c1 == Protocol.ENTRY_CLASS.PERIMETER, "Outer edge should classify as PERIMETER")

    local c2, pName = Math3d.classifyEntry({ x = 16, y = 64, z = -19 }, o, 150, 15, portals)
    assertTrue(c2 == Protocol.ENTRY_CLASS.PORTAL and pName == "Nether Portal", "Portal zone should classify as PORTAL")

    local c3 = Math3d.classifyEntry({ x = -25, y = 66, z = 20 }, o, 150, 15, portals)
    assertTrue(c3 == Protocol.ENTRY_CLASS.TELEPORT, "Interior pop-in should classify as TELEPORT")

    -- No-fire zones (box & sphere)
    local zones = {
        { name = "MOC_Room", type = "box", min = { x = -10, y = 60, z = -10 }, max = { x = 10, y = 75, z = 10 } },
        { name = "Radar_Dish", type = "sphere", center = { x = 0, y = 90, z = 0 }, radius = 8 },
    }
    local nf1, z1 = Math3d.isInNoFireZone({ x = 0, y = 65, z = 0 }, zones)
    assertTrue(nf1 and z1 == "MOC_Room", "Inside MOC box should trigger no-fire")
    local nf2, z2 = Math3d.isInNoFireZone({ x = 0, y = 95, z = 0 }, zones)
    assertTrue(nf2 and z2 == "Radar_Dish", "Inside Radar sphere should trigger no-fire")
    local nf3 = Math3d.isInNoFireZone({ x = 50, y = 65, z = 50 }, zones)
    assertTrue(not nf3, "Outside zones should be clear to fire")

    -- Friendly-fire proximity guard
    local trusted = { { name = "kamrantekkit", pos = { x = 30, y = 64, z = 30 } } }
    local ff1, who1 = Math3d.isFriendlyNearTarget({ x = 35, y = 64, z = 30 }, trusted, 10)
    assertTrue(ff1 and who1 == "kamrantekkit", "Friendly within 10 blocks must trigger hold-fire")
    local ff2 = Math3d.isFriendlyNearTarget({ x = 80, y = 64, z = 80 }, trusted, 10)
    assertTrue(not ff2, "Distant friendly should not trigger hold-fire")
end

local function testNetAndWatchdog()
    print("  [4/4] Testing common/net.lua (Watchdog & packet framing) ...")
    local wd = Net.Watchdog.new(2000)
    assertTrue(not wd:isAnyAlive(1000), "Fresh watchdog has no alive peers")

    wd:touch("radar_1", 1000)
    assertTrue(wd:isAlive("radar_1", 2500), "1500ms elapsed should still be alive")
    assertTrue(wd:isAnyAlive(2500), "isAnyAlive should be true at 1500ms")

    assertTrue(not wd:isAlive("radar_1", 3001), "2001ms elapsed must trip fail-safe timeout")
    local stale = wd:getStaleIds(3001)
    assertTrue(#stale == 1 and stale[1] == "radar_1", "Stale list should contain radar_1")

    -- Mock rednet broadcast/send sequence numbering
    local sent = {}
    local origRednet = _G.rednet
    _G.rednet = {
        broadcast = function(pkt, proto)
            table.insert(sent, { pkt = pkt, proto = proto })
        end,
        send = function(id, pkt, proto)
            table.insert(sent, { id = id, pkt = pkt, proto = proto })
        end,
    }
    local p1 = Protocol.makePing()
    local p2 = Protocol.makePing()
    Net.broadcast(p1)
    Net.send(42, p2)
    _G.rednet = origRednet

    assertTrue(#sent == 2, "Expected 2 sent packets")
    assertTrue(sent[1].proto == Protocol.PROTOCOL, "Protocol string mismatch")
    assertTrue(sent[2].pkt.seq == sent[1].pkt.seq + 1, "Sequence numbers should increment")

    -- Test keyed packet authentication, tampering, wrong key, replay, and staleness
    Net.setSecret("hunter2-moc-secret")
    local cmdPkt = Protocol.makeMocCmd(Protocol.CMD.MASTER_ARM, { armed = true }, nil, { ts = 100000, seq = 7, senderId = 5 })
    Net.sign(cmdPkt)
    assertTrue(type(cmdPkt.auth) == "string" and #cmdPkt.auth == 16, "Signed packet must have 16-char hex auth MAC")

    -- 1. Valid packet passes
    local ok1, err1 = Net.verify(cmdPkt, 100500)
    assertTrue(ok1, "Valid signed packet must pass: " .. tostring(err1))

    -- 2. Replayed packet (same senderId + ts + seq) must be rejected
    local okReplay = Net.verify(cmdPkt, 100600)
    assertTrue(not okReplay, "Replayed packet must be rejected")

    -- 3. Tampered payload must be rejected
    local tampered = Protocol.makeMocCmd(Protocol.CMD.MASTER_ARM, { armed = true }, nil, { ts = 101000, seq = 8, senderId = 5 })
    Net.sign(tampered)
    tampered.data.armed = false
    local okTamper = Net.verify(tampered, 101100)
    assertTrue(not okTamper, "Tampered packet payload must be rejected")

    -- 4. Unsigned packet must be rejected when secret is active
    local unsigned = Protocol.makeMocCmd(Protocol.CMD.EMERGENCY_STOP, {}, nil, { ts = 101200, seq = 9, senderId = 99 })
    local okUnsigned = Net.verify(unsigned, 101300)
    assertTrue(not okUnsigned, "Unsigned packet must be rejected when secret is set")

    -- 5. Stale packet (>15s old) must be rejected
    local stalePkt = Protocol.makeMocCmd(Protocol.CMD.MASTER_ARM, { armed = false }, nil, { ts = 50000, seq = 10, senderId = 5 })
    Net.sign(stalePkt)
    local okStale = Net.verify(stalePkt, 100000)
    assertTrue(not okStale, "Stale packet (>15s) must be rejected")

    -- 6. Wrong password must reject
    local wrongKeyPkt = Protocol.makeMocCmd(Protocol.CMD.PING, {}, nil, { ts = 102000, seq = 11, senderId = 5 })
    Net.setSecret("wrong-password")
    Net.sign(wrongKeyPkt)
    Net.setSecret("hunter2-moc-secret")
    local okWrong = Net.verify(wrongKeyPkt, 102100)
    assertTrue(not okWrong, "Packet signed with wrong password must be rejected")

    -- 7. configureSecret loads .net_secret.json and allows local cfg.netKey override
    local tmpSecret = "tmp_net_secret.json"
    Config.save(tmpSecret, { netKey = "file-secret" })
    local loaded1, src1 = Net.configureSecret("", tmpSecret)
    assertTrue(loaded1 and src1 == "secret_file" and Net.getSecret() == "file-secret",
        "Should load secret from .net_secret.json")
    local loaded2, src2 = Net.configureSecret("local-cfg-override", tmpSecret)
    assertTrue(loaded2 and src2 == "config" and Net.getSecret() == "local-cfg-override",
        "Local config netKey should override .net_secret.json")
    fs.delete(tmpSecret)
    Net.setSecret(nil)
end

print("=== Running Stage 1 (common/) Unit Tests ===")
testProtocol()
testConfig()
testMath3d()
testNetAndWatchdog()
print("=== ALL STAGE 1 UNIT TESTS PASSED! ===")
