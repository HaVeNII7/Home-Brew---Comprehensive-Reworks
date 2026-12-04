-- HomeBrew: one shared damage budget per party character and their summons, per combat round.
local RULE = 'b843263f-869c-4a21-960d-867091e8bd04'
local STATUS = 'MYTHIC_DAMAGE_CAP'
local BASE_LIMIT = 600
local pools, rounds = {}, {}
local MOD = ModuleUUID or '486d1526-3505-4b09-9790-0f6a60f5ac0f'
local SAVE_KEY = 'HB_MythicDamageCap_v1'
local ready, writable = false, false
local warned = {}
local restorePending = {}
local damageFrames = {}
local DEBUG = false -- optional bounded HP trace
local traceCount = 0
local function call(fn, ...) local ok,v = pcall(fn,...); if ok then return v end end
local function yes(v) return v == 1 or v == true end
local function key(s)
    local id = tostring(s):lower():match('(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$')
    if id ~= '00000000-0000-0000-0000-000000000000' then return id end
end
-- Store only plain values; assign a fresh snapshot so SE marks the ModVar dirty.
local function warnOnce(tag, message)
    if warned[tag] then return end
    warned[tag]=true
    Ext.Utils.Print('[HB Mythic Damage Cap] '..message)
end
local registered, registerError=pcall(function()
    Ext.Vars.RegisterModVariable(MOD,SAVE_KEY,{
        Server=true, Client=false, Persistent=true, WriteableOnServer=true, SyncToClient=false,
    })
end)
if not registered then warnOnce('register','Save storage registration failed: '..tostring(registerError)) end
local function roundNumber(value)
    return type(value)=='number' and value>=1 and value<math.huge and value%1==0 and value or nil
end
local function copyState(sourcePools,sourceRounds)
    assert(type(sourcePools)=='table' and type(sourceRounds)=='table','Invalid damage cap ledger')
    local nextPools,nextRounds={},{}
    for combat,round in pairs(sourceRounds) do
        assert(key(combat)==combat and roundNumber(round),'Invalid combat round')
        nextRounds[combat]=round
    end
    for combat,group in pairs(sourcePools) do
        assert(key(combat)==combat and type(group)=='table','Invalid combat pool')
        local nextGroup={}; nextPools[combat]=nextGroup
        for id,p in pairs(group) do
            assert(type(p)=='table' and key(id)==id and type(p.owner)=='string' and key(p.owner)==id
                and type(p.total)=='number' and p.total>=0 and p.total<math.huge
                and type(p.capped)=='boolean' and type(p.applied)=='table','Invalid owner pool')
            local applied={}
            for actor,a in pairs(p.applied) do
                assert(type(a)=='string' and key(actor)==actor and key(a)==actor,'Invalid status owner')
                applied[actor]=a
            end
            nextGroup[id]={owner=p.owner,total=p.total,capped=p.capped,applied=applied}
        end
    end
    return nextPools,nextRounds
end
local function persist()
    if not ready or not writable then return end
    local ok,err=pcall(function()
        local savedPools,savedRounds=copyState(pools,rounds)
        Ext.Vars.GetModVariables(MOD)[SAVE_KEY]={version=1,pools=savedPools,rounds=savedRounds}
    end)
    if not ok then warnOnce('write','Unable to persist damage totals: '..tostring(err)) end
end
local function restore()
    pools,rounds,restorePending={},{},{}
    writable=false
    if not registered then ready=true; return end
    local ok,savedPools,savedRounds=pcall(function()
        local saved=Ext.Vars.GetModVariables(MOD)[SAVE_KEY]
        if saved==nil then return {},{} end -- saves made before this feature
        assert(type(saved)=='table' and saved.version==1,'Unknown damage cap ledger version')
        return copyState(saved.pools,saved.rounds)
    end)
    if ok then
        pools,rounds=savedPools,savedRounds
        for _,group in pairs(pools) do
            for _,p in pairs(group) do
                if p.capped then
                    local pending={}; restorePending[p]=pending
                    for id in pairs(p.applied) do pending[id]=true end
                end
            end
        end
        writable=true
    else
        warnOnce('read','Unable to restore damage totals; original save ledger will not be overwritten: '..tostring(savedPools))
    end
    ready=true
end
local function party(a)
    return yes(call(Osi.IsCharacter,a)) and (yes(call(Osi.IsPlayer,a)) or yes(call(Osi.IsPartyMember,a)))
end
local function root(a)
    local seen = {}
    for _=1,16 do
        local id=key(a)
        if not id or seen[id] or not yes(call(Osi.IsCharacter,a)) then return end
        seen[id]=true
        if not yes(call(Osi.IsSummon,a)) then if party(a) then return a,id end; return end
        a=call(Osi.CharacterGetOwner,a)
    end
