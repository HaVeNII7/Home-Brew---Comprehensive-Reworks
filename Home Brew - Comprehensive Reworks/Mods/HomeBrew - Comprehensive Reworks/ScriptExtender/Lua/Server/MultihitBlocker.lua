-- HomeBrew MHB: experimental server-side cast ownership. No polling.
-- Keep Multihit_Blocker_Applicator as an inert eligibility passive in stats.
-- Disable the old applicator/remover functors before testing.
local STATUS = 'MULTIHIT_BLOCKER'
-- Inverted checkbox: true disables multi-hit damage scaling.
local RULE = '3467c109-9fad-487c-a8d6-67d3dfe13464'
local disabled = nil
local PASSIVE = 'Multihit_Blocker_Applicator'
local DEBUG = false -- opt-in bounded test trace
local PATH = 'HomeBrew/Diagnostics/HB_MultihitBlocker_Diagnostics.txt'
local casts, owners, interruptDepth = {}, {}, 0
local trace, dirty = {}, false
local function call(fn, ...) local ok,v = pcall(fn,...); if ok then return v end end
local function read(obj,k) if obj then return call(function() return obj[k] end) end end
local function yes(v) return v == 1 or v == true end
local function no(v) return v == 0 or v == false end
local function uuid(v)
    if v == nil then return end
    local id=tostring(v):lower():match('(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$')
    if id ~= '00000000-0000-0000-0000-000000000000' then return id end
end
local function entityUuid(handle)
    return uuid(read(read(call(Ext.Entity.Get,handle),'Uuid'),'EntityUuid'))
