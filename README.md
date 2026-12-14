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
| **MOC** | `moc/` | Main Operations Centre 3-screen military C2 console: ultra-wide split/expand radar map, contacts/entry inspector, weapons/ammo dashboard, `chat_box` Toasts & `$moc` commands, and `redstone_relay` base lockdown. |
| **Pocket Remote** | `pocket/` | Wireless Ender-Modem Pocket Computer handheld C2 remote (alerts, arm/safe, ROE, lockdown, trust, E-STOP). |
| **Common** | `common/` | Shared protocol definitions, config loader, math/vector helpers, and logger. |
| **Simulator** | `sim/` | Mock Create: Radars & Advanced Peripherals harness for local testing in CraftOS-PC. |
| **Tools** | `tools/` | GitHub installer/updater (`install.lua`) and Stage 0 hardware probe (`probe.lua`). |
| **Docs** | `docs/` | Multi-stage plan (`PLAN.md`), system context (`CONTEXT.md`), and mod integration notes (`docs/mods/`). |

## Installing / Updating In-Game (GitHub)

Run this single command on **any** computer to launch the interactive **Terminal GUI Installer**:

```sh
wget run https://raw.githubusercontent.com/kamrantekkit/radar/master/tools/install.lua
```

- Use **Up/Down + Enter** (or mouse click/scroll) to pick a role (`moc`, `radar`, `turret`, `pocket`, or `probe`).
- Automatically installs `<role>/startup.lua` as `/startup.lua` so the node starts on boot.
- Press **`[S]`** to set, confirm, or clear your shared **Network Password** (`.net_secret.json`, never committed to GitHub), or override anytime via `"netKey"` in each node's local config (`radar_config.json`, `turret_config.json`, `moc_config.json`, `pocket_config.json`).
- Press **`[R]`** to change the GitHub repo or branch on the fly.
- After the first install:
  - Run **`update`** to pull the latest files for that computer's saved role.
  - Run **`update --gui`** to reopen the Terminal GUI anytime to switch roles, repo/branch, or network secret.

*(Prefer direct CLI install? Pass the role directly: `wget run https://raw.githubusercontent.com/kamrantekkit/radar/master/tools/install.lua <role> [--key <secret>]`)*
