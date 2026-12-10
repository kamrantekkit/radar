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

## Current Status (All Stages 0–5 Complete!)
- **Completed (Stage 0):** Repo scaffolding, GitHub installer (`tools/install.lua` defaulting to `kamrantekkit/radar` on `master`, `manifest.json`), Stage 0 probe (`tools/probe.lua`), **verified in-game `probe_dump.json`**, updated mod docs (`docs/mods/`), and CraftOS-PC simulator (`sim/` + `tools/test.ps1`).
- **Completed (Stage 1):** Built and unit-tested `common/protocol.lua` (with `groupId`, `LOCK_TARGET`, `SET_LOCKDOWN`), `common/config.lua`, `common/math3d.lua`, and `common/net.lua` (`Watchdog` + pure Lua 5.2 keyed packet signing & replay protection via `.net_secret.json` or local config `netKey`) in CraftOS-PC (`sim/test_stage1.lua`).
- **Completed (Stage 2):** Built and integration-tested `radar/entry_store.lua`, `radar/tracker.lua` (UUID fusion, live HP, hysteresis, `PERIMETER`/`PORTAL`/`TELEPORT`), and `radar/startup.lua` in CraftOS-PC (`sim/test_stage2.lua`).
- **Completed (Stage 3):** Built and tested `turret/safety.lua`, `turret/hardware.lua`, and `turret/startup.lua` in CraftOS-PC (`sim/test_stage3.lua`).
- **Completed (Stage 4):** Built and tested the 3-screen military C2 MOC (`moc/state.lua`, `moc/ui_util.lua`, `moc/view_radar.lua`, `moc/view_contacts.lua`, `moc/view_weapons.lua`, `moc/startup.lua`) with interactive tap-to-assign monitor wizard, split-pane/expand ultra-wide radar, tap-entity-to-target, cross-radar `HANDOFF` suppression, toggleable `AUTO-JUMP`, and left/right Weapons console (`sim/test_stage4.lua`).
- **Completed (Stage 5):** Built and tested `moc/chat_alerts.lua` (`chat_box` Toast popups + authorized `$moc` chat commands), `moc/lockdown.lua` (`redstone_relay` sirens & Create blast doors), and `pocket/` wireless Ender-Modem Pocket Computer C2 Remote (`pocket` role in `manifest.json`, `sim/test_stage5.lua`).