end
local function enabled() return yes(call(Osi.GetRulesetModifierBool,RULE)) end
local function limit(a)
    if yes(call(Osi.HasActiveStatus,a,'CT_LONEWOLF_1')) then return BASE_LIMIT*4 end
    if yes(call(Osi.HasActiveStatus,a,'CT_LONEWOLF_2')) then return BASE_LIMIT*2 end
    return BASE_LIMIT
end
local function remove(a)
    if yes(call(Osi.HasActiveStatus,a,STATUS)) then call(Osi.RemoveStatus,a,STATUS) end
end
local function apply(p,a)
    local id=key(a)
    if not id or yes(call(Osi.IsDead,a)) then return end
    local pending=restorePending[p]
    if pending and pending[id] then
        local active=call(Osi.HasActiveStatus,a,STATUS)
        if active==0 or active==false then
            pending[id]=nil
            p.applied[id]=nil -- permit recovery of a missing saved status
        elseif yes(active) then
            pending[id]=nil -- never re-trigger an already active saved status
        end
    end
    if p.applied[id] then return end
    p.applied[id]=a -- guard against damage generated synchronously by blowback
    persist()
    -- A saved status may already be present even if its tracking entry was missing.
    if yes(call(Osi.HasActiveStatus,a,STATUS)) then return end
    local ok,err=pcall(Osi.ApplyStatus,a,STATUS,-1,1,a)
    if not ok then
        p.applied[id]=nil
        persist()
        Ext.Utils.Print('[HB Mythic Damage Cap] Apply failed: '..tostring(err))
    end
end
local function clear(p)
    restorePending[p]=nil
    for _,a in pairs(p.applied) do remove(a) end
end
local function clearCombat(combat,nextRound)
    local id=key(combat); if not id then return end
    local old=pools[id]; pools[id]=nil; rounds[id]=nextRound
    persist()
    for _,p in pairs(old or {}) do clear(p) end
end
local function clearAll()
    local old=pools; pools,rounds,restorePending={},{},{}
    persist()
    for _,group in pairs(old) do for _,p in pairs(group) do clear(p) end end
end
local function getPool(combat,owner,id,create)
    local group=pools[combat]
    if not group and create then group={}; pools[combat]=group end
    if not group then return end
    local p=group[id]
    if not p and create then p={owner=owner,total=0,capped=false,applied={}}; group[id]=p end
    return p
end
local function blowback(p,actor,combat,ownerId)
    p.capped=true
    persist()
    apply(p,p.owner)
    apply(p,actor)
    -- One bounded entity enumeration only when a pool reaches its limit.
    -- Include every living summon belonging to this owner, even if it has not acted.
    local entities=call(Ext.Entity.GetAllEntitiesWithComponent,'IsSummon')
    for _,entity in pairs(entities or {}) do
        local ok,a=pcall(function() return tostring(entity.Uuid.EntityUuid) end)
        if ok and key(a) then
            local _,id=root(a)
            if id==ownerId and key(call(Osi.CombatGetGuidFor,a))==combat then apply(p,a) end
        end
    end
end
local function countDamage(target,actor,amount)
    amount=tonumber(amount)
    if not ready or not amount or amount<=0 or not enabled() then return end
    local source,id=root(actor)
    if not id then return end
    local combat=key(call(Osi.CombatGetGuidFor,actor))
    if not combat then return end
    local victim=key(target)
    if not victim or victim==key(actor) or not yes(call(Osi.IsCharacter,target)) then return end
    local p=getPool(combat,source,id,true)
    if p.capped then apply(p,actor); return end
    p.total=p.total+amount
    local cap=limit(source)
    if p.total>=cap then
        blowback(p,actor,combat,id)
        if _G.HB_DebugConsole==true then
            Ext.Utils.Print('[HB Mythic Damage Cap] '..id..' damage='..p.total..' limit='..cap)
        end
    else
        persist()
    end
end
-- DealDamage and DealtDamage bracket the actual engine damage functor.
-- Never use rolled damage as a fallback: an unreadable HP snapshot is skipped.
local function entityId(handle)
    return call(function() return key(Ext.Entity.Get(handle).Uuid.EntityUuid) end)
end
local function hp(handle)
    local value=call(function() return Ext.Entity.Get(handle).Health.Hp end)
    if type(value)=='number' and value==value then return math.max(0,value) end
end
local function trace(...)
    if not DEBUG or traceCount>=200 then return end
    traceCount=traceCount+1
    local t={}; for i=1,select('#',...) do t[i]=tostring(select(i,...)) end
    Ext.Utils.Print('[HB Damage HP] '..table.concat(t,' '))
