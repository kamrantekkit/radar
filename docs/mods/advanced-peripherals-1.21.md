# Advanced Peripherals (MC 1.21+) — Verified Integration Context

- **Repository:** https://github.com/IntelligenceModding/AdvancedPeripherals
- **Docs:** https://docs.advanced-peripherals.de/
- **Status:** ✅ **Verified in-game** via `tools/probe.lua` (`tools/probe_dump.json`, Computer #0).

---

## Critical 1.21 Notes
1. **Snake-case peripheral names confirmed:** `player_detector`, `chat_box`, `block_reader`.
2. **Redstone Integrator removed** in `1.21.1-0.7.50b` — use CC: Tweaked's native **`redstone_relay`** for networked redstone I/O.

---

## Verified Peripherals & Methods (`probe_dump.json`)

### 1. `player_detector`
Used by **Radar Ingest (`radar/`)** to fuse exact player usernames, UUIDs, and health with `create_radar:monitor` tracks.
- **Methods:** `getConfiguration`, `getName`, `getOnlinePlayers`, `getPlayer`, `getPlayerPos`, `getPlayersInCoords`, `getPlayersInCubic`, `getPlayersInRange`, `isPlayerInCoords`, `isPlayerInCubic`, `isPlayerInRange`, `isPlayersInCoords`, `isPlayersInCubic`, `isPlayersInRange`.
- **Verified `getPlayerPos(username)` Return Schema:**
  ```json
  {
    "uuid": "d1d00fb5-ab98-4a2f-a0fd-25d0a1fc0ad0",
    "name": "kamrantekkit",
    "x": 125,
    "y": 105,
    "z": -35,
    "yaw": -25.4997,
    "pitch": 17.4001,
    "eyeHeight": 1.62,
    "health": 20,
    "maxHealth": 20,
    "airSupply": 300,
    "dimension": "minecraft:overworld",
    "respawnDimension": "minecraft:overworld",
    "respawnAngle": 0
  }
  ```
- **Key Advantage:** `uuid` matches `create_radar:monitor`'s `track.id` directly — enabling **exact UUID fusion** plus live player **HP (`health/maxHealth`)** on the MOC!

### 2. `chat_box`
Used by **MOC (`moc/`)** for intrusion/teleport alerts and optional remote chat commands.
- **Methods:** `getConfiguration`, `getName`, `getOperationCooldown`, `sendFormattedMessage`, `sendFormattedMessageToPlayer`, `sendFormattedToastToPlayer`, `sendMessage`, `sendMessageToPlayer`, `sendToastToPlayer`.
- **Key Advantage:** Supports **`sendToastToPlayer`** / **`sendFormattedToastToPlayer`** for native Minecraft top-right Toast alerts on interior teleport detection!

### 3. `block_reader`
- **Methods:** `getBlockData`, `getBlockName`, `getBlockStates`, `getConfiguration`, `getName`, `isTileEntity`.
- **Use:** Optional NBT inspection for any weapon or Create block if needed beyond standard peripheral methods.
