# Create: Radars (`v5.1.3`, MC 1.21) — Integration Context

- **Repository:** https://github.com/Arsenalists-of-Create/Create-Radar
- **Status:** ⚠️ Exact peripheral names & return schemas for `v5.1.3` should be **verified in-game** with `tools/probe.lua` and pasted into the "Verified Probe Output" section below.

## Known Architecture & Components
- **Radar Bearing / Plane Radar** — multiblock radar assembly that sweeps and tracks entities, players, contraptions, and ships.
- **Radar Monitor / Receiver** — displays tracks in-world; can also expose selected track info depending on version.
- **Weapon / Turret Controllers** — blocks such as **Auto Yaw Controller**, **Auto Pitch Controller**, and **Fire Controller** (often paired with *Create Big Cannons* mounts or custom turret assemblies).

## Expected Peripheral Methods (To Verify via `tools/probe.lua`)
- `getTracks()` — returns an array/table of currently tracked contacts.
  - Typical fields per track:
    - `id` (unique entity/track identifier — used for entry-point & teleport tracking)
    - `position` (`{ x, y, z }`)
    - `velocity` (`{ x, y, z }` or `{ vx, vy, vz }`)
    - `category` / `type` (e.g., player, mob, projectile, contraption, ship)
- `getRange()` / `getRotation()` / `getSelectedTrack()` (availability depends on block type and version).
- Weapon controllers: `setTarget(x, y, z)` or angle setters (`setYaw`, `setPitch`, `fire`) — verify exact names via probe.

## Known Caveats from GitHub Issues
1. **`getTracks()` Range Filtering:** In some versions, `getTracks()` may occasionally include tracks outside the nominal radar radius. Always compute `dist = distance(track.pos, radarPos)` in our ingest layer and apply our own configured `maxRange` / `edgeBuffer`.
2. **Valkyrien Skies / Sublevels:** If the radar is mounted on a moving ship/sublevel, coordinate frames may differ from world space. For a stationary base radar, world coordinates are standard.
3. **Track Persistence:** Brief sweep dropouts can cause a track to disappear for 1–2 polls. Our Radar Ingest node should keep a short `lostGraceSeconds` cache (e.g., 3–5s) before treating a returning ID as a brand-new entry point.

---

## Target Handoff Strategy (Decided: Native Targeting)
**Architecture Decision:** Let **Create: Radars' native weapon network** handle continuous aiming, tracking, and ballistics at 20 TPS. CC: Tweaked focuses on wide-area data ingestion, player fusion, entry-point/teleport tracking, high-level target handoff/automation, safety interlocks, and MOC visualization.

When running `tools/probe.lua`, attach wired modems to **all** Create: Radars blocks (Radar Bearing, Radar Monitor, Network Filterer / Data Link, Auto Yaw/Pitch/Fire Controllers) so we can wire directly into the highest native control hook `v5.1.3` exposes (e.g., track-ID lock, coordinate handoff, or redstone fire-enable).

## Verified Probe Output (`v5.1.3`)
> Run `tools/probe.lua` on your Radar and Turret computers and paste the dumped peripheral names, methods, and sample `getTracks()` JSON here.

*(Pending Stage 0 probe)*
