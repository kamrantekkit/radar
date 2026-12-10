# Radar & Automated Defense System (CC: Tweaked 1.21)

Multi-computer radar surveillance, entry-point / teleport detection, and automated turret fire-control system for **Minecraft 1.21** using:

- **CC: Tweaked** (ComputerCraft)
- **Create: Radars** `v5.1.3`
- **Advanced Peripherals** `1.21+`

## Architecture

| Node | Folder | Responsibility |
| :--- | :--- | :--- |
| **Radar Ingest** | `radar/` | Polls Create: Radars, fuses player identities via `player_detector`, detects initial entry points & interior teleports, broadcasts `RADAR_FRAME`. |
| **Turret Controller** | `turret/` | Receives radar tracks, filters trusted players, calculates aim/lead, enforces no-fire & friendly-fire interlocks, reports weapon/ammo status. |
| **MOC** | `moc/` | Main Operations Centre touchscreen UI: live radar map with entry-point markers, entity/player list, intrusion log, weapons/ammo dashboard, and master controls. |
| **Common** | `common/` | Shared protocol definitions, config loader, math/vector helpers, and logger. |
| **Simulator** | `sim/` | Mock Create: Radars & Advanced Peripherals harness for local testing in CraftOS-PC. |
| **Tools** | `tools/` | GitHub installer/updater (`install.lua`) and Stage 0 hardware probe (`probe.lua`). |
| **Docs** | `docs/` | Multi-stage plan (`PLAN.md`), system context (`CONTEXT.md`), and mod integration notes (`docs/mods/`). |

## Installing / Updating In-Game (GitHub)

Once this repo is pushed to GitHub, update `REPO_BASE` in `tools/install.lua` (or pass `--repo user/repo` when running):

```sh
wget run https://raw.githubusercontent.com/<USER>/<REPO>/main/tools/install.lua <role>
```

Valid `<role>` values: `radar`, `turret`, `moc`, `probe`.

After the first install, computers can self-update with:

```sh
update
```
