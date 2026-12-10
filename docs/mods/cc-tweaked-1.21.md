# CC: Tweaked (Minecraft 1.21) — Integration Context

- **Repository:** https://github.com/cc-tweaked/CC-Tweaked
- **Docs:** https://tweaked.cc/
- **Lua Runtime:** Lua 5.2 (Cobalt VM)

## Key APIs Used in This Project

### Networking (`rednet` / `modem`)
- Prefer **Wired Modems** on a shared cable network for low-latency, unlimited-range base networking; use **Ender Modems** for remote turrets, cross-dimension links, or Pocket Computer remotes.
- `rednet.open(side)` / `rednet.broadcast(message, protocol)` / `rednet.send(id, message, protocol)` / `rednet.receive(protocol, timeout)`.
- Always tag messages with a project protocol string (`"moc_radar_v1"`) and include a `seq` / `ts` timestamp so turrets can detect stale data.

### Redstone Relay (`redstone_relay`) — New in 1.21
- CC: Tweaked 1.21 includes a native **Redstone Relay** block (`redstone_relay`), replacing Advanced Peripherals' removed Redstone Integrator.
- Supports `setOutput(side, bool)`, `getInput(side)`, `setAnalogOutput(side, power)`, `getAnalogInput(side)`, and bundled cable methods over wired modem networks.
- Ideal for physical **Master Safe / Kill-Switch** levers, alarm sirens, and Create blast-door lockdowns.

### Monitors (`monitor`)
- Multi-block Advanced Monitors support `monitor_touch` events: `event, side, x, y = os.pullEvent("monitor_touch")`.
- Use `mon.setTextScale(0.5)` for high-resolution tactical radar maps.
- Use `window.create(mon, ...)` and double-buffering (`win.setVisible(false)` → draw → `win.setVisible(true)`) to eliminate flicker on high-refresh radar screens.

### Inventories (`inventory` peripheral)
- Any chest, barrel, or compatible ammo container connected via a Wired Modem exposes `list()`, `size()`, `getItemDetail(slot)`.
- Used by Turret Controllers to count remaining shells/rounds and report `LOW_AMMO` / `EMPTY` to the MOC.

### HTTP (`http`)
- Used by `tools/install.lua` and `update` to pull files from GitHub raw URLs.
- Note: CC: Tweaked blocks `localhost` / private LAN IPs by default unless explicitly allowed in `serverconfig/computercraft-server.toml`. Public `raw.githubusercontent.com` works out of the box when HTTP is enabled.

### CraftOS-PC Local Emulation
- Website: https://www.craftos-pc.cc/
- Supports `periphemu.create(side, type)` for mocking standard peripherals (`monitor`, `modem`, `speaker`, etc.) and custom Lua mock modules in `sim/` for Create: Radars and Advanced Peripherals.
