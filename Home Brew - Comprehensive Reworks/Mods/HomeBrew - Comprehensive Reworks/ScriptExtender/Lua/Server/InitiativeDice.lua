-- HomeBrew: campaign initiative die. Native ruleset remains authoritative.
local RULE_UUID = "ab426e40-cfa7-48bc-80af-5c9d81dcec0b"
local RULE_TOKEN = "INITIATIVE_DICE_SIZE_" .. RULE_UUID
local DEFAULT_DIE = 10
local dice = {
    INITIATIVE_DICE_D4 = 4,
    INITIATIVE_DICE_D6 = 6,
    INITIATIVE_DICE_D8 = 8,
    INITIATIVE_DICE_D10 = 10,
    INITIATIVE_DICE_D12 = 12,
    INITIATIVE_DICE_D20 = 20,
}
local active, generation = false, 0
local pending
local warned = {}

local function safe(fn)
    local ok, value = pcall(fn)
    if ok then return value end
end

local function warnOnce(key, message)
    if warned[key] then return end
    warned[key] = true
    Ext.Utils.PrintWarning("[HB Initiative] " .. message)
end

local function uuidOf(value)
    return tostring(value):lower():match("(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$")
end

local function campaignReady()
    if not active then return false end
    local host = uuidOf(safe(function() return Osi.GetHostCharacter() end))
    return host ~= nil and host ~= "00000000-0000-0000-0000-000000000000"
end

local function readRule()
    local value = safe(function() return Osi.GetRulesetModifierString(RULE_TOKEN) end)
    if dice[value] then return dice[value] end
    value = safe(function() return Osi.GetRulesetModifierString(RULE_UUID) end)
    return dice[value]
end

-- Use the native stats manager for both reading and writing the same value.
local function apply(die, reason)
    if not campaignReady() or die == nil then return end
    local before, after
    local ok, err = pcall(function()
        local extra = Ext.Stats.GetStatsManager().ExtraData
        before = extra.InitiativeDie
        if before ~= die then extra.InitiativeDie = die end
        after = extra.InitiativeDie
    end)
    local verified = ok and after == die
    if not verified then
        warnOnce("write", "Could not verify InitiativeDie = " .. tostring(die) .. " in native ExtraData." ..
            (ok and "" or (" Error: " .. tostring(err))))
    end
end

-- Apply immediately when the native choice is available. One bounded retry
-- handles delayed ruleset commits and stats initialization; no polling.
-- A later lifecycle event or save load invalidates older callbacks.
local function reconcile(reason)
    generation = generation + 1
    local ticket = generation
    if campaignReady() then apply(pending or readRule(), reason) end
    Ext.Timer.WaitFor(1000, function()
        if ticket ~= generation or not campaignReady() then return end
        local live = readRule()
        local desired = pending or live
        pending = nil
        if desired == nil then
            -- Older saves or a missing ruleset must not inherit the previous
            -- campaign's global ExtraData value. Use HB's declared D10 default.
            warnOnce("rule", "INITIATIVE_DICE_SIZE unavailable or invalid; using the D10 default.")
            desired = DEFAULT_DIE
        end
        apply(desired, tostring(reason) .. " deferred")
    end)
end

Ext.Events.SessionLoading:Subscribe(function()
    generation = generation + 1
    active = false
    pending = nil
    warned = {}
end)

local function ready(reason)
    active = true
    reconcile(reason)
end
Ext.Events.SessionLoaded:Subscribe(function() ready("SessionLoaded") end)
Ext.Events.ResetCompleted:Subscribe(function() ready("ResetCompleted") end)
Ext.Events.GameStateChanged:Subscribe(function(event)
    if event.FromState == "Sync" and event.ToState == "Running" then
        ready("SyncToRunning")
    end
end)
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function() ready("LevelGameplayStarted") end)
Ext.Osiris.RegisterListener("LevelGameplayReady", 2, "after", function() ready("LevelGameplayReady") end)
Ext.Osiris.RegisterListener("DifficultyChanged", 1, "after", function()
    if not active then return end
    pending = nil
    reconcile("DifficultyChanged")
end)
Ext.Osiris.RegisterListener("RulesetModifierChangedString", 3, "after", function(modifier, _, value)
    if not active or uuidOf(modifier) ~= RULE_UUID then return end
    local die = dice[value]
    if not die then
        warnOnce("event", "Ignoring unknown INITIATIVE_DICE_SIZE option: " .. tostring(value))
        return
    end
    pending = die
    reconcile("RulesetModifierChangedString " .. value)
end)
