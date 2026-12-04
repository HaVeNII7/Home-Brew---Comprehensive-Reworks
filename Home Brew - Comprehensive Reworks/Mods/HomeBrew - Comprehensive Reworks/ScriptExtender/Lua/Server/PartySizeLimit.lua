-- HomeBrew: native campaign party-size modifier. Server-side only.
-- The game's ruleset is authoritative; no MCM value or separate save data.
local RULE_UUID = "67b1ebfa-9a07-43d0-bfc6-a9ea42d39d14"
local RULE_TOKEN = "PARTY_SIZE_LIMIT_" .. RULE_UUID
local BEACH_FLAG = "c72b29a9-dcbc-487a-8ddd-707d8de73494"
local epoch, revision = 0, 0
local active = false
local pendingValue
local warned = {}
local compatibility = {}

local function call(fn, ...)
    local ok, value = pcall(fn, ...)
    if ok then return value, true end
    return nil, false
end

local function warnOnce(key, message)
    if warned[key] then return end
    warned[key] = true
    Ext.Utils.PrintWarning("[HB Party Limit] " .. message)
end

local function uuidOf(value)
    return tostring(value):lower():match("(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$")
end

local function validLimit(value)
    local n = tonumber(value)
    if n and n >= 1 and n <= 16 and n == math.floor(n) then
        return math.floor(n)
    end
end

local function readLimit()
    local value = validLimit(call(Osi.GetRulesetModifierFloat, RULE_TOKEN))
    if value == nil then value = validLimit(call(Osi.GetRulesetModifierFloat, RULE_UUID)) end
    return value
end

local function playableRegion()
    if not active then return false end
    local host = call(Osi.GetHostCharacter)
    if not host or not uuidOf(host) or uuidOf(host) == "00000000-0000-0000-0000-000000000000" then return false end
    local region = call(Osi.GetRegion, host)
    -- Do not interfere with the Nautiloid's own temporary tutorial cap.
    return type(region) == "string" and region ~= "" and not region:upper():match("^TUT_")
end

local function apply(limit)
    if not playableRegion() then return end
    if limit == nil then
        warnOnce("rule", "PARTY_SIZE_LIMIT is unavailable or invalid; leaving the native party limit unchanged.")
        return
    end
    local actual = call(Osi.GetMaxPartySize)
    if actual ~= limit then
        local _, ok = call(Osi.SetMaxPartySizeOverride, limit)
        if not ok then
            warnOnce("set", "Could not apply native party-size override.")
            return
        end
    end
    local _, ok = call(Osi.PROC_CheckPartyFull)
    if not ok then warnOnce("full", "Native party-full refresh unavailable.") end
end

-- A modifier-change event can precede its corresponding query update. Use
-- the event's value for this bounded reconciliation; never cache a setting
-- indefinitely or across save loads.
local function desiredLimit()
    local live = readLimit()
    if pendingValue ~= nil then
        if live == pendingValue then pendingValue = nil else return pendingValue end
    end
    return live
end

-- Every trigger queues at most one follow-up; tickets invalidate older work.
-- No recurring timer or polling. Re-read the engine limit before writing.
local function reconcile(delay, immediate)
    revision = revision + 1
    local ticket, session = revision, epoch
    if immediate and playableRegion() then apply(desiredLimit()) end
    Ext.Timer.WaitFor(delay, function()
        if epoch ~= session or revision ~= ticket or not playableRegion() then return end
        local desired = desiredLimit()
        apply(desired)
        pendingValue = nil
        if desired and compatibility.reconcile then compatibility.reconcile(desired) end
        if desired and call(Osi.GetMaxPartySize) ~= desired then
            warnOnce("verify", "Native party-size override did not verify; a later gameplay event can retry.")
        end
    end)
end

Ext.Events.SessionLoading:Subscribe(function()
    epoch = epoch + 1
    revision = revision + 1
    active = false
    pendingValue = nil
    warned = {}
    if compatibility.reset then compatibility.reset() end
end)

local function sessionReady()
    active = true
    reconcile(1000, false)
end
Ext.Events.SessionLoaded:Subscribe(sessionReady)
Ext.Events.ResetCompleted:Subscribe(sessionReady)

-- Reapply on transfers because story scripts may reset the native override.
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", sessionReady)
Ext.Osiris.RegisterListener("LevelGameplayReady", 2, "after", sessionReady)
Ext.Osiris.RegisterListener("DifficultyChanged", 1, "after", function()
    if active then reconcile(1000, false) end
end)
Ext.Osiris.RegisterListener("RulesetModifierChangedFloat", 3, "after", function(modifier, _, newValue)
    if uuidOf(modifier) ~= RULE_UUID then return end
    local value = validLimit(newValue)
    if value == nil then
        warnOnce("event", "Ignoring invalid PARTY_SIZE_LIMIT change.")
        return
    end
    if not active then return end
    pendingValue = value
    reconcile(1000, true)
end)

