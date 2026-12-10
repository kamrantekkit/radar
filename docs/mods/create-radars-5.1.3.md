# Create: Radars (`v5.1.3`, MC 1.21) & Create Big Cannons — Verified Integration Context

- **Repository:** https://github.com/Arsenalists-of-Create/Create-Radar
- **Status:** ✅ **Verified in-game** via `tools/probe.lua` (`tools/probe_dump.json`, Computer #0).

---

## Architecture Decision: Purely Native Turret Control + CC Wrapper
**Create: Radars' native weapon network** handles 100% of continuous aiming, tracking, and ballistics at 20 TPS.
Our CC: Tweaked layer acts as the **high-level wrapper, situational awareness, safety interlock, and telemetry layer**:
- **Ingest (`radar/`):** Reads `create_radar:monitor` (`getTracks()`, `getSelectedTrack()`, `getSelectedTrackId()`) and fuses tracks with `player_detector` by **exact UUID** (`track.id == player.uuid`).
- **Turret Wrapper (`turret/`):**
  - Reads live turret position (`getX/Y/Z`), angle (`getYaw/getPitch`), and firing/running state (`isRunning`) from `cbc_cannon_mount`.
  - Reads live ammo counts from `createbigcannons:autocannon_ammo_container` (`list()`, `size: 2`).
  - Enforces **Master Safe / Kill-Switch / ROE Mode** around native targeting via redstone (`redstone_relay` / Fire Controller inhibit), `create_radar:auto_pitch_controller.stopAuto()`, and/or swapping pre-configured Create filter items in/out of `create_radar:network_filterer_block_entity` (`size: 3`, `pushItems`/`pullItems`).

---

## Verified Peripheral Types & Methods (`probe_dump.json`)

### 1. `create_radar:monitor`
Primary radar data feed (aggregates tracks from linked Radar Bearing / Plane Radar / Sonar Radar / Sky Radar Mount).
- **Methods:** `getTracks()`, `getSelectedTrack()`, `getSelectedTrackId()` *(read-only)*
- **Verified Track Schema (`getTracks()`):**
  ```json
  {
    "id": "7e4c0e45-3805-4ef9-87d9-6af7b14d89e6",
    "entityType": "entity.minecraft.chicken",
    "category": "ANIMAL",
    "position": { "x": -16.13, "y": 85.0, "z": -52.12 },
    "velocity": { "x": 0.0, "y": -0.0784, "z": 0.0 },
    "scannedTime": 85531
  }
  ```
- **Observed Nuances:**
  - `id` is the entity's exact **UUID** (matches `player_detector.getPlayerPos(name).uuid`).
  - `category` is **UPPERCASE** (observed: `"ITEM"`, `"ANIMAL"`, `"CONTRAPTION"`; players/mobs/projectiles follow uppercase convention).
  - `entityType` uses translation-key format (`entity.minecraft.*`, `entity.create.*`).
  - Dropped items (`category == "ITEM"`) appear frequently — filter out by default in Radar Ingest (toggleable on MOC).
  - `scannedTime` is an in-world tick counter useful for staleness checks.

### 2. `create_radar:network_filterer_block_entity` (`inventory`)
- **Types:** `create_radar:network_filterer_block_entity`, `inventory`
- **Methods:** `size()` (`3`), `list()`, `getItemDetail(slot)`, `getItemLimit(slot)`, `pushItems(...)`, `pullItems(...)`
- **Use:** Holds up to 3 Create: Radars filter items (Target / Ident filters). CC can inspect active filters or swap pre-configured ROE filter items from an adjacent chest to switch native targeting modes (`SAFE` / `PLAYERS_ONLY` / `ALL_HOSTILES`).

### 3. `create_radar:auto_yaw_controller` & `create_radar:auto_pitch_controller`
- **`create_radar:auto_yaw_controller`:** `getAngle()`, `setAngle(deg)`
- **`create_radar:auto_pitch_controller`:** `getAngle()`, `setAngle(deg)`, `stopAuto()`
- **Use:** Telemetry (`getAngle()`) and safety stop (`stopAuto()`). Native Create: Radars drives angles during normal operation.

### 4. `cbc_cannon_mount` (Create Big Cannons)
- **Methods:** `assemble()`, `disassemble()`, `fire()`, `getDirection()`, `getPitch()`, `getX()`, `getY()`, `getYaw()`, `getZ()`, `isRunning()`, `setPitch(deg)`, `setYaw(deg)`
- **Use:** Automatic turret world-coordinate discovery (`getX/Y/Z()`), live azimuth/elevation (`getYaw/getPitch()`), and operational state (`isRunning()`).

### 5. `createbigcannons:autocannon_ammo_container` (`inventory`)
- **Types:** `createbigcannons:autocannon_ammo_container`, `inventory`
- **Methods:** `size()` (`2`), `list()`, `getItemDetail(slot)`, `getItemLimit(slot)`, `pushItems(...)`, `pullItems(...)`
- **Use:** Live ammo counts, ammo type display, and `LOW_AMMO` / `EMPTY` alerts on the MOC.
