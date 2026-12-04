-- HomeBrew: remove spell effects supplied by dismissed companions.
-- Server only; no recurring timers.
local BREAK = "HB_INTERNAL_CAMP_BREAK_CONCENTRATION"
local known, pending, generation = {}, {}, 0
local warned = {}
local function log(key, message)
    if warned[key] then return end
    warned[key] = true
    if Ext.IO and Ext.IO.SaveFile then
        local path = "HomeBrew/Diagnostics/HB_CampBuffPrevention_Diagnostics.txt"
        local ok, old = pcall(Ext.IO.LoadFile, path)
        pcall(Ext.IO.SaveFile, path, (ok and old or "") .. message .. "\n")
    end
end
local function call(fn, ...)
    local ok, v = pcall(fn, ...)
    if ok then return v end
end
local function read(o, k)
    if o then return call(function() return o[k] end) end
end
local function id(v)
    if not v then return nil end
    local s = tostring(v):lower():match("(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$")
    if s and s ~= "00000000-0000-0000-0000-000000000000" then return s end
end
local function uuid(entity)
    return id(read(read(entity, "Uuid"), "EntityUuid"))
end
local function resolve(handle)
    return uuid(handle) or uuid(call(Ext.Entity.Get, handle))
end
local function member(actor)
    local n = call(Osi.IsPartyMember, actor, 0)
    if n == 1 or n == true then return true end
    if n == 0 or n == false then return false end
end
local function db(name)
    return call(function() return Osi[name]:Get(nil) end)
end
local function party()
    local rows = db("DB_Players")
    if not rows then return nil end
    local out = {}
    for _, row in pairs(rows) do
        local actor = id(row[1])
        if actor and member(actor) == true then out[actor] = true; known[actor] = true end
    end
    return out
end
local function companion(actor)
    if known[actor] then return true end
    for _, name in ipairs({"DB_Origins", "DB_Hirelings_Hired"}) do
        for _, row in pairs(db(name) or {}) do
            if id(row[1]) == actor then return true end
        end
    end
    return false
end
-- A status ID may have multiple instances. Never remove by name unless
-- every instance has a proven matching source. No guessed event-only ownership.
local function scan(target)
    local ent = call(Ext.Entity.Get, target)
    local container = read(read(ent, "StatusContainer"), "Statuses")
    if not container then return nil end
    local groups = {}
    local ok = pcall(function()
        for handle, name in pairs(container) do
            local status = read(handle, "ServerStatus") and handle or Ext.Entity.Get(handle)
            local key = tostring(name)
            local row = groups[key] or {count=0, sources={}, valid=true}
            groups[key] = row
            row.count = row.count + 1
            local server = read(status, "ServerStatus")
            local cause = read(status, "ServerStatusCause")
            local source = id(read(cause, "Cause"))
            local other = resolve(read(read(status, "StatusCause"), "Cause"))
            -- Require an actual spell cast, not a permanent story or equipment status.
            local cast = id(read(server, "SpellCastSourceUuid"))
            if not source or not cast or (other and other ~= source)
                or tostring(read(server, "StatusId")) ~= key then
                row.valid = false
            else row.sources[source] = true end
        end
    end)
    if ok then return groups end
    log("scan", "Live status inspection failed; preserving ambiguous effects.")
end
-- Items are not party members. Resolve their current holder, not their historical owner.
local slots = {"Helmet", "Breast", "Cloak", "Gloves", "Boots", "Amulet",
    "Ring", "Ring2", "Underwear", "VanityBody", "VanityBoots",
    "Melee Main Weapon", "Melee Offhand Weapon", "Ranged Main Weapon", "Ranged Offhand Weapon"}
local function itemInParty(target)
    local ent = call(Ext.Entity.Get, target)
    if not read(ent, "ServerItem") then return false end
    local owner = id(call(Osi.GetInventoryOwner, target))
    if owner and member(owner) == true then return true end
    -- Equipped-item lookup is a second authoritative route for items not reported in inventory.
    for actor in pairs(party() or {}) do
        for _, slot in ipairs(slots) do
            if id(call(Osi.GetEquippedItem, actor, slot)) == target then return true end
        end
    end
    return false
