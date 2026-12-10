-- radar/entry_store.lua
-- Persistent rolling store of initial radar entry points (entry_history.json).
-- Survives computer reboots so the MOC can inspect historical entry points even after
-- contacts leave radar range.

local Config = require("common.config")

local M = {}

function M.new(opts)
    opts = opts or {}
    local self = {
        path = opts.path or "entry_history.json",
        maxEntries = opts.maxEntries or 200,
        entries = {},
        nextSeq = 1,
    }

    function self:load()
        local data, existed = Config.load(self.path, { nextSeq = 1, entries = {} })
        if existed and type(data.entries) == "table" then
            self.entries = data.entries
            self.nextSeq = tonumber(data.nextSeq) or (#self.entries + 1)
        else
            self.entries = {}
            self.nextSeq = 1
        end
        return self.entries
    end

    function self:save()
        return Config.save(self.path, {
            nextSeq = self.nextSeq,
            entries = self.entries,
        })
    end

    --- Append a new entry record, enforce rolling cap, and persist to disk.
    function self:add(record)
        local seq = self.nextSeq
        self.nextSeq = seq + 1

        local entry = {
            entryId = record.entryId or string.format("%s_%d", tostring(record.radarId or "radar"), seq),
            trackId = record.trackId,
            radarId = record.radarId,
            groupId = record.groupId,
            name = record.name,
            entityType = record.entityType,
            category = record.category,
            pos = {
                x = record.pos.x,
                y = record.pos.y,
                z = record.pos.z,
            },
            dist = record.dist,
            time = record.time,
            entryClass = record.entryClass,
            portalName = record.portalName,
            trusted = record.trusted == true,
        }

        -- Store newest first for fast MOC display
        table.insert(self.entries, 1, entry)
        while #self.entries > self.maxEntries do
            table.remove(self.entries)
        end

        self:save()
        return entry
    end

    function self:getAll()
        return self.entries
    end

    function self:getRecent(limit)
        local n = math.min(limit or #self.entries, #self.entries)
        local out = {}
        for i = 1, n do
            out[i] = self.entries[i]
        end
        return out
    end

    function self:dismiss(entryId)
        for i, e in ipairs(self.entries) do
            if e.entryId == entryId then
                table.remove(self.entries, i)
                self:save()
                return true
            end
        end
        return false
    end

    function self:clear()
        self.entries = {}
        self:save()
    end

    self:load()
    return self
end

return M
