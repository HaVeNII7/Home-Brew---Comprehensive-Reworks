-- Cheap, read-only gate for HomeBrew's menu-only client systems.
-- Called by existing Tick listeners at coarse intervals; it does no deep
-- Noesis traversal, static-data enumeration, or diagnostic file writes.
local Scope = {}
local groups = {
    -- This widget is already created by the Paused state in both input modes.
    -- Use it only as a cheap presence check; do not modify its game-over logic.
    Pause = { HB_NormalGameOverBridge = true },
    Difficulty = {
        DMSettings=true, NewGameSettings=true, NewGameSettings_c=true,
        HB_HonouredMyth_NewGameSettings=true, HB_HonouredMyth_NewGameSettings_c=true,
    },
    LevelUp = { CharacterLevelUp=true, CharacterLevelUp_c=true },
    Character = {
        CharacterCreation=true, CharacterCreation_c=true,
        CharacterLevelUp=true, CharacterLevelUp_c=true,
        CharacterRespec=true, CharacterRespec_c=true,
    },
    -- The passive-based ability allocator is only mounted in creation and
    -- full respec, not in an ordinary character level-up or Magic Mirror.
    Ability = {
        CharacterCreation=true, CharacterCreation_c=true,
        CharacterRespec=true, CharacterRespec_c=true,
    },
    Presets = {
        CharacterCreation=true, CharacterCreation_c=true,
        CharacterLevelUp=true, CharacterLevelUp_c=true,
        CharacterRespec=true, CharacterRespec_c=true,
        CharacterChangeAppearance=true, CharacterChangeAppearance_c=true,
        MagicMirror=true, MagicMirror_c=true,
    },
    Respec = { CharacterRespec=true, CharacterRespec_c=true },
    Save = {
        SaveGame=true, SaveGame_c=true,
        HB_SaveTitles_SaveGame=true, HB_SaveTitles_SaveGame_c=true,
    },
    SaveLoad = {
        SaveGame=true, SaveGame_c=true, LoadGame=true, LoadGame_c=true,
        HB_SaveTitles_SaveGame=true, HB_SaveTitles_SaveGame_c=true,
        HB_SaveTitles_LoadGame=true, HB_SaveTitles_LoadGame_c=true,
    },
}
local pageGroups = {}
for group, names in pairs(groups) do
    for name in pairs(names) do
        local groupSet = pageGroups[name]
        if not groupSet then groupSet = {}; pageGroups[name] = groupSet end
        groupSet[group] = true
    end
end
local function Read(o, key)
    if not o then return nil end
    local ok, value = pcall(function() return o[key] end)
    if ok then return value end
end
local function FilePage(name)
    if type(name) ~= 'string' then return nil end
    return name:match('([^/\\]+)%.xaml$')
end
-- Several independent UI workers can ask for different menu scopes in the
-- same Noesis frame. Share only a very short-lived *boolean* snapshot; never
-- retain native widget proxies across frames or cache game authority state.
local sampledAt, sampled = nil, {}
local SAMPLE_MS = 25
local sampleReady, started, sampling = false, false, false
local nextSample = 0
local activeGroup = false
local IDLE_MS, ACTIVE_MS, QUEUE_TIMEOUT_MS = 400, 120, 2000
local requestGeneration, queuedAt = 0, nil
local function InvalidateSample()
    sampledAt, sampled, sampleReady = nil, {}, false
    activeGroup = false
end
local function CancelPending()
    requestGeneration = requestGeneration + 1
    sampling, queuedAt = false, nil
end
local function ResetScope()
    CancelPending()
    InvalidateSample()
    nextSample = 0
end
-- Main-thread readers may consult only the last boolean snapshot. The native
-- Noesis root is NEVER accessed outside Ext.UI.Defer.
function Scope.MaybeOpen(group)
    if not groups[group] then return true end
    if not sampleReady then return true end
    return sampled[group] == true
end

