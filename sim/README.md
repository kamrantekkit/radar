# CraftOS-PC Local Simulator (`sim/`)

This folder provides deterministic mock peripherals so we can test the **Radar Ingest**, **Turret Controller**, and **MOC UI** locally in CraftOS-PC without launching Minecraft.

## Files
- `world.lua` — Deterministic entity & scenario engine (includes a trusted player, a perimeter walker with a brief sweep dropout, an interior teleport intruder, a Nether Portal arrival, and a flying phantom).
- `mock_radar.lua` — Mock Create: Radars `v5.1.3` peripheral (`getTracks`, `getRange`, `getRotation`, `getSelectedTrack`, `isRunning`).
- `mock_player_detector.lua` — Mock Advanced Peripherals `1.21` `player_detector` (`getOnlinePlayers`, `getPlayersInRange`, `getPlayerPos`).
- `mock_turret.lua` — Mock turret controller + standard CC `inventory` ammo chest.
- `run_sim.lua` — Verification runner that steps the scenario and tests `tools/probe.lua` against the mocks.

## Running Locally
In CraftOS-PC (with this repo mounted as the computer's root or `/radar`):

```sh
sim/run_sim.lua
```

Once you capture a real in-game `probe_dump.json` from Create: Radars v5.1.3, we'll align `sim/mock_radar.lua` and `sim/mock_turret.lua` to match the exact field names 1:1.
