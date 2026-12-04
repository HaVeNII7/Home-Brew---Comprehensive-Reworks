-- HomeBrew: actual-death-only Perilous Wounds and companion soul progression.
-- Requires the accompanying stats edit disabling the legacy wound functors.
local RULE = '7b71f512-6622-4b12-a33b-72cc76491de6'
local SINGLE_LIFE_RULE = 'cbc6d243-744a-4e2e-96a6-957bfec47c78'
local AVATAR = '306b9b05-1057-4770-aa17-01af21acd650'
local types = {'BLUDGEONING','PIERCING','SLASHING','ACID','COLD','FIRE','FORCE','LIGHTNING','NECROTIC','POISON','PSYCHIC','RADIANT','THUNDER'}
local valid = {}; for _, t in ipairs(types) do valid[t] = true end
local deathTypes = {CHASM='BLUDGEONING', FALL='BLUDGEONING', FALLING='BLUDGEONING', ELECTROCUTION='LIGHTNING', INCINERATE='FIRE', FROZEN='COLD', DISINTEGRATE='FORCE'}
local hits, handled, pendingSoul, pendingSingleLife = {}, {}, {}, {}
local function call(fn, ...) local ok,v = pcall(fn,...); if ok then return v end end
local function yes(v) return v == 1 or v == true end
local function no(v) return v == 0 or v == false end
local function key(s) return tostring(s):lower():match('(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$') end
local function db(name, actor)
    local rows = call(function() return Osi[name]:Get(actor) end)
    if type(rows) == 'table' then return next(rows) ~= nil end
end
local function ruleEnabled(rule)
    local v = call(Osi.GetRulesetModifierBool, rule)
    if yes(v) or no(v) then return yes(v) end
    return yes(call(Osi.CheckRulesetModifierBool, rule, 1))
end
local function enabled() return ruleEnabled(RULE) end
local function singleLifeCompanion(actor)
    -- Use the native companion roster, including camp members and hirelings.
    -- Never apply companion-only permadeath to an avatar or a summon.
    return no(call(Osi.IsSummon, actor)) and db('DB_PartOfTheTeam', actor) == true
        and no(call(Osi.IsTagged, actor, AVATAR)) and db('DB_Avatars', actor) == false
        and (db('DB_Origins', actor) == true or db('DB_Hirelings_Hired', actor) == true)
end
local function eligible(actor)
    return no(call(Osi.IsSummon, actor)) and db('DB_PartOfTheTeam', actor) == true
        and (db('DB_Players', actor) == true or db('DB_Origins', actor) == true or db('DB_Hirelings_Hired', actor) == true)
end
local function has(actor, status) return call(Osi.HasActiveStatus, actor, status) end
local function log(message) Ext.Utils.Print('[HB Perilous Wounds] '..message) end
local function apply(actor, status)
    local ok, err = pcall(Osi.ApplyStatus, actor, status, -1, 1, actor)
    if not ok then log('Apply failed: '..status..' '..tostring(err)) end
    return ok