end
local function eligible(target)
    local ent = call(Ext.Entity.Get, target)
    if read(ent, "ServerItem") then return itemInParty(target) end
    return member(target) == true
end
local function cleanup(target, onlySource, onlyStatus)
    if not eligible(target) then return end
    local groups = scan(target)
    if not groups then return end
    for name, row in pairs(groups) do
        if row.valid and (not onlyStatus or name == onlyStatus) then
            local source, count = nil, 0
            for actor in pairs(row.sources) do source=actor; count=count+1 end
            if count == 1 and source ~= target and (not onlySource or source == onlySource)
                and member(source) == false and companion(source) then
                if call(Osi.HasActiveStatus, target, name) == 1 then
                    local ok = pcall(Osi.RemoveStatus, target, name)
                    log("remove_"..name, (ok and "Removal requested: " or "Removal failed: ")..name)
                end
            end
        end
    end
end
local function prepareBreak()
    local ok = pcall(function()
        local stat = Ext.Stats.Get(BREAK)
        if not stat then
            stat = Ext.Stats.Create(BREAK, "StatusData")
            stat.StatusType = "BOOST"
            stat.OnApplyFunctors = "BreakConcentration()"
            stat.StatusPropertyFlags = {"DisableOverhead", "DisableCombatlog", "DisablePortraitIndicator"}
            stat:Sync()
        end
    end)
    if not ok then log("break_stat", "Concentration helper registration failed.") end
    return ok
end
local function breakConcentration(actor)
    if prepareBreak() then
        local ok = pcall(Osi.ApplyStatus, actor, BREAK, 0.1, 1, actor)
        log("break", ok and "Native concentration-break helper requested." or "Concentration helper application failed.")
    end
end
local function defer(ms, fn)
    local gen = generation
    Ext.Timer.WaitFor(ms, function()
        if gen ~= generation then return end
        local ok, err = pcall(fn)
        if not ok then log("callback", "Cleanup callback failed: "..tostring(err)) end
    end)
end
local function cleanupParty(onlySource)
    local roster = party()
    if not roster then return end
    local items = {}
    for target in pairs(roster) do
        cleanup(target, onlySource)
        for _, slot in ipairs(slots) do
            local item = id(call(Osi.GetEquippedItem, target, slot))
            if item then items[item] = true end
        end
    end
    -- Only enumerate status-bearing entities, once per relevant event, not every frame.
    local entities = call(Ext.Entity.GetAllEntitiesWithComponent, "StatusContainer")
    if entities then
        for _, ent in pairs(entities) do
            if read(ent, "ServerItem") then
                local item = uuid(ent)
                local owner = item and id(call(Osi.GetInventoryOwner, item))
                if owner and roster[owner] then items[item] = true end
            end
        end
    else log("item_scan", "Item status enumeration unavailable; equipped items still checked.") end
    for item in pairs(items) do cleanup(item, onlySource) end
end
local function seed() cleanupParty() end
Ext.Events.StatsLoaded:Subscribe(prepareBreak)
Ext.Events.SessionLoaded:Subscribe(function()
    generation = generation + 1; known = {}; pending = {}; warned = {}
    defer(1600, seed)
end)
Ext.Osiris.RegisterListener("SavegameLoaded", 0, "after", function() defer(1600, seed) end)
Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(actor)
    actor = id(actor); if not actor then return end
    pending[actor] = nil
    defer(200, function() party(); if member(actor) == true then cleanupParty() end end)
