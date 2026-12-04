-- HomeBrew: campaign-specific experience requirements, shared server/client.
-- Ruleset values are the sole authoritative source; no character XP writes.
local rules = {
    { "c3a4493b-2b64-4a87-86eb-2365453523fd", 250 }, -- Level1
    { "4e042f49-77b2-4664-9f4f-c57594468cf3", 750 }, -- Level2
    { "54500dee-54ff-4ca6-b671-3961cf6d7a40", 1500 }, -- Level3
    { "7674e0ef-de98-48f2-b6df-215c5789f46b", 2500 }, -- Level4
    { "ba570342-cf2f-4521-9835-f8181e9fca5a", 5000 }, -- Level5
    { "a102723e-1e32-4fe0-b2a4-4f7131ed8505", 7500 }, -- Level6
    { "06424c75-19a7-45d6-97d0-5b3281b92fa6", 10000 }, -- Level7
    { "42c2ede0-be02-4add-b571-86a6ae215d6a", 12500 }, -- Level8
    { "8804da19-acc2-4831-b089-63a8bada41fb", 15000 }, -- Level9
    { "ed7253e2-cde3-444f-a5a9-5998a0d79f1a", 20000 }, -- Level10
    { "7b11b138-c3d5-4c5d-9904-419037075492", 25000 }, -- Level11
    { "e8f7c778-0ae9-4863-a7f1-d1241cee9d9e", 12500 }, -- Level12
    { "af22ae30-f872-4e26-8e56-ddd7bef62023", 12500 }, -- Level13
    { "dd2069b9-d958-4c44-95f7-444756ed8f3c", 12500 }, -- Level14
    { "99fb4163-d54a-41dd-8685-236bf111f477", 12500 }, -- Level15
    { "470c9d10-bfc5-4cf6-8d13-f26967280db9", 12500 }, -- Level16
    { "559349a7-de9b-4f1a-833d-8bf110e8729d", 12500 }, -- Level17
    { "83fe63c3-9f11-4602-9723-9f001a7e210c", 12500 }, -- Level18
    { "582c600c-cee7-4e9d-9a64-d27c58bb3929", 12500 }, -- Level19
}
local server = Ext.IsServer()
local channel = Ext.Net.CreateChannel(ModuleUUID, "HB_XPCurve_v1")
local defaults = {}
local identifiers = {}
for i,r in ipairs(rules) do
    defaults[i] = r[2]
    identifiers[r[1]] = i
    identifiers["xp_required_level_"..i.."_"..r[1]] = i
    identifiers["xp_required_level_"..i] = i
end
local published, lastApplied, baseCap, ready
local warned = {}
local function warning(key, msg)
    if warned[key] then return end
    warned[key] = true
    Ext.Utils.Print("[HB XP Curve] "..msg)
end
local function valid(v)
    v = tonumber(v)
    if not v or v ~= v or v < 50 or v > 25000 then return nil end
    local rounded = math.floor(v / 50 + 0.5) * 50
    if math.abs(v-rounded) > 0.01 then return nil end
    return rounded
end
local function same(a,b)
    if not a or not b then return false end
    for i=1,19 do if a[i] ~= b[i] then return false end end
    return true