-- The vanilla tutorial can restore its original limit as the beach begins.
-- Run a bounded reconciliation after that story flag, not a permanent watcher.
local ok = pcall(Ext.Osiris.RegisterListener, "DB_GlobalFlag", 1, "after", function(flag)
    if active and uuidOf(flag) == BEACH_FLAG then reconcile(2000, false) end
end)
if not ok then warnOnce("beach", "Beach transition hook unavailable; using gameplay lifecycle events.") end

-- Oversized-party story compatibility. Independent of the native limit setter.
-- Only these story-specific events/DBs are touched; no party trimming or MCM.
do
    local raftDB = "DB_UND_EbonLake_Raft_Locations_PlayerPositions"
    local bedDB = "DB_Camp_PlayerInBed"
    local dialogDB = "DB_DialogPlayers"
    local entrance = "8f3c363b-b497-4318-ae1d-f5dd20d034bb"
    local helper = "S_SHA_NightsongPrison_ShadowfellEntranceHelper_1fc893ad-277f-4bb3-914c-9bdef4ff0385"
    local gatheredFlag = "SHA_NightsongPrison_State_AllPlayersAtEntrance_bcb4d489-aa30-236c-5a85-77d2ec1f939d"
    local hopeDialog = "32a22a1a-6052-0556-509b-a30105e5f4dc"
    local null = "NULL_00000000-0000-0000-0000-000000000000"
    local function realGuid(value)
        local id = uuidOf(value)
        return id and id ~= uuidOf(null) and id or nil
    end
    local function rows(name, ...)
        local args = table.pack(...)
        local result, ok = call(function() return Osi[name]:Get(table.unpack(args, 1, args.n)) end)
        if ok and type(result) == "table" then return result end
    end
    local function players()
        local data = rows("DB_Players", nil)
        if not data then return nil end
        local list, seen = {}, {}
        for _, row in ipairs(data) do
            local id = realGuid(row[1])
            if id and not seen[id] then
                seen[id] = true
                list[#list + 1] = row[1]
            end
        end
        return list
    end
    local function protected(name, fn)
        local ok, err = pcall(fn)
        if not ok then warnOnce("compat:" .. name, name .. " compatibility skipped: " .. tostring(err)) end
    end
    local function listen(name, arity, phase, fn)
        local ok = pcall(Ext.Osiris.RegisterListener, name, arity, phase, function(...)
            if not active then return end
            local args = table.pack(...)
            protected(name, function() fn(table.unpack(args, 1, args.n)) end)
        end)
        if not ok then warnOnce("compat-hook:" .. name .. phase, "Optional compatibility hook unavailable: " .. name) end
    end

    -- Extend only missing indices, using the four native positions. Existing
    -- custom seats are never replaced. DB rows may persist in this save.
    local function raft(limit)
        local party = players()
        local target = math.min(16, math.max(limit or 0, party and #party or 0))
        if target <= 4 then return end
        local data = rows(raftDB, nil, nil, nil)
        if not data then return end
        local groups = {}
        for _, row in ipairs(data) do
            local state, index, position = row[1], tonumber(row[2]), row[3]
            if state ~= nil and index and index >= 1 and index % 1 == 0 and realGuid(position) then
                local group = groups[state] or { seats = {}, ambiguous = false }
                groups[state] = group
                if group.seats[index] and group.seats[index] ~= position then group.ambiguous = true end
                group.seats[index] = position
            end
        end
        for state, group in pairs(groups) do
            local seats = group.seats
            if not group.ambiguous and seats[1] and seats[2] and seats[3] and seats[4] then
                for index = 5, target do
                    if not seats[index] then Osi[raftDB](state, index, seats[(index - 1) % 4 + 1]) end
                end
            end
        end
    end

    -- Only intervene during the native sleep/dialogue overlap, once per
    -- character per overlap. Clear the guard when either DB becomes empty.
    local released = {}
    local function camp()
        local party = players()
        if not party or #party <= 4 then released = {}; return end
        local beds, dialogs = rows(bedDB, nil, nil, nil), rows(dialogDB, nil, nil, nil)
        if not beds or not dialogs then return end
        if #beds == 0 or #dialogs == 0 then released = {}; return end
        for _, character in ipairs(party) do
            local id = realGuid(character)
            if not released[id] and call(Osi.IsDead, character) == 0 then
                released[id] = true -- prevent re-entry if the story changes a DB synchronously
                local _, ok = call(Osi.SetEntityEvent, character, "InterruptCampBehaviour_WithoutReselection", 1)
                if not ok then warnOnce("compat-camp-event", "Camp release event unavailable.") end
            end
        end
    end
    local campBusy = false
    local function campEvent()
        if campBusy or not playableRegion() then return end
        campBusy = true
        protected("camp", camp)
        campBusy = false
    end
    for _, name in ipairs({bedDB, dialogDB}) do
        listen(name, 3, "after", campEvent)
        listen(name, 3, "afterDelete", campEvent)
    end

    -- Shadowfell: use the actual native entrance and distance check. Never
    -- create a flag for an incomplete party. Only withdraw a flag we raised
    -- ourselves in this session, while the party is still at the entrance.
    local ownsGather = false
    local gatherRegion
    local gatherTicket = 0
    local function shadow()
        local party = players()
        if not party or (#party <= 4 and not ownsGather) then return end
        local region = call(Osi.GetRegion, helper)
        if type(region) ~= "string" or region == "" then return end
        local near, inRegion = 0, 0
        for _, character in ipairs(party) do
            if call(Osi.GetRegion, character) == region then
                inRegion = inRegion + 1
                local distance = call(Osi.GetDistanceTo, character, helper)
                if type(distance) == "number" and distance >= 0 and distance <= 15 then near = near + 1 end
            end
        end
        if near == 0 and (not ownsGather or inRegion == 0) then return end
        local flags = rows("DB_GlobalFlag", gatheredFlag)
        if not flags then return end
        local complete = #party > 4 and near == #party
        if complete and #flags == 0 then
            local _, ok = call(Osi.SetFlag, gatheredFlag, null, 0)
            if ok then ownsGather, gatherRegion = true, region end
        elseif not complete and ownsGather and gatherRegion == region then
            if #flags > 0 then
                local _, ok = call(Osi.ClearFlag, gatheredFlag, null, 0)
                if not ok then return end
            end
            ownsGather, gatherRegion = false, nil
        end
    end
    local function queueShadow()
        gatherTicket = gatherTicket + 1
        local session, ticket = epoch, gatherTicket
        -- A short finite follow-up allows native story processing to settle.
        for _, delay in ipairs({100, 600, 1500}) do
            Ext.Timer.WaitFor(delay, function()
                if epoch == session and gatherTicket == ticket and playableRegion() then
                    protected("Shadowfell", shadow)
                end
            end)
        end
    end
    for _, name in ipairs({"EnteredTrigger", "LeftTrigger"}) do
        listen(name, 2, "after", function(_, trigger)
            if uuidOf(trigger) == entrance and playableRegion() then queueShadow() end
        end)
    end
    for _, phase in ipairs({"after", "afterDelete"}) do
        listen("DB_Players", 1, phase, function()
            if ownsGather then queueShadow() end
        end)
    end

    -- Hope's initial successful disguise dialogue only. Confirm that four
    -- party members received the native disguise and that no alarm is active.
    -- Give missing local members the story's own attire, not a custom status.
    local function hope()
        local party = players()
        if not party or #party <= 4 then return end
        local alarm = rows("DB_LOW_HouseOfHope_AlarmIsReady", 1)
        if not alarm or #alarm > 0 then return end
        local sources = rows("DB_LOW_HouseOfHope_DebtorClothes", nil, nil)
        if not sources then return end
        local template
        for _, row in ipairs(sources) do
            local value = call(Osi.GetTemplate, row[2])
            if realGuid(value) then
                if template and uuidOf(template) ~= uuidOf(value) then return end -- ambiguous native attire
                template = value
            end
        end
        if not template then return end
        local groups, eligible = {}, {}
        for _, character in ipairs(party) do
            local region = call(Osi.GetRegion, character)
            if type(region) == "string" and region ~= "" and call(Osi.IsDead, character) == 0 and call(Osi.IsInCombat, character) == 0 then
                local disguised = call(Osi.HasAppliedStatus, character, "LOW_HOH_DEBTOR")
                if disguised == 1 then
                    groups[region] = groups[region] or {}
                    table.insert(groups[region], character)
                elseif disguised == 0 then eligible[#eligible + 1] = {character, region} end
            end
        end
        for _, entry in ipairs(eligible) do
            local character, region = entry[1], entry[2]
            local anchors = groups[region]
            if anchors and #anchors >= 4 then
                local nearby = 0
                for _, anchor in ipairs(anchors) do
                    local d = call(Osi.GetDistanceTo, character, anchor)
                    if type(d) == "number" and d >= 0 and d <= 30 then nearby = nearby + 1 end
                end
                if nearby >= 4 then
                    local item, ok = call(Osi.GetItemByTemplateInInventory, template, character)
                    if ok and not realGuid(item) then
                        local _, added = call(Osi.TemplateAddTo, template, character, 1, 0)
                        if added then item = call(Osi.GetItemByTemplateInInventory, template, character) end
                    end
                    if realGuid(item) then
                        local _, equipped = call(Osi.Equip, character, item, 0, 0, 0)
                        if not equipped then warnOnce("compat-hope-equip", "Could not equip additional Debtor's Attire; check inventory.") end
                    end
                end
            end
        end
    end
    local handledDialog = {}
    listen("DialogEnded", 2, "after", function(dialog, instance)
        if uuidOf(dialog) ~= hopeDialog or instance == nil or handledDialog[instance] or not playableRegion() then return end
        handledDialog[instance] = true
        local session = epoch
        Ext.Timer.WaitFor(2500, function()
            if session == epoch and playableRegion() then protected("House of Hope", hope) end
        end)
    end)
    compatibility.reset = function()
        released, handledDialog = {}, {}
        campBusy, ownsGather, gatherRegion = false, false, nil
        gatherTicket = gatherTicket + 1
    end
    compatibility.reconcile = function(limit)
        protected("raft", function() raft(limit) end)
        campEvent()
        -- On loading near the entrance, check the full party once. No timer.
        protected("Shadowfell", shadow)
    end
end
