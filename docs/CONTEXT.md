# Project Context

## Overview
This project is a distributed base-defense and situational-awareness system for **Minecraft 1.21** using **CC: Tweaked**, **Create: Radars v5.1.3**, and **Advanced Peripherals**.

It ingests live radar tracks across the area, fuses them with player detection against a trusted whitelist, flags **initial entry points** (specifically highlighting interior pop-ins / teleports vs. perimeter crossings), automates high-level target handoff & safety interlocks while **letting Create: Radars' native weapon network handle continuous aiming/ballistics**, and presents a wide-area tactical view on a **Main Operations Centre (MOC)** console.

---

## System Topology

```text
  [Group: main_base]                [Group: outpost_north]
   Radars (Ground/Sky/Sonar)         Outpost Radar(s) (Ender Modem)
   (Wired Modem)                     + Outpost Turrets
               │                                    │
               ▼                                    ▼
       ┌───────────────────────────────────────────────────┐
       │  Radar Ingest Node(s) — grouped by groupId        │
       │  - Track lifecycle & hysteresis                   │
       │  - Entry/TP detect & persistent entry_history     │
       │  - Exact UUID player_detector fusion              │
       └─────────────────────────┬─────────────────────────┘
                                 │  rednet (RADAR_FRAME / ENTRY_EVENT)
                        ┌────────┴────────┐
                        ▼                 ▼
┌──────────────────────────────┐ ┌─────────────────────────┐
│  MOC Console (moc/)          │ │  Turret Controller(s)   │
│  - Group / Single / ALL view │◄┤  (turret/, per groupId) │
│  - 2D map pan/zoom + follow  │ │  - Native radar wrapper │
│  - Toggleable alert auto-jump│ │  - ROE filter swapping  │
│  - Stored entry inspector    │ │  - Safe/FF interlocks   │
│  - Entity list + live HP     │ │  - Ammo/state telemetry │
│  - Group Weapons/Ammo & cmds ├►│  - Watchdog hold-fire   │
└──────────────────────────────┘ └─────────────────────────┘
      rednet (MOC_CMD / TURRET_STATUS)
```

---

## Mod Stack & Integration References

Detailed API notes, 1.21 breaking changes, and verified in-game probe outputs live in `docs/mods/`:

- **CC: Tweaked (1.21):** [docs/mods/cc-tweaked-1.21.md](mods/cc-tweaked-1.21.md)
- **Create: Radars (`v5.1.3`):** [docs/mods/create-radars-5.1.3.md](mods/create-radars-5.1.3.md)
- **Advanced Peripherals (`1.21+`):** [docs/mods/advanced-peripherals-1.21.md](mods/advanced-peripherals-1.21.md)

---

## Development & Deployment Workflow
- **Local Development:** VS Code + LuaLS (`.luarc.json`) + **CraftOS-PC** (`C:\Program Files\CraftOS-PC\CraftOS-PC_console.exe`) for running the local simulator (`sim/`) without launching Minecraft.
- **Local Verification:** Run `powershell -ExecutionPolicy Bypass -File ".\tools\test.ps1"` to execute `sim/run_sim.lua` headlessly in CraftOS-PC (tests mock radar/player_detector/turret/ammo + `tools/probe.lua` smoke test).
- **In-Game Deployment:** Source code is hosted on GitHub. Each in-game computer installs its role once via `tools/install.lua` (reading `manifest.json`) and self-updates thereafter by running `update`.

---

## Current Status (Stage 3 Complete → Ready for Stage 4)
- **Completed (Stage 0):** Repo scaffolding, GitHub installer (`tools/install.lua` defaulting to `kamrantekkit/radar` on `master`, `manifest.json`), Stage 0 probe (`tools/probe.lua`), **verified in-game `probe_dump.json`**, updated mod docs (`docs/mods/`), and CraftOS-PC simulator (`sim/` + `tools/test.ps1`).
- **Completed (Stage 1):** Built and unit-tested `common/protocol.lua` (with `groupId` site grouping), `common/config.lua`, `common/math3d.lua`, and `common/net.lua` (`Watchdog`) in CraftOS-PC (`sim/test_stage1.lua`).
- **Completed (Stage 2):** Built and integration-tested `radar/entry_store.lua` (`entry_history.json` persistence), `radar/tracker.lua` (exact UUID `player_detector` fusion, live HP, `ITEM` filtering, dropout hysteresis, `PERIMETER`/`PORTAL`/`TELEPORT` classification), and `radar/startup.lua` in CraftOS-PC (`sim/test_stage2.lua`).
- **Completed (Stage 3):** Built and tested `turret/safety.lua` (kill-switch, master safe/ROE, >2s radar watchdog, ammo empty/low, TELEPORT priority, no-fire zones, friendly-fire guard), `turret/hardware.lua` (`cbc_cannon_mount`, `autocannon_ammo_container`, `network_filterer` ROE swap, `auto_pitch.stopAuto()`, `redstone_relay`), and `turret/startup.lua` (per-`groupId` subscription + terminate fail-safe) in CraftOS-PC (`sim/test_stage3.lua`); synced `manifest.json`.
- **Next Up (Stage 4):** Build `moc/` Main Operations Centre (group/single/ALL radar fusion, 2D top-down camera with arrow pan/zoom, toggleable auto-jump, `[FOLLOW]`, selectable stored entry-point inspector, live contacts/HP list, and per-group weapons/ammo dashboard).
