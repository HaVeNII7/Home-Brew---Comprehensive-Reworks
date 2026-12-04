-- HomeBrew: native Short Rest capacity integration.
-- No artificial rests, story rest-blocking, or independent charge counter.
local RULE = "8bbee1b9-8d45-4272-bfc0-ee27774cf7ed"
local TOKEN = "SHORT_REST_LIMIT_" .. RULE
local active, generation, ticket = false, 0, 0
local warned, definitions, pending = {}, nil, nil
local function safe(fn, ...)
    local ok, result = pcall(fn, ...)
    if ok then return result, true end
    return nil, false
end
local function read(object, key)
    return safe(function() return object[key] end)
end
local function warnOnce(key, message)
    if warned[key] then return end
    warned[key] = true
    Ext.Utils.PrintWarning("[HB Short Rest] " .. message)
end
local function integer(value, min, max)
    return type(value) == "number" and value >= min and value <= max and value == math.floor(value)
end
local function limit(value)
    if integer(value, 0, 4) then return value end
end
local function rule()
    local value = limit(safe(function() return Osi.GetRulesetModifierFloat(TOKEN) end))
    if value ~= nil then return value end
    return limit(safe(function() return Osi.GetRulesetModifierFloat(RULE) end))
end
local function uuid(value)
    return tostring(value):lower():match("(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$")
end
local function entityFor(value)
    if value == nil then return nil end
    local entity = safe(function() return Ext.Entity.Get(value) end)
    if entity then return entity end
    -- Entity handles can already be indexable proxies in SE.
    if type(value) == "userdata" or type(value) == "table" then return value end
end
local function inspectDefinitions()
    if definitions ~= nil then return definitions end
    local found = {}
    local all = safe(function() return Ext.StaticData.GetAll("ActionResource") end)
    if not all then warnOnce("definitions", "ActionResource definitions unavailable"); return nil end
    local ok, err = pcall(function()
        for _, id in pairs(all) do
            local def = Ext.StaticData.Get(id, "ActionResource")
            if def then
                local name = tostring(def.Name)
                local shared = def.PartyActionResource == true
                local normalized = name:lower()
                if shared and (normalized == "shortrestpoint" or normalized == "shortrestpoints" or normalized == "shortrest") then
                    found[#found + 1] = {id = tostring(id), name = name, max = def.MaxValue}
                end
            end
        end
    end)
    if not ok then warnOnce("scan", "Definition scan failed: " .. tostring(err)); return nil end
    definitions = found
    return found
end
local function nativePool()
    local hostId = safe(function() return Osi.GetHostCharacter() end)
    if not uuid(hostId) or uuid(hostId) == "00000000-0000-0000-0000-000000000000" then return nil, "host unavailable" end
    local host = entityFor(hostId)
    if not host then return nil, "host entity unavailable" end
    local partyHandle = safe(function() return host.PartyMember.Party end)
    local party = entityFor(partyHandle)
    local candidates = inspectDefinitions()
    if not candidates or #candidates ~= 1 then return nil, "no unique shared rest resource definition" end
    if not party then return nil, "party owner unavailable" end
    local id = candidates[1].id
    local entries = safe(function() return party.ActionResources.Resources[id] end)
    if not entries then return nil, "no rest resource on native party owner" end
    local row, count = nil, 0
    local ok = pcall(function() for _, entry in pairs(entries) do row = entry; count = count + 1 end end)
    if not ok or count ~= 1 then return nil, "ambiguous resource tiers" end
    local rowId = read(row, "ResourceUUID")
    if uuid(rowId) ~= uuid(id) or uuid(id) == nil or read(row,"Level") ~= 0 then return nil, "resource identity or tier mismatch" end
    local amount, max = read(row,"Amount"), read(row,"MaxAmount")
    if not integer(max,0,100) or not integer(amount,0,max) then return nil, "invalid native capacity or balance" end
    return {party=party,row=row,amount=amount,max=max,name=candidates[1].name}
end
local function reconcile(reason)
    if not active then return end
    local requested = rule()
    if pending ~= nil then requested = pending end
    local pool, problem = nativePool()
    if not pool then
        warnOnce("pool:" .. tostring(problem), reason .. ": " .. tostring(problem))
        return
    end
    if requested == nil or requested == pool.max then return end
    -- Preserve consumed charges, not the remaining percentage. Never heal or
    -- execute a rest here. Existing native restrictions remain authoritative.
    local remaining = math.max(0, requested - (pool.max - pool.amount))
    local ok, err = pcall(function()
        if requested >= pool.max then
            pool.row.MaxAmount = requested
            pool.row.Amount = remaining
        else
            pool.row.Amount = remaining
            pool.row.MaxAmount = requested
        end
        if pool.row.Amount ~= remaining or pool.row.MaxAmount ~= requested then error("native readback mismatch") end
        pool.party:Replicate("ActionResources")
    end)
    if not ok then
        local restored = pcall(function()
            pool.row.MaxAmount = math.max(pool.max, requested)
            pool.row.Amount = pool.amount
            pool.row.MaxAmount = pool.max
            pool.party:Replicate("ActionResources")
        end)
        warnOnce("write", "write failed: " .. tostring(err) .. " rollback=" .. tostring(restored))
        return
    end
end
local function schedule(reason)
    if not active then return end
    ticket = ticket + 1
    local t, g = ticket, generation
    Ext.Timer.WaitFor(1000,function()
        if not active or generation ~= g or ticket ~= t then return end
        reconcile(reason)
        pending = nil
    end)
end
Ext.Events.SessionLoading:Subscribe(function()
    active = false; generation = generation + 1; ticket = ticket + 1
    warned, definitions, pending = {}, nil, nil
end)
local function ready(reason)
    active = true
    schedule(reason)
end
Ext.Events.SessionLoaded:Subscribe(function() ready("SessionLoaded") end)
Ext.Events.ResetCompleted:Subscribe(function() ready("ResetCompleted") end)
Ext.Events.GameStateChanged:Subscribe(function(e)
    if e.FromState == "Sync" and e.ToState == "Running" then ready("SyncToRunning") end
end)
Ext.Osiris.RegisterListener("LevelGameplayReady",2,"after",function() ready("LevelGameplayReady") end)
Ext.Osiris.RegisterListener("DifficultyChanged",1,"after",function() pending=nil; schedule("DifficultyChanged") end)
Ext.Osiris.RegisterListener("RulesetModifierChangedFloat",3,"after",function(modifier,_,value)
    if active and uuid(modifier)==RULE and limit(value)~=nil then pending=value; schedule("RulesetModifierChangedFloat") end
end)
-- Native rests consume and replenish the pool; no rest-event observer needed.