end)
Ext.Osiris.RegisterListener("CharacterLeftParty", 1, "after", function(actor)
    actor = id(actor)
    if not actor or not companion(actor) then return end
    local ticket = {}; pending[actor] = ticket
    defer(200, function()
        if pending[actor] ~= ticket or member(actor) ~= false then return end
        pending[actor] = nil
        breakConcentration(actor)
        cleanupParty(actor)
    end)
end)
Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(target, status, cause)
    target, cause = id(target), id(cause)
    if not target or not cause or target == cause or status == BREAK then return end
    if not eligible(target) or member(cause) ~= false or not companion(cause) then return end
    defer(100, function() cleanup(target, cause, status) end)
end)

-- Catch enchanted items transferred into the active party after dismissal.
Ext.Osiris.RegisterListener("AddedTo", 3, "after", function(item, owner)
    item, owner = id(item), id(owner)
    if not item or not owner then return end
    local holder = id(call(Osi.GetInventoryOwner, item))
    if member(owner) ~= true and (not holder or member(holder) ~= true) then return end
    defer(100, function() cleanup(item) end)
end)

-- Equipment-cast provenance is save-local and keyed by the engine's cast UUID.
local GEAR_KEY = "CampGearCasts_v1"
local gearReady = false
local gearReports = 0
local gearRegistered = pcall(function()
    Ext.Vars.RegisterModVariable(ModuleUUID, GEAR_KEY, {
        Server=true, Client=false, Persistent=true, WriteableOnServer=true, SyncToClient=false
    })
end)
local function gearLedger()
    if not gearReady then return end
    local vars = call(Ext.Vars.GetModVariables, ModuleUUID)
    if not vars then return end
    local records = read(vars, GEAR_KEY)
    if records == nil then records = {} end
    if type(records) == "table" then return records, vars end
end
local function saveGear(records, vars)
    local ok = pcall(function() vars[GEAR_KEY] = records end)
    if not ok then log("gear_save", "Equipment cast provenance could not be saved.") end
    return ok
end
local function equippedSlot(actor, item)
    for _, slot in ipairs(slots) do
        if id(call(Osi.GetEquippedItem, actor, slot)) == item then return slot end
    end
    for _, slot in ipairs({"Weapon", "Shield", "MusicalInstrument", "Belt", "Leggings"}) do
        if id(call(Osi.GetEquippedItem, actor, slot)) == item then return slot end
    end
end
-- Source-less Boost casts: resolve a unique equipped grant, including HB item feats.
local function stat(name)
    if type(name) == "string" and name ~= "" then return call(Ext.Stats.Get, name) end
