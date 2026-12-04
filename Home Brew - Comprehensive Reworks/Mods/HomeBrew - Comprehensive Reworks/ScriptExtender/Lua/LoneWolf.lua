-- Lone Wolf (party-size based)

local LONE_WOLF_PASSIVE = "CT_LoneWolf"
local SOLO_STATUS       = "CT_LONEWOLF_1"
local DUO_STATUS        = "CT_LONEWOLF_2"
local PARTY_LIMIT       = 2

local LOG_PREFIX = "[LoneWolf] "
local function Log(msg)
    if _G.HB_DebugConsole == true then Ext.Utils.Print(LOG_PREFIX .. msg) end
end

-- Party counting (DB_Players)
local function GetValidParty()
    -- SessionLoaded/Tick can fire before Osiris databases are available.
    -- Retry later rather than throwing every time story initialization lags.
    local database = Osi and Osi.DB_Players
    if not database then return nil end
    local ok, players = pcall(function() return database:Get(nil) end)
    if not ok then return nil end
    local valid, seen = {}, {}

    for _, entry in pairs(players or {}) do
        local charID = entry[1]
        local queried, isPlayer = pcall(Osi.IsPlayer, charID)
        if not queried then return nil end
        local key = tostring(charID):sub(-36):lower()
        if isPlayer == 1 and Osi.IsSummon(charID) == 0 and not seen[key] then
            seen[key] = true
            table.insert(valid, charID)
        end
    end

    return valid
end

-- Apply/remove Lone Wolf statuses
-- Party events can fire repeatedly during CC, respec and multiplayer joins.
-- Only change a character's statuses when the real status state differs.
local SUMMON_SOLO = "CT_LONEWOLF_SUMMON_1"
local SUMMON_DUO = "CT_LONEWOLF_SUMMON_2"
local pending = {}
local generation = 0
local UpdateLoneWolf
local RefreshSummons
local didInitialRefresh=false
local function Key(id) return tostring(id):sub(-36):lower() end

-- Serialize replacements across engine updates. Never add the desired status
-- while another Lone Wolf status is still active on a normal party character.
local function SetStatuses(charID, wanted)
    local key = Key(charID)
    if pending[key] then return end
    local active, count = {}, 0
    local ids = {SOLO_STATUS, DUO_STATUS, SUMMON_SOLO, SUMMON_DUO}
    for _, id in ipairs(ids) do
        active[id] = Osi.HasActiveStatus(charID, id) == 1
        if active[id] then count = count + 1 end
    end
    if count == 1 and wanted and active[wanted] then return end
    if count == 0 and not wanted then return end
    if count > 0 then
        local ticket = {attempts=0, generation=generation}
        pending[key] = ticket
        for _, id in ipairs(ids) do
            if active[id] then Osi.RemoveStatus(charID, id) end
        end
        local function retry()
            if pending[key] ~= ticket or generation ~= ticket.generation then return end
            ticket.attempts = ticket.attempts + 1
            local blocked = false
            for _, id in ipairs(ids) do
                if Osi.HasActiveStatus(charID, id) == 1 then blocked = true end
            end
            if blocked and ticket.attempts < 5 then
                Ext.Timer.WaitFor(150, retry)
            else
                pending[key] = nil
                if not blocked then UpdateLoneWolf("StatusRemovalSettled")
                else Log("Lone Wolf removal did not settle on " .. key) end
            end
        end
        Ext.Timer.WaitFor(150, retry)
    elseif wanted then
        Osi.ApplyStatus(charID, wanted, -1, 100, charID)
    end
end