end
local function apply(curve, reason)
    local values, total = {}, 0
    for i=1,19 do
        values[i] = valid(curve[i])
        if not values[i] then return false end
        total = total + values[i]
    end
    local old, oldCap, data = {}, nil, nil
    local ok,err = pcall(function()
        data = Ext.Stats.GetStatsManager().ExtraData
        for i=1,19 do
            local key = "Level"..i
            old[i] = data[key]
            assert(tonumber(old[i]), "Missing XP threshold "..key)
        end
        oldCap = tonumber(data.MaximumXPCap)
        if not baseCap then baseCap = oldCap end
        for i=1,19 do
            local key = "Level"..i
            if tonumber(old[i]) ~= values[i] then data[key] = values[i] end
            assert(tonumber(data[key]) == values[i], "XP threshold readback "..key)
        end
        -- Do not reduce the original global XP ceiling. Raise it only if the
        -- selected curve would otherwise make the final level unreachable.
        if baseCap and baseCap > 0 then
            local cap = math.max(baseCap,total)
            if oldCap ~= cap then data.MaximumXPCap = cap end
            assert(tonumber(data.MaximumXPCap)==cap, "XP ceiling readback")
        end
    end)
    if not ok then
        if data then
            for i=1,19 do
                if old[i] ~= nil then pcall(function() data["Level"..i] = old[i] end) end
            end
            if oldCap then pcall(function() data.MaximumXPCap = oldCap end) end
        end
        warning("write", "Could not apply curve: "..tostring(err))
        return false
    end
    if not same(lastApplied,values) then
        lastApplied = values
        -- One snapshot per changed curve, not per XP award or frame.
        local lines = { "HB XP Curve v1", "Context: "..(server and "server" or "client"), "Event: "..reason, "Total XP to level 20: "..total }
        local cumulative = 0
        for i=1,19 do
            cumulative = cumulative + values[i]
            lines[#lines+1] = ("Level%d=%d cumulative=%d"):format(i,values[i],cumulative)
        end
        if Ext.IO and Ext.IO.SaveFile then
            pcall(Ext.IO.SaveFile,"HomeBrew/Diagnostics/HB_XPCurve_"..(server and "Server" or "Client")..".txt",table.concat(lines,"\n").."\n")
        end
    end
    return true
end
local function reset()
    -- The stats registry can survive a campaign change. Do not leak curves
    -- from the last campaign into a new game or into another save.
    if lastApplied then apply(defaults,"session reset") end
    published, lastApplied, ready = nil, nil, false
    warned = {}
end
local function subscribe(name, fn)
    if Ext.Events[name] then Ext.Events[name]:Subscribe(fn) end
end
subscribe("StatsLoaded", function()
    baseCap, published, lastApplied, ready = nil, nil, nil, false
end)
subscribe("SessionLoading", reset)
subscribe("GameStateChanged", function(e)
    local state = tostring(e.ToState)
    if state=="UnloadSession" or state=="Disconnect" or state=="MainMenu" then reset() end
end)
if server then
    local function query(i)
        if not Osi or not Osi.GetRulesetModifierFloat then return nil end
        local uuid = rules[i][1]
        for _,id in ipairs({"XP_REQUIRED_LEVEL_"..i.."_"..uuid,uuid}) do
            local ok,v = pcall(Osi.GetRulesetModifierFloat,id)
            if ok and valid(v) then return valid(v) end
        end
    end
    local pending = {}
    subscribe("SessionLoading", function() pending = {} end)
    local function refresh(reason, force)
        if not ready then return false end
        local curve = {}
        for i=1,19 do
            curve[i] = query(i)
            if pending[i] then
                if curve[i] == pending[i] then pending[i] = nil
                else curve[i] = pending[i] end
            end
            if not curve[i] then
                warning("query"..i,"Ruleset XP_REQUIRED_LEVEL_"..i.." unavailable; leaving curve unchanged")
                return false
            end
        end
        local changed = not same(published,curve)
        if not apply(curve,reason) then return false end
        published = curve
        if changed or force then
            local ok,err = pcall(function() channel:Broadcast({Curve=curve}) end)
            if not ok then warning("broadcast",tostring(err)) end
        end
        return true
    end
    local function start(reason) ready = true; refresh(reason,true) end
    subscribe("SessionLoaded",function() start("SessionLoaded") end)
    subscribe("ResetCompleted",function() start("ResetCompleted") end)
    Ext.Osiris.RegisterListener("CharacterCreationStarted",0,"after",function() start("CharacterCreationStarted") end)
    Ext.Osiris.RegisterListener("CharacterCreationFinished",0,"after",function() start("CharacterCreationFinished") end)
    Ext.Osiris.RegisterListener("LevelGameplayStarted",2,"after",function() start("LevelGameplayStarted") end)
    Ext.Osiris.RegisterListener("RulesetModifierChangedFloat",3,"after",function(id,old,new)
        local i = identifiers[tostring(id):lower()]
        if not i then return end
        local v = valid(new)
        if not v then warning("event"..i,"Invalid XP ruleset value"); return end
        pending[i] = v
        if ready then refresh("RulesetModifierChangedFloat",false) end
    end)
    channel:SetHandler(function(_,user)
        -- Requests carry no curve; never accept client-authored XP values.
        if not ready then return end
        if not published then refresh("client request",false) end
        if published then pcall(function() channel:SendToClient({Curve=published},user) end) end
    end)
else
    local function request()
        ready = true
        pcall(function() channel:SendToServer({Request=true}) end)
    end
    subscribe("SessionLoaded",request)
    subscribe("ResetCompleted",request)
    channel:SetHandler(function(data)
        if not ready or type(data)~="table" or type(data.Curve)~="table" then return end
        apply(data.Curve,"server synchronization")
    end)
end