end
local function choices(actor, category)
    local out = {}
    for i=1,6 do
        local status = 'PERILOUS_WOUNDS_'..category..'_'..i
        if no(has(actor,status)) then out[#out+1] = status end
    end
    return out
end
local function wound(actor, category)
    local options = choices(actor, category)
    -- If this damage family is exhausted, choose an unused wound in another family.
    if #options == 0 then
        for _, t in ipairs(types) do
            if t ~= category then for _, s in ipairs(choices(actor,t)) do options[#options+1] = s end end
        end
    end
    if #options == 0 then log('No unused wound for '..actor); return end
    local status = options[math.random(#options)]
    if apply(actor,status) then log(actor..' wound='..status) end
end
local function soul(actor)
    -- Match the existing MythicPermadeath story's origin/non-avatar policy.
    -- Hirelings retain their existing Mythic_Hireling rule instead.
    if db('DB_Origins', actor) ~= true or db('DB_Hirelings_Hired', actor) ~= false
        or not no(call(Osi.IsTagged, actor, AVATAR)) then return end
    local a,b,c = has(actor,'RESURRECTION_LIMIT_1'),has(actor,'RESURRECTION_LIMIT_2'),has(actor,'RESURRECTION_LIMIT_3')
    if yes(c) then return end
    if not no(c) or not (yes(b) or no(b)) or not (yes(a) or no(a)) then return end
    local tier = yes(b) and 3 or 2
    if apply(actor,'RESURRECTION_LIMIT_'..tier) then log(actor..' soul='..tier) end
end
local function clear() hits, handled, pendingSoul, pendingSingleLife = {}, {}, {}, {} end
Ext.Events.SessionLoaded:Subscribe(clear)
Ext.Osiris.RegisterListener('Resurrected',1,'after',function(actor)
    local id=key(actor); if id then hits[id],handled[id],pendingSoul[id],pendingSingleLife[id]=nil,nil,nil,nil end
end)
Ext.Osiris.RegisterListener('AttackedBy',7,'before',function(actor,owner,attacker,damageType,amount)
    if not tonumber(amount) or tonumber(amount)<=0 then return end
    local t=tostring(damageType):upper(); if not valid[t] then return end
    if not eligible(actor) then return end
    local id=key(actor); if not id or handled[id] then return end
    hits[id]={type=t, time=Ext.Timer.MonotonicTime(), downed=yes(has(actor,'DOWNED'))}
end)
Ext.Osiris.RegisterListener('StatusApplied',4,'after',function(actor,status)
    if status~='DOWNED' then return end
    local id=key(actor); if id and hits[id] then hits[id].downed=true end
end)
Ext.Osiris.RegisterListener('StatusRemoved',4,'after',function(actor,status)
    if status~='DOWNED' then return end
    local id=key(actor); if id and hits[id] then hits[id].removed=Ext.Timer.MonotonicTime() end
end)
-- Keep wound timing unchanged. Advance soul only AFTER the story goal checks
-- the pre-existing tier, so Shattered Soul permits the second resurrection.
Ext.Osiris.RegisterListener('Died',1,'before',function(actor)
    local id=key(actor); if not id or handled[id] then return end
    local hit=hits[id]; hits[id]=nil
    -- Snapshot the ruleset and eligibility at the actual death event, before
    -- native story handlers can remove this companion from the team.
    if ruleEnabled(SINGLE_LIFE_RULE) and singleLifeCompanion(actor) then
        handled[id]=true
        pendingSingleLife[id]=true
        return -- No wound or soul-tier advancement for a final death.
    end
    if not enabled() or not eligible(actor) then return end
    handled[id]=true
    local dt=tostring(call(Osi.GetDeathType,actor) or ''):upper()
    local category=valid[dt] and dt or deathTypes[dt]
    if not category and hit then
        local now=Ext.Timer.MonotonicTime()
        if now-hit.time<=2000 or (hit.downed and (not hit.removed or now-hit.removed<=2000)) then category=hit.type end
    end
    wound(actor,category or 'BLUDGEONING')
    pendingSoul[id]=true
end)
Ext.Osiris.RegisterListener('Died',1,'after',function(actor)
    local id=key(actor)
    if not id then return end
    if pendingSingleLife[id] then
        pendingSingleLife[id]=nil
        -- If the existing Mythic story already processed the last life, do
        -- not dispatch its permanent-leave procedure a second time.
        local stillOnTeam = db('DB_PartOfTheTeam', actor)
        if stillOnTeam == false then return end
        if stillOnTeam ~= true or not singleLifeCompanion(actor) then
            log('Single Life: companion ownership could not be reverified: '..actor)
            return
        end
        -- Use the same story procedure as MythicPermadeath.txt. It handles
        -- the resurrection tag, party/recruitment cleanup and quest updates.
        local ok, err = pcall(function()
            Osi.PROC_Origins_CompanionLeavePermanently(actor, 'Killed')
        end)
        if not ok then log('Single Life: permanent departure failed: '..tostring(err))
        elseif db('DB_PartOfTheTeam', actor) ~= false then
            log('Single Life: permanent departure not confirmed: '..actor)
        end
        return
    end
    if not pendingSoul[id] then return end
    pendingSoul[id]=nil
    soul(actor)
end)