end
local function tokens(value)
    local out = {}
    if type(value) == "string" then
        for v in value:gmatch("[^;,%s]+") do out[#out+1] = v end
    end
    return out
end
local function unlocks(value, wanted)
    if type(value) ~= "string" then return false end
    for spell in value:gmatch("UnlockSpell%s*%(%s*['\"]?([%w_]+)") do
        if wanted[spell] then return true end
    end
    return false
end
local function directUnlock(value, wanted)
    if type(value) ~= "string" then return false end
    for part in value:gmatch("[^;]+") do
        local spell = part:match("^%s*UnlockSpell%s*%(%s*['\"]?([%w_]+)")
        if spell and wanted[spell] then return true end
    end
    return false
end
local function fallbackEquipmentSource(actor, state)
    local sid = read(state, "SpellId")
    if tostring(read(sid, "SourceType")) ~= "Boost" or id(read(sid, "Source"))
        or resolve(read(state, "Source")) then return end
    local proto = tostring(read(sid, "Prototype") or "")
    if proto == "" then return end
    local wanted = {[proto]=true}
    local origin = tostring(read(sid, "OriginatorPrototype") or "")
    if origin ~= "" then wanted[origin]=true end
    local container = read(stat(proto), "SpellContainerID")
    if type(container) == "string" and container ~= "" then wanted[container]=true end
    local ent = call(Ext.Entity.Get, actor)
    local entries = read(read(ent, "SpellContainer"), "Spells")
    local passives = read(read(ent, "PassiveContainer"), "Passives")
    if not entries or not passives then return end
    -- Multiple live spell grants, including class or permanent grants, are ambiguous.
    local matches, parentMatches = 0, 0
    for _, entry in pairs(entries) do
        local meta = read(entry, "SpellId")
        if wanted[tostring(read(meta, "Prototype") or "")] or wanted[tostring(read(meta, "OriginatorPrototype") or "")] then
            if tostring(read(meta, "SourceType")) ~= "Boost" or id(read(meta, "Source")) then return end
            if container and container ~= proto and tostring(read(meta, "Prototype") or "") == container then
                parentMatches = parentMatches + 1
            else matches = matches + 1 end
        end
    end
    if matches > 1 or parentMatches > 1 or matches + parentMatches == 0 then return end
    local found, seen, allowed = nil, {}, {}
    local allSlots = {}
    for _, slot in ipairs(slots) do allSlots[#allSlots+1] = slot end
    for _, slot in ipairs({"Weapon", "Shield", "MusicalInstrument", "Belt", "Leggings"}) do allSlots[#allSlots+1] = slot end
    for _, slot in ipairs(allSlots) do
        local item = id(call(Osi.GetEquippedItem, actor, slot))
        if item and not seen[item] then
            seen[item]=true
            local obj = call(Ext.Entity.Get, item)
            if not read(obj,"ServerItem") then return end
            local definition = stat(read(read(obj, "Data"), "StatsId"))
            if not definition then return end
            local boosts, defaults = read(definition,"Boosts"), read(definition,"DefaultBoosts")
            local grant = directUnlock(boosts,wanted) or directUnlock(defaults,wanted)
            if not grant and (unlocks(boosts,wanted) or unlocks(defaults,wanted)) then return end
            for _, passive in ipairs(tokens(read(definition,"PassivesOnEquip"))) do
                local p = stat(passive)
                if not p then return end
                if unlocks(read(p,"Boosts"), wanted) then
                    if not passive:match("_Item$") or call(Osi.HasPassive, actor, passive) ~= 1 then return end
                    local base = passive:sub(1,-6)
                    if call(Osi.HasPassive, actor, base) ~= 0 then return end
                    local condition = read(p,"BoostConditions")
                    if type(condition) == "string" and condition ~= "" and
                        condition:gsub("%s+", "") ~= "notHasPassive('"..base.."',context.Source)" then return end
                    allowed[passive]=item
                    grant = true
                end
            end
            if grant then
                if found then return end
                found={item=item,slot=slot}
            end
        end
    end
    if not found then return end
    -- Reject any other live passive granting the same spell, including permanent feats.
    for _, handle in pairs(passives) do
        local p = read(handle,"Passive") or read(call(Ext.Entity.Get,handle),"Passive")
        local name = read(p,"PassiveId")
        if type(name) ~= "string" or name == "" then return end
        local definition = stat(name)
        if not definition then return end
        if unlocks(read(definition,"Boosts"),wanted) and allowed[name] ~= found.item then return end
    end
    -- Permanent status grants (e.g. a consumed Frontier Knight weapon) also compete.
    local statuses = read(read(ent,"StatusContainer"),"Statuses")
    if statuses then
        for _, name in pairs(statuses) do
            local definition = stat(tostring(name))
            if not definition or unlocks(read(definition,"Boosts"),wanted) then return end
        end
    end
    return found
end

local function equipmentSource(actor, state)
    local sid = read(state, "SpellId")
    local kind = tostring(read(sid, "SourceType"))
    if kind ~= "Boost" and kind ~= "UseAction" and kind ~= "EquippedItem" then return end
    local found, conflict = nil, false
    local function candidate(item)
        if not item or not read(call(Ext.Entity.Get, item), "ServerItem") then return end
        local slot = equippedSlot(actor, item)
        if not slot then return end
        if found and found.item ~= item then conflict = true end
        found = {item=item, slot=slot}
    end
    local source = read(sid, "Source")
    candidate(id(source) or resolve(source))
    if kind == "Boost" then
        -- Match the full granted-spell identity, never simply its prototype.
        local entries = read(read(call(Ext.Entity.Get, actor), "SpellContainer"), "Spells")
        local proto = tostring(read(sid, "Prototype") or "")
        local origin = tostring(read(sid, "OriginatorPrototype") or proto)
        local sourceId = id(source) or resolve(source)
        local progression = tostring(read(sid, "ProgressionSource") or "")
        if entries and sourceId and proto ~= "" then
            local ok = pcall(function()
                for _, entry in pairs(entries) do
                    local meta = read(entry, "SpellId")
                    local metaSource = read(meta, "Source")
                    local metaProto = tostring(read(meta, "OriginatorPrototype") or "")
                    if tostring(read(meta, "SourceType")) == kind
                        and (metaProto == proto or metaProto == origin)
                        and (id(metaSource) or resolve(metaSource)) == sourceId
                        and tostring(read(meta, "ProgressionSource") or "") == progression then
                        local boost = call(Ext.Entity.Get, read(entry, "BoostHandle"))
                        local info = read(boost, "BoostInfo")
                        candidate(id(read(info, "CauseUuid")))
                        candidate(resolve(read(read(info, "Cause"), "Entity")))
                    end
                end
            end)
            if not ok then return end
        end
    else
        candidate(resolve(read(state, "Source")))
    end
    if conflict then return end
    if found then return found end
    return call(fallbackEquipmentSource, actor, state)
end
local function spellIdentity(sid)
    local source = id(read(sid, "Source"))
    local proto = tostring(read(sid, "Prototype") or "")
    local kind = tostring(read(sid, "SourceType") or "")
    if not source or proto == "" or kind == "" then return end
    return table.concat({kind, source, proto, tostring(read(sid, "OriginatorPrototype") or ""),
        tostring(read(sid, "ProgressionSource") or "")}, "|")
end
local function captureCast(entity)
    if not gearReady then return end
    local state = read(entity, "SpellCastState")
    local actor = resolve(read(state, "Caster"))
    local cast = id(read(state, "SpellCastGuid"))
    if not actor or not cast or member(actor) ~= true then return end
    local source = equipmentSource(actor, state)
    if not source then
        local sid = read(state, "SpellId")
        local kind = tostring(read(sid, "SourceType"))
        if gearReports < 12 and (kind == "Boost" or kind == "UseAction" or kind == "EquippedItem") then
            local spell = tostring(read(sid, "Prototype") or "unknown")
            local key = "gear_unverified_"..spell
            if not warned[key] then
                gearReports = gearReports + 1
                log(key, "Equipment source unverified: "..spell.." type="..kind
                    .." source="..tostring(id(read(sid, "Source")) or "none")
                    .." castSource="..tostring(resolve(read(state, "Source")) or "none"))
            end
        end
        return
    end
    local records, vars = gearLedger()
    if not records or records[cast] then return end
    local count = 0
    for _ in pairs(records) do count = count + 1 end
    if count >= 4096 then log("gear_limit", "Equipment cast ledger capacity reached; new casts preserved."); return end
    records[cast] = {actor=actor, item=source.item, slot=source.slot,
        signature=spellIdentity(read(state, "SpellId")), targets={}}
    -- Record explicit friendly targets as well as later status applications.
    local targets = read(state, "Targets")
    pcall(function()
        for _, entry in pairs(targets or {}) do
            local target = resolve(read(entry, "Target"))
            if target and eligible(target) then records[cast].targets[target] = true end
        end
    end)
    records[cast].targets[actor] = true
    if saveGear(records, vars) and gearReports < 12 then
        local spell = tostring(read(read(state, "SpellId"), "Prototype") or "unknown")
        local key = "gear_capture_"..spell
        if not warned[key] then
            gearReports = gearReports + 1
            log(key, "Equipment cast verified: "..spell.." item="..source.item.." slot="..source.slot)
        end
    end
end
local function captureActor(actor)
    if not gearReady or member(actor) ~= true then return end
    local ent = call(Ext.Entity.Get, actor)
    local handle = read(read(ent, "SpellCastIsCasting"), "Cast")
    if handle then captureCast(call(Ext.Entity.Get, handle)) end
    -- Some spells do not populate IsCasting at the Osiris event boundary.
    local entities = call(Ext.Entity.GetAllEntitiesWithComponent, "SpellCastState")
    for _, e in pairs(entities or {}) do
        if resolve(read(read(e, "SpellCastState"), "Caster")) == actor then captureCast(e) end
    end
end
local function gearGroups(target)
    local ent = call(Ext.Entity.Get, target)
    if not ent then return nil end
    local statuses = read(read(ent, "StatusContainer"), "Statuses")
    if not statuses then return nil end
    local groups = {}
    local ok = pcall(function()
        for handle, name in pairs(statuses) do
            local status = read(handle, "ServerStatus") and handle or Ext.Entity.Get(handle)
            local server = read(status, "ServerStatus")
            local cause = read(status, "ServerStatusCause")
            local actor = id(read(cause, "Cause"))
            local other = resolve(read(read(status, "StatusCause"), "Cause"))
            local cast = id(read(server, "SpellCastSourceUuid"))
            local key = tostring(name)
            local group = groups[key] or {}
            groups[key] = group
            group[#group+1] = {cast=cast, actor=actor,
                valid=actor ~= nil and cast ~= nil and (not other or other == actor)
                    and tostring(read(server, "StatusId")) == key}
        end
    end)
    if ok then return groups end
end
local function gearCleanup(target, records, onlyName)
    local groups = gearGroups(target)
    if not groups then return end
    for name, group in pairs(groups) do
        if name ~= BREAK and (not onlyName or onlyName == name) then
            local remove = #group > 0
            for _, instance in ipairs(group) do
                local record = instance.valid and records[instance.cast]
                if not record or not record.revoked or record.actor ~= instance.actor then
                    remove = false; break
                end
            end
            if remove and call(Osi.HasActiveStatus, target, name) == 1 then
                local ok = pcall(Osi.RemoveStatus, target, name)
                if not ok then
                    log("gear_remove_failed_"..name, "Equipment spell removal failed: "..name)
                elseif gearReports < 12 and not warned["gear_remove_"..name] then
                    gearReports = gearReports + 1
                    log("gear_remove_"..name, "Equipment spell removal requested: "..name)
                end
            end
        end
    end
end
local function recordTarget(target, name)
    local records, vars = gearLedger()
    if not records or next(records) == nil or not eligible(target) then return end
    local groups = gearGroups(target)
    local changed, revoked = false, false
    for _, instance in ipairs(groups and groups[name] or {}) do
        local record = instance.valid and records[instance.cast]
        if record and record.actor == instance.actor then
            if not record.targets[target] then record.targets[target] = true; changed = true end
            if record.revoked then revoked = true end
        end
    end
    if changed then saveGear(records, vars) end
    if revoked then defer(50, function()
        local latest = gearLedger(); if latest then gearCleanup(target, latest, name) end
    end) end
end
local function breakGearConcentration(actor, item, records)
    local concentration = read(call(Ext.Entity.Get, actor), "Concentration")
    local sid = read(concentration, "SpellId")
    if not sid or resolve(read(concentration, "Caster")) ~= actor then return end
    local signature = spellIdentity(sid)
    if not signature then return end
    local match = false
    for _, record in pairs(records) do
        if record.actor == actor and record.signature == signature then
            if record.item ~= item or not record.revoked then return end
            match = true
        end
    end
    if match then breakConcentration(actor) end
end
local function gearSweep(actor, item, loading, markOnly)
    local records, vars = gearLedger()
    if not records then return end
    local changed, targets, concentrations = false, {}, {}
    for _, record in pairs(records) do
        if type(record) == "table" and id(record.actor) and id(record.item) and type(record.targets) == "table" then
            if actor and item and record.actor == actor and record.item == item then
                if not record.revoked then record.revoked = true; changed = true end
            elseif loading and not record.revoked and read(call(Ext.Entity.Get, record.actor), "ServerCharacter") then
                -- Only infer missing gear from a known equipped slot and loaded item.
                local ent = call(Ext.Entity.Get, record.item)
                local inventory = read(ent, "InventoryMember")
                local slot = read(inventory, "EquipmentSlot")
                local holder = id(call(Osi.GetInventoryOwner, record.item))
                if (holder and holder ~= record.actor) or (type(slot) == "number" and slot < 0) then
                    if not equippedSlot(record.actor, record.item) then record.revoked = true; changed = true end
                end
            end
            if record.revoked and (loading or (record.actor == actor and record.item == item)) then
                for target in pairs(record.targets) do targets[target] = true end
                if not markOnly and not equippedSlot(record.actor, record.item) then
                    concentrations[record.actor] = concentrations[record.actor] or {}
                    concentrations[record.actor][record.item] = true
                end
            end
        end
    end
    if changed then saveGear(records, vars) end
    if markOnly then return end
    for owner, items in pairs(concentrations) do
        for gear in pairs(items) do breakGearConcentration(owner, gear, records) end
    end
    for target in pairs(targets) do gearCleanup(target, records) end
end
-- Capture native cast state before it is destroyed. Osiris provides a second capture boundary.
local gearHook = pcall(function()
    Ext.Entity.OnCreateDeferred("SpellCastState", function(entity)
        local ok, err = pcall(captureCast, entity)
        if not ok then log("gear_native_callback", "Equipment cast capture failed: "..tostring(err)) end
    end)
end)
Ext.Events.SessionLoaded:Subscribe(function()
    gearReady = gearRegistered
    gearReports = 0
    if not gearRegistered then log("gear_register", "Persistent equipment cast registration failed.") end
    if not gearHook then log("gear_hook", "Native cast creation hook unavailable; using spell events.") end
    defer(1800, function() gearSweep(nil, nil, true) end)
end)
Ext.Osiris.RegisterListener("SavegameLoaded", 0, "after", function()
    defer(1800, function() gearSweep(nil, nil, true) end)
end)
for _, event in ipairs({"UsingSpell", "CastSpell"}) do
    Ext.Osiris.RegisterListener(event, 5, "after", function(actor)
        actor = id(actor); if actor then captureActor(actor) end
    end)
end
Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function(target, name, cause)
    target, cause = id(target), id(cause)
    if not gearReady or not target or not cause or name == BREAK then return end
    if member(cause) == true then
        -- Capture synchronously if still casting; scan again once status is fully attached.
        local ent = call(Ext.Entity.Get, cause)
        local handle = read(read(ent, "SpellCastIsCasting"), "Cast")
        if handle then captureCast(call(Ext.Entity.Get, handle)) end
        recordTarget(target, name)
        defer(100, function() recordTarget(target, name) end)
    end
end)
Ext.Osiris.RegisterListener("Unequipped", 2, "after", function(item, actor)
    item, actor = id(item), id(actor)
    if not gearReady or not item or not actor then return end
    gearSweep(actor, item, false, true)
    defer(150, function() gearSweep(actor, item, false) end)
end)

Ext.Osiris.RegisterListener("AddedTo", 3, "after", function(item, owner)
    item, owner = id(item), id(owner)
    if not gearReady or not item or not owner or member(owner) ~= true then return end
    defer(100, function()
        local records = gearLedger()
        if records and next(records) then gearCleanup(item, records) end
    end)
end)

Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(actor)
    actor = id(actor); if not actor then return end
    defer(250, function()
        local records = gearLedger()
        if records and member(actor) == true and next(records) then gearCleanup(actor, records) end
    end)
end)
