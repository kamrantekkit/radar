# Multi-Stage Implementation Plan

**Project:** Automated Radar Surveillance & Turret Defense System (CC: Tweaked 1.21 + Create: Radars v5.1.3 + Advanced Peripherals)

## Progress Tracker

| Stage | Focus | Status | Notes |
| :--- | :--- | :--- | :--- |
| **Stage 0** | Hardware Discovery & CraftOS-PC Simulator | 🟢 Complete (4/4) | `probe_dump.json` verified; `docs/mods/` & CraftOS-PC `sim/` aligned to exact v5.1.3 schemas |
| **Stage 1** | Shared Protocol, Config, Net & Zone Math (`common/`) | 🟢 Complete (3/3) | `protocol.lua`, `config.lua`, `math3d.lua`, `net.lua` built & verified in CraftOS-PC |
| **Stage 2** | Radar Ingest, Entry-Point Storage & Teleport Detection (`radar/`) | ⚪ Not Started (0/6) | Depends on Stage 1 (+ Stage 0 probe for real Create: Radars fields) |
| **Stage 3** | Turret Automation, Safety & Telemetry (`turret/`) | ⚪ Not Started (0/4) | Uses native Create: Radars targeting; depends on Stage 0 probe & Stage 1 |
| **Stage 4** | Main Operations Centre UI & Entry-Point Inspector (`moc/`) | ⚪ Not Started (0/4) | Depends on Stages 1–2 (can test in CraftOS-PC `sim/`) |
| **Stage 5** | Optional Upgrades (Chat Box, Pocket Remote, Lockdown, Multi-Radar) | ⚪ Not Started (0/4) | Post-MVP |

---

## Open Configuration Details (Can Be Set Anytime in Stage 1–4)

Stage 0 hardware discovery is complete (`tools/probe_dump.json`). Remaining user preferences to confirm as we build:

1. **Rules of Engagement (ROE) & Trusted List**
   - Initial trusted player usernames (e.g., `kamrantekkit`, plus teammates — editable live on the MOC).
   - Default filter behavior for `ITEM` drops (filtered out by default on MOC, toggleable) and whether `ANIMAL` / `CONTRAPTION` should be shown or muted.
2. **MOC & Network Layout**
   - Number and approximate block dimensions of MOC monitors (single large screen vs. 2–3 dedicated screens).
   - Networking: **Wired Modems** (base LAN), **Ender Modems** (wireless/long-range), or both.
3. **Known Entry Zones (Optional)**
   - Coordinates of any expected interior entry points (e.g., Nether portal, Waystone, spawn/bed room) so the radar distinguishes `PORTAL` from `UNKNOWN TELEPORT`.

---

## Stage 0: Hardware Discovery & Local Simulation Harness
**Goal:** Confirm exact `v5.1.3` peripheral methods and build a local testbed in CraftOS-PC.
- [x] Initialize Git repo, folder scaffold, `.luarc.json`, and `docs/`.
- [x] Create GitHub manifest installer (`tools/install.lua`, `manifest.json`) and hardware probe (`tools/probe.lua`).
- [x] Build `sim/` mock peripherals & CraftOS-PC headless test runner (`tools/test.ps1` → `sim/run_sim.lua`) to simulate walking intruders, portal entries, interior teleports, sweep dropouts, and turret fire/ammo locally.
- [x] Run `tools/probe.lua` in-game on Radar and Turret peripherals, record verified APIs in `docs/mods/`, and align `sim/` mocks to exact `v5.1.3` schemas (`create_radar:monitor`, `cbc_cannon_mount`, `createbigcannons:autocannon_ammo_container`, `create_radar:network_filterer_block_entity`, `player_detector` UUID/HP).

---

## Stage 1: Shared Network Protocol & Core Libraries (`common/`)
**Goal:** Establish a reliable, versioned messaging backbone between all computers.
- [x] Finalize `common/protocol.lua` packet schemas:
  - `RADAR_FRAME`: normalized tracks (`id`, `name`, `category`, `pos`, `vel`, `dist`, `trusted`, `firstSeenPos`, `firstSeenTime`, `entryClass`, `entryId`).
  - `ENTRY_EVENT`: discrete stored entry-point record (`entryId`, `trackId`, `name`, `category`, `pos`, `time`, `entryClass`, `trusted`) so historical entries persist even after contacts leave.
  - `TURRET_STATUS`: per-turret heartbeat (`id`, `pos`, `state`, `yaw`, `pitch`, `targetId`, `ammoCount`, `ammoMax`, `online`).
  - `MOC_CMD`: operator commands (`SET_ROE`, `MASTER_ARM`, `TRUST_ADD`, `TRUST_REMOVE`, `LOCK_TARGET`, `CLEAR_ENTRIES`, `EMERGENCY_STOP`).
- [x] Build `common/config.lua` (JSON config loader/saver with defaults) and `common/net.lua` (auto-open wired/ender modems, send/broadcast helpers, heartbeat watchdog).
- [x] Build `common/math3d.lua` (3D distance, perimeter/portal/teleport zone geometry, and no-fire/friendly-fire proximity checks).

---