end
local function action(v) local n=tonumber(v); if n and n>0 and n%1==0 then return n end end
local function note(...)
    if not DEBUG or #trace>=500 then return end
    local out={}; for i=1,select('#',...) do out[i]=tostring(select(i,...)) end
    trace[#trace+1]=table.concat(out,' '); dirty=true
end
local function flush()
    if not dirty then return end
    local ok,v=pcall(Ext.IO.SaveFile,PATH,table.concat(trace,'\n')..'\n')
    if ok and v~=false then dirty=false end
end
local function release(actor, id, why)
    local bucket=casts[actor]; local cast=bucket and bucket[id]
    if not cast then return end
    bucket[id]=nil; if not next(bucket) then casts[actor]=nil end
    for target in pairs(cast.targets) do
        local count=(owners[target] or 1)-1
        if count<=0 then
            owners[target]=nil
            local ok,err=pcall(Osi.RemoveStatus,target,STATUS)
            note('REMOVE',actor,id,target,ok,err)
        else owners[target]=count end
    end
    note('END',why,actor,id,cast.spell); flush()
end
local function clearActor(actor,why)
    local bucket=casts[actor]; if not bucket then return end
    local ids={}; for id in pairs(bucket) do ids[#ids+1]=id end
    for _,id in ipairs(ids) do release(actor,id,why) end
end
local function clearAll(why)
    local actors={}; for actor in pairs(casts) do actors[#actors+1]=actor end
    for _,actor in ipairs(actors) do clearActor(actor,why) end
end
-- Read once per session; committed native rule changes update the cache.
-- If the rule is temporarily unavailable, retain the original enabled behavior
-- and retry on the next cast instead of caching an unknown value.
local function blockerDisabled()
    if disabled == nil then
        local value = call(Osi.GetRulesetModifierBool,RULE)
        if yes(value) or no(value) then disabled = yes(value) end
    end
    return disabled == true
end
Ext.Osiris.RegisterListener('RulesetModifierChangedBool',3,'after',function(rule,old,new)
    if uuid(rule) ~= RULE and tostring(rule):upper() ~= STATUS then return end
    if not yes(new) and not no(new) then return end
    disabled = yes(new)
    if disabled then clearAll('ruleset-disabled') end
end)
local function start(actor,spell,_,__,story)
    if blockerDisabled() then return end
    actor,story=uuid(actor),action(story)
    if not actor or not story or not yes(call(Osi.HasPassive,actor,PASSIVE)) then return end
    casts[actor]=casts[actor] or {}
    if casts[actor][story] then return end
    casts[actor][story]={spell=tostring(spell),targets={},combat=uuid(call(Osi.CombatGetGuidFor,actor))}
    note('START',actor,story,spell)
end
local function finish(why,actor,spell,story)
    actor,story=uuid(actor),action(story)
    if not actor or not story then return end
    local c=casts[actor] and casts[actor][story]
    if c then release(actor,story,why) end
end
-- The native interrupt executor surrounds direct reaction functors. This
-- excludes all synchronous interrupt damage even if it shares the cast ID.
local function isInterrupt(e)
    local t=read(read(e,'Params'),'Type')
    return t~=nil and tostring(t)=='Interrupt'
end
Ext.Events.ExecuteFunctor:Subscribe(function(e)
    if isInterrupt(e) then interruptDepth=interruptDepth+1; note('INTERRUPT_BEGIN',interruptDepth) end
end)
Ext.Events.AfterExecuteFunctor:Subscribe(function(e)
    if isInterrupt(e) then interruptDepth=math.max(0,interruptDepth-1); note('INTERRUPT_END',interruptDepth); flush() end
end)
Ext.Events.DealtDamage:Subscribe(function(e)
    if disabled == true then return end
    local story=action(read(e,'StoryActionId'))
    local actor=entityUuid(read(e,'Caster'))
    if not actor then return end
    local cast=story and casts[actor] and casts[actor][story]
    if not cast then
        if DEBUG and #trace<500 and yes(call(Osi.HasPassive,actor,PASSIVE)) then
            note('UNMATCHED_DAMAGE',actor,story,'interrupt',interruptDepth,'spell',read(read(e,'Hit'),'SpellId')); flush()
        end
        return
    end
    local target=entityUuid(read(e,'Target'))
    local result=read(e,'Result')
    local inputHit=read(e,'Hit')
    local hit=read(result,'Hit') or inputHit
    -- Hit and Attack are distinct native structures. A populated Hit may
    -- report zero while the corresponding Attack contains the damage total.
    local resultHitAmount=tonumber(read(read(result,'Hit'),'TotalDamageDone')) or 0
    local resultAttackAmount=tonumber(read(read(result,'Attack'),'TotalDamageDone')) or 0
    local inputHitAmount=tonumber(read(inputHit,'TotalDamageDone')) or 0
    local inputAttackAmount=tonumber(read(read(e,'Attack') or read(e,'DamageSums'),'TotalDamageDone')) or 0
    local amount=math.max(resultHitAmount,resultAttackAmount,inputHitAmount,inputAttackAmount)
    local spell=read(hit,'SpellId')
    note('DAMAGE',actor,story,target,'amount',amount,'resultHit',resultHitAmount,'resultAttack',resultAttackAmount,'inputHit',inputHitAmount,'inputAttack',inputAttackAmount,'interrupt',interruptDepth,'hitSpell',spell,'castSpell',cast.spell)
    if interruptDepth>0 then note('SKIP_INTERRUPT',story); return end
    if not target or target==actor or amount<=0 then return end
    local status=read(hit,'StatusId')
    if status and tostring(status)~='' and tostring(status)~='None' then note('SKIP_STATUS_DAMAGE',status); return end
    if not yes(call(Osi.IsCharacter,target)) or not no(call(Osi.IsAlly,actor,target)) then return end
    if cast.targets[target] then note('REPEAT',story,target); return end
    -- Finite original-equivalent duration is a fail-safe if the engine never
    -- reports completion. Actual cleanup normally happens on CastedSpell.
    cast.targets[target]=true; owners[target]=(owners[target] or 0)+1
    local ok,err=pcall(Osi.ApplyStatus,target,STATUS,6.0,1,actor)
    note('APPLY',story,target,ok,err,'active',call(Osi.HasActiveStatus,target,STATUS))
    if not ok then
        cast.targets[target]=nil; owners[target]=owners[target]-1
        if owners[target]<=0 then owners[target]=nil end
    end
end)
Ext.Osiris.RegisterListener('UsingSpell',5,'before',start)
for _,name in ipairs({'CastedSpell','CastSpellFailed'}) do
    Ext.Osiris.RegisterListener(name,5,'after',function(actor,spell,_,__,story) finish(name,actor,spell,story) end)
end
Ext.Osiris.RegisterListener('TurnEnded',1,'after',function(actor) actor=uuid(actor); if actor then clearActor(actor,'turn-end') end; flush() end)
Ext.Osiris.RegisterListener('LeftCombat',2,'after',function(actor) actor=uuid(actor); if actor then clearActor(actor,'left-combat') end end)
Ext.Osiris.RegisterListener('Died',1,'after',function(actor) actor=uuid(actor); if actor then clearActor(actor,'death') end end)
Ext.Osiris.RegisterListener('CombatEnded',1,'after',function(combat)
    combat=uuid(combat); if not combat then return end
    local pending={}
    for actor,bucket in pairs(casts) do for id,c in pairs(bucket) do
        if c.combat==combat then pending[#pending+1]={actor,id} end
    end end
    for _,p in ipairs(pending) do release(p[1],p[2],'combat-end') end
    flush()
end)
Ext.Events.SessionLoaded:Subscribe(function()
    -- Do not touch entity IDs from a previous save.
    casts,owners,interruptDepth={}, {}, 0
    disabled=nil
    trace,dirty={},false; note('MHB_TEST_SESSION_RULESET_V3'); flush()
end)
