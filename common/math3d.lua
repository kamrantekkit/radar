-- common/math3d.lua
-- Pure 3D geometry, entry-point classification, and safety-zone helpers (Lua 5.2).

local Protocol = require("common.protocol")

local M = {}

--- Euclidean 3D distance between two {x, y, z} points.
function M.dist3(a, b)
    local dx = (a.x or 0) - (b.x or 0)
    local dy = (a.y or 0) - (b.y or 0)
    local dz = (a.z or 0) - (b.z or 0)
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

--- Horizontal XZ distance between two {x, z} points.
function M.dist2XZ(a, b)
    local dx = (a.x or 0) - (b.x or 0)
    local dz = (a.z or 0) - (b.z or 0)
    return math.sqrt(dx * dx + dz * dz)
end

--- Magnitude of a 3D velocity vector.
function M.speed3(vel)
    if not vel then return 0 end
    local vx = vel.x or 0
    local vy = vel.y or 0
    local vz = vel.z or 0
    return math.sqrt(vx * vx + vy * vy + vz * vz)
end

--- Compass bearing in degrees [0, 360) in Minecraft coords:
--- 0 = North (-Z), 90 = East (+X), 180 = South (+Z), 270 = West (-X).
function M.bearingDeg(fromPos, toPos)
    local dx = (toPos.x or 0) - (fromPos.x or 0)
    local dz = (toPos.z or 0) - (fromPos.z or 0)
    local deg = math.deg(math.atan2(dx, -dz))
    if deg < 0 then
        deg = deg + 360
    end
    return deg
end

--- Check if point `pos` is inside an axis-aligned 3D bounding box { min={x,y,z}, max={x,y,z} }.
function M.isInBox(pos, box)
    if not pos or not box or not box.min or not box.max then
        return false
    end
    local minX = math.min(box.min.x, box.max.x)
    local maxX = math.max(box.min.x, box.max.x)
    local minY = math.min(box.min.y, box.max.y)
    local maxY = math.max(box.min.y, box.max.y)
    local minZ = math.min(box.min.z, box.max.z)
    local maxZ = math.max(box.min.z, box.max.z)

    return pos.x >= minX and pos.x <= maxX
        and pos.y >= minY and pos.y <= maxY
        and pos.z >= minZ and pos.z <= maxZ
end

--- Check if point `pos` is within `radius` blocks of `center`.
function M.isInSphere(pos, center, radius)
    if not pos or not center or not radius then
        return false
    end
    return M.dist3(pos, center) <= radius
end

--- Check if `pos` falls inside any configured no-fire zone (box or sphere).
--- Returns (inZone, zoneName).
function M.isInNoFireZone(pos, zones)
    if not pos or type(zones) ~= "table" then
        return false, nil
    end
    for _, z in ipairs(zones) do
        if z.type == "box" or (z.min and z.max) then
            if M.isInBox(pos, z) then
                return true, z.name or "no_fire_box"
            end
        elseif z.type == "sphere" or (z.center and z.radius) then
            if M.isInSphere(pos, z.center or z.pos, z.radius) then
                return true, z.name or "no_fire_sphere"
            end
        end
    end
    return false, nil
end

--- Friendly-fire proximity guard: returns (isNear, nearestName, nearestDist)
--- if any trusted player position is within `safeRadius` of `targetPos`.
function M.isFriendlyNearTarget(targetPos, trustedPlayers, safeRadius)
    if not targetPos or type(trustedPlayers) ~= "table" then
        return false, nil, nil
    end
    local r = safeRadius or 12
    local bestName = nil
    local bestDist = nil

    for _, p in ipairs(trustedPlayers) do
        if p.pos then
            local d = M.dist3(targetPos, p.pos)
            if d <= r and (not bestDist or d < bestDist) then
                bestDist = d
                bestName = p.name or p.id or "trusted"
            end
        end
    end

    if bestDist ~= nil then
        return true, bestName, bestDist
    end
    return false, nil, nil
end

--- Classify a track's initial entry point as PERIMETER, PORTAL, or TELEPORT.
--- Uses horizontal XZ distance for perimeter check (radars sweep cylindrically/spherically).
--- Returns (entryClass, portalName, distXZ).
function M.classifyEntry(pos, radarPos, maxRange, edgeBuffer, knownPortals)
    local distXZ = M.dist2XZ(pos, radarPos)
    local range = maxRange or 150
    local buffer = edgeBuffer or 15

    -- 1. Check known expected interior entry zones (Nether portals, waystones, spawn)
    if type(knownPortals) == "table" then
        for _, portal in ipairs(knownPortals) do
            local pPos = portal.pos or portal.center
            local pRad = portal.radius or 6
            if pPos and M.dist3(pos, pPos) <= pRad then
                return Protocol.ENTRY_CLASS.PORTAL, portal.name or "Portal", distXZ
            end
        end
    end

    -- 2. Outer perimeter crossing
    if distXZ >= (range - buffer) then
        return Protocol.ENTRY_CLASS.PERIMETER, nil, distXZ
    end

    -- 3. Appeared well inside radar perimeter -> TELEPORT / POP-IN
    return Protocol.ENTRY_CLASS.TELEPORT, nil, distXZ
end

return M
