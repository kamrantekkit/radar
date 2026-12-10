# Advanced Peripherals (MC 1.21+) — Integration Context

- **Repository:** https://github.com/IntelligenceModding/AdvancedPeripherals
- **Docs:** https://docs.advanced-peripherals.de/

## Critical 1.21 Changes
1. **Snake-case peripheral names:** Starting in 1.21.1+, peripheral types switched from camelCase to `snake_case`:
   - `playerDetector` → **`player_detector`**
   - `chatBox` → **`chat_box`**
   - `blockReader` → **`block_reader`**
   - `inventoryManager` → **`inventory_manager`**
2. **Redstone Integrator removed:** Removed starting in `1.21.1-0.7.50b` because CC: Tweaked 1.21 added the native **`redstone_relay`**. Use `redstone_relay` for all networked redstone I/O.

## Peripherals Useful for This Project

### 1. Player Detector (`player_detector`)
Used by the **Radar Ingest** node to fuse exact Minecraft usernames with Create: Radars tracks and verify the **Trusted Players** whitelist.
- `getPlayersInRange(range)` → `{ "Player1", "Player2", ... }` (radius centered on the detector block).
- `getPlayersInCubic(x, y, z)` → players in a box around the detector.
- `getPlayersInCoords(posOne, posTwo)` → players inside a world-coordinate bounding box.
- `getPlayerPos(username)` → table with `x`, `y`, `z`, `dimension` (plus `eyeHeight`, `pitch`, `yaw` depending on patch).
- Events: `playerClick`, `playerJoin`, `playerLeave`.

### 2. Chat Box (`chat_box`)
Optional MOC integration for intrusion/teleport alerts and remote chat commands.
- `sendMessageToPlayer(message, username [, prefix, brackets, bracketColor, range, utf8Support])`
- `sendMessage(message [, prefix, brackets, bracketColor, range, utf8Support])`
- Event: `chat` (`event, username, message, uuid, isHidden`). Messages starting with `$` are hidden from public chat while still triggering the event (great for `$moc` commands).

### 3. Block Reader (`block_reader`)
Useful on **Turret Controllers** if an ammo container or Create contraption/weapon block exposes useful NBT state (`getBlockData()`) that standard CC `inventory` methods don't show (e.g., loaded cannon chamber state, breech status).

### 4. Inventory Manager (`inventory_manager`)
Optional future use (e.g., checking if a player is carrying an authorization keycard/item, or auto-resupplying a bound player). Requires a player-bound Memory Card.

---

## Verified Probe Output (1.21)
> Paste any `tools/probe.lua` output for attached Advanced Peripherals here to lock in exact method signatures for your modpack version.

*(Pending Stage 0 probe)*