end
-- Ignore load-time events until the new save's own ledger has been read.
Ext.Events.SessionLoading:Subscribe(function()
    ready,writable=false,false
    pools,rounds,restorePending,damageFrames={},{},{},{}
    traceCount=0
end)
Ext.Events.SessionLoaded:Subscribe(function()
    damageFrames={}; traceCount=0
    restore()
    local setting=call(Osi.GetRulesetModifierBool,RULE)
    if setting==0 or setting==false then clearAll() end
end)
Ext.Events.DealDamage:Subscribe(function(e)
    if not ready then return end
    -- Keep every frame, including non-party damage, so nested damage can be
    -- subtracted from its parent's HP delta rather than counted twice.
    local target=entityId(e.Target)
    damageFrames[#damageFrames+1]={target=target,actor=entityId(e.Caster),
        fallback=entityId(e.Caster2),story=e.StoryActionId,before=hp(e.Target),nested=0}
end)
Ext.Events.DealtDamage:Subscribe(function(e)
    if not ready then return end
    local f=table.remove(damageFrames)
    local target=entityId(e.Target)
    local actor=entityId(e.Caster)
    if not f or f.target~=target or f.actor~=actor or f.story~=e.StoryActionId then
        damageFrames={}; trace('unmatched damage hook',target); return
    end
    if not target then return end
    local after=hp(e.Target)
    if f.before==nil or after==nil then
        -- Do not charge an enclosing hit for an unmeasurable child hit.
        for i=#damageFrames,1,-1 do
            if damageFrames[i].target==target then damageFrames[i].invalid=true; break end
        end
        trace('unavailable HP',target); return
    end
    local delta=math.max(0,f.before-after)
    -- Propagate gross HP loss to the nearest enclosing frame for this target.
    -- Inner frames have already charged their own exclusive loss.
    for i=#damageFrames,1,-1 do
        local parent=damageFrames[i]
        if parent.target==target then
            parent.nested=parent.nested+math.max(delta,f.nested)
            if f.invalid then parent.invalid=true end
            break
        end
    end
    if f.invalid then return end
    local amount=math.max(0,delta-f.nested)
    trace(target,'before',f.before,'after',after,'nested',f.nested,'counted',amount)
    if amount<=0 then return end
    if not actor or not yes(call(Osi.IsCharacter,actor)) then actor=f.fallback end
    if actor then countDamage(target,actor,amount) end
end)
-- Reset once per actual combat round, not once per individual turn.
Ext.Osiris.RegisterListener('CombatRoundStarted',2,'after',function(combat,round)
    if not ready or not enabled() then return end
    local id=key(combat); round=roundNumber(round)
    if not id or not round then return end
    if rounds[id]==round then return end -- duplicate event, including after loading
    clearCombat(combat,round)
end)
Ext.Osiris.RegisterListener('CombatEnded',1,'after',function(combat)
    if ready then clearCombat(combat) end
end)
local function reconcile(a,combat)
    if not ready then return end
    local owner,id=root(a); if not id then return end
    combat=key(combat) or key(call(Osi.CombatGetGuidFor,a))
    local p=combat and getPool(combat,owner,id,false)
    if enabled() and p and p.capped then
        apply(p,a)
    else remove(a) end
end
-- Recover missing statuses after the saved actors are available, using the same
-- reconciliation path as native turn/entry events. Unavailable actors are deferred.
Ext.Events.SessionLoaded:Subscribe(function()
    if not ready or not enabled() then return end
    for combat,group in pairs(pools) do
        for _,p in pairs(group) do
            if p.capped then
                local actors={}
                for id,a in pairs(p.applied) do actors[id]=a end
                actors[key(p.owner)]=p.owner
                for _,a in pairs(actors) do
                    if key(call(Osi.CombatGetGuidFor,a))==combat then reconcile(a,combat) end
                end
            end
        end
    end
end)
Ext.Osiris.RegisterListener('TurnStarted',1,'after',function(a) reconcile(a) end)
Ext.Osiris.RegisterListener('EnteredCombat',2,'after',function(a,combat) reconcile(a,combat) end)
local function detach(a)
    if not ready then return end
    local id=key(a); if not id then return end
    for _,group in pairs(pools) do
        for _,p in pairs(group) do
            if p.applied[id] then
                p.applied[id]=nil
                if restorePending[p] then restorePending[p][id]=nil end
                persist(); remove(a)
            end
        end
    end
end
Ext.Osiris.RegisterListener('LeftCombat',2,'after',function(a) detach(a) end)
Ext.Osiris.RegisterListener('Died',1,'after',function(a) detach(a) end)
Ext.Osiris.RegisterListener('RulesetModifierChangedBool',3,'after',function(rule,old,new)
    if ready and key(rule)==RULE and not yes(new) then clearAll() end
end)
