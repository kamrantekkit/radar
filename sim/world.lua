-- sim/world.lua
-- Deterministic entity & scenario simulator for local CraftOS-PC testing.
-- Aligned to verified Create: Radars v5.1.3 & Advanced Peripherals 1.21 schemas.

local M = {}

local function dist3(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    local dz = a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function M.new(opts)
    opts = opts or {}
    local self = {
        radarPos = opts.radarPos or { x = 0, y = 64, z = 0 },
        maxRange = opts.maxRange or 150,
        time = 0,
        baseTick = opts.baseTick or 85000,
        entities = {},
        knownPortals = opts.knownPortals or {
            { name = "Nether Portal", pos = { x = 15, y = 64, z = -20 }, radius = 6 },
        },
    }

    function self:getTick()
        return self.baseTick + math.floor(self.time * 20)
    end

    function self:addEntity(spec)
        local e = {
            id = spec.id, -- real UUID string
            name = spec.name,
            category = spec.category or "MOB", -- UPPERCASE: PLAYER | MOB | ANIMAL | ITEM | CONTRAPTION
            entityType = spec.entityType or "entity.minecraft.player",
            pos = { x = spec.pos.x, y = spec.pos.y, z = spec.pos.z },
            vel = {
                x = (spec.vel and spec.vel.x) or 0,
                y = (spec.vel and spec.vel.y) or 0,
                z = (spec.vel and spec.vel.z) or 0,
            },
            health = spec.health or 20,
            maxHealth = spec.maxHealth or 20,
            spawnAt = spec.spawnAt or 0,
            despawnAt = spec.despawnAt,
            dropoutStart = spec.dropoutStart,
            dropoutEnd = spec.dropoutEnd,
            orbit = spec.orbit, -- optional { cx, cz, radius, speed }
        }
        table.insert(self.entities, e)
        return e
    end

    function self:isActive(e)
        if self.time < e.spawnAt then
            return false
        end
        if e.despawnAt and self.time >= e.despawnAt then
            return false
        end
        return true
    end

    function self:isRadarVisible(e)
        if not self:isActive(e) then
            return false
        end
        if e.dropoutStart and e.dropoutEnd and self.time >= e.dropoutStart and self.time < e.dropoutEnd then
            return false
        end
        return dist3(e.pos, self.radarPos) <= (self.maxRange + 10)
    end

    function self:step(dt)
        self.time = self.time + dt
        for _, e in ipairs(self.entities) do
            if self:isActive(e) then
                if e.orbit then
                    local angle = self.time * e.orbit.speed
                    local nx = e.orbit.cx + math.cos(angle) * e.orbit.radius
                    local nz = e.orbit.cz + math.sin(angle) * e.orbit.radius
                    e.vel.x = (nx - e.pos.x) / math.max(dt, 0.001)
                    e.vel.z = (nz - e.pos.z) / math.max(dt, 0.001)
                    e.pos.x = nx
                    e.pos.z = nz
                else
                    e.pos.x = e.pos.x + e.vel.x * dt
                    e.pos.y = e.pos.y + e.vel.y * dt
                    e.pos.z = e.pos.z + e.vel.z * dt
                end
            end
        end
    end

    return self
end

function M.createDefaultScenario()
    local world = M.new({
        radarPos = { x = 0, y = 64, z = 0 },
        maxRange = 150,
    })

    -- 1. Trusted player patrolling near base center
    world:addEntity({
        id = "d1d00fb5-ab98-4a2f-a0fd-25d0a1fc0ad0",
        name = "kamrantekkit",
        category = "PLAYER",
        entityType = "entity.minecraft.player",
        pos = { x = 12, y = 64, z = 0 },
        health = 20,
        maxHealth = 20,
        orbit = { cx = 0, cz = 0, radius = 12, speed = 0.4 },
    })

    -- 2. Untrusted intruder walking in from the outer perimeter (with brief 0.5s sweep dropout)
    world:addEntity({
        id = "11111111-2222-4333-8444-555555555501",
        name = "Bandit_Walk",
        category = "PLAYER",
        entityType = "entity.minecraft.player",
        pos = { x = 146, y = 64, z = 12 },
        vel = { x = -4.0, y = 0, z = -0.3 },
        health = 18,
        maxHealth = 20,
        spawnAt = 0.5,
        dropoutStart = 3.0,
        dropoutEnd = 3.5,
    })

    -- 3. Untrusted intruder teleporting inside the perimeter at t = 4.0s
    world:addEntity({
        id = "11111111-2222-4333-8444-555555555502",
        name = "Bandit_TP",
        category = "PLAYER",
        entityType = "entity.minecraft.player",
        pos = { x = -28, y = 66, z = 22 },
        vel = { x = 2.0, y = 0, z = -1.5 },
        health = 20,
        maxHealth = 20,
        spawnAt = 4.0,
    })

    -- 4. Player arriving via configured Nether Portal at t = 6.0s
    world:addEntity({
        id = "11111111-2222-4333-8444-555555555503",
        name = "Alex_Portal",
        category = "PLAYER",
        entityType = "entity.minecraft.player",
        pos = { x = 16, y = 64, z = -19 },
        vel = { x = -1.2, y = 0, z = 1.0 },
        health = 20,
        maxHealth = 20,
        spawnAt = 6.0,
    })

    -- 5. Hostile mob flying overhead
    world:addEntity({
        id = "22222222-3333-4444-8555-666666666601",
        name = nil,
        category = "MOB",
        entityType = "entity.minecraft.phantom",
        pos = { x = 70, y = 96, z = -45 },
        vel = { x = -3.0, y = -0.2, z = 2.0 },
        spawnAt = 1.0,
    })

    -- 6. Dropped item clutter (verified in probe_dump.json — should be filtered by default)
    world:addEntity({
        id = "7e4c0e45-3805-4ef9-87d9-6af7b14d89e6",
        name = nil,
        category = "ITEM",
        entityType = "entity.minecraft.item",
        pos = { x = -20, y = 64, z = -10 },
        vel = { x = 0, y = 0, z = 0 },
        spawnAt = 0,
    })

    return world
end

return M
