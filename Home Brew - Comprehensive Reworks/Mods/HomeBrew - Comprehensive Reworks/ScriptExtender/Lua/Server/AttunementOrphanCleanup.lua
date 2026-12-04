-- HomeBrew: restore attunement capacity by removing orphaned equipment statuses.
-- Server-only, event-driven. No polling, no manually adjusted action resources.
-- Only runs for party characters, and only after the ENTIRE equipped loadout
-- is proven to contain no items above Common rarity.

local STATUSES = {
    'ATTUNEMENT1', 'ATTUNEMENT2', 'ATTUNEMENT3', 'ATTUNEMENT4',
    'GREATER_ATTUNEMENT',
}

-- BG3 GetEquippedItem slot names (including both weapon sets and camp gear).
local SLOTS = {
    'Helmet', 'Breast', 'Cloak', 'Gloves', 'Boots', 'Amulet',
    'Ring', 'Ring2', 'Underwear', 'VanityBody', 'VanityBoots',
    'Melee Main Weapon', 'Melee Offhand Weapon',
    'Ranged Main Weapon', 'Ranged Offhand Weapon',
}

local session = 0
local queued = {}
local warned = {}
local loadSeedQueued = false

local function warnOnce(key, message)
    if warned[key] then return end
    warned[key] = true
    if Ext.Utils and Ext.Utils.Print then
        Ext.Utils.Print('[HB Attunement Cleanup] ' .. message)
    end
end

local function call(fn, ...)
    if not fn then return nil, false end
    local ok, result = pcall(fn, ...)
    return result, ok
end

local function read(obj, field)
    if not obj then return nil end
    local ok, value = pcall(function() return obj[field] end)
    if ok then return value end
    return nil
end

local function isPartyMember(actor)
    local yes, ok = call(Osi.IsPartyMember, actor, 1)
    return ok and (yes == 1 or yes == true)
end

local function hasStatuses(actor)
    local found = {}
    for _, status in ipairs(STATUSES) do
        local yes, ok = call(Osi.HasActiveStatus, actor, status)
        if not ok then
            warnOnce('status_query', 'Status lookup failed; leaving statuses untouched.')
            return nil
        end
        if yes == 1 or yes == true then found[#found + 1] = status end
    end
    return found
end

-- A stat lookup must be authoritative: missing or unfamiliar rarity is NOT Common.
-- This protects magical/modded equipment whose statistics are unavailable.
local function isCommonItem(item)
    local name, okName = call(Osi.GetStatString, item)
    if not okName or type(name) ~= 'string' or name == '' then
        -- SE entity stats are a secondary source if Osiris cannot resolve it.
        local entity, got = call(Ext.Entity.Get, item)
        if got and entity then
            local data = read(entity, 'Data')
            name = read(data, 'StatsId')
            if not name or tostring(name) == '' then
                name = read(read(entity, 'Stats'), 'Name')
            end
        end
    end
    if not name or tostring(name) == '' then
        warnOnce('stat_missing', 'Equipped item has no readable stats; cleanup safely skipped.')
        return false
    end
    local stat, okStat = call(Ext.Stats.Get, tostring(name))
    if not okStat or not stat then
        warnOnce('stat_unresolved', 'An equipped item stat could not be resolved; cleanup safely skipped.')
        return false
    end
    local rarity = read(stat, 'Rarity')
    if rarity == nil then
        warnOnce('rarity_missing', 'Equipped item has no readable rarity; cleanup safely skipped.')
        return false
    end
    local value = tostring(rarity):lower():gsub('[%s_%-]', '')
    -- Numeric zero is the BG3 Common tier, on runtimes exposing the enum by ID.
    if value == 'common' or value == '0' then return true end
    -- Uncommon/Rare/VeryRare/Legendary, plus unknown tiers, all block cleanup.
    return false
end

local function hasNoMagicEquipment(actor)
    for _, slot in ipairs(SLOTS) do
        local item, ok = call(Osi.GetEquippedItem, actor, slot)
        if not ok then
            warnOnce('slot_' .. slot, 'Unable to inspect equipment slot ' .. slot .. '; cleanup skipped.')
            return false
        end
        if item ~= nil and tostring(item) ~= '' and tostring(item) ~= 'NULL_00000000-0000-0000-0000-000000000000' then
            if not isCommonItem(item) then return false end
        end
    end
    return true
end

local function cleanup(actor)
    if not isPartyMember(actor) then return end
    -- Avoid fifteen item queries entirely when no correction is necessary.
    local present = hasStatuses(actor)
    if not present or #present == 0 then return end
    if not hasNoMagicEquipment(actor) then return end

    -- Recheck each status before removal. These use ActionResource boosts, so
    -- removing the status reverses its boost without manually editing resources.
    for _, status in ipairs(present) do
        local yes, valid = call(Osi.HasActiveStatus, actor, status)
        if valid and (yes == 1 or yes == true) then
            local _, removed = call(Osi.RemoveStatus, actor, status)
            if not removed then
                warnOnce('remove_' .. status, 'Unable to remove orphaned status ' .. status .. '.')
            end
        end
    end
end

local function queueActor(actor, delay)
    if type(actor) ~= 'string' or actor == '' then return end
    local state = queued[actor]
    local serial = (state or 0) + 1
    queued[actor] = serial
    local generation = session
    if not Ext.Timer or not Ext.Timer.WaitFor then return end
    local ok = pcall(Ext.Timer.WaitFor, delay or 650, function()
        if session ~= generation or queued[actor] ~= serial then return end
        queued[actor] = nil
        local success, err = pcall(cleanup, actor)
        if not success then
            warnOnce('cleanup_error', 'Cleanup declined after a runtime error: ' .. tostring(err))
        end
    end)
    if not ok then
        queued[actor] = nil
        warnOnce('timer', 'Equipment-settle scheduling unavailable; cleanup skipped.')
    end
end

local function uuid(entity)
    local id = read(read(entity, 'Uuid'), 'EntityUuid')
    return id and tostring(id) or nil
end

local function seedParty()
    local entities, ok = call(Ext.Entity.GetAllEntitiesWithComponent, 'PartyMember')
    if not ok or not entities then return end
    for _, entity in pairs(entities) do
        local id = uuid(entity)
        if id then queueActor(id, 350) end
    end
end

local function scheduleLoadSeed()
    if loadSeedQueued then return end
    loadSeedQueued = true
    local generation = session
    if not Ext.Timer or not Ext.Timer.WaitFor then return end
    pcall(Ext.Timer.WaitFor, 1600, function()
        if generation ~= session then return end
        loadSeedQueued = false
        seedParty()
    end)
end

-- An equip event also pushes a queued inspection back until the loadout is stable.
for _, event in ipairs({'Unequipped', 'Equipped'}) do
    Ext.Osiris.RegisterListener(event, 2, 'after', function(_, actor)
        queueActor(actor, 650)
    end)
end

Ext.Osiris.RegisterListener('CharacterJoinedParty', 1, 'after', function(actor)
    queueActor(actor, 1400)
end)

Ext.Osiris.RegisterListener('SavegameLoaded', 0, 'after', scheduleLoadSeed)

if Ext.Events and Ext.Events.SessionLoading then
    Ext.Events.SessionLoading:Subscribe(function()
        session = session + 1
        queued = {}
        loadSeedQueued = false
        warned = {}
    end)
end
if Ext.Events and Ext.Events.SessionLoaded then
    Ext.Events.SessionLoaded:Subscribe(scheduleLoadSeed)
end