## Stage 2: Radar Ingest & Entry-Point Detection (`radar/`)
**Goal:** Single source of truth for spatial tracking, player identity, and teleport detection.
- [ ] Poll Create: Radars peripheral at a steady tick rate (0.1–0.25s) with `pcall` safety.
- [ ] Apply our own distance filter against `radarPos` and `maxRange` (works around known `getTracks()` out-of-range issues).
- [ ] **Track Lifecycle & Hysteresis:** Maintain active tracks + a short `lostGraceSeconds` cache (3–5s) so brief sweep flickers don't spawn false new entries.
- [ ] **Initial Entry-Point Storage & Teleport Classifier:**
  - Record `entryId`, `firstSeenPos`, and `firstSeenTime` on first appearance of a track ID and persist it to disk (`entry_history.json`, rolling history cap) so past entry points survive reboots and track departures.
  - Classify as **`PERIMETER`** if `dist >= maxRange - edgeBuffer`.
  - Classify as **`PORTAL`** if within a configured expected-entry zone.
  - Classify as **`TELEPORT`** if appearing well inside the perimeter (ender pearl, chorus, `/tp`, login, waystone) — flag as high-priority alert.
  - Emit `ENTRY_EVENT` immediately when a new entry is recorded so the MOC stores and indexes it for inspection.
- [ ] **Player Identity Fusion (Exact UUID):** Pair `create_radar:monitor` tracks (`track.id`) with Advanced Peripherals `player_detector` (`getPlayerPos(name).uuid`, plus `health`/`maxHealth`) to attach exact Minecraft usernames, live HP, and evaluate the **Trusted Players** list; filter `ITEM` clutter by default.
- [ ] Broadcast enriched `RADAR_FRAME` packets to MOC and Turret nodes.

---

## Stage 3: Native Turret Wrapper, Safety & Telemetry (`turret/`)
**Goal:** Purely native **Create: Radars** aiming, tracking, and ballistics wrapped with CC safety interlocks, ROE filter control, and weapon/ammo telemetry.
- [ ] Support 1 computer per weapon battery/turret (or 1 Fire Control computer managing multiple networked turrets).
- [ ] **Native Targeting Wrapper & ROE Control:** Let Create: Radars' native weapon network handle continuous targeting; wrap it with CC ROE mode switching (swapping pre-configured Create filter items in/out of `create_radar:network_filterer_block_entity` slots `1..3` + `create_radar:auto_pitch_controller.stopAuto()` / redstone Fire Controller inhibit).
- [ ] **Safety Interlocks:**
  - **Trusted Whitelist & Friendly-Fire / No-Fire Guard:** Hold/inhibit fire via redstone (`redstone_relay`) or `stopAuto()` if a trusted player is in danger or if Master Safe is active.
  - **Watchdog & Physical Kill-Switch:** Auto `HOLD_FIRE` if radar heartbeat times out (>2s) or if physical redstone kill-switch (`redstone_relay` / local input) is active.
- [ ] **Ammo & Weapon Telemetry:** Auto-discover turret world coords (`cbc_cannon_mount.getX/Y/Z()`), live yaw/pitch/running state (`getYaw/getPitch/isRunning`), and live ammo counts (`createbigcannons:autocannon_ammo_container.list()`), broadcasting `TURRET_STATUS` heartbeats to the MOC.

---

## Stage 4: Main Operations Centre (`moc/`)
**Goal:** Responsive, flicker-free touchscreen command center.
- [ ] Double-buffered `window.create()` UI supporting either a single tabbed large monitor or a multi-monitor wall:
  1. **Tactical Radar Screen:** 2D top-down map, range rings, zoom (`1x`/`2x`/`4x`), turret icons, color-coded blips, **`X` entry-point markers**, and toggleable `Entry → Current Pos` vector trails.
  2. **Stored Entry-Point Inspector & Intrusion Log:** Persistent list of stored entry points (both active and historical). Selecting any entry point in the list (or tapping its `X` marker on the map) **highlights its exact `(x, y, z)` location on the radar screen with a crosshair/marker**, shows its detail card (`Who`, `Coords`, `Distance`, `Entry Class`, `Timestamp`, `Active/Departed`), and draws its trail if the contact is still on radar.
  3. **Contacts List:** Live table of all currently detected players/entities with distance, Y-level, trust status, and entry classification (`PERIMETER` / `PORTAL` / `TELEPORT!`).
  4. **Weapons & Ammo Dashboard + Controls:** Per-turret cards (online status, state, locked target, ammo bar/count) plus touch buttons for `MASTER ARM / SAFE`, ROE selector, Trusted List editor, and `Clear/Dismiss Entry Markers`.

---

## Stage 5: Optional Upgrades & Polish
- [ ] **Chat Alerts & Commands (`chat_box`):** Whisper trusted players on intrusion/teleport and accept hidden `$moc` commands (`$moc safe`, `$moc trust <player>`, `$moc status`).
- [ ] **Pocket Computer Remote:** Ender-modem handheld companion for remote alerts, arm/disarm, and temporary whitelisting.
- [ ] **Base Lockdown (`redstone_relay`):** Trigger alarm sirens, warning lights, or Create blast doors on interior teleport detection.
- [ ] **Multi-Radar Sensor Fusion:** Merge multiple radar dishes into one unified world-coordinate map on the MOC.