-- Resolve the custom HORDE tag by name from installed static data, not a guessed UUID.
local hordeTags
local function Horde(actor)
    if not hordeTags then
        local ok, tags = pcall(function()
            local found = {}
            for _, uuid in pairs(Ext.StaticData.GetAll("Tag")) do
                local tag = Ext.StaticData.Get(uuid, "Tag")
                if tag and tostring(tag.Name):upper() == "HORDE" then
                    found[#found+1] = tostring(uuid)
                end
            end
            return found
        end)
        if not ok then return nil end
        hordeTags = tags
    end
    for _, uuid in ipairs(hordeTags) do
        local ok, tagged = pcall(Osi.IsTagged, actor, uuid)
        if not ok or (tagged ~= 0 and tagged ~= 1) then return nil end
        if tagged == 1 then return true end
    end
    return false
end

local function RefreshSummon(actor, owners)
    if Osi.IsSummon(actor) ~= 1 then return end
    local ok, owner = pcall(Osi.CharacterGetOwner, actor)
    if not ok then return end
    local partyOwner = owner and owners[Key(owner)]
    local hasSummonStatus = Osi.HasActiveStatus(actor, SUMMON_SOLO) == 1
        or Osi.HasActiveStatus(actor, SUMMON_DUO) == 1
    if not partyOwner and not hasSummonStatus then return end
    local wanted
    if partyOwner then
        local horde = Horde(actor)
        if horde == nil then return end -- never bypass an unknown exclusion
        if not horde and not pending[Key(partyOwner)] then
            if Osi.HasActiveStatus(partyOwner, SOLO_STATUS) == 1 then wanted = SUMMON_SOLO
            elseif Osi.HasActiveStatus(partyOwner, DUO_STATUS) == 1 then wanted = SUMMON_DUO end
        end
    end
    SetStatuses(actor, wanted)
end

RefreshSummons = function(valid)
    local owners = {}
    for _, actor in ipairs(valid) do owners[Key(actor)] = actor end
    local ok, entities = pcall(Ext.Entity.GetAllEntitiesWithComponent, "IsSummon")
    if not ok or not entities then return end
    for _, entity in pairs(entities) do
        local worked, actor = pcall(function() return tostring(entity.Uuid.EntityUuid) end)
        if worked and actor then
            local success, err = pcall(RefreshSummon, actor, owners)
            if not success then Log("Summon refresh failed: " .. tostring(err)) end
        end
    end
end

-- Main update
UpdateLoneWolf = function(reason)
    local valid = GetValidParty()
    if not valid then return false end
    local partySize = #valid

    Log(string.format("Update (%s) | valid players=%d", reason or "?", partySize))

    for _, charID in ipairs(valid) do
        local hasPassive = (Osi.HasPassive(charID, LONE_WOLF_PASSIVE) == 1)

        local wanted = nil
        if hasPassive and partySize <= PARTY_LIMIT then
            if partySize == 1 then wanted = SOLO_STATUS
            elseif partySize == 2 then wanted = DUO_STATUS end
        end
        SetStatuses(charID, wanted)
    end
    RefreshSummons(valid)
    return true
end

-- A party change event can be delivered before DB_Players reflects its
-- final roster. Keep the immediate refresh for fast responses, then reconcile
-- again after the database has settled. No recurring gameplay polling.
local function AfterTransition(reason)
    local current = generation
    Ext.Timer.WaitFor(250,function() if generation == current then UpdateLoneWolf(reason) end end)
    Ext.Timer.WaitFor(1450,function() if generation == current then UpdateLoneWolf(reason.."Settled") end end)
end

-- Listeners
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function()
    UpdateLoneWolf("LevelGameplayStarted")
end)

Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function()
    UpdateLoneWolf("CharacterJoinedPartyImmediate")
    AfterTransition("CharacterJoinedParty")
    -- Some joins report through Osiris before DB_Players contains the
    -- newly joined character. One final removal-only check handles that
    -- transition without reapplying any status or polling during gameplay.
    local current = generation
    Ext.Timer.WaitFor(3500, function()
        if generation ~= current then return end
        local valid = GetValidParty()
        if valid and #valid >= 3 then
            for _, charID in ipairs(valid) do
                if Osi.HasActiveStatus(charID, SOLO_STATUS) == 1 then
                    Osi.RemoveStatus(charID, SOLO_STATUS)
                end
                if Osi.HasActiveStatus(charID, DUO_STATUS) == 1 then
                    Osi.RemoveStatus(charID, DUO_STATUS)
                end
            end
        end
    end)
end)

Ext.Osiris.RegisterListener("CharacterLeftParty", 1, "after", function()
    UpdateLoneWolf("CharacterLeftPartyImmediate")
    AfterTransition("CharacterLeftParty")
end)

-- BG3's LeveledUp event represents XP eligibility, not necessarily the
-- completion of the native level-up UI. The existing client watcher sends
-- an authoritative server refresh request when that UI closes instead.

-- The vanilla completion event may precede HomeBrew's level-one restoration;
-- PartialRespecFlow additionally signals Lone Wolf after its verified replay.
Ext.Osiris.RegisterListener("RespecCompleted",1,"after",function()
    AfterTransition("RespecCompleted")
end)

_G.HB_LoneWolfRefresh=function(actor,reason)
    AfterTransition(tostring(reason or "Handoff"))
end

local levelUpChannel=Ext.Net.CreateChannel(ModuleUUID,"HB_LoneWolf_LevelUp_v1")
levelUpChannel:SetHandler(function(message,peer)
    if type(message)~="table" or message.Phase~="NativeLevelUpClosed" then return end
    local actor=message.Character
    if type(actor)~="string" or #actor~=36
        or not actor:match("^[%x%-]+$") then return end
    local valid=GetValidParty()
    if not valid then return end
    local found=false
    for _,id in ipairs(valid) do
        if tostring(id):sub(-36)==actor then found=true;break end
    end
    if not found then return end
    -- This is only a read/reconcile request; still reject a foreign player's
    -- notification when BG3 exposes an explicit reserved owner.
    local ok,owner=pcall(Osi.GetReservedUserID,actor)
    if ok and tonumber(owner) and tonumber(owner)~=0 then
        local sender=tonumber(peer)
        if not sender then return end
        local user=sender-(sender%0x10000)+1
        if tonumber(owner)~=user then return end
    end
    AfterTransition("NativeLevelUpClosed")
end)

-- Coalesce status and spawn notifications; healthy statuses are never reapplied.
local auditQueued = false
local function QueueAudit()
    if auditQueued then return end
    auditQueued = true
    local current = generation
    Ext.Timer.WaitFor(100, function()
        if generation ~= current then return end
        auditQueued = false
        UpdateLoneWolf("StatusOrSummonChanged")
    end)
end
for _, event in ipairs({"StatusApplied", "StatusRemoved"}) do
    Ext.Osiris.RegisterListener(event, 4, "after", function(actor, status)
        if status == SOLO_STATUS or status == DUO_STATUS or status == SUMMON_SOLO or status == SUMMON_DUO then
            QueueAudit()
        end
    end)
end
Ext.Entity.OnCreateDeferred("IsSummon", function()
    QueueAudit()
    AfterTransition("SummonCreated")
end)
Ext.Events.SessionLoaded:Subscribe(function()
    generation = generation + 1
    pending = {}
    auditQueued = false
    hordeTags = nil
    didInitialRefresh = false
end)

-- Retain startup retries until story databases are usable. Once successful,
-- Tick does not query any party or passives during ordinary gameplay.
Ext.Events.Tick:Subscribe(function()
    if not didInitialRefresh then
        didInitialRefresh=UpdateLoneWolf("InitialTick")
    end
end)

Log("LoneWolf.lua loaded (event-driven level-up/respec/party; startup retry)")