function Scope.IsOpen(group)
    if not groups[group] or not Ext or not Ext.UI or not Ext.UI.GetRoot then return false end
    local timer = Ext.Timer and Ext.Timer.MonotonicTime
    local now = timer and timer()
    if now and sampledAt and now >= sampledAt and now - sampledAt <= SAMPLE_MS then
        return sampled[group] == true
    end
    local visible = {}
    local ok, root = pcall(Ext.UI.GetRoot)
    if not ok or not root then InvalidateSample(); return false end
    local content = Read(root, 'ContentRoot')
    if not content then
        local found, fallback = pcall(function() return root:Find('ContentRoot') end)
        if found then content = fallback end
    end
    local count = content and tonumber(Read(content, 'ChildrenCount'))
    -- A missing root/count is not proof that every menu is closed. Allow
    -- consumers to use their existing fallback paths until a valid sample.
    if not count then InvalidateSample(); return false end
    count = math.min(count, 120)
    for index = 1, count do
        local safe, node = pcall(function() return content:Child(index) end)
        if safe and node and Read(node, 'IsVisible') ~= false then
            -- Hidden pages never contribute to any scope. Skip both native
            -- name/filename reads and filename parsing for those pages.
            local name = Read(node, 'Name')
            local file = FilePage(Read(node, 'FileName'))
            local fromName, fromFile = pageGroups[name], pageGroups[file]
            if fromName then
                for matchedGroup in pairs(fromName) do visible[matchedGroup] = true end
            end
            if fromFile and fromFile ~= fromName then
                for matchedGroup in pairs(fromFile) do visible[matchedGroup] = true end
            end
        end
    end
    sampledAt, sampled = now, visible
    sampleReady = true
    activeGroup = next(visible) ~= nil
    -- An explicit consumer scan already refreshed every group. Do not queue
    -- a separate background sample until the normal sampling interval elapses.
    if now then
        nextSample = now + (activeGroup and ACTIVE_MS or IDLE_MS)
        -- This complete consumer scan supersedes any queued background scan.
        -- Retire it now, rather than letting a stalled request prevent new
        -- samples until its timeout. The scheduled callback checks its token.
        if sampling then CancelPending() end
    end
    return visible[group] == true
end
-- Called once, from the client bootstrap. Poll one shallow set of mounted
-- pages rather than running separate deferred discovery callbacks for each
-- menu-only module while exploring. No application or spell/feat work here.
function Scope.Start()
    if started or not (Ext.Events and Ext.Events.Tick and Ext.UI
        and Ext.UI.Defer and Ext.Timer and Ext.Timer.MonotonicTime) then return end
    started = true
    if Ext.Events.SessionLoading then Ext.Events.SessionLoading:Subscribe(ResetScope) end
    if Ext.Events.SessionLoaded then Ext.Events.SessionLoaded:Subscribe(ResetScope) end
    if Ext.Events.GameStateChanged then
        Ext.Events.GameStateChanged:Subscribe(function(event)
            local state = tostring(event and event.ToState or '')
            if state == 'UnloadSession' or state == 'UnloadModule' or state == 'Disconnect'
                or state == 'LoadModule' or state == 'MainMenu' then ResetScope() end
        end)
    end
    Ext.Events.Tick:Subscribe(function()
        local now = Ext.Timer.MonotonicTime()
        if sampling then
            if now - queuedAt < QUEUE_TIMEOUT_MS then return end
            -- A dropped UI callback must not disable menu discovery forever.
            local fresh = sampleReady and sampledAt and sampledAt >= queuedAt
                and now >= sampledAt and now < nextSample
            CancelPending()
            if not fresh then InvalidateSample() end
        end
        if now < nextSample then return end
        nextSample = now + (activeGroup and ACTIVE_MS or IDLE_MS)
        sampling, queuedAt = true, now
        requestGeneration = requestGeneration + 1
        local request = requestGeneration
        local ok, result = pcall(Ext.UI.Defer, function()
            if request ~= requestGeneration then return end
            sampling, queuedAt = false, nil
            -- A consumer may have sampled all groups while this callback
            -- was waiting. In that case the queued scan is unnecessary.
            local current = Ext.Timer.MonotonicTime()
            if sampleReady and sampledAt and sampledAt >= now
                and current >= sampledAt and current < nextSample then return end
            local sampledOk = pcall(Scope.IsOpen, 'Character')
            if not sampledOk then InvalidateSample() end
        end)
        if (not ok or result == false) and request == requestGeneration then
            CancelPending()
            InvalidateSample()
        end
    end)
end
return Scope
