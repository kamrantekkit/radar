?# AGENTS.md — Project Guide for AI Assistants

This repository contains a multi-computer **Radar Surveillance, Intrusion/Teleport Detection, and Automated Turret Defense System** built for **Minecraft 1.21** using **CC: Tweaked**, **Create: Radars v5.1.3**, and **Advanced Peripherals**.

---

## 1. Target Platform & Mod Stack
- **Minecraft:** `1.21`
- **CC: Tweaked (ComputerCraft):** Lua **5.2** runtime (Cobalt VM). Do **not** use Lua 5.3+ features (e.g., bitwise operators `&`, `|`, `~`, `//` integer division) — use `bit32` and `math.floor()` instead.
- **Create: Radars:** `v5.1.3` (`Arsenalists-of-Create/Create-Radar`)
- **Advanced Peripherals:** `1.21+` (`IntelligenceModding/AdvancedPeripherals`)
  - **1.21 Breaking Changes to Always Respect:**
    - Peripheral types are **`snake_case`** (`player_detector`, `chat_box`, `block_reader`, `inventory_manager`), not camelCase.
    - `redstoneIntegrator` was **removed** in `1.21.1-0.7.50b`; use CC: Tweaked's native **`redstone_relay`** instead.

---

## 2. Repository Layout
```text
radar/
├── AGENTS.md           # This file — agent instructions & conventions
├── README.md           # Quick-start & GitHub install instructions
├── manifest.json       # Role-to-file mapping consumed by tools/install.lua
├── .luarc.json         # LuaLS config (Lua 5.2 + CC: Tweaked globals)
├── common/             # Shared libraries (protocol, config, math, logger)
├── radar/              # Radar Ingest node (Create: Radars + player_detector)
├── turret/             # Turret Controller node (aiming, fire control, safety, ammo)
├── moc/                # Main Operations Centre (radar display, contacts, weapons UI)
├── sim/                # CraftOS-PC local simulator & mock peripherals
├── tools/              # GitHub installer (install.lua) & Stage 0 probe (probe.lua)
└── docs/
    ├── PLAN.md         # Multi-stage implementation plan & requirements checklist
    ├── CONTEXT.md      # System architecture, topology, and design context
    └── mods/           # Mod-specific CC: Tweaked integration references & probe dumps
```

---

## 3. Core Architectural Rules
1. **Strict Role Separation:**
   - **Radar Ingest (`radar/`)** owns sensor polling, player identity fusion, track lifecycle, and **initial entry-point / teleport detection**.
   - **Turret Controller (`turret/`)** owns high-level target selection & automation handoff to **Create: Radars' native weapon network** (which handles continuous aiming/ballistics), ammo/weapon telemetry, and **safety interlocks** (trusted whitelist, no-fire zones, friendly-fire guard, watchdog hold-fire).
   - **MOC (`moc/`)** owns visualization, intrusion logs, and operator commands (`MOC_CMD`). UI rendering must never block radar polling or turret fire control.
2. **Safety First (Fail-Safe Default):**
   - If radar heartbeats stop (>2s), turrets **must** immediately hold fire.
   - Untrusted-only engagement: never engage a player on the trusted whitelist, and never fire if a trusted player is near the line of fire.
   - Always support a physical redstone kill-switch (`redstone_relay` or local redstone input) that overrides software arming.
3. **Keep `manifest.json` in Sync:**
   - Whenever adding or renaming any Lua file used in-game, update `manifest.json` so `tools/install.lua` and `update` pull it automatically.
4. **Verify Before Assuming Mod APIs:**
   - Check `docs/mods/create-radars-5.1.3.md` for verified Stage 0 `probe_dump.json` method names and track fields before writing hardware-facing calls.
5. **Local Testing with CraftOS-PC:**
   - Build and test protocol logic, entry-point classification, aiming math, and MOC rendering inside `sim/` using **CraftOS-PC** (`powershell -ExecutionPolicy Bypass -File ".\tools\test.ps1"`) before deploying to Minecraft.
6. **Keep Context & Plan Docs Up to Date:**
   - After completing any milestone, adding modules/tools, or capturing new hardware probe data, immediately update `docs/CONTEXT.md`, `docs/PLAN.md` (including its Progress Tracker), and `docs/mods/` so context never goes stale.
7. **Conventional Commits:**
   - Commit logical units of work using **Conventional Commits** (`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`, `test:`, with optional scope like `feat(sim):`, `docs(plan):`).

---

## 4. Coding Conventions (CC: Tweaked Lua 5.2)
- Use `local` everywhere; avoid leaking globals.
- Keep modules pure and testable (`common/` modules should not hard-depend on live peripherals so CraftOS-PC tests can import them directly).
- Wrap all external peripheral calls (`radar.*`, `player_detector.*`, turret controllers) in `pcall` so a broken cable or unloaded chunk degrades gracefully instead of crashing a node.
- Use `window.create()` double-buffering on MOC monitors (`win.setVisible(false)` → draw → `win.setVisible(true)`) to prevent flicker.
- Use `parallel.waitForAny()` for concurrent loops (e.g., network listener + poll loop + UI touch handler).

---

## 5. Current Project Status & What Is Required Next
See `docs/PLAN.md` and `docs/CONTEXT.md` for full status. **All Stages (0–5) are Complete**:
- **Verified in-game (`probe_dump.json`):** `create_radar:monitor`, `create_radar:network_filterer_block_entity` (`inventory`, size 3), `create_radar:auto_yaw_controller`, `create_radar:auto_pitch_controller` (`stopAuto`), `cbc_cannon_mount` (`getX/Y/Z`, `getYaw/Pitch`, `isRunning`), `createbigcannons:autocannon_ammo_container` (`inventory`, size 2), `player_detector` (`uuid` + `health`/`maxHealth`), `chat_box` (Toast popups), `block_reader`.
- **Architecture Locked:** Purely native Create: Radars turret targeting wrapped with CC safety/ROE/telemetry, grouped by `groupId` (`main_base`, `outpost_north`, etc.), protected by keyed Lua 5.2 packet signing + replay protection (`.net_secret.json` / `netKey`).
- **Built & Verified in CraftOS-PC:** `common/` (`test_stage1.lua`), `radar/` (`test_stage2.lua`), `turret/` (`test_stage3.lua`), `moc/` (`test_stage4.lua` — 3-screen military C2 UI + setup wizard), and Stage 5 upgrades (`test_stage5.lua` — `chat_box` Toasts & `$moc` commands, `redstone_relay` base lockdown, and `pocket/` wireless handheld C2 remote).
