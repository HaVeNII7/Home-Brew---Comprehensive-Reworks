-- HomeBrew Scroll Transmog: original reversible same-slot equipment field trial.
-- On failure, reusable scroll tools and both equipment ingredients remain untouched.

local PREFIX = '[HB Scroll Transmog] '
local SavedGameplay = Ext.Require('Server/HBPersistentGameplay.lua')
local LOG_PATH = 'HomeBrew/Diagnostics/HB_ScrollTransmog_Test.txt'
local RESOURCE_STAT = 'OBJ_Scroll_ScrollofTransmogrification'
local REVERSION_STAT = 'OBJ_Scroll_ScrollofReversion'
local RESULT_STAT = 'OBJ_Scroll_TransmogToken'  -- The same ordinary native success item for BOTH recipes
local WAIT_MS = 9000
-- All native recipe input Transform fields MUST be None. Both scroll inputs
-- are REUSABLE tools: neither is consumed. Native transmog-token results provide the
-- BG3 success display, but are verified and retired by unique ID so crafting
-- does not multiply either reusable tool. The generated OBJ_Scroll_TransmogToken must be
-- unstacked, quantity 1; never delete any pre-existing transmog token.
local records = { 'HomeBrew Scroll Transmog; reusable tools, transmog-token native-result readback v18; weapon-donor-root-native-serializer v2; summoned-cross-type-private-cache; dual-wield-load-guard v1; guarded-weapon-reversion-recovery v1; general-weapon-scripted-recipe-fallback v1; native-result-post-retire-gate-repair v1' }
local waiting = nil
local sequence = 0
-- Preserve the proven armour/donor-root path byte-for-byte in behavior.
-- New weapon transactions use a separate donor-root trial; previously saved
-- source-root visual-only records keep their independent restoration route.
-- Offhand shields are ARMOUR and are NOT accepted as weapon donors or sources.
-- Jewelry, quest equipment with unknown mechanics and non-equipment are excluded.
-- Equipable.Slot is an ECS enum (MeleeMainHand), whereas Osiris
-- GetEquippedItem and weapon stat Slot use spaced names. Never pass the
-- native enum directly into GetEquippedItem or our allowed-slot checks.
local NATIVE_TO_OSIRIS_SLOT = {
    MeleeMainHand='Melee Main Weapon', MeleeOffHand='Melee Offhand Weapon',
    RangedMainHand='Ranged Main Weapon', RangedOffHand='Ranged Offhand Weapon',
}
local function osirisSlot(slot)
    local value = tostring(slot or '')
    return NATIVE_TO_OSIRIS_SLOT[value] or value
end
local WEAPON_SLOTS = {
    ['Melee Main Weapon']=true, ['Melee Offhand Weapon']=true,
    ['Ranged Main Weapon']=true, ['Ranged Offhand Weapon']=true,
}
local ALLOWED_SLOTS = {
    Breast=true, Helmet=true, Gloves=true, Boots=true, Cloak=true,
    -- Camp equipment stays restricted to its own native slot.
    VanityBody=true, VanityBoots=true,
    ['Melee Main Weapon']=true, ['Melee Offhand Weapon']=true,
    ['Ranged Main Weapon']=true, ['Ranged Offhand Weapon']=true,
}
local function isWeaponSlot(slot)
    return WEAPON_SLOTS[osirisSlot(slot)] == true
end
local function supportedSlot(slot)
    return ALLOWED_SLOTS[osirisSlot(slot)] == true
end



local function report(message)
    records[#records + 1] = tostring(message)
    if #records > 110 then table.remove(records, 2) end
    local value=tostring(message):lower()
    -- Write once on script start and on each user-triggered craft request.
    -- This distinguishes an absent native ItemCombination recipe (no request)
    -- from a rejected Lua preflight (REFUSED reason), without changing gameplay.
    if _G.HB_DebugDiagnostics == true or value:find('error',1,true)
        or value:find('failed',1,true) or value:find('refused',1,true)
        or value:find('timeout',1,true)
        or value:find('handlers_registered',1,true)
        or value:find('weapon_combo_category_',1,true)
        or value:find('weapon_creation_stat_',1,true)
        or value:find('native_combine_request',1,true)
        or value:find('combine_result',1,true)
        or value:find('weapon_optional_',1,true)
        or value:find('craft_reusable_verified',1,true)
        or value:find('weapon_generic_scripted_recipe',1,true)
        or value:find('weapon_scripted_no_token_cleanup',1,true)
        or value:find('craft_scripted_weapon_verified',1,true)
        or value:find('load_dual_wield_',1,true)
        or value:find('revert_',1,true)
        or value:find('native_combined_v14',1,true)
        or value:find('native_templates_combined_v14',1,true) then
        pcall(function() Ext.IO.SaveFile(LOG_PATH, table.concat(records, '\n') .. '\n') end)
    end
end

local function read(container, field)
    if not container then return nil end
    local ok, value = pcall(function() return container[field] end)
    if ok then return value end
end

-- Weapon creation safety: isolate source stats at creation for EVERY
-- donor-root weapon with a different stat, without altering armor.
-- Prevent donor weapon stats from being used when the donor-shaped item is
-- CREATED. The other mod
-- demonstrates the donor-root visual route, but copying native components
-- AFTER spawning cannot undo effects initialized from donor stats.
--
-- This temporarily substitutes the source stat on the shared DONOR ROOT
-- template during one protected TemplateAddTo operation. Restoration is
-- mandatory and immediate upon the matching spawn callback; a bounded timer
-- restores it on timeout. This now applies to all different-stat
-- donor-root weapon pairs; the armor branch remains unchanged.
-- Disposable-save-only:
-- the engine's
-- global template cache may have side effects that are not testable offline.
local creationStatLease = nil
local function creationStatProbePair(tx)
    -- Original weapon mechanics must be initialized at spawn time, not copied
    -- after the donor's boost/passive/status lifecycle has run. A root whose
    -- stat cannot be isolated is refused, never allowed through unaudited.
    return tx and tx.kind == 'craft' and tx.weaponDonorRoot == true
        and type(tx.originalStat) == 'string' and tx.originalStat ~= ''
        and type(tx.donorStat) == 'string' and tx.donorStat ~= ''
        and tx.originalStat ~= tx.donorStat
end
local function releaseCreationStatLease(tx, why)
    local lease = creationStatLease
    if not lease or lease.tx ~= tx then return true end
    local ok, err = pcall(function() lease.template.Stats = lease.original end)
    local after = read(lease.template, 'Stats')
    local restored = ok and tostring(after or '') == lease.original
    report('WEAPON_CREATION_STAT_RESTORE_V1 request=' .. tostring(tx.request)
        .. ' trigger=' .. tostring(why)
        .. ' restored=' .. tostring(restored)
        .. ' old=' .. lease.original .. ' readback=' .. tostring(after)
        .. ' error=' .. (ok and 'none' or tostring(err)))
    if restored then
        creationStatLease = nil
        tx.creationStatReleased = true
    else
        -- Do not proceed with another crafting request when the global
        -- donor root is not verified back to its original stat.
        tx.creationStatRestoreFailed = true
    end
    return restored
end
local function acquireCreationStatLease(tx)
    if not creationStatProbePair(tx) then return true, 'not-target-pair' end
    if creationStatLease then return false, 'creation-stat-lease-already-active' end
    if not Ext.Template or type(Ext.Template.GetRootTemplate) ~= 'function' then
        return false, 'root-template-api-unavailable'
    end
    local found, template = pcall(Ext.Template.GetRootTemplate, tx.donorRoot)
    if not found or not template then return false, 'donor-root-template-unavailable' end
    local current = tostring(read(template, 'Stats') or '')
    if current ~= tx.donorStat then
        return false, 'donor-root-stat-unexpected:' .. current
    end
    local ok, err = pcall(function() template.Stats = tx.originalStat end)
    local changed = ok and tostring(read(template, 'Stats') or '') == tx.originalStat
    if not changed then
        -- Undo a partial setter side effect before denying the transaction.
        local returned = pcall(function() template.Stats = current end)
        local after = tostring(read(template, 'Stats') or '')
        local trulyRestored = returned and after == current
        report('WEAPON_CREATION_STAT_ARM_REFUSED_V1 request=' .. tostring(tx.request)
            .. ' setter=' .. tostring(ok) .. ' restored=' .. tostring(trulyRestored)
            .. ' readback=' .. after .. ' error=' .. tostring(err))
        if not trulyRestored then
            -- A failed setter can still have a side effect. Retain the global
            -- crafting lock and retry restoration in finishDenied.
            creationStatLease = {tx=tx, template=template, original=current, root=tx.donorRoot}
            tx.creationStatRestoreFailed = true
        end
        return false, 'donor-root-stat-override-unsupported'
    end
    creationStatLease = {tx=tx, template=template, original=current, root=tx.donorRoot}
    report('WEAPON_CREATION_STAT_ARM_V1 request=' .. tostring(tx.request)
        .. ' donorRoot=' .. tostring(tx.donorRoot)
        .. ' originalDonorStat=' .. current .. ' creationStat=' .. tx.originalStat)
    return true, 'armed'
end

-- Native weapon recipes need a real ComboCategory on the weapon stat.
-- This is crafting metadata only: never alter weapon damage, flags, boosts,
-- proficiency, slot, visuals, or any existing nonempty crafting category.
local WEAPON_COMBO_CATEGORY = 'HB_TransmogWeapon'
local weaponComboCategoryReady = false
local function applyWeaponComboCategory(trigger)
    if weaponComboCategoryReady then return end
    if not Ext.Stats or type(Ext.Stats.GetStats) ~= 'function'
        or type(Ext.Stats.Get) ~= 'function' then
        report('WEAPON_COMBO_CATEGORY_UNAVAILABLE trigger=' .. tostring(trigger))
        return
    end
    local ok, names = pcall(Ext.Stats.GetStats, 'Weapon')
    if not ok or type(names) ~= 'table' then
        report('WEAPON_COMBO_CATEGORY_ENUM_FAILED trigger=' .. tostring(trigger))
        return
    end
    local matched, changed, already, occupied, rejected = 0, 0, 0, 0, 0
    local sample = nil
    for _, name in ipairs(names) do
        local found, entry = pcall(Ext.Stats.Get, name)
        if found and entry then
            local slot = tostring(read(entry, 'Slot') or '')
            local group = tostring(read(entry, 'Weapon Group') or '')
            if isWeaponSlot(slot) and (group == 'SimpleMeleeWeapon'
                or group == 'MartialMeleeWeapon' or group == 'SimpleRangedWeapon'
                or group == 'MartialRangedWeapon') then
                matched = matched + 1
                local existing = read(entry, 'ComboCategory')
                if existing == WEAPON_COMBO_CATEGORY then
                    already = already + 1
                elseif existing ~= nil and tostring(existing) ~= '' then
                    occupied = occupied + 1
                else
                    local written = pcall(function() entry.ComboCategory = WEAPON_COMBO_CATEGORY end)
                    if written and read(entry, 'ComboCategory') == WEAPON_COMBO_CATEGORY then
                        if trigger ~= 'StatsLoaded' then
                            -- The late fallback needs explicit client synchronization.
                            local synced = pcall(function() entry:Sync() end)
                            if not synced then
                                report('WEAPON_COMBO_CATEGORY_LATE_SYNC_REFUSED stat=' .. tostring(name))
                            end
                        end
                        changed = changed + 1
                        if not sample then sample = tostring(name) end
                    else
                        rejected = rejected + 1
                    end
                end
            end
        end
    end
    weaponComboCategoryReady = (changed + already) > 0
    report('WEAPON_COMBO_CATEGORY_SETUP trigger=' .. tostring(trigger)
        .. ' eligible=' .. tostring(matched) .. ' assigned=' .. tostring(changed)
        .. ' already=' .. tostring(already) .. ' existingPreserved=' .. tostring(occupied)
        .. ' rejected=' .. tostring(rejected) .. ' sample=' .. tostring(sample))
end
Ext.Events.StatsLoaded:Subscribe(function()
    weaponComboCategoryReady = false
    applyWeaponComboCategory('StatsLoaded')
end)
Ext.Events.SessionLoading:Subscribe(function()
    if not weaponComboCategoryReady then applyWeaponComboCategory('SessionLoading') end
end)

local function component(entity, name)
    if not entity then return nil end
    local ok, value = pcall(function() return entity:GetComponent(name) end)
    if ok then return value end
end

local function entityFor(id)
    local ok, value = pcall(Ext.Entity.Get, id)
    if ok then return value end
end
local function itemSlot(id)
    local e = entityFor(id)
    local slot = e and component(e, 'Equipable')
    return slot and osirisSlot(read(slot, 'Slot')) or nil
end

local function root(id)
    local ok, value = pcall(Osi.GetTemplate, id)
    if not ok or type(value) ~= 'string' then return nil end
    return value:match('(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$')
end

local function stat(id)
    local templateRoot = root(id)
    if not templateRoot then return nil end
    local ok, template = pcall(Ext.Template.GetRootTemplate, templateRoot)
    if ok and template then return tostring(read(template, 'Stats') or ''), template end
end

local function installedStat(id)
    local ok, result = pcall(Osi.GetStatString, id)
    if not ok or type(result) ~= 'string' or result == '' then return nil end
    return result
end

local function itemExists(id)
    if type(id) ~= 'string' then return false end
    local ok, exists = pcall(Osi.Exists, id)
    return ok and exists == 1
end

local function inventoryOwner(id)
    local ok, owner = pcall(Osi.GetInventoryOwner, id)
    return ok and owner or nil
end

-- Osiris NameGUIDs can have different names but refer to the same UUID.
-- The first-character-owner query resolves the actual character holding an
-- item, including items inside a container, without relying on item theft
-- ownership metadata or UI selection state.
local function uuidSuffix(id)
    if type(id) ~= 'string' then return nil end
    local uuid = id:match('(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$')
    return uuid and uuid:lower() or nil
end

local function sameEntity(a, b)
    if type(a) ~= 'string' or type(b) ~= 'string' then return false end
    if a == b then return true end
    local x, y = uuidSuffix(a), uuidSuffix(b)
    return x ~= nil and y ~= nil and x == y
end

local function firstCharacterOwner(id)
    local ok, owner = pcall(Osi.GetFirstInventoryOwnerCharacter, id)
    return ok and owner or nil
end

local function ownedBy(actor, item)
    return sameEntity(inventoryOwner(item), actor)
        or sameEntity(firstCharacterOwner(item), actor)
end

local function scrollMatches(id)
    if not itemExists(id) then return false end
    return installedStat(id) == RESOURCE_STAT and stat(id) == RESOURCE_STAT
end

local function reversionMatches(id)
    if not itemExists(id) then return false end
    return installedStat(id) == REVERSION_STAT and stat(id) == REVERSION_STAT
end

local function singleItem(id)
    local ok, amount = pcall(Osi.GetStackAmount, id)
    return ok and amount == 1
end

local function nativeTokenMatches(id)
    return itemExists(id) and installedStat(id) == RESULT_STAT and stat(id) == RESULT_STAT
end

local function snapshot(value)
    local ok, result = pcall(Ext.Types.Serialize, value)
    if ok and type(result) == 'table' then return result end
end

local function scalarSignature(value, level, seen)
    level, seen = level or 0, seen or {}
    if level > 10 then return nil end
    local t = type(value)
    if t == 'string' then return 's' .. value end
    if t == 'number' then return 'n' .. tostring(value) end
    if t == 'boolean' then return tostring(value) end
    if t == 'nil' then return 'nil' end
    if t ~= 'table' or seen[value] then return nil end
    seen[value] = true
    local keys = {}
    for key in pairs(value) do
        if type(key) ~= 'string' and type(key) ~= 'number' then return nil end
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a,b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, key in ipairs(keys) do
        local v = scalarSignature(value[key], level + 1, seen)
        if not v then seen[value] = nil return nil end
        out[#out + 1] = tostring(key) .. '=' .. v
    end
    seen[value] = nil
    return '{' .. table.concat(out, ';') .. '}'
end

-- Visual-only replacement v1. A disposable replacement MUST be spawned from the
-- SOURCE root. The donor supplies ONLY its serialized Equipment.Visuals.
-- `CreateCacheTemplate` is called on the destination first; never write a shared
-- root template or mutate the donor's own visual object/proxy.
local function donorVisualData(donorRoot)
    if type(donorRoot) ~= 'string' then return nil, 'no-donor-root' end
    local ok, template = pcall(Ext.Template.GetRootTemplate, donorRoot)
    if not ok or not template then return nil, 'donor-root-unavailable' end
    local equipment = read(template, 'Equipment')
    local visualData = snapshot(read(equipment, 'Visuals'))
    if not visualData or not scalarSignature(visualData) then
        return nil, 'donor-visuals-not-serializable'
    end
    return visualData
end

local function expectedDonorVisualSignature(donorRoot)
    local visualData = donorVisualData(donorRoot)
    return visualData and scalarSignature(visualData) or nil
end

local function itemVisualSignature(item)
    local entity = entityFor(item)
    local serverItem = component(entity, 'ServerItem')
    local visualData = snapshot(read(read(read(serverItem, 'Template'), 'Equipment'), 'Visuals'))
    return visualData and scalarSignature(visualData) or nil
end

-- Weapon models live on the root template's VisualTemplate, rather than the
-- race-keyed Equipment.Visuals used by armour. Copy only this per-item field.
local function weaponModelReference(donorRoot)
    if type(donorRoot) ~= 'string' or donorRoot == '' then
        return nil, 'weapon-donor-root-missing'
    end
    local ok, donor = pcall(Ext.Template.GetRootTemplate, donorRoot)
    if not ok or not donor then return nil, 'weapon-donor-template-unavailable' end
    local model = read(donor, 'VisualTemplate')
    if model == nil then return nil, 'weapon-donor-visual-template-missing' end
    local ref = tostring(model)
    if not ref:match('^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$') then
        return nil, 'weapon-donor-visual-template-invalid:' .. ref
    end
    return ref
end

local function weaponModelSignature(reference)
    return reference and 'weapon-model:' .. tostring(reference) or nil
end

local function expectedDonorWeaponModelSignature(donorRoot)
    return weaponModelSignature(weaponModelReference(donorRoot))
end

local function itemWeaponModelSignature(item)
    local e = entityFor(item)
    local serverItem = component(e, 'ServerItem')
    local template = read(serverItem, 'Template')
    local model = template and read(template, 'VisualTemplate')
    return model and weaponModelSignature(tostring(model)) or nil
end

local function transplantDonorWeaponModel(cache, donorRoot)
    if not cache then return false, 'weapon-instance-template-missing' end
    local model, err = weaponModelReference(donorRoot)
    if not model then return false, err end
    local sourceModel = read(cache, 'VisualTemplate')
    if sourceModel == nil or tostring(sourceModel) == '' then
        return false, 'source-weapon-visual-template-unreadable'
    end
    -- These fields must not move even if the engine invokes a template setter.
    local fields = {'Stats', 'PhysicsTemplate', 'EquipmentTypeID', 'Icon',
        'ParentTemplateId', 'MaterialPreset', 'ColorPreset'}
    local baseline = {}
    for _, field in ipairs(fields) do baseline[field] = tostring(read(cache, field)) end
    local written, reason = pcall(function() cache.VisualTemplate = model end)
    if not written or tostring(read(cache, 'VisualTemplate')) ~= model then
        return false, 'weapon-instance-model-write-refused:' .. tostring(reason)
    end
    for _, field in ipairs(fields) do
        if tostring(read(cache, field)) ~= baseline[field] then
            return false, 'weapon-model-write-changed-' .. field
        end
    end
    report('WEAPON_VISUAL_TEMPLATE_V1 model=' .. model
        .. ' sourceModel=' .. tostring(sourceModel) .. ' donorRoot=' .. donorRoot)
    return true, weaponModelSignature(model)
end

local function transplantDonorVisuals(cache, donorRoot)
    local equipment = read(cache, 'Equipment')
    if not equipment then return false, 'source-equipment-template-missing' end
    local sourceEquipment = snapshot(equipment)
    if not sourceEquipment or not scalarSignature(sourceEquipment) then
        return false, 'source-equipment-unserializable'
    end
    local originalVisuals = sourceEquipment.Visuals
    if type(originalVisuals) ~= 'table' then
        return false, 'source-visuals-not-in-serialized-equipment'
    end
    local donorVisuals, err = donorVisualData(donorRoot)
    if not donorVisuals then return false, err end
    local expectedSignature = scalarSignature(donorVisuals)
    if not expectedSignature then return false, 'donor-visual-signature-invalid' end
    -- Serialize creates standalone Lua tables; do not assign a live C++ donor
    -- proxy, and do not alter other Equipment fields. A full parent readback
    -- proves that only the Visuals child changed.
    local desired = snapshot(equipment)
    if not desired or not scalarSignature(desired) then
        return false, 'source-equipment-resnapshot-failed'
    end
    desired.Visuals = donorVisuals
    local ok, result = pcall(Ext.Types.Unserialize, equipment, desired)
    if not ok or result == false then return false, 'instance-visual-write-refused:' .. tostring(result) end
    local after = snapshot(read(cache, 'Equipment'))
    if not after or scalarSignature(after) ~= scalarSignature(desired) then
        return false, 'instance-equipment-readback-differs'
    end
    local visualNow = snapshot(read(read(cache, 'Equipment'), 'Visuals'))
    if not visualNow or scalarSignature(visualNow) ~= expectedSignature then
        return false, 'donor-visual-readback-mismatch'
    end
    -- Do not mistake an unmodified source visual for a successful donor change.
    -- Identical source/donor visual data is allowed; it is already visually exact.
    return true, expectedSignature
end

-- BG3 builds equipped visuals from its live visual ECS state, not merely
-- ServerItem.Template.Equipment.Visuals. Keep the mechanical source item/root
-- unchanged; change only the visual component's presentation template and
-- replicate that one component. This is an experimental renderer cue, not a
-- claim that template readback proves the on-screen model has changed.
local function cueDonorVisualRoot(itemId, sourceRoot, donorRoot)
    local e = entityFor(itemId)
    if not e then return false, 'visual-owner-not-resolved' end
    local visual = component(e, 'GameObjectVisual')
    if not visual then return false, 'game-object-visual-not-present' end
    -- Native visual components need not serialize to an ordinary Lua table.
    -- Compare every exposed scalar field, not an opaque component proxy.
    local fields = {'RootTemplateType', 'Icon', 'Scale', 'Type'}
    local baseline = {}
    for _, field in ipairs(fields) do
        local value = read(visual, field)
        if value == nil then return false, 'visual-field-unreadable:' .. field end
        baseline[field] = tostring(value)
    end
    local originalVisualRoot = tostring(read(visual, 'RootTemplateId') or '')
    local uuidPattern = '^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$'
    if not originalVisualRoot:match(uuidPattern) or not tostring(donorRoot or ''):match(uuidPattern) then
        return false, 'visual-root-invalid-or-unavailable:' .. originalVisualRoot
    end
    -- The live renderer root is an engine-created visual identifier, not the
    -- item's Osi.GetTemplate root. Do not require those identifiers to match.
    if originalVisualRoot ~= donorRoot then
        local wrote, err = pcall(function() visual.RootTemplateId = donorRoot end)
        if not wrote or tostring(read(visual, 'RootTemplateId')) ~= donorRoot then
            return false, 'visual-root-write-refused:' .. tostring(err)
        end
    end
    for _, field in ipairs(fields) do
        if tostring(read(visual, field)) ~= baseline[field] then
            return false, 'other-visual-component-field-changed:' .. field
        end
    end
    local replicated, result = pcall(function() return e:Replicate('GameObjectVisual') end)
    if not replicated or result == false then
        pcall(function() visual.RootTemplateId = originalVisualRoot end)
        return false, 'visual-component-replication-failed:' .. tostring(result)
    end
    report('WEAPON_RENDERER_CUE_V2 item=' .. tostring(itemId)
        .. ' previousLiveRoot=' .. originalVisualRoot
        .. ' donorRoot=' .. tostring(donorRoot)
        .. ' rootType=' .. baseline.RootTemplateType
        .. ' readbackRoot=' .. tostring(read(visual, 'RootTemplateId')))
    -- Mechanical root and stat are independently verified by the transaction.
    return true, originalVisualRoot
end

local function sourceRootIdentityMatches(item, sourceRoot, sourceStat)
    local e = entityFor(item)
    local template = read(component(e, 'ServerItem'), 'Template')
    return type(sourceRoot) == 'string' and sourceRoot ~= ''
        and root(item) == sourceRoot
        and stat(item) == sourceStat
        and installedStat(item) == sourceStat
        and template and tostring(read(template, 'Stats')) == sourceStat
end

-- The item Stats entry defines the expected proficiency group, but the donor
-- root may leave the runtime ECS proficiency component in its donor category.
-- Osiris IsEquipmentWithProficiency is a query that can fail when a group is
-- not matched; it is NOT a reliable four-category fingerprint, and MUST NOT
-- be used to gate the recipe. Use the authoritative source stat plus its
-- actual native item components instead. Do not clone engine-owned components.
-- BG3SE exposes ProficiencyGroupFlags stat fields as Lua arrays of flag names,
-- not necessarily strings. tostring(table) produces a different pointer-like
-- value on separate reads; comparing those pointers previously caused every
-- recipe to be rolled back as "source-group-drift" even when the flags matched.
-- Canonicalize the actual enum values, independent of table identity and order.
local function normalizeProficiencyFlags(value)
    if value == nil then return '', nil end
    local kind = type(value)
    if kind == 'userdata' then
        value = snapshot(value)
        kind = type(value)
    end
    local names = {}
    local count = 0
    local function add(name)
        if type(name) ~= 'string' then return false end
        name = name:match('^%s*(.-)%s*$')
        if name == '' or name == 'None' then return true end
        if not name:match('^[%a_][%w_]*$') then return false end
        if not names[name] then
            count = count + 1
            if count > 64 then return false end
            names[name] = true
        end
        return true
    end
    if kind == 'string' then
        for name in (value .. ';'):gmatch('(.-);') do
            if not add(name) then return nil, 'invalid-proficiency-flag-string' end
        end
    elseif kind == 'table' then
        for key, flag in pairs(value) do
            if type(key) == 'number' and type(flag) == 'string' then
                if not add(flag) then return nil, 'invalid-proficiency-array-entry' end
            elseif type(key) == 'string' and type(flag) == 'boolean' then
                if flag and not add(key) then return nil, 'invalid-proficiency-set-entry' end
            else
                return nil, 'unknown-proficiency-flag-representation'
            end
        end
    else
        return nil, 'unreadable-proficiency-flags:' .. kind
    end
    local sorted = {}
    for name in pairs(names) do sorted[#sorted + 1] = name end
    table.sort(sorted)
    return table.concat(sorted, ';'), nil
end

local function statsProficiency(statsId)
    if type(statsId) ~= 'string' or statsId == '' then
        return nil, 'missing-item-stat'
    end
    local ok, object = pcall(Ext.Stats.Get, statsId)
    if not ok or not object then return nil, 'item-stats-unavailable:' .. statsId end
    local value = read(object, 'Proficiency Group')
    return normalizeProficiencyFlags(value)
end

local function proficiencySignature(item)
    if not itemExists(item) then return nil, 'item-unavailable' end
    local itemStat = installedStat(item)
    if not itemStat then return nil, 'item-runtime-stat-unavailable' end
    return statsProficiency(itemStat)
end

-- Weapon models may influence grip, handedness, animation and projectile
-- semantics independently of the source stat override. For the donor-root
-- visual route, admit only weapons of the SAME concrete proficiency category,
-- main/offhand slot and structural wield profile. This is more conservative
-- than allowing a longsword to masquerade as a bow or greataxe.
local WEAPON_WIELD_FLAGS = {
    TwoHanded=true, Versatile=true, Light=true, Heavy=true, Finesse=true,
    Reach=true, Ammunition=true, Loading=true, Thrown=true,
}
local WEAPON_GROUPS = {
    SimpleMeleeWeapon=true, MartialMeleeWeapon=true,
    SimpleRangedWeapon=true, MartialRangedWeapon=true,
}
local function weaponWieldProfile(stats)
    local flags, err = normalizeProficiencyFlags(read(stats, 'Weapon Properties'))
    if not flags then return nil, 'weapon-flags:' .. tostring(err) end
    local present = {}
    for flag in (flags .. ';'):gmatch('(.-);') do
        if WEAPON_WIELD_FLAGS[flag] then present[#present + 1] = flag end
    end
    return table.concat(present, ';')
end

-- Weapon is a native ECS proxy that can contain engine-owned objects which
-- Ext.Types.Serialize cannot always represent as plain Lua tables. New weapon
-- outputs are constructed from the SOURCE root and retain the SOURCE stat.
-- Validate that immutable identity and readable gameplay fields instead of
-- serializing/unserializing or writing the opaque native Weapon component.
local WEAPON_AUDIT_FIELDS = {
    'DamageDice', 'DamageRange', 'WeaponRange', 'WeaponProperties',
    'DamageType', 'WeaponType', 'WeaponGroup', 'VersatileDamage',
    'WeaponDamage', 'DamageTypeList',
}
local function weaponFieldSignature(value)
    local kind = type(value)
    if kind == 'string' or kind == 'number' or kind == 'boolean' then
        return kind .. ':' .. tostring(value)
    end
    local serialized = snapshot(value)
    local signature = serialized and scalarSignature(serialized)
    if signature then return signature end
    if kind == 'userdata' then
        local numericFlags = read(value, '__Value')
        if type(numericFlags) == 'number' then return 'flags:' .. tostring(numericFlags) end
        local label = tostring(value)
        if label ~= '' and not label:find('0x%x+') and not label:find('Entity %(') then
            return 'enum:' .. label
        end
    end
end
local function weaponComponentSignature(id)
    local weapon = component(entityFor(id), 'Weapon')
    if not weapon then return nil, 'weapon-component-missing' end
    local itemRoot, itemStat, rootStat = root(id), installedStat(id), stat(id)
    if not itemRoot or not itemStat or itemStat == '' or rootStat ~= itemStat then
        return nil, 'weapon-root-or-stat-unverified'
    end
    local fields = {}
    for _, field in ipairs(WEAPON_AUDIT_FIELDS) do
        local value = read(weapon, field)
        if value ~= nil then
            local signature = weaponFieldSignature(value)
            if signature then fields[#fields + 1] = field .. '=' .. signature end
        end
    end
    -- The same root + stat is the critical invariant: it ensures that BG3
    -- created the replacement's native weapon mechanics from the original
    -- template, not the donor. Field readbacks add comparison when exposed.
    return itemRoot .. '|' .. itemStat .. '|' .. table.concat(fields, ';'), #fields
end

local function sameWeaponMechanics(original, replacement)
    local source, sourceWhy = weaponComponentSignature(original)
    if not source then return false, 'source-' .. tostring(sourceWhy) end
    local result, resultWhy = weaponComponentSignature(replacement)
    if not result then return false, 'output-' .. tostring(resultWhy) end
    if source ~= result then return false, 'weapon-component-differs-from-source' end
    return true
end

-- The donor-root appearance trial intentionally has a different template
-- identity from the original. Compare source weapon's readable functional
-- fields, not the root UUID. Never treat a matching stat string alone as proof.
local function weaponFunctionalSignature(id)
    local native = component(entityFor(id), 'Weapon')
    if not native then return nil, 'missing-native-weapon' end
    local properties = {}
    for _, name in ipairs(WEAPON_AUDIT_FIELDS) do
        local v = read(native, name)
        if v ~= nil then
            local sig = weaponFieldSignature(v)
            if not sig then return nil, 'unreadable-field:' .. name end
            properties[#properties + 1] = name .. '=' .. sig
        end
    end
    if #properties < 3 then return nil, 'insufficient-readable-weapon-fields:' .. #properties end
    return table.concat(properties, ';'), #properties
end

local function sameDonorWeaponMechanics(original, replacement)
    if not component(entityFor(original), 'Weapon') or not component(entityFor(replacement), 'Weapon') then
        return false, 'weapon-component-missing'
    end
    local sourceStat = installedStat(original)
    if not sourceStat or sourceStat ~= installedStat(replacement)
        or stat(original) ~= sourceStat then
        return false, 'weapon-installed-source-stat-not-matching'
    end
    local from, countOrError = weaponFunctionalSignature(original)
    if not from then return false, 'source:' .. tostring(countOrError) end
    local to, countOrErrorTo = weaponFunctionalSignature(replacement)
    if not to then return false, 'output:' .. tostring(countOrErrorTo) end
    if from ~= to then return false, 'weapon-native-fields-differ' end
    return true, 'source-stats-and-' .. tostring(countOrError) .. '-native-fields-matched'
end

-- Transmog Enhanced demonstrates native component-to-component reserialization
-- on donor-root equipment. Use this ONLY for a new weapon output and confirm
-- the readable fields. Do not transfer the original's entity, template, root,
-- visual, or live boost handles.
local function copyDonorWeaponNative(source, destination, originalID, outputID)
    local from = component(source, 'Weapon')
    local to = component(destination, 'Weapon')
    if not from or not to then return false, 'weapon-copy-component-missing' end
    -- TryToReserializeObject is a private helper in Transmog Enhanced, not an
    -- Ext.Utils API. Perform the same protected operation with BG3SE's real
    -- Ext.Types functions, restricted to the disposable weapon output.
    local serializeOk, payload = pcall(Ext.Types.Serialize, from)
    if not serializeOk or payload == nil then
        return false, 'native-weapon-serialize-refused:' .. tostring(payload)
    end
    local writeOk, writeResult = pcall(Ext.Types.Unserialize, to, payload)
    if not writeOk or writeResult == false then
        return false, 'native-weapon-unserialize-refused:' .. tostring(writeResult)
    end
    local replicated, replicateErr = pcall(function() destination:Replicate('Weapon') end)
    if not replicated then return false, 'native-weapon-replicate-refused:' .. tostring(replicateErr) end
    local verified, why = sameDonorWeaponMechanics(originalID, outputID)
    report('WEAPON_DONOR_NATIVE_COPY_V1 result=' .. tostring(verified) .. ' detail=' .. tostring(why))
    if not verified then return false, why end
    return true, 'native-weapon-fields-copied-and-verified'
end

local function verifyCraftWeapon(tx, output)
    if tx.weaponDonorRoot then return sameDonorWeaponMechanics(tx.original, output) end
    return sameWeaponMechanics(tx.original, output)
end

local function isDonorWeaponMode(mode)
    return mode == 'DonorRootWeaponV1' or mode == 'DonorRootWeaponV2'
end

local function compatibleWeaponDonor(target, donor, slot, sourceStat, donorStat)
    if not isWeaponSlot(slot) then return false, 'not-a-weapon-slot' end
    local sourceEntity, donorEntity = entityFor(target), entityFor(donor)
    if not component(sourceEntity, 'Weapon') or not component(donorEntity, 'Weapon')
        or component(sourceEntity, 'Armor') or component(donorEntity, 'Armor') then
        return false, 'weapon-components-or-shield-category-mismatch'
    end
    local sourceSig, sourceFields = weaponComponentSignature(target)
    local donorSig, donorFields = weaponComponentSignature(donor)
    if not sourceSig or not donorSig then
        return false, 'weapon-component-preflight:' .. tostring(sourceFields or donorFields)
    end
    report('WEAPON_COMPONENT_IDENTITY_V2 sourceFields=' .. tostring(sourceFields)
        .. ' donorFields=' .. tostring(donorFields)
        .. ' sourceRoot=' .. tostring(root(target))
        .. ' donorRoot=' .. tostring(root(donor)))
    local okS, sourceStats = pcall(Ext.Stats.Get, sourceStat)
    local okD, donorStats = pcall(Ext.Stats.Get, donorStat)
    if not okS or not okD or not sourceStats or not donorStats then
        return false, 'weapon-stats-not-readable'
    end
    local groupS, groupD = tostring(read(sourceStats, 'Weapon Group') or ''),
        tostring(read(donorStats, 'Weapon Group') or '')
    if not WEAPON_GROUPS[groupS] or not WEAPON_GROUPS[groupD] then
        return false, 'weapon-group-unsupported:' .. groupS .. ':' .. groupD
    end
    -- Different weapon types are only visual alternatives. Preserve source
    -- gameplay fields by validating the clone against the SOURCE, not donor.
    -- Still require both models to be in the same melee/ranged family and
    -- to occupy the same physical equipment slot (no bows -> swords).
    local meleeS, meleeD = groupS:find('Melee', 1, true) ~= nil,
        groupD:find('Melee', 1, true) ~= nil
    if meleeS ~= meleeD then
        return false, 'weapon-melee-ranged-family-incompatible:' .. groupS .. ':' .. groupD
    end
    local statSlotS, statSlotD = tostring(read(sourceStats, 'Slot') or ''),
        tostring(read(donorStats, 'Slot') or '')
    if not isWeaponSlot(statSlotS) or statSlotS ~= statSlotD or statSlotS ~= slot then
        return false, 'weapon-physical-slot-incompatible:' .. statSlotS .. ':' .. statSlotD
    end
    local profS, profSWhy = statsProficiency(sourceStat)
    local profD, profDWhy = statsProficiency(donorStat)
    if not profS or not profD or profS == '' or profD == '' then
        return false, 'weapon-class-unreadable:' .. tostring(profSWhy or profS)
            .. ':' .. tostring(profDWhy or profD)
    end
    local wieldS, wieldSWhy = weaponWieldProfile(sourceStats)
    local wieldD, wieldDWhy = weaponWieldProfile(donorStats)
    if not wieldS or not wieldD then
        return false, 'weapon-wield-profile-unreadable:' .. tostring(wieldSWhy or wieldS)
            .. ':' .. tostring(wieldDWhy or wieldD)
    end
    local crossProfile = groupS ~= groupD or profS ~= profD or wieldS ~= wieldD
    if crossProfile then
        report('WEAPON_CROSS_TYPE_TRIAL_V1 sourceGroup=' .. groupS
            .. ' donorGroup=' .. groupD
            .. ' sourceProficiency=' .. profS
            .. ' donorProficiency=' .. profD
            .. ' sourceWield=' .. wieldS
            .. ' donorWield=' .. wieldD
            .. ' gameplayOwner=source')
    end
    return true, groupS .. ':' .. profS .. ':' .. wieldS, crossProfile
end

-- Fingerprint only scalar/serializable flag data. If the native type cannot be
-- meaningfully read, refuse rather than claim we proved item classification.
local function nativeFlagsSignature(flags)
    if flags == nil then return nil end
    local kind = type(flags)
    if kind == 'string' or kind == 'number' or kind == 'boolean' then
        return kind .. ':' .. tostring(flags)
    end
    local serialized = snapshot(flags)
    if serialized then return scalarSignature(serialized) end
    local value = tostring(flags)
    -- Avoid comparing heap pointer strings from opaque userdata proxies.
    if value:find('0x%x+') then return nil end
    if value ~= '' then return value end
end

local function sameProficiency(original, replacement, expected)
    local source, sourceErr = proficiencySignature(original)
    if not source then return false, 'source:' .. tostring(sourceErr) end
    if expected and source ~= expected then return false, 'source-group-drift:' .. source end
    local target, targetErr = proficiencySignature(replacement)
    if not target then return false, 'output:' .. tostring(targetErr) end
    if source ~= target then
        return false, 'stat-proficiency-mismatch:source=' .. source .. ':output=' .. target
    end
    local oldEntity, newEntity = entityFor(original), entityFor(replacement)
    local oldComponent = component(oldEntity, 'ProficiencyGroup')
    local newComponent = component(newEntity, 'ProficiencyGroup')
    if (oldComponent == nil) ~= (newComponent == nil) then
        return false, 'native-proficiency-component-presence-mismatch'
    end
    if oldComponent and newComponent then
        local oldSig = nativeFlagsSignature(read(oldComponent, 'Flags'))
        local newSig = nativeFlagsSignature(read(newComponent, 'Flags'))
        if not oldSig or not newSig then return false, 'native-proficiency-flags-unreadable' end
        if oldSig ~= newSig then
            return false, 'native-proficiency-flags-mismatch:source=' .. oldSig .. ':output=' .. newSig
        end
    end
    local originalServer = component(oldEntity, 'ServerProficiencyGroupStats')
    local outputServer = component(newEntity, 'ServerProficiencyGroupStats')
    if (originalServer == nil) ~= (outputServer == nil) then
        return false, 'native-proficiency-stats-component-presence-mismatch'
    end
    if originalServer and outputServer then
        local sourceServerStat = read(originalServer, 'Stats')
        local outputServerStat = read(outputServer, 'Stats')
        if tostring(sourceServerStat) ~= tostring(outputServerStat) then
            return false, 'native-proficiency-stats-mismatch'
        end
    end
    return true, source
end

local function synchronizeNativeProficiency(original, replacement, statsId)
    if not original or not replacement or type(statsId) ~= 'string' then
        return false, 'missing-source-target-or-stat'
    end
    local sourceGroup, groupErr = statsProficiency(statsId)
    if not sourceGroup then return false, groupErr end
    local originalGroup = component(original, 'ProficiencyGroup')
    local outputGroup = component(replacement, 'ProficiencyGroup')
    if (originalGroup == nil) ~= (outputGroup == nil) then
        return false, 'required-native-proficiency-component-missing'
    end
    if originalGroup then
        local sourceFlags = read(originalGroup, 'Flags')
        local expectedSig = nativeFlagsSignature(sourceFlags)
        if not expectedSig then return false, 'source-proficiency-flags-unreadable' end
        -- Assign individual scalar/flag field; do not Unserialize the component.
        local written, writeErr = pcall(function() outputGroup.Flags = sourceFlags end)
        local currentSig = nativeFlagsSignature(read(outputGroup, 'Flags'))
        if not written or currentSig ~= expectedSig then
            return false, 'native-proficiency-flags-write-refused:' .. tostring(writeErr)
        end
        local replicated, replicateErr = pcall(function()
            replacement:Replicate('ProficiencyGroup')
        end)
        if not replicated then
            return false, 'native-proficiency-replication-failed:' .. tostring(replicateErr)
        end
    elseif sourceGroup ~= '' then
        return false, 'armour-proficiency-component-missing'
    end
    local oldServerStats = component(original, 'ServerProficiencyGroupStats')
    local newServerStats = component(replacement, 'ServerProficiencyGroupStats')
    if (oldServerStats == nil) ~= (newServerStats == nil) then
        return false, 'native-proficiency-stat-component-missing'
    end
    if newServerStats then
        local sourceValue = read(oldServerStats, 'Stats')
        if sourceValue == nil then return false, 'source-native-proficiency-stat-unreadable' end
        local ok, err = pcall(function() newServerStats.Stats = sourceValue end)
        if not ok or tostring(read(newServerStats, 'Stats')) ~= tostring(sourceValue) then
            return false, 'native-proficiency-stat-write-refused:' .. tostring(err)
        end
    end
    return true, 'native-proficiency-fields-synchronized:' .. tostring(sourceGroup)
end

local function donorRootIdentityMatches(item, donorRoot, sourceStat)
    local e = entityFor(item)
    local template = read(component(e, 'ServerItem'), 'Template')
    return root(item) == donorRoot and installedStat(item) == sourceStat
        and template and tostring(read(template, 'Stats')) == sourceStat
end

-- The established armour route still spawns a donor-root clone. Weapons now
-- spawn from the source root; their instance cache receives only donor visuals.
-- Check both roots AND the exact cached appearance after each asynchronous
-- equip/escrow transition. No donor-root stat override for new weapons.
local function craftOutputMatches(tx, output, requireVisualCue)
    if not tx or not itemExists(output) then return false end
    if tx.weaponVisualOnly then
        if not sourceRootIdentityMatches(output, tx.sourceRoot, tx.originalStat)
            or itemWeaponModelSignature(output) ~= tx.appliedVisualSignature then
            return false
        end
        if requireVisualCue then
            local visual = component(entityFor(output), 'GameObjectVisual')
            if not visual or tostring(read(visual, 'RootTemplateId') or '') ~= tx.donorRoot then
                return false
            end
        end
        return true
    end
    if tx.weaponDonorRoot then
        return donorRootIdentityMatches(output, tx.donorRoot, tx.originalStat)
            and itemWeaponModelSignature(output) == tx.appliedVisualSignature
    end
    return donorRootIdentityMatches(output, tx.donorRoot, tx.originalStat)
        and itemVisualSignature(output) == tx.appliedVisualSignature
end

-- Clone only explicit gameplay components, not identity, template, physics or owner records.
-- A component that cannot be read back exactly causes the entire craft to be refused.
local REQUIRED = {'Data', 'Equipable', 'Armor'}
local WEAPON_REQUIRED = {'Data', 'Equipable', 'Weapon'}
local function requiredForSlot(slot)
    return isWeaponSlot(slot) and WEAPON_REQUIRED or REQUIRED
end
local OPTIONAL = {'ItemBoosts', 'PassiveContainer', 'StatusImmunities', 'Value', 'DisplayName'}

-- Engine components can contain opaque, scoped proxies and references that are
-- not portable Lua table values. Never attempt to serialize the entire Equipable
-- component or copy an engine-owned entity pointer into a newly spawned item.
-- Instead, validate its shared chest slot and reconcile readable ordinary fields
-- individually. Refuse unknown *different* opaque properties rather than silently
-- losing mechanics. This implementation is HomeBrew-specific and independent.
local ENGINE_FIELDS = {
    Entity=true, Template=true, OriginalTemplate=true, Parent=true,
    Owner=true, GetReplicationFlags=true,
}
local function copyEquipable(source, destination)
    local original = component(source, 'Equipable')
    local target = component(destination, 'Equipable')
    if not original or not target then return false, 'equipable-component-missing' end
    local slotBefore = osirisSlot(read(original, 'Slot'))
    if not supportedSlot(slotBefore) or osirisSlot(read(target, 'Slot')) ~= slotBefore then
        return false, 'equipable-unsupported-or-mismatched-slot'
    end
    local fieldNames, count = {}, 0
    local ok, fail = pcall(function()
        for key, value in pairs(original) do
            if type(key) == 'string' then
                count = count + 1
                if count > 96 then error('equipable-field-limit') end
                local kind = type(value)
                fieldNames[#fieldNames + 1] = key .. ':' .. kind
                if not ENGINE_FIELDS[key] and key ~= 'Slot' and kind ~= 'function' then
                    local prior = read(target, key)
                    if kind == 'string' or kind == 'number' or kind == 'boolean' then
                        if prior ~= value then
                            local wrote, message = pcall(function() target[key] = value end)
                            if not wrote or read(target, key) ~= value then
                                error('equipable-scalar-write:' .. key .. ':' .. tostring(message))
                            end
                        end
                    else
                        -- Compare read-only complex data without moving live proxies
                        -- between entities. A mismatch must be investigated before use.
                        local sourceSerialized = snapshot(value)
                        local targetSerialized = snapshot(prior)
                        local sourceSignature = sourceSerialized and scalarSignature(sourceSerialized)
                        local targetSignature = targetSerialized and scalarSignature(targetSerialized)
                        local equalSafe = sourceSignature and targetSignature
                            and sourceSignature == targetSignature
                        local equalEnum = kind == 'userdata' and prior ~= nil
                            and tostring(value) == tostring(prior)
                            and not tostring(value):find('Entity %(')
                        if not equalSafe and not equalEnum then
                            error('equipable-opaque-difference:' .. key .. ':' .. kind)
                        end
                    end
                end
            end
        end
    end)
    report('EQUIPABLE_V5 fields=' .. table.concat(fieldNames, ',')
        .. ' slot=' .. slotBefore .. ' count=' .. tostring(count)
        .. ' inspected=' .. tostring(ok))
    if not ok then return false, 'equipable-field-audit-failed:' .. tostring(fail) end
    if osirisSlot(read(target, 'Slot')) ~= slotBefore then
        return false, 'equipable-slot-drift'
    end
    local replicated = pcall(function() destination:Replicate('Equipable') end)
    if not replicated then return false, 'equipable-replication-refused' end
    return true, 'field-verified-matching-slot'
end

local function syncComponent(source, destination, name)
    if name == 'Equipable' then return copyEquipable(source, destination) end
    local original = component(source, name)
    if not original then return true, 'absent' end
    local target = component(destination, name)
    if not target then
        local ok, made = pcall(function() return destination:CreateComponent(name) end)
        if not ok then return false, 'component-create-failed:' .. name end
        target = made or component(destination, name)
        if not target then return false, 'component-missing:' .. name end
    end
    local old = snapshot(original)
    if not old then return false, 'component-unreadable:' .. name end
    local signature = scalarSignature(old)
    if not signature then return false, 'component-unserializable:' .. name end
    local ok, result = pcall(Ext.Types.Unserialize, target, old)
    if not ok or result == false then return false, 'component-write-failed:' .. name end
    local now = snapshot(component(destination, name))
    if not now or scalarSignature(now) ~= signature then
        return false, 'component-readback-mismatch:' .. name
    end
    local replicateOk = pcall(function() destination:Replicate(name) end)
    if not replicateOk then return false, 'component-replication-failed:' .. name end
    return true, 'matched'
end

-- Source-root weapons inherit their stat-defined gameplay components from
-- BG3. A live ItemBoosts/PassiveContainer proxy may contain engine-owned
-- handles which cannot safely be copied as Lua tables. Compare the native
-- source/clone state without writing those handles into another entity.
-- Any difference or unreadable opaque value is refused, not ignored.
local function equalNativeValues(a, b, path, depth, budget, seen)
    if depth > 14 or budget.count >= 4096 then
        return false, path .. ':inspection-limit'
    end
    budget.count = budget.count + 1
    local ta, tb = type(a), type(b)
    if ta ~= tb then return false, path .. ':type-' .. ta .. '-vs-' .. tb end
    if ta == 'nil' or ta == 'string' or ta == 'number' or ta == 'boolean' then
        return a == b, a == b and nil or (path .. ':value-mismatch')
    end
    if ta == 'userdata' then
        local sa, sb = snapshot(a), snapshot(b)
        if sa and sb then
            return equalNativeValues(sa, sb, path .. '.native', depth + 1, budget, seen)
        end
        -- A native enum/UUID may be a scalar userdata; never mistake an
        -- opaque component or entity-pointer address for a persistent value.
        local ra, rb = tostring(a), tostring(b)
        local uuid = '^[%x]+%-[%x]+%-[%x]+%-[%x]+%-[%x]+$'
        local scalar = '^[%a_][%w_%.:]*$'
        if ra == rb and (ra:match(uuid) or ra:match(scalar)) then
            return true
        end
        return false, path .. ':opaque-native-value'
    end
    if ta ~= 'table' then return false, path .. ':unsupported-type-' .. ta end
    if seen[a] or seen[b] then return false, path .. ':recursive-object' end
    seen[a], seen[b] = true, true
    local keyCount = 0
    for k, v in pairs(a) do
        local keyKind = type(k)
        if keyKind ~= 'string' and keyKind ~= 'number' and keyKind ~= 'boolean' then
            seen[a], seen[b] = nil, nil
            return false, path .. ':opaque-table-key'
        end
        keyCount = keyCount + 1
        if rawget(b, k) == nil and v ~= nil then
            seen[a], seen[b] = nil, nil
            return false, path .. '.' .. tostring(k) .. ':missing-from-output'
        end
        local equal, reason = equalNativeValues(v, rawget(b, k), path .. '.' .. tostring(k), depth + 1, budget, seen)
        if not equal then
            seen[a], seen[b] = nil, nil
            return false, reason
        end
    end
    local outputCount = 0
    for _ in pairs(b) do outputCount = outputCount + 1 end
    seen[a], seen[b] = nil, nil
    if keyCount ~= outputCount then return false, path .. ':field-count-mismatch' end
    return true
end

local function auditSourceRootWeaponOptional(source, destination, name)
    local original, replacement = component(source, name), component(destination, name)
    if not original and not replacement then return true, 'both-absent' end
    if not original or not replacement then
        return false, 'weapon-native-' .. name .. '-presence-mismatch'
    end
    local originalData, replacementData = snapshot(original), snapshot(replacement)
    if not originalData or not replacementData then
        return false, 'weapon-native-' .. name .. '-snapshot-unavailable'
    end
    local ok, equal, reason = pcall(equalNativeValues, originalData, replacementData,
        name, 0, {count=0}, {})
    if not ok then
        return false, 'weapon-native-' .. name .. '-audit-error:' .. tostring(equal)
    end
    if not equal then
        return false, 'weapon-native-' .. name .. '-not-equivalent:' .. tostring(reason)
    end
    return true, 'source-root-native-verified-without-copy'
end

-- A source weapon is equipped during preflight, while its source-root clone
-- has only just spawned. Engine-owned boost/passive containers can be attached
-- by the equip lifecycle; demanding their presence on an unequipped clone is
-- not a valid like-for-like comparison. Capture the source state now, but do
-- not skip the verification: audit the clone AFTER its equip has settled.
-- Creation mirrors the small missing-container repair used by the reference
-- weapon transmog, but NO live boost references are copied or serialized into
-- a different entity. Armor never enters this code path.
-- ItemBoosts stores runtime boost-entity handles. Their identities legitimately
-- change when an equivalent weapon is spawned/equipped; compare each boost's
-- engine-owned definition instead of comparing the handles or raw proxies.
-- All values are captured while their owning weapon is still equipped, never
-- dereference source handles after native Unequip has destroyed them.
local function nativeArrayLength(array)
    if array == nil then return nil end
    local ok, length = pcall(function() return #array end)
    if ok and type(length) == 'number' and length >= 0 and length <= 512
        and length == math.floor(length) then
        return length
    end
end

local function stableBoostType(value)
    if value == nil then return nil end
    local s = tostring(value)
    if s:match('^[%a_][%w_]*$') then return s end
end

local function boostDefinitionSignature(handle)
    local ok, boostEntity = pcall(Ext.Entity.Get, handle)
    if not ok or not boostEntity then return nil, 'boost-entity-not-resolvable' end
    local info = component(boostEntity, 'BoostInfo')
    if not info then return nil, 'boost-info-not-exposed' end
    local boostType = stableBoostType(read(info, 'Type'))
    if not boostType then return nil, 'boost-type-unreadable' end
    local params = read(info, 'Params')
    local serialized = params and snapshot(params)
    if not serialized and type(params) == 'table' then serialized = params end
    local paramsSignature = serialized and scalarSignature(serialized)
    if not paramsSignature then return nil, 'boost-params-not-value-serializable' end
    -- Prototype is stable for ordinary derived boosts, but a missing or
    -- temporary prototype must not become an unverified dynamic exception.
    local prototype = read(info, 'Prototype')
    local prototypeValue = prototype and tostring(prototype) or ''
    if not (prototypeValue == '' or prototypeValue:match('^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$')) then
        return nil, 'boost-prototype-not-stable'
    end
    return boostType .. '|' .. prototypeValue .. '|' .. paramsSignature
end

-- SE exposes some Boosts entries as native userdata rather than ordinary
-- Lua tables. Try the declared native BoostEntry fields, a value-serialized
-- BoostEntry, and finally a direct boost entity handle. An unrecognized entry
-- still fails closed; never treat an opaque entity ID as boost equivalence.
local function nativeBoostEntryProbe(entry)
    local details = {'kind=' .. type(entry)}
    local typeNameFunction = Ext.Types and read(Ext.Types, 'GetTypeName')
    if type(typeNameFunction) == 'function' then
        local ok, typeName = pcall(typeNameFunction, entry)
        if ok and typeName then details[#details+1] = 'native=' .. tostring(typeName):sub(1, 80) end
    end
    local serialized = snapshot(entry)
    if serialized then
        local keys = {}
        for key in pairs(serialized) do
            if type(key) == 'string' or type(key) == 'number' then
                keys[#keys+1] = tostring(key)
            end
        end
        table.sort(keys)
        details[#details+1] = 'serializedFields=' .. table.concat(keys, ','):sub(1, 160)
    else
        details[#details+1] = 'serializable=false'
    end
    for _, field in ipairs({'Type', 'Boosts', 'Handle', 'Boost', 'Entity', 'BoostInfo'}) do
        local value = read(entry, field)
        details[#details+1] = field .. '=' .. type(value)
    end
    local ok, entity = pcall(Ext.Entity.Get, entry)
    details[#details+1] = 'directBoostInfo=' .. tostring(ok and entity ~= nil
        and component(entity, 'BoostInfo') ~= nil)
    return table.concat(details, ';')
end

local function groupBoostSignature(entry, groupIndex)
    local group = entry
    local entryType = stableBoostType(read(group, 'Type'))
    local handles = read(group, 'Boosts')
    if not entryType or handles == nil then
        local serialized = snapshot(entry)
        if serialized then
            local serializedType = stableBoostType(read(serialized, 'Type'))
            local serializedHandles = read(serialized, 'Boosts')
            if serializedType and serializedHandles ~= nil then
                group, entryType, handles = serialized, serializedType, serializedHandles
            end
        end
    end
    local count = nativeArrayLength(handles)
    if entryType and count then
        local groupSignatures = {}
        for i = 1, count do
            local handle = read(handles, i)
            if handle == nil then return nil, 'boost-handle-missing:' .. groupIndex .. ':' .. i end
            local signature, why = boostDefinitionSignature(handle)
            if not signature then
                return nil, 'boost-group-' .. groupIndex .. '-entry-' .. i .. ':' .. tostring(why)
            end
            groupSignatures[#groupSignatures+1] = signature
        end
        table.sort(groupSignatures)
        return entryType .. '=' .. table.concat(groupSignatures, ';'), nil, #groupSignatures
    end
    -- An ItemBoosts array may expose the boost handle directly, without a
    -- nested BoostEntry. A resolvable BoostInfo is required; mere userdata
    -- or matching handle strings are not sufficient proof.
    local direct, why = boostDefinitionSignature(entry)
    if direct then return 'direct=' .. direct, nil, 1 end
    return nil, 'boost-group-' .. groupIndex .. '-shape-unreadable:'
        .. nativeBoostEntryProbe(entry) .. ';direct=' .. tostring(why)
end

local function nativeWeaponBoostSignature(itemEntity)
    local boosts = component(itemEntity, 'ItemBoosts')
    if not boosts then return nil, 'component-absent' end
    local groups = read(boosts, 'Boosts')
    local count = nativeArrayLength(groups)
    if not count then
        return nil, 'boost-groups-unavailable:' .. tostring(type(groups))
    end
    local signatures = {}
    local total = 0
    for i = 1, count do
        local entry = read(groups, i)
        if entry == nil then return nil, 'boost-group-' .. i .. '-absent' end
        local signature, reason, entries = groupBoostSignature(entry, i)
        if not signature then return nil, reason end
        total = total + entries
        if total > 512 then return nil, 'too-many-boosts' end
        signatures[#signatures+1] = signature
    end
    table.sort(signatures)
    return table.concat(signatures, '||'), 'groups=' .. count .. ',boosts=' .. total
end

local function prepareWeaponOptionalEquipAudit(tx, source, destination, name)
    tx.weaponOptionalBefore = tx.weaponOptionalBefore or {}
    local original = component(source, name)
    local target = component(destination, name)
    local sourceState = original and snapshot(original) or nil
    if original and not sourceState then
        return false, 'weapon-native-' .. name .. '-source-snapshot-unavailable'
    end
    local created, creationError = false, nil
    if original and not target then
        local ok, result = pcall(function() return destination:CreateComponent(name) end)
        target = component(destination, name)
        created = ok and target ~= nil
        if not created then
            creationError = tostring(result)
        else
            local replicated, replicationError = pcall(function() destination:Replicate(name) end)
            if not replicated then
                return false, 'weapon-native-' .. name .. '-component-replication-refused:' .. tostring(replicationError)
            end
        end
    end
    local boostSignature, boostAuditReason
    if name == 'ItemBoosts' and original then
        boostSignature, boostAuditReason = nativeWeaponBoostSignature(source)
        report('WEAPON_BOOST_SOURCE_VALUE_V4 request=' .. tostring(tx.request)
            .. ' verified=' .. tostring(boostSignature ~= nil)
            .. ' detail=' .. tostring(boostAuditReason))
        if not boostSignature then
            return false, 'weapon-native-ItemBoosts-source-value-audit:' .. tostring(boostAuditReason)
        end
    end
    tx.weaponOptionalBefore[name] = {
        present = original ~= nil,
        data = sourceState,
        boostSignature = boostSignature,
    }
    report('WEAPON_OPTIONAL_PRE_EQUIP_V2 request=' .. tostring(tx.request)
        .. ' name=' .. name .. ' sourcePresent=' .. tostring(original ~= nil)
        .. ' clonePresent=' .. tostring(target ~= nil)
        .. ' created=' .. tostring(created)
        .. ' createError=' .. tostring(creationError)
        .. ' audit=deferred-until-equipped')
    -- We cannot conclude missing or different native boost components are a
    -- loss until BG3 has actually equipped the newly constructed clone.
    return true, 'weapon-native-' .. name .. '-deferred-until-equipped'
end

local function equippedSlot(actor, item, slot)
    slot = osirisSlot(slot or itemSlot(item) or 'Breast')
    local ok, equipped = pcall(Osi.GetEquippedItem, actor, slot)
    return ok and sameEntity(equipped, item)
end

local function liveChestItem(actor, slot)
    local ok, equipped = pcall(Osi.GetEquippedItem, actor, osirisSlot(slot or 'Breast'))
    if ok then return equipped end
end

local function verifyWeaponOptionalEquipAudit(tx, output)
    local before = tx.weaponOptionalBefore
    if type(before) ~= 'table' then return false, 'weapon-native-pre-equip-audit-missing' end
    local newEntity = entityFor(output)
    if not newEntity or not equippedSlot(tx.actor, output, tx.slot) then
        return false, 'weapon-native-post-equip-item-not-equipped'
    end
    for _, name in ipairs({'ItemBoosts', 'PassiveContainer', 'StatusImmunities'}) do
        local baseline = before[name]
        if not baseline then return false, 'weapon-native-' .. name .. '-baseline-missing' end
        local liveComponent = component(newEntity, name)
        local livePresent = liveComponent ~= nil
        report('WEAPON_OPTIONAL_POST_EQUIP_V2 request=' .. tostring(tx.request)
            .. ' name=' .. name
            .. ' sourcePresent=' .. tostring(baseline.present)
            .. ' clonePresent=' .. tostring(livePresent))
        if baseline.present ~= livePresent then
            return false, 'weapon-native-' .. name .. '-equipped-presence-mismatch'
        end
        if baseline.present then
            if name == 'ItemBoosts' then
                if not baseline.boostSignature then
                    return false, 'weapon-native-ItemBoosts-source-value-signature-missing'
                end
                local nowSignature, detail = nativeWeaponBoostSignature(newEntity)
                report('WEAPON_BOOST_EQUIPPED_VALUE_V4 request=' .. tostring(tx.request)
                    .. ' verified=' .. tostring(nowSignature ~= nil)
                    .. ' detail=' .. tostring(detail)
                    .. ' matchesSource=' .. tostring(nowSignature ~= nil
                        and nowSignature == baseline.boostSignature))
                if not nowSignature then
                    return false, 'weapon-native-ItemBoosts-output-value-audit:' .. tostring(detail)
                end
                if nowSignature ~= baseline.boostSignature then
                    return false, 'weapon-native-ItemBoosts-value-mismatch'
                end
            else
                local newData = snapshot(liveComponent)
                if not newData then
                    return false, 'weapon-native-' .. name .. '-equipped-snapshot-unavailable'
                end
                local ok, equal, reason = pcall(equalNativeValues,
                    baseline.data, newData, name, 0, {count=0}, {})
                if not ok then
                    return false, 'weapon-native-' .. name .. '-equipped-audit-error:' .. tostring(equal)
                end
                if not equal then
                    return false, 'weapon-native-' .. name .. '-equipped-not-equivalent:' .. tostring(reason)
                end
            end
        end
        report('WEAPON_OPTIONAL_POST_EQUIP_MATCH_V2 request=' .. tostring(tx.request)
            .. ' name=' .. name)
    end
    return true
end


local function sameOwner(owner, first, second, third)
    return ownedBy(owner, first)
        and ownedBy(owner, second)
        and ownedBy(owner, third)
end

local function respond(actor, requestID, allowed)
    local ok, err = pcall(Osi.RequestProcessed, actor, requestID, allowed and 1 or 0)
    report('COMBINE_RESULT request=' .. tostring(requestID) .. ' approved=' .. tostring(allowed)
        .. ' dispatched=' .. tostring(ok) .. (ok and '' or ' error=' .. tostring(err)))
    return ok
end

-- Native combine permissions must be answered promptly: unanswered requests are
-- allowed by the engine after ~1 second. Native recipe results are generated
-- by BG3, but only this guarded transaction moves the original, creates the
-- appearance copy, and retires the NEW transmog-token result. The input tools remain. A later failure
-- must never be sent as a second/stale RequestProcessed response.
local function replyOnce(tx, allowed)
    if tx.nativeReplied then return end
    tx.nativeReplied = true
    local dispatched = respond(tx.actor, tx.request, allowed)
    tx.nativeAccepted = allowed == true and dispatched
    return dispatched
end

local function isNullItem(id)
    if id == nil or id == '' then return true end
    if type(id) ~= 'string' then return false end
    -- The engine represents unused input positions as NULL_<zero-guid>.
    return id:match('^NULL_0+%-0+%-0+%-0+%-0+$') ~= nil
end

-- Only newly created, unstacked OBJ_Scroll_TransmogToken results observed during this
-- transaction may be cleaned up. Both input scrolls remain reusable. Never
-- scan inventory for an existing token or remove either input scroll.
local function nativeResultMatches(tx, item)
    if not sameEntity(tx.nativeCandidate, item) then return false end
    if type(item) ~= 'string' or isNullItem(item) or not itemExists(item)
        or not ownedBy(tx.actor, item) or not singleItem(item) then return false end
    if sameEntity(item, tx.scroll) or sameEntity(item, tx.original)
        or sameEntity(item, tx.appearance) or sameEntity(item, tx.output) then return false end
    if tx.kind == 'craft' or tx.kind == 'revert' then return nativeTokenMatches(item) end
    return false
end

local function recordNativeResult(tx, item, source)
    if not tx or not tx.kind or not nativeResultMatches(tx, item) then return false end
    if tx.nativeResult and not sameEntity(tx.nativeResult, item) then
        tx.rewardConflict = true
        report('NATIVE_RESULT_CONFLICT_V12 request=' .. tostring(tx.request)
            .. ' first=' .. tostring(tx.nativeResult) .. ' extra=' .. tostring(item)
            .. ' source=' .. tostring(source))
        return false
    end
    tx.nativeResult = item
    tx.nativeResultSource = source
    report('NATIVE_RESULT_CAPTURED_V12 request=' .. tostring(tx.request)
        .. ' kind=' .. tostring(tx.kind) .. ' item=' .. tostring(item)
        .. ' stat=' .. tostring(installedStat(item)) .. ' source=' .. tostring(source))
    return true
end

local function nativeExpectedStat(tx)
    if tx.kind == 'craft' or tx.kind == 'revert' then return RESULT_STAT end
end

local function stageNativeCandidate(tx, item, origin)
    if not tx or not tx.kind or type(item) ~= 'string' or isNullItem(item) then return false end
    -- Transmog tokens are ordinary loot. A TemplateAddedTo/AddedTo event alone
    -- does NOT prove that this token is our combination's generated result.
    -- Require the actual native combination's result ID; v14 in-game logging
    -- confirmed both Combined and TemplatesCombined supply it.
    if origin ~= 'Combined' and origin ~= 'TemplatesCombined' then return false end
    if sameEntity(item, tx.scroll) or sameEntity(item, tx.original)
        or sameEntity(item, tx.appearance) or sameEntity(item, tx.output) then return false end
    local expected = nativeExpectedStat(tx)
    if installedStat(item) ~= expected and stat(item) ~= expected then
        report('NATIVE_RESULT_WRONG_STAT_V14 request=' .. tostring(tx.request)
            .. ' from=' .. tostring(origin)
            .. ' item=' .. tostring(item)
            .. ' expected=' .. tostring(expected)
            .. ' installed=' .. tostring(installedStat(item))
            .. ' rootStat=' .. tostring(stat(item)))
        return false
    end
    if tx.nativeCandidate and not sameEntity(tx.nativeCandidate, item) then
        tx.rewardConflict = true
        report('NATIVE_CANDIDATE_CONFLICT_V12 request=' .. tostring(tx.request)
            .. ' first=' .. tostring(tx.nativeCandidate) .. ' next=' .. tostring(item))
        return false
    end
    tx.nativeCandidate = item
    report('NATIVE_RESULT_STAGED_V12 request=' .. tostring(tx.request)
        .. ' item=' .. tostring(item) .. ' from=' .. tostring(origin))
    if recordNativeResult(tx, item, origin) then return true end
    -- A freshly generated recipe output can appear in TemplateAddedTo before
    -- its final inventory ownership has propagated. Only retry this EXACT ID.
    local scheduled = pcall(Ext.Timer.WaitFor, 200, function()
        if waiting == tx and tx.nativeCandidate == item then
            recordNativeResult(tx, item, origin .. '-settled')
        end
    end)
    if not scheduled then
        report('NATIVE_RESULT_STAGE_TIMER_FAILED_V12 request=' .. tostring(tx.request))
    end
    return true
end

local function verifiedNativeResult(tx)
    -- Native Combined/TemplatesCombined can announce the exact freshly
    -- generated result before BG3 has finished attaching it to the character.
    -- The initial event and the one-shot 200ms callback may therefore fail
    -- ownership/Exists checks. Re-read ONLY the captured combination-result ID
    -- at the actual transaction gate (the rollback path already proved that
    -- the same ID is valid at this point in a live v16 save). No inventory scan.
    if not tx.nativeResult and tx.nativeCandidate and not tx.rewardConflict then
        if recordNativeResult(tx, tx.nativeCandidate, 'transaction-gate-readback') then
            report('NATIVE_RESULT_LATE_CONFIRMED_V17 request=' .. tostring(tx.request)
                .. ' kind=' .. tostring(tx.kind)
                .. ' item=' .. tostring(tx.nativeCandidate))
        end
    end
    return tx.nativeResult ~= nil and not tx.rewardConflict
        and nativeResultMatches(tx, tx.nativeResult)
end

-- Transmog Enhanced uses RequestCanCombine/RequestProcessed and creates its
-- own appearance copy instead of requiring a native ItemCombinationResult.
-- HomeBrew retains the real native-token route whenever available. If a
-- weapon combination has no recipe result, use the same guarded craft without
-- inventing any OBJ_Scroll_TransmogToken. Armor never uses this fallback.
-- A late/conflicting native candidate invalidates the fallback at EVERY gate.
local function verifiedCraftResultOrScriptedWeapon(tx)
    if not tx or tx.kind ~= 'craft' then return false end
    if tx.weaponScriptedFallback == true then
        return isWeaponSlot(tx.slot) and tx.nativeReplied == true
            and tx.nativeAccepted == true and tx.nativeCandidate == nil
            and tx.nativeResult == nil and not tx.rewardConflict
    end
    return verifiedNativeResult(tx)
end

-- A native result is deliberately deleted before the last settlement tick.
-- verifiedNativeResult() is only valid while that item still exists. At the
-- post-retirement gate, compare the exact ID verified BEFORE RequestDelete,
-- and require that same item to be gone. A scripted weapon has no token and
-- retains its separate no-candidate/no-conflict proof.
local function verifiedCraftAfterRetirement(tx, nativeResultGone)
    if not tx or tx.kind ~= 'craft' or nativeResultGone ~= true then return false end
    if tx.weaponScriptedFallback == true then
        return verifiedCraftResultOrScriptedWeapon(tx)
    end
    return tx.nativeReplied == true and tx.nativeAccepted == true
        and not tx.rewardConflict
        and type(tx.nativeRetireIssuedFor) == 'string'
        and sameEntity(tx.nativeRetireIssuedFor, tx.nativeResult)
        and sameEntity(tx.nativeRetireIssuedFor, tx.nativeCandidate)
        and not itemExists(tx.nativeRetireIssuedFor)
end

local function revokeNativeResult(tx, reason)
    if not tx.nativeResult and tx.nativeCandidate then
        recordNativeResult(tx, tx.nativeCandidate, 'rollback-readback')
    end
    if not tx.nativeResult then return end
    local result = tx.nativeResult
    if nativeResultMatches(tx, result) then
        local ok = pcall(Osi.RequestDelete, result)
        report('NATIVE_RESULT_ROLLBACK_V12 request=' .. tostring(tx.request)
            .. ' item=' .. tostring(result) .. ' sent=' .. tostring(ok)
            .. ' reason=' .. tostring(reason))
    else
        report('NATIVE_RESULT_ROLLBACK_UNSAFE_V12 request=' .. tostring(tx.request)
            .. ' item=' .. tostring(result) .. ' reason=' .. tostring(reason))
    end
end

local function discard(item)
    if itemExists(item) then
        local ok = pcall(Osi.RequestDelete, item)
        return ok
    end
    return true
end

-- Storage is discovered only from the base game's character-creation-dummy
-- database. No hardcoded reference-mod container GUIDs, custom assets, or
-- player-accessible chests are used. If no loaded game-owned holder is
-- available, refuse the transaction *before* it begins.
local function escrowHolder(actor)
    local ok, rows = pcall(function() return Osi.DB_CharacterCreationDummy:Get(nil) end)
    if not ok or type(rows) ~= 'table' then return nil, 'dummy-database-unavailable' end
    local ids, seen = {}, {}
    for _, row in pairs(rows) do
        local candidate = type(row) == 'table' and row[1] or nil
        if type(candidate) == 'string' and uuidSuffix(candidate)
            and not sameEntity(candidate, actor) and not seen[uuidSuffix(candidate)]
            and itemExists(candidate) and entityFor(candidate) then
            seen[uuidSuffix(candidate)] = true
            ids[#ids + 1] = candidate
        end
    end
    table.sort(ids)
    if #ids == 0 then return nil, 'no-loaded-character-creation-dummy' end
    return ids[1], 'game-dummy-database'
end

local function heldBy(holder, item)
    return sameEntity(inventoryOwner(item), holder)
        or sameEntity(firstCharacterOwner(item), holder)
end

-- If a move to escrow has been dispatched, NEVER destroy the replacement
-- until the source has actually been returned to the player's inventory.
-- In an unrecoverable situation retain the replacement, source, and scroll
-- and block further crafts until the test save is reloaded.
local function recoverEscrow(tx, reason)
    if tx.recovering then return end
    tx.recovering = true
    report('ESCROW_RECOVERY_BEGIN_V8 request=' .. tostring(tx.request)
        .. ' reason=' .. tostring(reason) .. ' source=' .. tostring(tx.original))
    local moved = itemExists(tx.original) and pcall(Osi.ToInventory, tx.original, tx.actor, 1, 0, 0)
    report('ESCROW_RECOVERY_DISPATCH_V8 request=' .. tostring(tx.request)
        .. ' sent=' .. tostring(moved))
    pcall(Ext.Timer.WaitFor, 450, function()
        local restored = itemExists(tx.original) and ownedBy(tx.actor, tx.original)
        report('ESCROW_RECOVERY_READBACK_V8 request=' .. tostring(tx.request)
            .. ' restored=' .. tostring(restored)
            .. ' owner=' .. tostring(inventoryOwner(tx.original)))
        if not restored then
            report('ESCROW_CRITICAL_V8 source-not-returned; clone-kept; scroll-preserved; reload-disposable-save')
            -- Keep waiting set: do not permit a second craft in an unsafe state.
            return
        end
        if tx.spawn and itemExists(tx.spawn) then
            if equippedSlot(tx.actor, tx.spawn) then pcall(Osi.Unequip, tx.actor, tx.spawn) end
            -- Native equipment updates may settle later. Only delete after
            -- the source has been safely returned to its character.
            discard(tx.spawn)
        end
        if tx.oldEquipped and not equippedSlot(tx.actor, tx.original) then
            local chest = liveChestItem(tx.actor, tx.slot)
            if not chest or chest == '' or isNullItem(chest)
                or (tx.spawn and sameEntity(chest, tx.spawn)) then
                pcall(Osi.Equip, tx.actor, tx.original)
            end
        end
        revokeNativeResult(tx, 'escrow-recovered')
        report('ESCROW_RECOVERY_FINISHED_V8 request=' .. tostring(tx.request))
        if waiting == tx then waiting = nil end
    end)
end

local function finishDenied(tx, reason)
    releaseCreationStatLease(tx, 'denied:' .. tostring(reason))
    report('REFUSED request=' .. tostring(tx.request) .. ' reason=' .. tostring(reason))
    if tx.escrowMoveRequested then
        if tx.nativeReplied and tx.nativeAccepted then
            report('POST_APPROVAL_RECOVERY request=' .. tostring(tx.request)
                .. ' reason=' .. tostring(reason) .. ' native-inputs-preserved=true')
        else
            replyOnce(tx, false)
        end
        return recoverEscrow(tx, reason)
    end
    if tx.spawn and itemExists(tx.spawn) then
        if equippedSlot(tx.actor, tx.spawn) then pcall(Osi.Unequip, tx.actor, tx.spawn) end
        discard(tx.spawn)
    end
    revokeNativeResult(tx, reason)
    if tx.oldEquipped and itemExists(tx.original) and not equippedSlot(tx.actor, tx.original) then
        local chest = liveChestItem(tx.actor, tx.slot)
        if not chest or chest == '' or isNullItem(chest)
            or (tx.spawn and sameEntity(chest, tx.spawn)) then
            pcall(Osi.Equip, tx.actor, tx.original)
        else
            report('RECOVERY_PRESERVED_FOREIGN_CHEST request=' .. tostring(tx.request)
                .. ' chest=' .. tostring(chest))
        end
    end
    if tx.nativeReplied and tx.nativeAccepted then
        report('POST_APPROVAL_RECOVERY request=' .. tostring(tx.request)
            .. ' reason=' .. tostring(reason) .. ' native-inputs-preserved=true')
    else
        replyOnce(tx, false)
    end
    if waiting == tx then waiting = nil end
end

-- The game's native combine may still finish moving inventory/equipment after
-- TemplateAddedTo has returned. Never spend the scroll or declare success in
-- that callback. A late, persistent equipped-state readback is authoritative.
local function settleCraft(tx, spawnedId)
    if waiting ~= tx or tx.spawn ~= spawnedId then return end
    if not itemExists(spawnedId) or not itemExists(tx.original)
        or not itemExists(tx.appearance) or not itemExists(tx.scroll) then
        return finishDenied(tx, 'settle-ingredient-or-output-missing')
    end
    if not ownedBy(tx.actor, spawnedId)
        or not sameOwner(tx.actor, tx.scroll, tx.original, tx.appearance) then
        return finishDenied(tx, 'settle-owner-mismatch')
    end
    if not craftOutputMatches(tx, spawnedId, false) then
        return finishDenied(tx, 'settle-source-identity-or-appearance-drift')
    end
    if not verifiedCraftResultOrScriptedWeapon(tx) then
        return finishDenied(tx, 'weapon-scripted-or-native-result-gate-failed-at-settle')
    end
    local current = liveChestItem(tx.actor, tx.slot)
    report('EQUIP_SETTLE_V7 request=' .. tostring(tx.request)
        .. ' initiallyEquipped=' .. tostring(tx.oldEquipped)
        .. ' chest=' .. tostring(current)
        .. ' replacementEquipped=' .. tostring(equippedSlot(tx.actor, spawnedId)))
    if current and current ~= '' and not isNullItem(current)
        and not sameEntity(current, tx.original)
        and not sameEntity(current, spawnedId) then
        return finishDenied(tx, 'chest-now-holds-unrelated-equipment')
    end
    if not equippedSlot(tx.actor, spawnedId) then
        -- One bounded retry after native combine, never unbounded polling.
        local ok, errorMessage = pcall(Osi.Equip, tx.actor, spawnedId)
        report('EQUIP_RETRY_V7 request=' .. tostring(tx.request)
            .. ' dispatched=' .. tostring(ok)
            .. ' error=' .. (ok and 'none' or tostring(errorMessage)))
        if not ok then return finishDenied(tx, 'settle-equip-dispatch-failed') end
    end
    local scheduled, why = pcall(Ext.Timer.WaitFor, 350, function()
        if waiting ~= tx then return end
        report('EQUIP_FINAL_V7 request=' .. tostring(tx.request)
            .. ' equipped=' .. tostring(equippedSlot(tx.actor, spawnedId))
            .. ' chest=' .. tostring(liveChestItem(tx.actor, tx.slot))
            .. ' sourcePresent=' .. tostring(itemExists(tx.original))
            .. ' donorPresent=' .. tostring(itemExists(tx.appearance))
            .. ' scrollPresent=' .. tostring(itemExists(tx.scroll))
            .. ' outputStat=' .. tostring(installedStat(spawnedId)))
        if not equippedSlot(tx.actor, spawnedId) then
            return finishDenied(tx, 'replacement-not-stably-equipped')
        end
        if tx.weaponVisualOnly or tx.weaponDonorRoot then
            local vEntity = entityFor(spawnedId)
            local runtimeVisual = component(vEntity, 'GameObjectVisual')
            local visualRoot = read(runtimeVisual, 'RootTemplateId')
            local cachedTemplate = read(component(vEntity, 'ServerItem'), 'Template')
            report('WEAPON_RENDER_STATE_PRE_AUDIT_V3 request=' .. tostring(tx.request)
                .. ' liveVisualRoot=' .. tostring(visualRoot)
                .. ' cachedModel=' .. tostring(read(cachedTemplate, 'VisualTemplate'))
                .. ' intendedModel=' .. tostring(weaponModelReference(tx.donorRoot)))
            -- Native on-equip boosts must be compared only after both items
            -- have experienced the equip lifecycle. A mismatch still rolls
            -- back before escrow, so the original item stays recoverable.
            local optionalOK, optionalWhy = verifyWeaponOptionalEquipAudit(tx, spawnedId)
            if not optionalOK then
                return finishDenied(tx, 'weapon-post-equip-audit:' .. tostring(optionalWhy))
            end
            -- Equip may rebuild the weapon's GameObjectVisual. Cue it only
            -- AFTER the native equip settles, then prove no other visual ECS
            -- fields, source-root identity, or stats were altered.
            if tx.weaponVisualOnly then
                local cued, why = cueDonorVisualRoot(spawnedId, tx.sourceRoot, tx.donorRoot)
                if not cued then return finishDenied(tx, 'weapon-visual-renderer-cue:' .. tostring(why)) end
                tx.visualCueApplied = true
                if not craftOutputMatches(tx, spawnedId, true) then
                    return finishDenied(tx, 'weapon-cue-source-root-or-visual-drift')
                end
                report('WEAPON_SOURCE_ROOT_VISUAL_CUE_V1 item=' .. tostring(spawnedId)
                    .. ' originalRoot=' .. tostring(tx.sourceRoot)
                    .. ' donorVisualRoot=' .. tostring(tx.donorRoot))
            else
                report('WEAPON_DONOR_ROOT_RENDER_V1 item=' .. tostring(spawnedId)
                    .. ' actualRoot=' .. tostring(root(spawnedId))
                    .. ' cachedModel=' .. tostring(itemWeaponModelSignature(spawnedId))
                    .. ' expected=' .. tostring(tx.appliedVisualSignature))
            end
        end
        if tx.weaponSummonedTrial then
            report('WEAPON_SUMMONED_SETTLE_TRIAL_V1 request=' .. tostring(tx.request)
                .. ' sourceStillSummoned=' .. tostring(component(entityFor(tx.original), 'IsSummon') ~= nil)
                .. ' donorStillSummoned=' .. tostring(component(entityFor(tx.appearance), 'IsSummon') ~= nil)
                .. ' outputSummoned=' .. tostring(component(entityFor(spawnedId), 'IsSummon') ~= nil)
                .. ' sourceExists=' .. tostring(itemExists(tx.original))
                .. ' donorExists=' .. tostring(itemExists(tx.appearance)))
        end
        if not itemExists(tx.original) or not itemExists(tx.appearance)
            or not itemExists(tx.scroll) or not ownedBy(tx.actor, spawnedId)
            or not craftOutputMatches(tx, spawnedId, tx.weaponVisualOnly) then
            return finishDenied(tx, 'final-readback-failed')
        end
        local groupOK, groupWhy = sameProficiency(tx.original, spawnedId, tx.sourceProficiency)
        if not groupOK then return finishDenied(tx, 'equipped-proficiency-mismatch:' .. tostring(groupWhy)) end
        if isWeaponSlot(tx.slot) then
            local same, reason = verifyCraftWeapon(tx, spawnedId)
            if not same then return finishDenied(tx, 'equipped-weapon-mechanics:' .. tostring(reason)) end
        end
        -- Treat original-item storage as a separate, audited phase. Never
        -- retire the native result until the protected original is stored.
        if not verifiedCraftResultOrScriptedWeapon(tx) then
            return finishDenied(tx, 'weapon-scripted-or-native-result-gate-failed-before-escrow')
        end
        if not tx.escrow or not itemExists(tx.escrow) then
            return finishDenied(tx, 'escrow-holder-disappeared-before-move')
        end
        if not ownedBy(tx.actor, tx.original) then
            return finishDenied(tx, 'original-not-held-before-escrow')
        end
        tx.escrowMoveRequested = true
        local moved, moveError = pcall(Osi.ToInventory, tx.original, tx.escrow, 1, 0, 0)
        report('ESCROW_MOVE_V8 request=' .. tostring(tx.request)
            .. ' dispatched=' .. tostring(moved)
            .. ' holder=' .. tostring(tx.escrow)
            .. (moved and '' or ' error=' .. tostring(moveError)))
        if not moved then return finishDenied(tx, 'escrow-move-command-failed') end
        local escrowTimer, escrowError = pcall(Ext.Timer.WaitFor, 450, function()
            if waiting ~= tx then return end
            local stored = itemExists(tx.original) and heldBy(tx.escrow, tx.original)
                and not ownedBy(tx.actor, tx.original)
            local equipped = equippedSlot(tx.actor, spawnedId)
            report('ESCROW_SETTLE_V8 request=' .. tostring(tx.request)
                .. ' stored=' .. tostring(stored)
                .. ' originalOwner=' .. tostring(inventoryOwner(tx.original))
                .. ' cloneEquipped=' .. tostring(equipped)
                .. ' donorPresent=' .. tostring(itemExists(tx.appearance))
                .. ' scrollPresent=' .. tostring(itemExists(tx.scroll)))
            if not stored or not equipped or not itemExists(tx.appearance)
                or not verifiedCraftResultOrScriptedWeapon(tx)
                or not itemExists(tx.scroll) or not ownedBy(tx.actor, spawnedId)
                or not craftOutputMatches(tx, spawnedId, tx.weaponVisualOnly) then
                return finishDenied(tx, 'escrow-or-equipment-settlement-failed')
            end
            local groupOK, groupWhy = sameProficiency(tx.original, spawnedId, tx.sourceProficiency)
            if not groupOK then return finishDenied(tx, 'escrow-proficiency-mismatch:' .. tostring(groupWhy)) end
            if isWeaponSlot(tx.slot) then
                local same, reason = verifyCraftWeapon(tx, spawnedId)
                if not same then return finishDenied(tx, 'escrow-weapon-mechanics:' .. tostring(reason)) end
            end
            -- A real native token is retired by its verified identity. Scripted
            -- recipe fallback has NO result token and must never create, find,
            -- claim, or delete one. The reusable input scroll stays untouched.
            if not verifiedCraftResultOrScriptedWeapon(tx) or not itemExists(tx.scroll)
                or not scrollMatches(tx.scroll) or not ownedBy(tx.actor, tx.scroll) then
                return finishDenied(tx, 'reusable-tool-or-craft-result-gate-lost-before-cleanup')
            end
            if tx.weaponScriptedFallback then
                report('WEAPON_SCRIPTED_NO_TOKEN_CLEANUP_V1 request=' .. tostring(tx.request)
                    .. ' tool=' .. tostring(tx.scroll)
                    .. ' noNativeToken=true originalStored=' .. tostring(stored))
            else
                local retired = discard(tx.nativeResult)
                report('NATIVE_RESULT_RETIRE_V15 request=' .. tostring(tx.request)
                    .. ' item=' .. tostring(tx.nativeResult)
                    .. ' sent=' .. tostring(retired) .. ' tool=' .. tostring(tx.scroll))
                if not retired then return finishDenied(tx, 'native-result-retire-command-failed') end
                -- Verified before deletion by the common pre-cleanup gate.
                -- Seal the exact confirmed token ID only after RequestDelete
                -- dispatched successfully; it must be absent at final settle.
                tx.nativeRetireIssuedFor = tx.nativeResult
            end
            local payTimer, payError = pcall(Ext.Timer.WaitFor, 400, function()
                if waiting ~= tx then return end
                local resultRemoved = tx.weaponScriptedFallback and
                    tx.nativeResult == nil and tx.nativeCandidate == nil
                    and not tx.rewardConflict or
                    (not tx.weaponScriptedFallback and not itemExists(tx.nativeResult))
                local toolRetained = itemExists(tx.scroll) and scrollMatches(tx.scroll)
                    and ownedBy(tx.actor, tx.scroll)
                local sourceStored = itemExists(tx.original) and heldBy(tx.escrow, tx.original)
                local stillEquipped = itemExists(spawnedId) and equippedSlot(tx.actor, spawnedId)
                report('POSTCRAFT_REUSABLE_V15 request=' .. tostring(tx.request)
                    .. ' nativeResultRemoved=' .. tostring(resultRemoved)
                    .. ' toolRetained=' .. tostring(toolRetained)
                    .. ' sourceInEscrow=' .. tostring(sourceStored)
                    .. ' donorPresent=' .. tostring(itemExists(tx.appearance))
                    .. ' cloneEquipped=' .. tostring(stillEquipped)
                    .. ' cloneStat=' .. tostring(installedStat(spawnedId)))
                local completionGate = verifiedCraftAfterRetirement(tx, resultRemoved)
                report('POSTCRAFT_RESULT_GATE_V2 request=' .. tostring(tx.request)
                    .. ' mode=' .. (tx.weaponScriptedFallback and 'scripted-no-token' or 'native-retired-token')
                    .. ' tokenGone=' .. tostring(resultRemoved)
                    .. ' authorized=' .. tostring(completionGate)
                    .. ' verifiedToken=' .. tostring(tx.nativeRetireIssuedFor)
                    .. ' candidate=' .. tostring(tx.nativeCandidate))
                if not completionGate then
                    return finishDenied(tx, 'native-result-or-scripted-gate-unsafe-after-cleanup')
                end
                if not craftOutputMatches(tx, spawnedId, tx.weaponVisualOnly) then
                    return finishDenied(tx, 'post-craft-source-identity-or-appearance-drift')
                end
                if not toolRetained or not sourceStored or not stillEquipped
                    or not itemExists(tx.appearance) then
                    -- The original remains recoverable in escrow, and the
                    -- input tool was never deliberately consumed.
                    report('ESCROW_CRITICAL_V15 post-result-cleanup-integrity-failed; do-not-save')
                    return
                end
                local groupOK, groupWhy = sameProficiency(tx.original, spawnedId, tx.sourceProficiency)
                if not groupOK then return finishDenied(tx, 'final-proficiency-mismatch:' .. tostring(groupWhy)) end
                if isWeaponSlot(tx.slot) then
                    local same, reason = verifyCraftWeapon(tx, spawnedId)
                    if not same then return finishDenied(tx, 'final-weapon-mechanics:' .. tostring(reason)) end
                end
                local saved, saveReason = SavedGameplay.AddTransmog(spawnedId, {
                    Original=tx.original, DonorRoot=tx.donorRoot, SourceRoot=tx.sourceRoot,
                    VisualMode=tx.weaponVisualOnly and 'SourceRootVisualOnlyV1'
                        or (tx.weaponDonorRoot and 'DonorRootWeaponV2' or 'DonorRootProficiencyV2'),
                    SourceStats=tx.originalStat, SourceProficiency=tx.sourceProficiency,
                    Actor=tx.actor, Escrow=tx.escrow, Slot=tx.slot, Trial=true
                })
                if not saved then
                    -- Critical: a verified native transmog must have a saved
                    -- provenance record to permit future safe reversal.
                    -- Do not clear the transaction or advertise completion.
                    report('ESCROW_CRITICAL_V19 ledger-persist-failed:' .. tostring(saveReason) .. ';do-not-save')
                    return
                end
                if tx.weaponScriptedFallback then
                    report('CRAFT_SCRIPTED_WEAPON_VERIFIED_V1 request=' .. tostring(tx.request)
                        .. ' realNativeResult=false originalInEscrow=true'
                        .. ' owner=' .. tostring(tx.actor)
                        .. ' source=' .. tostring(tx.originalStat)
                        .. ' donor=' .. tostring(tx.donorStat)
                        .. ' transformed=' .. tostring(spawnedId))
                else
                    report('CRAFT_REUSABLE_VERIFIED_V15 request=' .. tostring(tx.request)
                        .. ' tool=' .. tostring(tx.scroll)
                        .. ' nativeResultRetired=' .. tostring(tx.nativeResult)
                        .. ' source=' .. tostring(tx.nativeResultSource))
                end
                report('CRAFT_VERIFIED_ESCROW_V8 original=' .. tx.original
                    .. ' transformed=' .. spawnedId .. ' donor=' .. tx.appearance
                    .. ' holder=' .. tx.escrow)
                if waiting == tx then waiting = nil end
            end)
            if not payTimer then
                report('ESCROW_CRITICAL_V15 native-result-verification-timer-failed:' .. tostring(payError))
            end
        end)
        if not escrowTimer then return finishDenied(tx, 'escrow-verification-timer-failed:' .. tostring(escrowError)) end
    end)
    if not scheduled then finishDenied(tx, 'final-timer-failed:' .. tostring(why)) end
end

local function applyCraft(tx, spawnedId)
    if waiting ~= tx then return end
    if creationStatLease and creationStatLease.tx == tx then
        return finishDenied(tx, 'weapon-creation-stat-root-still-overridden')
    end
    tx.spawn = spawnedId
    local original = entityFor(tx.original)
    local newItem = entityFor(spawnedId)
    if not original or not newItem then return finishDenied(tx, 'entity-not-resolved') end
    if not itemExists(tx.scroll) or not itemExists(tx.appearance) or not itemExists(tx.original) then
        return finishDenied(tx, 'ingredient-disappeared')
    end
    if not sameOwner(tx.actor, tx.scroll, tx.original, tx.appearance) then
        return finishDenied(tx, 'inventory-ownership-changed')
    end
    local sourceRootStats = stat(tx.original)
    if sourceRootStats ~= tx.originalStat then return finishDenied(tx, 'source-stats-drift') end
    local serverItem = component(newItem, 'ServerItem')
    if not serverItem then return finishDenied(tx, 'spawned-server-item-missing') end
    local create = read(serverItem, 'CreateCacheTemplate')
    if type(create) ~= 'function' then return finishDenied(tx, 'per-instance-template-unavailable') end
    -- For the exact-pair probe, a PRIVATE cache was created while the
    -- source stat was still active on the donor template. Re-creating that
    -- cache after restoring the shared donor template would defeat the test.
    local made = tx.creationPrivateCacheReady == true
    if not made then
        made = pcall(function() serverItem:CreateCacheTemplate() end)
    end
    if not made then return finishDenied(tx, 'per-instance-template-refused') end
    local cache = read(serverItem, 'Template')
    if not cache then return finishDenied(tx, 'per-instance-template-missing') end
    if tx.weaponVisualOnly then
        if not sourceRootIdentityMatches(spawnedId, tx.sourceRoot, tx.originalStat)
            or tostring(read(cache, 'Stats')) ~= tx.originalStat then
            return finishDenied(tx, 'weapon-source-root-or-stat-before-visual-transfer')
        end
        local sourceStatsBefore = tostring(read(cache, 'Stats'))
        local visualOK, signature = transplantDonorWeaponModel(cache, tx.donorRoot)
        if not visualOK then
            return finishDenied(tx, 'weapon-model-transfer-refused:' .. tostring(signature))
        end
        tx.appliedVisualSignature = signature
        if tostring(read(cache, 'Stats')) ~= sourceStatsBefore
            or not craftOutputMatches(tx, spawnedId, false) then
            return finishDenied(tx, 'weapon-source-root-or-visual-write-readback-mismatch')
        end
        report('WEAPON_SOURCE_ROOT_TEMPLATE_V1 item=' .. tostring(spawnedId)
            .. ' sourceRoot=' .. tostring(tx.sourceRoot)
            .. ' visualFrom=' .. tostring(tx.donorRoot)
            .. ' stat=' .. tostring(tx.originalStat))
    elseif tx.weaponDonorRoot then
        if root(spawnedId) ~= tx.donorRoot then
            return finishDenied(tx, 'weapon-donor-root-spawn-mismatch')
        end
        local donorModel = weaponModelReference(tx.donorRoot)
        tx.appliedVisualSignature = weaponModelSignature(donorModel)
        if not tx.appliedVisualSignature or itemWeaponModelSignature(spawnedId) ~= tx.appliedVisualSignature then
            return finishDenied(tx, 'weapon-donor-root-model-unavailable')
        end
        local written, reason = pcall(function() cache.Stats = tx.originalStat end)
        if not written or tostring(read(cache, 'Stats')) ~= tx.originalStat
            or not donorRootIdentityMatches(spawnedId, tx.donorRoot, tx.originalStat) then
            return finishDenied(tx, 'weapon-donor-root-source-stat-install-refused:' .. tostring(reason))
        end
        if creationStatProbePair(tx) then
            report('WEAPON_CREATION_STAT_OUTPUT_V1 request=' .. tostring(tx.request)
                .. ' originalStat=' .. tostring(tx.originalStat)
                .. ' engineStat=' .. tostring(installedStat(spawnedId))
                .. ' templateStat=' .. tostring(stat(spawnedId))
                .. ' donorRootRestored=' .. tostring(tx.creationStatReleased == true)
                .. ' privateCache=' .. tostring(tx.creationPrivateCacheReady == true))
            if not tx.creationStatReleased or tx.creationStatRestoreFailed then
                return finishDenied(tx, 'weapon-creation-stat-lease-not-released')
            end
        end
        report('WEAPON_DONOR_ROOT_TEMPLATE_V1 item=' .. tostring(spawnedId)
            .. ' donorRoot=' .. tostring(tx.donorRoot)
            .. ' sourceRoot=' .. tostring(tx.sourceRoot)
            .. ' model=' .. tostring(donorModel)
            .. ' sourceStat=' .. tostring(tx.originalStat))
    else
        -- Unchanged, previously working armour route: use the donor root,
        -- cache its visuals, then install the source stat on that instance.
        local donorBefore = snapshot(read(read(cache, 'Equipment'), 'Visuals'))
        tx.appliedVisualSignature = donorBefore and scalarSignature(donorBefore)
        if not tx.appliedVisualSignature or root(spawnedId) ~= tx.donorRoot then
            return finishDenied(tx, 'donor-root-appearance-or-template-unavailable')
        end
        local wrote, statErr = pcall(function() cache.Stats = tx.originalStat end)
        if not wrote or tostring(read(cache, 'Stats')) ~= tx.originalStat then
            return finishDenied(tx, 'source-stat-instance-override-refused:' .. tostring(statErr))
        end
        if not donorRootIdentityMatches(spawnedId, tx.donorRoot, tx.originalStat)
            or itemVisualSignature(spawnedId) ~= tx.appliedVisualSignature then
            return finishDenied(tx, 'donor-visual-or-source-stat-readback-failed')
        end
    end
    for _, name in ipairs(requiredForSlot(tx.slot)) do
        local componentIsPresent = component(original, name) ~= nil
        if not componentIsPresent then return finishDenied(tx, 'source-critical-component-missing:' .. name) end
        local ok, why
        if name == 'Weapon' and tx.weaponVisualOnly then
            ok, why = sameWeaponMechanics(tx.original, spawnedId)
            if ok then why = 'source-root-native-weapon-preserved' end
        elseif name == 'Weapon' and tx.weaponDonorRoot then
            ok, why = copyDonorWeaponNative(original, newItem, tx.original, spawnedId)
        else
            ok, why = syncComponent(original, newItem, name)
        end
        report('COMPONENT ' .. name .. '=' .. tostring(why))
        if not ok then return finishDenied(tx, why) end
    end
    for _, name in ipairs(OPTIONAL) do
        local ok, why
        if (tx.weaponVisualOnly or tx.weaponDonorRoot) and (name == 'ItemBoosts'
            or name == 'PassiveContainer' or name == 'StatusImmunities') then
            ok, why = prepareWeaponOptionalEquipAudit(tx, original, newItem, name)
        else
            ok, why = syncComponent(original, newItem, name)
        end
        report('COMPONENT ' .. name .. '=' .. tostring(why))
        if not ok then return finishDenied(tx, why) end
    end
    if isWeaponSlot(tx.slot) then
        local same, reason = verifyCraftWeapon(tx, spawnedId)
        if not same then return finishDenied(tx, 'weapon-copy-pre-equip:' .. tostring(reason)) end
    end
    if tx.weaponVisualOnly then
        -- A source-root weapon can retain the source renderer presentation
        -- even after its private VisualTemplate changes. Seed the private
        -- visual component before BG3 first equips the replacement; the
        -- existing after-equip cue and all mechanical audits remain intact.
        local preVisual = component(newItem, 'GameObjectVisual')
        if preVisual then
            local beforeRoot = tostring(read(preVisual, 'RootTemplateId') or '')
            local seeded, seedWhy = cueDonorVisualRoot(spawnedId, tx.sourceRoot, tx.donorRoot)
            report('WEAPON_PRE_EQUIP_VISUAL_SEED_V1 request=' .. tostring(tx.request)
                .. ' present=true initialRoot=' .. beforeRoot
                .. ' seeded=' .. tostring(seeded)
                .. ' readbackRoot=' .. tostring(read(preVisual, 'RootTemplateId'))
                .. (seeded and '' or (' reason=' .. tostring(seedWhy))))
            -- Do not turn an unavailable early renderer into a new preflight
            -- blocker. The verified post-equip cue still owns the transaction.
        else
            report('WEAPON_PRE_EQUIP_VISUAL_SEED_V1 request=' .. tostring(tx.request)
                .. ' present=false seeded=false')
        end
    end
    local profOk, profWhy = synchronizeNativeProficiency(original, newItem, tx.originalStat)
    if not profOk then return finishDenied(tx, 'proficiency-sync-refused:' .. tostring(profWhy)) end
    local groupsOk, groupsWhy = sameProficiency(tx.original, spawnedId, tx.sourceProficiency)
    if not groupsOk then return finishDenied(tx, 'proficiency-pre-equip:' .. tostring(groupsWhy)) end
    report('PROFICIENCY_NATIVE_PREFLIGHT source=' .. tx.sourceProficiency
        .. ' output=' .. tostring(groupsWhy))
    if tx.oldEquipped then
        local un = pcall(Osi.Unequip, tx.actor, tx.original)
        if not un then return finishDenied(tx, 'unequip-refused') end
    end
    local toOwner = pcall(Osi.ToInventory, spawnedId, tx.actor, 1, 1, 1)
    if not toOwner or not ownedBy(tx.actor, spawnedId) then
        return finishDenied(tx, 'spawned-item-not-in-inventory')
    end
    -- The Osiris Equip command dispatches work to BG3; GetEquippedItem is
    -- not guaranteed to reflect it in the same Lua callback. Never refuse
    -- an item merely because synchronous readback still shows the old slot.
    local installed = installedStat(spawnedId)
    report('ENGINE_STAT_READBACK cloned=' .. tostring(installed) .. ' expected=' .. tx.originalStat)
    if installed ~= tx.originalStat then
        return finishDenied(tx, 'engine-did-not-adopt-source-stats')
    end
    if not itemExists(tx.original) or not itemExists(tx.appearance) then
        return finishDenied(tx, 'original-or-donor-missing-post-equip')
    end
    if not itemExists(tx.scroll) then return finishDenied(tx, 'reusable-scroll-missing-before-equip') end
    report('OUTPUT_READY_V7 request=' .. tostring(tx.request)
        .. ' originalEquippedAtStart=' .. tostring(tx.oldEquipped)
        .. ' chestImmediately=' .. tostring(liveChestItem(tx.actor, tx.slot))
        .. ' sourceStillPresent=' .. tostring(itemExists(tx.original)))
    -- Allow native inventory/unequip callbacks to finish before dispatching
    -- the new equip command. Validate the slot again to avoid displacing gear
    -- equipped by the player or another mod in the intervening interval.
    local scheduled, why = pcall(Ext.Timer.WaitFor, 350, function()
        if waiting ~= tx then return end
        local before = liveChestItem(tx.actor, tx.slot)
        if before and not isNullItem(before)
            and not sameEntity(before, tx.original)
            and not sameEntity(before, spawnedId) then
            return finishDenied(tx, 'foreign-equipment-after-spawn')
        end
        if not itemExists(spawnedId) or not ownedBy(tx.actor, spawnedId)
            or not itemExists(tx.original) or not itemExists(tx.appearance)
            or not itemExists(tx.scroll) then
            return finishDenied(tx, 'missing-before-deferred-equip')
        end
        local ok, err = pcall(Osi.Equip, tx.actor, spawnedId)
        report('EQUIP_DISPATCH_V7 request=' .. tostring(tx.request)
            .. ' sent=' .. tostring(ok)
            .. ' priorChest=' .. tostring(before)
            .. ' immediateChest=' .. tostring(liveChestItem(tx.actor, tx.slot))
            .. (ok and '' or ' error=' .. tostring(err)))
        if not ok then return finishDenied(tx, 'deferred-equip-dispatch-failed') end
        local timerOk, timerError = pcall(Ext.Timer.WaitFor, 400, function()
            settleCraft(tx, spawnedId)
        end)
        if not timerOk then return finishDenied(tx, 'settle-timer-failed:' .. tostring(timerError)) end
    end)
    if not scheduled then
        return finishDenied(tx, 'first-equip-timer-failed:' .. tostring(why))
    end
end

local function startCraft(actor, scroll, target, donor, request)
    if creationStatLease then
        report('WEAPON_CREATION_STAT_GLOBAL_LOCK_V1 request=' .. tostring(request))
        return respond(actor, request, false)
    end
    if waiting then return respond(actor, request, false) end
    -- Treat the equipped chest piece as the mechanical source, regardless of
    -- which of the two armor boxes it occupies. Refuse ambiguous/unworn pairs.
    local originallySecond = equippedSlot(actor, target)
    local originallyThird = equippedSlot(actor, donor)
    if not originallySecond and originallyThird then
        target, donor = donor, target
        report('INGREDIENT_ROLES_V7 request=' .. tostring(request)
            .. ' sourcePosition=3 appearancePosition=2')
    else
        report('INGREDIENT_ROLES_V7 request=' .. tostring(request)
            .. ' sourcePosition=2 appearancePosition=3')
    end
    if not Ext.Timer or type(Ext.Timer.WaitFor) ~= 'function' then
        report('REFUSED request=' .. tostring(request) .. ' reason=server-timer-unavailable')
        return respond(actor, request, false)
    end
    local tx = {actor=actor, scroll=scroll, original=target, appearance=donor,
        request=request, kind='craft', oldEquipped=equippedSlot(actor, target)}
    if isWeaponSlot(itemSlot(target)) then
        report('WEAPON_SLOT_BRIDGE_V1 request=' .. tostring(request)
            .. ' raw=' .. tostring(read(component(entityFor(target), 'Equipable'), 'Slot'))
            .. ' osiris=' .. tostring(itemSlot(target))
            .. ' sourceEquipped=' .. tostring(tx.oldEquipped))
    end
    report('INITIAL_EQUIP_V7 request=' .. tostring(request)
        .. ' chest=' .. tostring(liveChestItem(actor, itemSlot(target)))
        .. ' targetWasEquipped=' .. tostring(tx.oldEquipped))
    if scroll == target or scroll == donor or target == donor then
        return finishDenied(tx, 'ingredients-not-distinct')
    end
    -- Only an actually worn, exactly identified slot may be replaced.
    -- In particular, Osi.Equip has no slot argument: an ordinary mainhand
    -- weapon worn in an offhand slot cannot be safely auto-re-equipped here.
    -- Refuse it instead of risking displacement of the other hand's gear.
    if isWeaponSlot(itemSlot(target)) then
        local main = itemSlot(target)
        local alternate = main == 'Melee Main Weapon' and 'Melee Offhand Weapon'
            or main == 'Ranged Main Weapon' and 'Ranged Offhand Weapon' or nil
        if alternate and equippedSlot(actor, target, alternate) then
            return finishDenied(tx, 'offhand-weapon-requires-slot-specific-equip')
        end
    end
    -- Keep the v10 verified assumption: only replace equipment already worn by
    -- the actor, so a change is observable and no unrelated slot is displaced.
    if not tx.oldEquipped then
        return finishDenied(tx, 'target-must-be-equipped-for-trial')
    end
    -- Audit each ingredient independently, so a failed preflight can identify
    -- precisely which engine lookup failed on the live server.
    local actorExists = itemExists(actor)
    local scrollExists = itemExists(scroll)
    local targetExists = itemExists(target)
    local donorExists = itemExists(donor)
    local scrollRoot = root(scroll)
    local scrollStat = stat(scroll)
    local scrollMatch = scrollMatches(scroll)
    local ownedScroll = ownedBy(actor, scroll)
    local ownedTarget = ownedBy(actor, target)
    local ownedDonor = ownedBy(actor, donor)
    report('PREFLIGHT_V7 request=' .. tostring(request)
        .. ' actorExists=' .. tostring(actorExists)
        .. ' scrollExists=' .. tostring(scrollExists)
        .. ' targetExists=' .. tostring(targetExists)
        .. ' donorExists=' .. tostring(donorExists)
        .. ' scrollRoot=' .. tostring(scrollRoot)
        .. ' scrollStat=' .. tostring(scrollStat)
        .. ' scrollMatch=' .. tostring(scrollMatch)
        .. ' ownersDirect=[' .. tostring(inventoryOwner(scroll)) .. '|'
            .. tostring(inventoryOwner(target)) .. '|' .. tostring(inventoryOwner(donor)) .. ']'
        .. ' ownersCharacter=[' .. tostring(firstCharacterOwner(scroll)) .. '|'
            .. tostring(firstCharacterOwner(target)) .. '|' .. tostring(firstCharacterOwner(donor)) .. ']'
        .. ' owned=[' .. tostring(ownedScroll) .. '|'
            .. tostring(ownedTarget) .. '|' .. tostring(ownedDonor) .. ']')
    if not actorExists then return finishDenied(tx, 'actor-not-present') end
    if not scrollExists then return finishDenied(tx, 'scroll-not-present') end
    if not targetExists then return finishDenied(tx, 'target-not-present') end
    if not donorExists then return finishDenied(tx, 'donor-not-present') end
    if not scrollMatch then return finishDenied(tx, 'scroll-template-or-stat-mismatch') end
    if not ownedScroll then return finishDenied(tx, 'scroll-not-owned-by-crafting-character') end
    if not ownedTarget then return finishDenied(tx, 'target-not-owned-by-crafting-character') end
    if not ownedDonor then return finishDenied(tx, 'donor-not-owned-by-crafting-character') end
    local countOk, count = pcall(Osi.GetStackAmount, scroll)
    if not countOk or count ~= 1 then return finishDenied(tx, 'scroll-must-be-single-item-stack') end
    local a, b = entityFor(target), entityFor(donor)
    if not a or not b then
        return finishDenied(tx, 'equipment-entity-unavailable')
    end
    local sourceSummoned = component(a, 'IsSummon') ~= nil
    local donorSummoned = component(b, 'IsSummon') ~= nil
    if sourceSummoned or donorSummoned then
        -- Explicit disposable-save experiment: allow summoned WEAPONS on
        -- EITHER side only. Armor and shields keep their prior restriction.
        if not isWeaponSlot(itemSlot(target)) or not component(a, 'Weapon')
            or not component(b, 'Weapon') or component(a, 'Armor')
            or component(b, 'Armor') then
            return finishDenied(tx, 'summoned-nonweapon-equipment-blocked')
        end
        tx.weaponSummonedTrial = true
        report('WEAPON_SUMMONED_INGREDIENTS_TRIAL_V1 request=' .. tostring(request)
            .. ' sourceSummoned=' .. tostring(sourceSummoned)
            .. ' donorSummoned=' .. tostring(donorSummoned)
            .. ' mode=experimental-both-ends-no-auto-rollback-override')
    end
    local targetSlot = osirisSlot(read(component(a, 'Equipable'), 'Slot'))
    local donorSlot = osirisSlot(read(component(b, 'Equipable'), 'Slot'))
    if not supportedSlot(targetSlot) or targetSlot ~= donorSlot then
        return finishDenied(tx, 'unsupported-or-mismatched-equipment-slots')
    end
    tx.slot = targetSlot
    report('SLOT_PREFLIGHT_V11 request=' .. tostring(request) .. ' slot=' .. tx.slot)
    if isWeaponSlot(tx.slot) then
        if not component(a, 'Weapon') or not component(b, 'Weapon')
            or component(a, 'Armor') or component(b, 'Armor') then
            return finishDenied(tx, 'both-ingredients-must-be-weapons-not-shields')
        end
    elseif not component(a, 'Armor') then
        return finishDenied(tx, 'original-is-not-armor')
    end
    local originalStat = installedStat(target)
    local donorStat = installedStat(donor)
    if not originalStat or not donorStat then
        return finishDenied(tx, 'equipment-stats-unavailable')
    end
    if originalStat ~= stat(target) or donorStat ~= stat(donor) then
        return finishDenied(tx, 'runtime-and-root-stats-disagree')
    end
    if isWeaponSlot(tx.slot) then
        local compatible, reason, crossProfile = compatibleWeaponDonor(target, donor, tx.slot, originalStat, donorStat)
        if not compatible then return finishDenied(tx, 'weapon-donor-preflight:' .. tostring(reason)) end
        tx.weaponCrossProfile = crossProfile == true
        report('WEAPON_COMPATIBLE_V1 slot=' .. tx.slot .. ' class=' .. tostring(reason)
            .. ' crossProfile=' .. tostring(tx.weaponCrossProfile)
            .. ' sourceSummoned=' .. tostring(sourceSummoned)
            .. ' donorSummoned=' .. tostring(donorSummoned))
    end
    tx.weaponVisualOnly = false -- Legacy saved source-root experiments remain supported.
    tx.weaponDonorRoot = isWeaponSlot(tx.slot)
    tx.originalStat = originalStat
    tx.donorStat = donorStat
    tx.sourceProficiency = proficiencySignature(target)
    if not tx.sourceProficiency then
        return finishDenied(tx, 'source-proficiency-stats-unavailable')
    end
    tx.sourceRoot = root(target)
    tx.donorRoot = root(donor)
    if not tx.sourceRoot or not tx.donorRoot or tx.donorRoot == tx.sourceRoot then
        return finishDenied(tx, 'same-appearance-or-invalid-template')
    end
    if tx.weaponDonorRoot then
        report('WEAPON_CREATION_STAT_PAIR_V2 request=' .. tostring(request)
            .. ' source=' .. tostring(tx.originalStat)
            .. ' donor=' .. tostring(tx.donorStat)
            .. ' active=' .. tostring(creationStatProbePair(tx))
            .. ' summonedTrial=' .. tostring(tx.weaponSummonedTrial == true)
            .. ' crossProfile=' .. tostring(tx.weaponCrossProfile == true))
    end
    -- Require donor visuals before approving the native recipe, avoiding
    -- an avoidable post-approval failure on exotic/modded armor.
    local visuals, visualReason
    if tx.weaponVisualOnly or tx.weaponDonorRoot then
        visuals, visualReason = weaponModelReference(tx.donorRoot)
        report('WEAPON_MODEL_PREFLIGHT_V1 request=' .. tostring(request)
            .. ' donorRoot=' .. tostring(tx.donorRoot)
            .. ' visualTemplate=' .. tostring(visuals)
            .. ' reason=' .. tostring(visualReason))
    else
        visuals, visualReason = donorVisualData(tx.donorRoot)
    end
    if not visuals then return finishDenied(tx, 'donor-visual-preflight:' .. tostring(visualReason)) end
    local escrow, escrowReason = escrowHolder(actor)
    report('ESCROW_PREFLIGHT_V8 request=' .. tostring(request)
        .. ' holder=' .. tostring(escrow) .. ' source=' .. tostring(escrowReason))
    if not escrow then return finishDenied(tx, 'no-verified-escrow-holder:' .. tostring(escrowReason)) end
    tx.escrow = escrow
    local ledger = SavedGameplay.TransmogRecords()
    if ledger then
        if ledger[target] or ledger[donor] then
            return finishDenied(tx, 'already-transmogged-item-used-as-ingredient')
        end
        for transformed, record in pairs(ledger) do
            if itemExists(transformed) and type(record) == 'table'
                and record.Original == target then
                return finishDenied(tx, 'source-already-has-a-test-copy')
            end
        end
    end
    waiting = tx
    -- Arm cancellation BEFORE permitting native combine or spawning anything.
    sequence = sequence + 1
    local ticket = sequence
    local timerOk, timerErr = pcall(Ext.Timer.WaitFor, WAIT_MS, function()
        if waiting == tx and sequence == ticket then finishDenied(tx, 'spawn-timeout') end
    end)
    if not timerOk then return finishDenied(tx, 'timer-registration-failed:' .. tostring(timerErr)) end
    report('CRAFT_BEGIN request=' .. tostring(request) .. ' scroll=' .. scroll
        .. ' original=' .. target .. ' donor=' .. donor .. ' baseStat=' .. originalStat)
    -- The original Scroll of Transmogrification remains with its owner.
    if not replyOnce(tx, true) then
        return finishDenied(tx, 'native-permission-dispatch-failed')
    end
    report('NATIVE_REAL_RESULT_RECIPE_APPROVED_V12 request=' .. tostring(request))
    -- Yield until after the native combination's synchronous processing has
    -- returned, so it cannot subsequently undo the new item's equip state.
    -- A native OBJ_Scroll_TransmogToken recipe result may arrive after RequestProcessed, and
    -- equipment/inventory ownership can settle after the result event itself.
    -- Poll ONLY a captured result ID; never infer success from a pre-existing
    -- inventory stack or synthesize the native reward. Bound the wait to 2.65s.
    local function afterNativeResult(attempt)
        if waiting ~= tx then return end
        if not sameOwner(tx.actor, tx.scroll, tx.original, tx.appearance)
            or not itemExists(tx.scroll) then
            return finishDenied(tx, 'postnative-ingredient-drift')
        end
        if not verifiedNativeResult(tx) and tx.nativeCandidate then
            recordNativeResult(tx, tx.nativeCandidate, 'bounded-inventory-settlement')
        end
        if verifiedCraftResultOrScriptedWeapon(tx) then
            report('SPAWN_DEFERRED_V14 request=' .. tostring(tx.request)
                .. ' attempts=' .. tostring(attempt)
                .. ' nativeResult=' .. tostring(tx.nativeResult)
                .. ' scriptedWeapon=' .. tostring(tx.weaponScriptedFallback == true))
            local spawnRoot = tx.weaponVisualOnly and tx.sourceRoot or tx.donorRoot
            tx.spawnIssued = true
            report('SPAWN_ROOT_V1 mode=' .. (tx.weaponVisualOnly and 'weapon-source'
                    or (tx.weaponDonorRoot and 'weapon-donor' or 'armor-donor'))
                .. ' root=' .. tostring(spawnRoot))
            -- Exact-pair creation-time diagnostic. All other weapons and
            -- armor take the byte-identical original spawn path.
            if creationStatProbePair(tx) then
                local armed, armReason = acquireCreationStatLease(tx)
                if not armed then
                    return finishDenied(tx, 'weapon-creation-stat-arm:' .. tostring(armReason))
                end
            end
            local ok, errorMessage = pcall(Osi.TemplateAddTo, spawnRoot, actor, 1, 0)
            if not ok then
                return finishDenied(tx, 'spawn-dispatch-failed:' .. tostring(errorMessage))
            end
            if creationStatProbePair(tx) and creationStatLease and creationStatLease.tx == tx then
                -- TemplateAddedTo can be delayed; never retain the shared
                -- root mutation indefinitely. A failure remains fail-closed.
                local timed, timeError = pcall(Ext.Timer.WaitFor, 1100, function()
                    if creationStatLease and creationStatLease.tx == tx then
                        local restored = releaseCreationStatLease(tx, 'spawn-result-timeout')
                        if waiting == tx then
                            finishDenied(tx, restored and 'weapon-creation-stat-spawn-timeout'
                                or 'weapon-creation-stat-critical-restore-failed')
                        end
                    end
                end)
                if not timed then
                    return finishDenied(tx, 'creation-stat-timeout-registration-failed:' .. tostring(timeError))
                end
            end
            return
        end
        report('NATIVE_RESULT_PENDING_V14 request=' .. tostring(tx.request)
            .. ' attempt=' .. tostring(attempt)
            .. ' candidate=' .. tostring(tx.nativeCandidate)
            .. ' nativeResult=' .. tostring(tx.nativeResult)
            .. ' conflict=' .. tostring(tx.rewardConflict))
        if tx.rewardConflict then return finishDenied(tx, 'conflicting-native-results') end
        if attempt >= 6 then
            -- The reference mod uses a direct Osiris-crafted replacement even
            -- without a recipe result. Here we wait for a genuine native token
            -- first, then offer a weapon-only, user-approved, audited fallback.
            -- No candidate means we know no native token to retire; we never
            -- synthesize a token or scan the inventory for one.
            if tx.kind == 'craft' and isWeaponSlot(tx.slot)
                and tx.nativeReplied == true and tx.nativeAccepted == true
                and tx.nativeCandidate == nil and tx.nativeResult == nil
                and not tx.rewardConflict
                and sameOwner(tx.actor, tx.scroll, tx.original, tx.appearance)
                and itemExists(tx.scroll) and scrollMatches(tx.scroll) then
                tx.weaponScriptedFallback = true
                report('WEAPON_GENERIC_SCRIPTED_RECIPE_V1 request=' .. tostring(tx.request)
                    .. ' recipeResult=none actorApproved=true source=' .. tostring(tx.originalStat)
                    .. ' donor=' .. tostring(tx.donorStat)
                    .. ' nativeTokenSynthesized=false nativeRecipeWaits=' .. tostring(attempt))
                return afterNativeResult(attempt)
            end
            return finishDenied(tx, 'native-transmog-token-ui-result-not-seen')
        end
        local scheduled, why = pcall(Ext.Timer.WaitFor, 440, function()
            afterNativeResult(attempt + 1)
        end)
        if not scheduled then return finishDenied(tx, 'native-result-follow-up-timer-failed:' .. tostring(why)) end
    end
    local scheduled, why = pcall(Ext.Timer.WaitFor, 450, function()
        afterNativeResult(1)
    end)
    if not scheduled then return finishDenied(tx, 'spawn-timer-failed:' .. tostring(why)) end
end

-- Reversal uses the original physical item held in escrow, never a fresh
-- reconstruction. ANY independently verified Scroll of Reversion (one item,
-- currently held by the wearer) can revert ANY valid recorded transmog;
-- tokens are fungible, not tied to an item, actor, or prior craft. The input
-- Scroll of Reversion is NEVER consumed. The native recipe creates a
-- temporary OBJ_Scroll_TransmogToken for a genuine success message; after
-- the original equipment has been safely returned, HomeBrew retires ONLY that
-- newly generated result. Both scroll types stay reusable and interchangeable.
-- All input Transform values MUST be None in the author's ItemCombos.txt.
local function startRevert(actor, scroll, output, request)
    if waiting then return respond(actor, request, false) end
    local ledger = SavedGameplay.TransmogRecords()
    local record = type(ledger) == 'table' and ledger[output] or nil
    if not record then
        report('REVERT_REFUSED_V12 reason=not-a-recorded-transmog')
        return respond(actor, request, false)
    end
    if not reversionMatches(scroll) or not singleItem(scroll)
        or not ownedBy(actor, scroll)
        or not ownedBy(actor, output) or not itemExists(actor)
        or not itemExists(record.Original) or not itemExists(record.Escrow)
        or not heldBy(record.Escrow, record.Original)
        or (record.VisualMode == 'SourceRootVisualOnlyV1'
            and (not record.SourceRoot or root(output) ~= record.SourceRoot))
        or (record.VisualMode ~= 'SourceRootVisualOnlyV1'
            and tostring(root(output)):lower() ~= tostring(record.DonorRoot):lower())
    then
        report('REVERT_REFUSED_V13 reason=token-type-count-owner-or-escrow-invalid')
        return respond(actor, request, false)
    end
    local slot = itemSlot(output)
    if not supportedSlot(slot) or slot ~= itemSlot(record.Original)
        or (record.Slot and record.Slot ~= slot)
        or stat(record.Original) ~= record.SourceStats
        or installedStat(record.Original) ~= record.SourceStats
        or (isWeaponSlot(slot)
            and (not isDonorWeaponMode(record.VisualMode)
                and record.VisualMode ~= 'SourceRootVisualOnlyV1'
                or not component(entityFor(output), 'Weapon')
                or not component(entityFor(record.Original), 'Weapon')
                or component(entityFor(output), 'Armor')))
        or (not isWeaponSlot(slot) and isDonorWeaponMode(record.VisualMode)) then
        report('REVERT_REFUSED_V11 reason=slot-or-source-mechanics-invalid')
        return respond(actor, request, false)
    end
    local worn = equippedSlot(actor, output, slot)
    local current = liveChestItem(actor, slot)
    if current and current ~= '' and not isNullItem(current)
        and not sameEntity(current, output) then
        -- It is still safe to revert an unequipped item; no equipment is moved.
        if worn then return respond(actor, request, false) end
    end
    -- Preserve both weapon slots during reversion, just as the load guard
    -- preserves them during restoration. BG3 can promote an offhand item into
    -- the main hand when the latter is explicitly unequipped. Instead, where
    -- another weapon occupies the paired slot, equip the REAL original
    -- directly over its appearance copy after recovering it from escrow.
    local handPairs = {
        ['Melee Main Weapon']='Melee Offhand Weapon',
        ['Melee Offhand Weapon']='Melee Main Weapon',
        ['Ranged Main Weapon']='Ranged Offhand Weapon',
        ['Ranged Offhand Weapon']='Ranged Main Weapon',
    }
    local pairedSlot = worn and handPairs[slot] or nil
    local pairedItem = pairedSlot and liveChestItem(actor, pairedSlot) or nil
    -- Generic Osiris Equip has no offhand-specific destination. Never risk
    -- moving an occupied main-hand weapon when reverting an offhand source.
    if worn and (slot == 'Melee Offhand Weapon' or slot == 'Ranged Offhand Weapon')
        and pairedItem and not isNullItem(pairedItem) and itemExists(pairedItem) then
        report('REVERT_REFUSED_OFFHAND_PAIR_V1 reason=slot-specific-equip-unavailable')
        return respond(actor, request, false)
    end
    local preservePair = (slot == 'Melee Main Weapon' or slot == 'Ranged Main Weapon')
        and pairedSlot ~= nil and pairedItem ~= nil
        and not isNullItem(pairedItem) and itemExists(pairedItem)
        and not sameEntity(pairedItem, output)
    local tx = {actor=actor, scroll=scroll, output=output, original=record.Original,
        escrow=record.Escrow, request=request, slot=slot, oldEquipped=worn,
        kind='revert', record=record, originalMoved=false,
        preservePair=preservePair, pairedSlot=pairedSlot,
        pairedItem=preservePair and pairedItem or nil}
    waiting = tx
    local function pairedHandStillMatches()
        return not tx.preservePair
            or (itemExists(tx.pairedItem)
                and sameEntity(liveChestItem(actor, tx.pairedSlot), tx.pairedItem))
    end
    -- BG3 sometimes approves the native weapon-category reversion request
    -- without emitting a corresponding Combined/TemplateCombined token. A
    -- bounded, weapon-only fallback can restore the ACTUAL escrowed item using
    -- the explicit player RequestCanCombine approval, never a guessed token.
    -- Any observed token candidate must still pass the original strict gate.
    -- Armour continues to require its proven native result token.
    local function reversionResultReady()
        if tx.weaponTokenlessRevert then
            return tx.nativeCandidate == nil and tx.nativeResult == nil
                and not tx.rewardConflict and tx.nativeAccepted
        end
        if verifiedNativeResult(tx) then return true end
        if not isWeaponSlot(slot) or tx.nativeCandidate or tx.nativeResult
            or tx.rewardConflict or not tx.nativeAccepted or not tx.nativeReplied then
            return false
        end
        tx.weaponTokenlessRevert = true
        report('REVERT_WEAPON_NO_TOKEN_FALLBACK_V1 request=' .. tostring(request)
            .. ' nativeApproved=true recordVerified=true escrowVerified=true'
            .. ' action=restore-real-original-only-no-token-invented')
        return true
    end
    local function rollback(reason)
        report('REVERT_ROLLBACK_V11 request=' .. tostring(request)
            .. ' reason=' .. tostring(reason))
        if tx.preservePair and tx.originalMoved
            and equippedSlot(actor, record.Original, slot) then
            -- Returning an equipped original to escrow could promote the
            -- other hand and lose the player's actual slot assignment.
            -- Fail closed with both real items preserved for a save reload.
            report('REVERT_CRITICAL_DUAL_WIELD_V1 reason=' .. tostring(reason)
                .. ' originalNowEquipped=true sourceRetained=true'
                .. ' action=reload-original-save-before-retrying')
            return
        end
        if tx.originalMoved and not itemExists(output)
            and itemExists(record.Original) and ownedBy(actor, record.Original) then
            -- If the disposable replacement vanished unexpectedly after the
            -- source was recovered, never hide the only surviving real item.
            report('REVERT_CRITICAL_V11 output-already-absent; source-kept-with-actor; review-ledger-before-saving')
            return
        end
        if not tx.originalMoved then
            revokeNativeResult(tx, reason)
            if tx.oldEquipped and itemExists(output) and not equippedSlot(actor, output, slot)
                and (not liveChestItem(actor, slot) or isNullItem(liveChestItem(actor, slot))) then
                pcall(Osi.Equip, actor, output)
            end
            if waiting == tx then waiting = nil end
            return
        end
        local move = pcall(Osi.ToInventory, record.Original, record.Escrow, 1, 0, 0)
        report('REVERT_ROLLBACK_RETURN_V11 dispatched=' .. tostring(move))
        local timerOk = pcall(Ext.Timer.WaitFor, 450, function()
            if not itemExists(record.Original) or not heldBy(record.Escrow, record.Original) then
                report('REVERT_CRITICAL_V11 original-not-returned; output-kept; do-not-save')
                return -- Keep the global transaction lock until reload.
            end
            revokeNativeResult(tx, reason)
            if tx.oldEquipped and itemExists(output) and not equippedSlot(actor, output, slot)
                and (not liveChestItem(actor, slot) or isNullItem(liveChestItem(actor, slot))) then
                pcall(Osi.Equip, actor, output)
            end
            if waiting == tx then waiting = nil end
        end)
        if not timerOk then report('REVERT_CRITICAL_V11 rollback-timer-unavailable; do-not-save') end
    end
    report('REVERT_BEGIN_V13 request=' .. tostring(request)
        .. ' original=' .. record.Original .. ' output=' .. output
        .. ' slot=' .. slot .. ' originallyEquipped=' .. tostring(worn)
        .. ' scroll=' .. tostring(scroll) .. ' fungible=true')
    report('REVERT_HAND_PRESERVATION_V1 request=' .. tostring(request)
        .. ' active=' .. tostring(preservePair)
        .. ' partnerSlot=' .. tostring(pairedSlot)
        .. ' partner=' .. tostring(pairedItem))
    -- Do not leave a locked transaction indefinitely if native inventory
    -- callbacks are swallowed by another mod or interrupted by travel.
    local deadline = pcall(Ext.Timer.WaitFor, WAIT_MS, function()
        if waiting == tx then rollback('revert-transaction-timeout') end
    end)
    if not deadline then waiting = nil return respond(actor, request, false) end
    if not replyOnce(tx, true) then
        waiting = nil
        return
    end
    local scheduled = pcall(Ext.Timer.WaitFor, 450, function()
        if waiting ~= tx then return end
        if not itemExists(output) or not ownedBy(actor, output)
            or not reversionMatches(scroll) or not ownedBy(actor, scroll)
            or not heldBy(record.Escrow, record.Original) then return rollback('post-native-input-drift') end
        if not pairedHandStillMatches() then return rollback('paired-hand-changed-before-restore') end
        if worn and not preservePair and not pcall(Osi.Unequip, actor, output) then
            return rollback('unequip-dispatch-failed')
        end
        report('REVERT_EQUIP_PREP_V1 request=' .. tostring(request)
            .. ' unequipSkippedForDualWield=' .. tostring(preservePair)
            .. ' outputEquipped=' .. tostring(equippedSlot(actor, output, slot)))
        local timerOk = pcall(Ext.Timer.WaitFor, 350, function()
            if waiting ~= tx then return end
            local now = liveChestItem(actor, slot)
            if worn and (preservePair and not sameEntity(now, output)
                or not preservePair and now and now ~= '' and not isNullItem(now)) then
                return rollback(preservePair and 'paired-mainhand-drift-before-revert'
                    or 'output-did-not-unequip')
            end
            if not pairedHandStillMatches() then return rollback('paired-hand-drift-before-release') end
            if not heldBy(record.Escrow, record.Original) or not ownedBy(actor, output) then
                return rollback('source-or-output-owner-changed') end
            if not reversionResultReady() then
                return rollback('native-transmog-token-ui-result-not-confirmed')
            end
            report('REVERT_RESULT_GATE_V1 request=' .. tostring(request)
                .. ' nativeConfirmed=' .. tostring(not tx.weaponTokenlessRevert)
                .. ' fallback=' .. tostring(tx.weaponTokenlessRevert))
            local transferred = pcall(Osi.ToInventory, record.Original, actor, 1, 0, 0)
            if not transferred then return rollback('escrow-release-dispatch-failed') end
            tx.originalMoved = true
            local moveTimer = pcall(Ext.Timer.WaitFor, 450, function()
                if waiting ~= tx then return end
                if not itemExists(record.Original) or not ownedBy(actor, record.Original)
                    or not itemExists(output) or not ownedBy(actor, output) then
                    return rollback('source-not-delivered-or-output-lost')
                end
                if not pairedHandStillMatches() then return rollback('paired-hand-changed-before-equip') end
                if worn then
                    local slotNow = liveChestItem(actor, slot)
                    if preservePair then
                        if not sameEntity(slotNow, output) then
                            return rollback('dual-wield-output-not-in-original-slot')
                        end
                    elseif slotNow and slotNow ~= '' and not isNullItem(slotNow) then
                        return rollback('different-item-equipped')
                    end
                    if not pcall(Osi.Equip, actor, record.Original) then
                        return rollback('source-equip-dispatch-failed')
                    end
                    report('REVERT_EQUIP_SOURCE_V1 request=' .. tostring(request)
                        .. ' preservedPair=' .. tostring(preservePair)
                        .. ' original=' .. tostring(record.Original))
                end
                local equipTimer = pcall(Ext.Timer.WaitFor, 450, function()
                    if waiting ~= tx then return end
                    local restored = itemExists(record.Original) and ownedBy(actor, record.Original)
                        and (not worn or equippedSlot(actor, record.Original, slot))
                        and (not preservePair or not equippedSlot(actor, output, slot))
                        and pairedHandStillMatches()
                    report('REVERT_RESTORED_AUDIT_V1 request=' .. tostring(request)
                        .. ' sourceEquipped=' .. tostring(equippedSlot(actor, record.Original, slot))
                        .. ' outputEquipped=' .. tostring(equippedSlot(actor, output, slot))
                        .. ' partnerPreserved=' .. tostring(pairedHandStillMatches()))
                    if not restored or not itemExists(output) or not ownedBy(actor, output)
                        or not itemExists(scroll) or not reversionMatches(scroll)
                        or not reversionResultReady() then
                        return rollback('restore-verification-or-native-ui-result-failed') end
                    -- The original is back in circulation before retiring its
                    -- disposable appearance copy. Don't delete on uncertainty.
                    local deleted = discard(output)
                    if not deleted then return rollback('output-delete-failed') end
                    local deleteTimer = pcall(Ext.Timer.WaitFor, 400, function()
                        if waiting ~= tx then return end
                        if itemExists(output) then return rollback('output-still-present') end
                        if not reversionResultReady() or not pairedHandStillMatches()
                            or not itemExists(record.Original) or not ownedBy(actor, record.Original) then
                            report('REVERT_CRITICAL_V15 original-or-native-result-drift-after-output-deletion; do-not-save')
                            return
                        end
                        -- Keep the original, interchangeable Reversion tool.
                        -- The NEW native recipe result only exists for UI success;
                        -- its exact entity ID was captured by the engine event.
                        if not itemExists(scroll) or not reversionMatches(scroll)
                            or not ownedBy(actor, scroll) then
                            report('REVERT_CRITICAL_V15 reusable-tool-lost-after-output-removal; do-not-save')
                            return
                        end
                        local retired = tx.weaponTokenlessRevert or discard(tx.nativeResult)
                        report('REVERT_NATIVE_RESULT_RETIRE_V15 request=' .. tostring(request)
                            .. ' item=' .. tostring(tx.nativeResult)
                            .. ' fallbackNoNativeToken=' .. tostring(tx.weaponTokenlessRevert == true)
                            .. ' sent=' .. tostring(retired)
                            .. ' reusableTool=' .. tostring(scroll))
                        if not retired then
                            report('REVERT_CRITICAL_V15 native-result-retirement-refused; do-not-save')
                            return
                        end
                        local finalTimer = pcall(Ext.Timer.WaitFor, 400, function()
                            if waiting ~= tx then return end
                            if (not tx.weaponTokenlessRevert and itemExists(tx.nativeResult))
                                or (tx.weaponTokenlessRevert and (tx.nativeCandidate ~= nil
                                    or tx.nativeResult ~= nil or tx.rewardConflict))
                                or not itemExists(scroll) or not reversionMatches(scroll)
                                or not ownedBy(actor, scroll)
                                or not itemExists(record.Original) or not ownedBy(actor, record.Original)
                                or (worn and not equippedSlot(actor, record.Original, slot))
                                or not pairedHandStillMatches() then
                                report('REVERT_CRITICAL_V15 native-result-or-tool-or-original-check-failed; do-not-save')
                                return
                            end
                            ledger[output] = nil
                            report('REVERT_VERIFIED_REUSABLE_V15 original=' .. record.Original
                                .. ' outputRemoved=' .. output
                                .. ' toolRetained=true nativeResultRetired=' .. tostring(tx.nativeResult)
                                .. ' fallbackWithoutNativeToken=' .. tostring(tx.weaponTokenlessRevert == true)
                                .. ' partnerPreserved=' .. tostring(pairedHandStillMatches())
                                .. ' sourceEquipped=' .. tostring(equippedSlot(actor, record.Original, slot)))
                            if waiting == tx then waiting = nil end
                        end)
                        if not finalTimer then report('REVERT_CRITICAL_V12 final-verification-timer-failed') end
                    end)
                    if not deleteTimer then
                        report('REVERT_CRITICAL_V11 output-delete-verification-timer-failed; do-not-save')
                    end
                end)
                if not equipTimer then rollback('source-equip-check-timer-unavailable') end
            end)
            if not moveTimer then rollback('source-transfer-timer-unavailable') end
        end)
        if not timerOk then rollback('unequip-check-timer-unavailable') end
    end)
    if not scheduled then
        report('REVERT_CRITICAL_V11 unable-to-schedule-after-native-approval')
    end
end

-- Diagnose native-combination routing without assuming that a loaded Lua module
-- means the separate ItemCombos.txt was packed into the active game mod.
local function shortInput(id)
    if not id or id == '' then return '<empty>' end
    local engineStat = installedStat(id)
    local templateStat = stat(id)
    local slot = read(component(entityFor(id), 'Equipable'), 'Slot')
    local itemStats = engineStat and Ext.Stats.Get(engineStat)
    local category = itemStats and read(itemStats, 'ComboCategory')
    return tostring(id) .. '[engine=' .. tostring(engineStat)
        .. ',rootStat=' .. tostring(templateStat) .. ',slot=' .. tostring(slot)
        .. ',combo=' .. tostring(category) .. ']'
end

Ext.Osiris.RegisterListener('RequestCanCombine', 7, 'before', function(actor, a, b, c, d, e, requestID)
    -- Requests are user-triggered; this does no ongoing polling or global search.
    -- Check all five inputs because the native UI may reorder recipe ingredients.
    local inputs = {a, b, c, d, e}
    local sawScroll = false
    for i = 1, 5 do
        local id = inputs[i]
        if id and not isNullItem(id) and (installedStat(id) == RESOURCE_STAT or stat(id) == RESOURCE_STAT
            or installedStat(id) == REVERSION_STAT or stat(id) == REVERSION_STAT) then
            sawScroll = true
            break
        end
    end
    if not sawScroll then return end
    report('NATIVE_COMBINE_REQUEST request=' .. tostring(requestID)
        .. ' actor=' .. tostring(actor)
        .. ' slot1=' .. shortInput(a) .. ' slot2=' .. shortInput(b)
        .. ' slot3=' .. shortInput(c) .. ' slot4=' .. shortInput(d)
        .. ' slot5=' .. shortInput(e))
    if reversionMatches(a) and isNullItem(c) and isNullItem(d) and isNullItem(e) then
        report('REVERT_ROUTE_TWO_ITEMS_V13 request=' .. tostring(requestID))
        return startRevert(actor, a, b, requestID)
    end
    if not scrollMatches(a) then
        report('RECIPE_ROUTE_NOT_HANDLED_V12 reason=unexpected-scroll-or-ingredient-order')
        return
    end
    report('RECIPE_ROUTE_MATCHED request=' .. tostring(requestID))
    if isNullItem(c) and isNullItem(d) and isNullItem(e) then
        report('REVERT_LEGACY_UNAVAILABLE_V13 reason=use-scroll-of-reversion-to-revert')
        return respond(actor, requestID, false)
    end
    if not isNullItem(d) or not isNullItem(e) then
        report('RECIPE_ROUTE_REJECTED request=' .. tostring(requestID)
            .. ' reason=unexpected-fourth-or-fifth-ingredient')
        return respond(actor, requestID, false)
    end
    report('RECIPE_ROUTE_THREE_ITEMS request=' .. tostring(requestID)
        .. ' unused-slots-normalized=true')
    startCraft(actor, a, b, c, requestID)
end)

Ext.Osiris.RegisterListener('TemplateAddedTo', 4, 'after', function(template, spawned, owner, _)
    local tx = waiting
    if not tx then return end
    local expected = nativeExpectedStat(tx)
    if expected and (installedStat(spawned) == expected or stat(spawned) == expected) then
        report('NATIVE_TEMPLATE_ADDED_V14 request=' .. tostring(tx.request)
            .. ' result=' .. tostring(spawned) .. ' owner=' .. tostring(owner)
            .. ' stat=' .. tostring(installedStat(spawned))
            .. ' rootStat=' .. tostring(stat(spawned)))
        -- A newly added item may temporarily be in the native crafting holder.
        -- Stage its exact ID, but require verified character ownership before
        -- accepting it as the recipe result. Never scan existing inventory.
        if stageNativeCandidate(tx, spawned, 'TemplateAddedTo') then return end
    end
    -- Restore shared donor root AS SOON AS the expected clone is created;
    -- never leave the donor's shared template repointed during any subsequent
    -- component copy, equip, escrow, or timer callback.
    if creationStatLease and creationStatLease.tx == tx and tx.spawnIssued
        and root(spawned) == tx.donorRoot
        and not sameEntity(spawned, tx.appearance)
        and not sameEntity(spawned, tx.original) then
        if not sameEntity(owner, tx.actor) then
            local restored = releaseCreationStatLease(tx, 'unexpected-owner')
            return finishDenied(tx, restored and 'weapon-creation-stat-foreign-spawn'
                or 'weapon-creation-stat-critical-restore-failed')
        end
        local engineBefore = installedStat(spawned)
        local rootBefore = stat(spawned)
        -- Isolate the newly created item's private template BEFORE restoring
        -- the shared donor root. All other weapon pairs and armor are unchanged.
        -- No native boost handles or gameplay data are copied from the donor.
        local newEntity = entityFor(spawned)
        local newServer = component(newEntity, 'ServerItem')
        local createFn = read(newServer, 'CreateCacheTemplate')
        local cacheMade, cacheErr = false, 'create-cache-template-not-available'
        if engineBefore == tx.originalStat and rootBefore == tx.originalStat
            and type(createFn) == 'function' then
            local made, result = pcall(function() newServer:CreateCacheTemplate() end)
            local cache = read(newServer, 'Template')
            cacheMade = made and cache ~= nil
                and tostring(read(cache, 'Stats') or '') == tx.originalStat
            cacheErr = made and (cacheMade and 'none' or 'created-cache-not-source')
                or tostring(result)
        end
        tx.creationPrivateCacheReady = cacheMade
        report('WEAPON_CREATION_PRIVATE_CACHE_V2 request=' .. tostring(tx.request)
            .. ' created=' .. tostring(cacheMade)
            .. ' before=' .. tostring(engineBefore) .. '/' .. tostring(rootBefore)
            .. ' reason=' .. tostring(cacheErr))
        local restored = releaseCreationStatLease(tx, 'matching-TemplateAddedTo-private-cache')
        local engineAfter = installedStat(spawned)
        local rootAfter = stat(spawned)
        local cacheAfter = read(newServer, 'Template')
        local cacheStatAfter = tostring(read(cacheAfter, 'Stats') or '')
        report('WEAPON_CREATION_STAT_SPAWN_V2 request=' .. tostring(tx.request)
            .. ' before=' .. tostring(engineBefore) .. '/' .. tostring(rootBefore)
            .. ' after=' .. tostring(engineAfter) .. '/' .. tostring(rootAfter)
            .. ' cacheAfter=' .. cacheStatAfter
            .. ' source=' .. tx.originalStat .. ' restored=' .. tostring(restored))
        -- The shared donor root MUST return to donor stats. The replacement
        -- must retain independent original stats in both its live identity
        -- and private instance cache; otherwise safely destroy this trial.
        if not restored or not cacheMade
            or engineAfter ~= tx.originalStat
            or rootAfter ~= tx.donorStat
            or cacheStatAfter ~= tx.originalStat then
            tx.spawn = spawned
            return finishDenied(tx, 'weapon-creation-private-cache-not-isolated')
        end
    end
    if not sameEntity(owner, tx.actor) then return end
    if tx.kind ~= 'craft' or not tx.spawnIssued
        or root(spawned) ~= (tx.weaponVisualOnly and tx.sourceRoot or tx.donorRoot)
        or sameEntity(spawned, tx.original) or sameEntity(spawned, tx.appearance) then return end
    if not itemExists(spawned) then return end
    local ok, err = pcall(applyCraft, tx, spawned)
    if not ok then
        report('CRAFT_CALLBACK_ERROR request=' .. tostring(tx.request) .. ' error=' .. tostring(err))
        if waiting == tx then
            tx.spawn = spawned
            finishDenied(tx, 'unexpected-craft-callback-error')
        end
    end
end)

-- A genuine ItemCombinationResult may report its actual result through this
-- engine event. Treat it as a second exact-ID source, never as permission to
-- infer a reward from preexisting inventory stacks.
Ext.Osiris.RegisterListener('TemplatesCombined', 7, 'after', function(a, b, c, d, e, actor, result)
    local tx = waiting
    if not tx or not sameEntity(actor, tx.actor) then return end
    report('NATIVE_TEMPLATES_COMBINED_V14 request=' .. tostring(tx.request)
        .. ' kind=' .. tostring(tx.kind) .. ' result=' .. tostring(result)
        .. ' resultStat=' .. tostring(installedStat(result)))
    stageNativeCandidate(tx, result, 'TemplatesCombined')
end)

-- Native crafting can emit Combined instead of, or alongside, the
-- template-specific variant. Both provide an exact newly created result ID.
Ext.Osiris.RegisterListener('Combined', 7, 'after', function(a, b, c, d, e, actor, result)
    local tx = waiting
    if not tx or not sameEntity(actor, tx.actor) then return end
    report('NATIVE_COMBINED_V14 request=' .. tostring(tx.request)
        .. ' kind=' .. tostring(tx.kind) .. ' result=' .. tostring(result)
        .. ' resultStat=' .. tostring(installedStat(result)))
    stageNativeCandidate(tx, result, 'Combined')
end)

-- When the generated result is added directly to the crafter's inventory,
-- inspect that event even if the engine did not emit TemplatesCombined.
-- This is an event for an item added NOW, not a scan of existing inventory.
Ext.Osiris.RegisterListener('AddedTo', 3, 'after', function(item, owner, _)
    local tx = waiting
    if not tx or not sameEntity(owner, tx.actor) then return end
    local expected = nativeExpectedStat(tx)
    if expected and (installedStat(item) == expected or stat(item) == expected) then
        report('NATIVE_ADDED_TO_V14 request=' .. tostring(tx.request)
            .. ' item=' .. tostring(item) .. ' stat=' .. tostring(installedStat(item)))
        stageNativeCandidate(tx, item, 'AddedTo')
    elseif tx.nativeCandidate and sameEntity(tx.nativeCandidate, item) then
        recordNativeResult(tx, item, 'AddedTo-candidate')
    end
end)

-- Version 8 used a transient per-item cache-template stat override, which is
-- not sufficient as a save-load restoration strategy. The original item in
-- protected escrow is the canonical gameplay source. Never derive mechanics
-- from the donor's root template after reload. Do not create a second item.
-- This routine also accepts existing v8 records, without changing their schema.
local restoreInFlight = {}
local function restoreOutputFromSource(output, record, origin)
    if type(output) ~= 'string' or type(record) ~= 'table' then return false, 'invalid-ledger-record' end
    if type(record.Original) ~= 'string' or type(record.DonorRoot) ~= 'string'
        or type(record.SourceStats) ~= 'string' or type(record.Actor) ~= 'string'
        or type(record.Escrow) ~= 'string' or record.SourceStats == '' then
        return false, 'incomplete-record'
    end
    if not uuidSuffix(output) or not uuidSuffix(record.Original) or not uuidSuffix(record.Actor) then
        return false, 'unrecognized-item-identity'
    end
    if sameEntity(output, record.Original) then return false, 'output-is-original' end
    if not itemExists(output) or not itemExists(record.Original) or not itemExists(record.Actor) then
        return false, 'saved-item-or-character-not-loaded'
    end
    if not itemExists(record.Escrow) or not heldBy(record.Escrow, record.Original) then
        return false, 'protected-original-not-in-escrow'
    end
    local visualOnly = record.VisualMode == 'SourceRootVisualOnlyV1'
    if visualOnly then
        if type(record.SourceRoot) ~= 'string' or root(output) ~= record.SourceRoot
            or root(record.Original) ~= record.SourceRoot then
            return false, 'source-root-record-identity-mismatch'
        end
    elseif root(output) ~= record.DonorRoot then
        return false, 'legacy-output-no-longer-donor-root'
    end
    local oldRootStat = stat(record.Original)
    if oldRootStat ~= record.SourceStats or installedStat(record.Original) ~= record.SourceStats then
        return false, 'protected-original-stat-disagrees-with-ledger'
    end
    -- A replacement may legitimately move between party characters while its
    -- original remains in escrow. Bind the current actor only through the
    -- engine's verified inventory-character ownership query.
    local actor = record.Actor
    if not ownedBy(actor, output) then
        local currentOwner = firstCharacterOwner(output)
        if not currentOwner or not itemExists(currentOwner)
            or sameEntity(currentOwner, record.Escrow)
            or not ownedBy(currentOwner, output) then
            return false, 'replacement-holder-not-a-verified-character'
        end
        report('TRANSFER_OWNER_V11 output=' .. output .. ' previous=' .. tostring(actor)
            .. ' current=' .. tostring(currentOwner))
        record.Actor = currentOwner
        actor = currentOwner
    end
    local original = entityFor(record.Original)
    local replacement = entityFor(output)
    if not original or not replacement then return false, 'saved-components-not-available' end
    local actualSlot = itemSlot(output)
    if not supportedSlot(actualSlot) or itemSlot(record.Original) ~= actualSlot
        or (record.Slot and record.Slot ~= actualSlot) then
        return false, 'saved-equipment-slot-mismatch'
    end
    if isWeaponSlot(actualSlot) then
        if not isDonorWeaponMode(record.VisualMode) and not visualOnly then
            return false, 'weapon-record-without-verified-mode'
        end
        if not component(original, 'Weapon') or not component(replacement, 'Weapon')
            or component(original, 'Armor') or component(replacement, 'Armor') then
            return false, 'saved-weapon-components-or-shield-mismatch'
        end
    elseif not component(original, 'Armor') or isDonorWeaponMode(record.VisualMode) then
        return false, 'saved-armour-type-or-mode-mismatch'
    end
    -- Weapon donor-root V2: visual is native from the donor item root.
    -- The original in escrow supplies stats and gameplay components; never
    -- copy donor weapon boosts or overwrite its visual with the source root.
    if record.VisualMode == 'DonorRootWeaponV2' then
        if not isWeaponSlot(actualSlot) or root(output) ~= record.DonorRoot
            or type(record.SourceRoot) ~= 'string'
            or root(record.Original) ~= record.SourceRoot then
            return false, 'donor-weapon-record-or-root-drift'
        end
        local serverItem = component(replacement, 'ServerItem')
        if not serverItem or type(read(serverItem, 'CreateCacheTemplate')) ~= 'function' then
            return false, 'donor-weapon-missing-cache-template'
        end
        local made, reason = pcall(function() serverItem:CreateCacheTemplate() end)
        if not made then return false, 'donor-weapon-cache-refused:' .. tostring(reason) end
        local cache = read(serverItem, 'Template')
        local model = weaponModelReference(record.DonorRoot)
        if not cache or not model or tostring(read(cache, 'VisualTemplate')) ~= model then
            return false, 'donor-weapon-appearance-drift'
        end
        local wrote, why = pcall(function() cache.Stats = record.SourceStats end)
        if not wrote or tostring(read(cache, 'Stats')) ~= record.SourceStats then
            return false, 'donor-weapon-source-stat-not-restored:' .. tostring(why)
        end
        for _, name in ipairs(requiredForSlot(actualSlot)) do
            local ok, reason
            if name == 'Weapon' then
                ok, reason = copyDonorWeaponNative(original, replacement, record.Original, output)
            else
                ok, reason = syncComponent(original, replacement, name)
            end
            if not ok then return false, 'donor-weapon-restore-' .. name .. ':' .. tostring(reason) end
        end
        for _, name in ipairs(OPTIONAL) do
            if name == 'ItemBoosts' or name == 'PassiveContainer' or name == 'StatusImmunities' then
                -- The weapon is re-equipped by the existing restoration
                -- lifecycle; engine-owned boost handles are never transplanted.
                local src = component(original, name)
                local dst = component(replacement, name)
                if src and not dst then
                    local created = pcall(function() replacement:CreateComponent(name) end)
                    if not created or not component(replacement, name) then
                        return false, 'donor-weapon-native-' .. name .. '-missing'
                    end
                end
            else
                local ok, reason = syncComponent(original, replacement, name)
                if not ok then return false, 'donor-weapon-restore-' .. name .. ':' .. tostring(reason) end
            end
        end
        local profOK, profWhy = synchronizeNativeProficiency(original, replacement, record.SourceStats)
        if not profOK then return false, 'donor-weapon-proficiency-copy:' .. tostring(profWhy) end
        local groupOK, groupWhy = sameProficiency(record.Original, output, record.SourceProficiency)
        if not groupOK then return false, 'donor-weapon-proficiency:' .. tostring(groupWhy) end
        local weaponOK, weaponWhy = sameDonorWeaponMechanics(record.Original, output)
        if not weaponOK then return false, 'donor-weapon-stats-or-fields:' .. tostring(weaponWhy) end
        if not donorRootIdentityMatches(output, record.DonorRoot, record.SourceStats)
            or itemWeaponModelSignature(output) ~= weaponModelSignature(model) then
            return false, 'donor-weapon-final-readback-failed'
        end
        report('LOAD_DONOR_WEAPON_V2 origin=' .. tostring(origin)
            .. ' output=' .. tostring(output)
            .. ' stat=' .. tostring(installedStat(output))
            .. ' donorRoot=' .. tostring(record.DonorRoot))
        return true, false
    end
    -- Compatibility: pre-v1 donor-root records are not safe by the new
    -- mechanical standard. Preserve their EXACT previous restoration behavior
    -- and their verified Scroll of Reversion, rather than silently damaging
    -- an existing campaign. They must be reverted/retransmogged to gain the
    -- new source-root mechanics. Do not claim they have been converted.
    if not visualOnly then
        if record.VisualMode ~= 'DonorRootProficiencyV2' then
            report('LEGACY_DONOR_ROOT_NEEDS_REVERSION output=' .. tostring(output)
                .. ' retainedOldRestore=true mechanicsNotGuaranteed=true')
        end
        -- Only repair the naturally reverted donor stat or the already-restored
        -- original stat. A third stat suggests an unrelated edit; fail closed.
        local donorBaseStat = stat(output)
        local before = installedStat(output)
        if before ~= donorBaseStat and before ~= record.SourceStats then
            return false, 'replacement-has-unrecognized-runtime-stat:' .. tostring(before)
        end
        local serverItem = component(replacement, 'ServerItem')
        if not serverItem or type(read(serverItem, 'CreateCacheTemplate')) ~= 'function' then
            return false, 'saved-server-item-cannot-create-instance-template'
        end
        local made, makeError = pcall(function() serverItem:CreateCacheTemplate() end)
        if not made then return false, 'saved-template-create-failed:' .. tostring(makeError) end
        local cache = read(serverItem, 'Template')
        if not cache then return false, 'saved-instance-template-missing' end
        -- Preserve the donor's visuals unchanged. Only restore the source stats.
        local visuals = snapshot(read(read(cache, 'Equipment'), 'Visuals'))
        local signature = visuals and scalarSignature(visuals)
        if not signature then return false, 'saved-donor-visuals-unreadable' end
        local wrote, writeError = pcall(function() cache.Stats = record.SourceStats end)
        if not wrote or tostring(read(cache, 'Stats')) ~= record.SourceStats then
            return false, 'saved-stat-override-refused:' .. tostring(writeError)
        end
        local after = snapshot(read(read(cache, 'Equipment'), 'Visuals'))
        if not after or scalarSignature(after) ~= signature then
            return false, 'saved-visuals-changed-while-restoring-stats'
        end
        for _, name in ipairs(requiredForSlot(actualSlot)) do
            if not component(original, name) then return false, 'protected-original-lacks:' .. name end
            local ok, why = syncComponent(original, replacement, name)
            if not ok then return false, 'restore-' .. name .. ':' .. tostring(why) end
        end
        for _, name in ipairs(OPTIONAL) do
            local ok, why = syncComponent(original, replacement, name)
            if not ok then return false, 'restore-' .. name .. ':' .. tostring(why) end
        end
        if record.VisualMode == 'DonorRootProficiencyV2' or isDonorWeaponMode(record.VisualMode) then
            if type(record.SourceProficiency) ~= 'string' then
                return false, 'new-record-missing-source-group'
            end
            local profOk, profWhy = synchronizeNativeProficiency(original, replacement, record.SourceStats)
            if not profOk then return false, 'saved-proficiency-sync-refused:' .. tostring(profWhy) end
            local matchOK, matchWhy = sameProficiency(record.Original, output, record.SourceProficiency)
            if not matchOK then return false, 'saved-proficiency-mismatch:' .. tostring(matchWhy) end
        end
        if isWeaponSlot(actualSlot) then
            local same, reason = sameWeaponMechanics(record.Original, output)
            if not same then return false, 'saved-weapon-mechanics-mismatch:' .. tostring(reason) end
        end
        local got = installedStat(output)
        report('LOAD_COMPONENTS_V10 origin=' .. tostring(origin)
            .. ' output=' .. output .. ' previousStat=' .. tostring(before)
            .. ' donorStat=' .. tostring(donorBaseStat)
            .. ' restoredStat=' .. tostring(got)
            .. ' originalStat=' .. record.SourceStats)
        if got ~= record.SourceStats then return false, 'restored-stat-engine-readback-mismatch' end
        return true, before ~= record.SourceStats
    end
    -- New source-root output is mechanically the original equipment. Never
    -- overwrite Stats or any gameplay component on load. A source-root stat
    -- mismatch is a genuine integrity failure, not an invitation to patch it.
    local before = installedStat(output)
    if before ~= record.SourceStats or stat(output) ~= record.SourceStats then
        return false, 'source-root-output-stat-drift'
    end
    if isWeaponSlot(actualSlot) then
        if type(record.SourceProficiency) ~= 'string' then
            return false, 'source-root-weapon-proficiency-not-recorded'
        end
        local groupsOK, groupWhy = sameProficiency(record.Original, output, record.SourceProficiency)
        if not groupsOK then return false, 'source-root-weapon-proficiency-drift:' .. tostring(groupWhy) end
        local weaponOK, weaponWhy = sameWeaponMechanics(record.Original, output)
        if not weaponOK then return false, 'source-root-weapon-mechanics-drift:' .. tostring(weaponWhy) end
    end
    local serverItem = component(replacement, 'ServerItem')
    if not serverItem or type(read(serverItem, 'CreateCacheTemplate')) ~= 'function' then
        return false, 'saved-server-item-cannot-create-instance-template'
    end
    local made, makeError = pcall(function() serverItem:CreateCacheTemplate() end)
    if not made then return false, 'saved-template-create-failed:' .. tostring(makeError) end
    local cache = read(serverItem, 'Template')
    if not cache then return false, 'saved-instance-template-missing' end
    local visualOK, signature = transplantDonorWeaponModel(cache, record.DonorRoot)
    if not visualOK then return false, 'saved-weapon-model-transfer-refused:' .. tostring(signature) end
    if not sourceRootIdentityMatches(output, record.SourceRoot, record.SourceStats)
        or itemWeaponModelSignature(output) ~= signature then
        return false, 'saved-visual-only-readback-mismatch'
    end
    local cueOK, cueResult = cueDonorVisualRoot(output, record.SourceRoot, record.DonorRoot)
    if not cueOK then return false, 'saved-visual-renderer-cue-refused:' .. tostring(cueResult) end
    if not sourceRootIdentityMatches(output, record.SourceRoot, record.SourceStats) then
        return false, 'saved-visual-cue-changed-mechanical-identity'
    end
    if isWeaponSlot(actualSlot) then
        local groupsOK, groupWhy = sameProficiency(record.Original, output, record.SourceProficiency)
        if not groupsOK then return false, 'saved-weapon-proficiency-drift-after-cue:' .. tostring(groupWhy) end
        local weaponOK, weaponWhy = sameWeaponMechanics(record.Original, output)
        if not weaponOK then return false, 'saved-weapon-component-drift-after-cue:' .. tostring(weaponWhy) end
    end
    report('LOAD_SOURCE_ROOT_VISUAL_ONLY_V1 origin=' .. tostring(origin)
        .. ' output=' .. tostring(output) .. ' stat=' .. tostring(before)
        .. ' sourceRoot=' .. tostring(record.SourceRoot)
        .. ' appearanceRoot=' .. tostring(record.DonorRoot))
    return true, false
end

-- Applying stat and component values restores the item's saved mechanics, but
-- does not itself reenact BG3's equipment passive/status grant lifecycle.
-- A restored stat can already match its source while those grants are absent.
-- Therefore every VERIFIED and CURRENTLY WORN transmog must be refreshed on
-- load, regardless of whether its stat ID was reverted. No other equipment is
-- ever unequipped, and an unequipped transmog is left alone until worn normally.
local function performRestore(recordId, record, trigger)
    if restoreInFlight[recordId] then
        report('LOAD_REFRESH_COALESCED_V10 output=' .. tostring(recordId)
            .. ' trigger=' .. tostring(trigger))
        return
    end
    restoreInFlight[recordId] = true
    local ok, outcome, statWasReverted = pcall(restoreOutputFromSource, recordId, record, trigger)
    if not ok or not outcome then
        restoreInFlight[recordId] = nil
        report('LOAD_RESTORE_REFUSED_V10 output=' .. tostring(recordId)
            .. ' trigger=' .. tostring(trigger)
            .. ' reason=' .. tostring(ok and statWasReverted or outcome)
            .. ' originalOwner=' .. tostring(type(record)=='table' and inventoryOwner(record.Original) or nil)
            .. ' originalCharacterOwner=' .. tostring(type(record)=='table' and firstCharacterOwner(record.Original) or nil)
            .. ' outputStat=' .. tostring(installedStat(recordId))
            .. (type(record)=='table' and record.VisualMode ~= 'SourceRootVisualOnlyV1'
                and record.VisualMode ~= 'DonorRootProficiencyV2'
                and not isDonorWeaponMode(record.VisualMode)
                and ' action=legacy-donor-root-please-revert' or ' action=do-not-overwrite-this-save'))
        return
    end
    if not equippedSlot(record.Actor, recordId) then
        report('LOAD_RESTORED_V10 output=' .. recordId .. ' stat=' .. record.SourceStats
            .. ' equipped=false refreshed=false reason=item-not-worn')
        restoreInFlight[recordId] = nil
        return
    end
    -- On BG3, unequipping a mainhand weapon while dual wielding can promote
    -- the offhand weapon to mainhand. A later generic Osi.Equip has no slot
    -- argument, and cannot safely reconstruct the original hand assignment.
    -- Keep the two actual equipment slots unchanged. Source mechanics above
    -- are still restored from protected escrow, not from the appearance donor.
    -- This exception only skips the optional unequip/re-equip passive refresh;
    -- a read-only boost check makes any unverified live effects explicit.
    local activeSlot = osirisSlot(record.Slot or itemSlot(recordId) or '')
    local pairedSlots = {
        ['Melee Main Weapon']='Melee Offhand Weapon',
        ['Melee Offhand Weapon']='Melee Main Weapon',
        ['Ranged Main Weapon']='Ranged Offhand Weapon',
        ['Ranged Offhand Weapon']='Ranged Main Weapon',
    }
    local pairedSlot = pairedSlots[activeSlot]
    local partner = pairedSlot and liveChestItem(record.Actor, pairedSlot) or nil
    if pairedSlot and partner and not isNullItem(partner)
        and not sameEntity(partner, recordId) and itemExists(partner) then
        local sourceBoostMatch = 'not-audited'
        local sourceAudit, outputAudit
        if record.VisualMode == 'DonorRootWeaponV2' then
            sourceAudit = entityFor(record.Original)
            outputAudit = entityFor(recordId)
            local a = sourceAudit and nativeWeaponBoostSignature(sourceAudit)
            local b = outputAudit and nativeWeaponBoostSignature(outputAudit)
            sourceBoostMatch = tostring(a ~= nil and b ~= nil and a == b)
        end
        report('LOAD_DUAL_WIELD_PRESERVED_V1 output=' .. tostring(recordId)
            .. ' actor=' .. tostring(record.Actor)
            .. ' slot=' .. activeSlot .. ' partnerSlot=' .. pairedSlot
            .. ' partner=' .. tostring(partner)
            .. ' sourceStat=' .. tostring(record.SourceStats)
            .. ' outputStat=' .. tostring(installedStat(recordId))
            .. ' boostsMatch=' .. sourceBoostMatch
            .. ' refresh=skipped-to-preserve-both-hands')
        restoreInFlight[recordId] = nil
        return
    end
    report('LOAD_PASSIVES_REFRESH_V10 output=' .. recordId
        .. ' sourceStat=' .. tostring(record.SourceStats)
        .. ' statWasReverted=' .. tostring(statWasReverted)
        .. ' equippedAtStart=true refreshRequired=true')
    -- Validate immediately before disturbing the player's equipment.
    if not itemExists(recordId) or not ownedBy(record.Actor, recordId)
        or not itemExists(record.Original) or not heldBy(record.Escrow, record.Original)
        or installedStat(recordId) ~= record.SourceStats then
        restoreInFlight[recordId] = nil
        report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId
            .. ' reason=provenance-changed-before-unequip')
        return
    end
    local dispatched = pcall(Osi.Unequip, record.Actor, recordId)
    report('LOAD_REEQUIP_DISPATCH_V10 output=' .. recordId .. ' unequip=' .. tostring(dispatched))
    if not dispatched then
        restoreInFlight[recordId] = nil
        report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId .. ' reason=unequip-dispatch-failed')
        return
    end
    local function attemptReequip(attempt)
        if not restoreInFlight[recordId] then return end
        local current = liveChestItem(record.Actor, record.Slot or 'Breast')
        if not itemExists(recordId) or not ownedBy(record.Actor, recordId)
            or not itemExists(record.Original) or not heldBy(record.Escrow, record.Original)
            or installedStat(recordId) ~= record.SourceStats then
            report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId .. ' reason=pre-equip-provenance-or-stat-drift')
            restoreInFlight[recordId] = nil
            return
        end
        if current and current ~= '' and not isNullItem(current) then
            if sameEntity(current, recordId) then
                -- The unequip operation is still settling. Never send Equip
                -- against a still-worn item; BG3 may consider it a no-op and
                -- fail to reapply equipment-granted effects.
                if attempt < 3 then
                    report('LOAD_WAIT_UNEQUIP_V10 output=' .. recordId
                        .. ' attempt=' .. tostring(attempt) .. ' stillEquipped=true')
                    local scheduled = pcall(Ext.Timer.WaitFor, 250, function() attemptReequip(attempt + 1) end)
                    if scheduled then return end
                    report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId .. ' reason=unequip-retry-timer-failed')
                else
                    report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId .. ' reason=unequip-not-settled')
                end
            else
                report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId
                    .. ' reason=unrelated-chest-equipped chest=' .. tostring(current))
            end
            restoreInFlight[recordId] = nil
            return
        end
        local sent = pcall(Osi.Equip, record.Actor, recordId)
        report('LOAD_EQUIP_DISPATCH_V10 output=' .. recordId
            .. ' sent=' .. tostring(sent) .. ' attempt=' .. tostring(attempt))
        if not sent then
            restoreInFlight[recordId] = nil
            report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId .. ' reason=reequip-dispatch-failed')
            return
        end
        local timerOk = pcall(Ext.Timer.WaitFor, 450, function()
            -- The donor-root output must keep the original weapon's native
            -- boosts, including after save/load equipment lifecycle updates.
            -- Never claim restore success merely from stat ID equality.
            if record.VisualMode == 'DonorRootWeaponV2' then
                local sourceEntity, outputEntity = entityFor(record.Original), entityFor(recordId)
                if not sourceEntity or not outputEntity then
                    report('LOAD_DONOR_WEAPON_AUDIT_REFUSED_V2 reason=entity-missing')
                    restoreInFlight[recordId] = nil
                    return
                end
                local sourceBoost, sourceWhy = nativeWeaponBoostSignature(sourceEntity)
                local outputBoost, outputWhy = nativeWeaponBoostSignature(outputEntity)
                if not sourceBoost or not outputBoost or sourceBoost ~= outputBoost then
                    report('LOAD_DONOR_WEAPON_AUDIT_REFUSED_V2 output=' .. tostring(recordId)
                        .. ' source=' .. tostring(sourceWhy)
                        .. ' replacement=' .. tostring(outputWhy)
                        .. ' same=' .. tostring(sourceBoost ~= nil and sourceBoost == outputBoost))
                    restoreInFlight[recordId] = nil
                    return
                end
                for _, key in ipairs({'PassiveContainer', 'StatusImmunities'}) do
                    local sourceComp, outputComp = component(sourceEntity, key), component(outputEntity, key)
                    if (sourceComp == nil) ~= (outputComp == nil) then
                        report('LOAD_DONOR_WEAPON_AUDIT_REFUSED_V2 mismatch=' .. key .. ':presence')
                        restoreInFlight[recordId] = nil
                        return
                    end
                    if sourceComp then
                        local from, to = snapshot(sourceComp), snapshot(outputComp)
                        local ok, equal, detail = pcall(equalNativeValues, from, to, key, 0, {count=0}, {})
                        if not from or not to or not ok or not equal then
                            report('LOAD_DONOR_WEAPON_AUDIT_REFUSED_V2 mismatch=' .. key
                                .. ':' .. tostring(detail or equal))
                            restoreInFlight[recordId] = nil
                            return
                        end
                    end
                end
            end
            -- Native re-equip may reconstruct the live weapon presentation.
            -- Reapply ONLY its visual root after the equip lifecycle settles.
            -- No other save-load modes (including armour) take this branch.
            if record.VisualMode == 'SourceRootVisualOnlyV1'
                and isWeaponSlot(record.Slot)
                and itemExists(recordId) and equippedSlot(record.Actor, recordId)
                and sourceRootIdentityMatches(recordId, record.SourceRoot, record.SourceStats) then
                local cued, cueWhy = cueDonorVisualRoot(recordId, record.SourceRoot, record.DonorRoot)
                if not cued then
                    report('LOAD_WEAPON_VISUAL_RECUE_REFUSED_V1 output=' .. tostring(recordId)
                        .. ' reason=' .. tostring(cueWhy))
                end
            end
            local verified = itemExists(recordId) and equippedSlot(record.Actor, recordId)
                and installedStat(recordId) == record.SourceStats
                and itemExists(record.Original) and heldBy(record.Escrow, record.Original)
                and ownedBy(record.Actor, recordId)
                and (record.VisualMode ~= 'SourceRootVisualOnlyV1'
                    or (sourceRootIdentityMatches(recordId, record.SourceRoot, record.SourceStats)
                        and (not isWeaponSlot(record.Slot)
                            or (itemWeaponModelSignature(recordId) == expectedDonorWeaponModelSignature(record.DonorRoot)
                                and tostring(read(component(entityFor(recordId), 'GameObjectVisual'), 'RootTemplateId') or '')
                                    == record.DonorRoot))))
                and (record.VisualMode ~= 'DonorRootProficiencyV2'
                    and not isDonorWeaponMode(record.VisualMode)
                    and (record.VisualMode ~= 'SourceRootVisualOnlyV1'
                        or not isWeaponSlot(record.Slot))
                    or (select(1, sameProficiency(record.Original, recordId, record.SourceProficiency))))
                and (record.VisualMode ~= 'DonorRootWeaponV2'
                    or (donorRootIdentityMatches(recordId, record.DonorRoot, record.SourceStats)
                        and itemWeaponModelSignature(recordId) == expectedDonorWeaponModelSignature(record.DonorRoot)
                        and (select(1, sameDonorWeaponMechanics(record.Original, recordId)))))
                and (record.VisualMode ~= 'DonorRootWeaponV1'
                    and (record.VisualMode ~= 'SourceRootVisualOnlyV1' or not isWeaponSlot(record.Slot))
                    or (select(1, sameWeaponMechanics(record.Original, recordId))))
            report('LOAD_RESTORED_V10 output=' .. recordId
                .. ' stat=' .. tostring(installedStat(recordId))
                .. ' equipped=' .. tostring(equippedSlot(record.Actor, recordId))
                .. ' sourceInEscrow=' .. tostring(heldBy(record.Escrow, record.Original))
                .. ' refreshed=' .. tostring(verified)
                .. ' equipLifecycleCompleted=' .. tostring(verified))
            if not verified then
                report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId
                    .. ' reason=post-reequip-validation-failed')
            end
            restoreInFlight[recordId] = nil
        end)
        if not timerOk then
            restoreInFlight[recordId] = nil
            report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId .. ' reason=post-reequip-timer-failed')
        end
    end
    local scheduled = pcall(Ext.Timer.WaitFor, 250, function() attemptReequip(1) end)
    if not scheduled then
        restoreInFlight[recordId] = nil
        report('LOAD_RESTORE_UNSAFE_V10 output=' .. recordId .. ' reason=reequip-timer-failed')
    end
end

-- SessionLoaded and SavegameLoaded can both fire for one actual load. The
-- engine can re-run equipped-passive lifecycle twice if each event starts an
-- independent restore. Combine events into one bounded per-load batch. A
-- subsequent load is not permanently suppressed: the gate reopens after a
-- short interval and, when available, on SessionUnloading.
local loadBatchPending = false
local loadBatchClosed = false
local loadBatchSerial = 0
local function reopenLoadBatch(serial)
    if loadBatchSerial == serial then
        loadBatchClosed = false
        loadBatchPending = false
    end
end
-- SE v33 has no SessionUnloading event. The Lua VM resets at unload,
-- and the existing 5.5-second gate reopens across repeated load notifications.
-- Do not subscribe to an unavailable lifecycle event.

local function queueLoadRestore(trigger)
    if loadBatchPending or loadBatchClosed then
        report('LOAD_EVENT_COALESCED_V11 trigger=' .. tostring(trigger))
        return
    end
    loadBatchPending = true
    loadBatchSerial = loadBatchSerial + 1
    local serial = loadBatchSerial
    local scheduled, timerError = pcall(Ext.Timer.WaitFor, 700, function()
        if serial ~= loadBatchSerial then return end
        loadBatchPending = false
        loadBatchClosed = true
        -- No always-on polling. The gate is bounded so a later genuine reload
        -- can restore once again even if SessionUnloading was not available.
        local reopen = pcall(Ext.Timer.WaitFor, 5500, function() reopenLoadBatch(serial) end)
        if not reopen then report('LOAD_BATCH_GATE_TIMER_FAILED_V11') end
        if waiting then
            report('LOAD_RESTORE_SKIPPED_V11 reason=craft-or-revert-active trigger=' .. tostring(trigger))
            return
        end
        local ledger = SavedGameplay.TransmogRecords()
        local count = 0
        if type(ledger) == 'table' then for _ in pairs(ledger) do count = count + 1 end end
        report('LOAD_LEDGER_V11 trigger=' .. tostring(trigger)
            .. ' storage=' .. (SavedGameplay.Ready() and 'ModVars' or 'legacy-fallback')
            .. ' ledger=' .. type(ledger)
            .. ' records=' .. tostring(count))
        if type(ledger) ~= 'table' then return end
        for output, record in pairs(ledger) do performRestore(output, record, trigger) end
    end)
    if not scheduled then
        loadBatchPending = false
        report('LOAD_RESTORE_UNSAFE_V11 reason=unable-to-schedule:' .. tostring(timerError))
    end
end

Ext.Osiris.RegisterListener('SavegameLoaded', 0, 'after', function()
    queueLoadRestore('SavegameLoaded')
end)
-- The mod's bootstrap can run before the persistent table is restored. The
-- extender guarantees it is available by SessionLoaded, so listen there too.
if Ext.Events and Ext.Events.SessionLoaded then
    Ext.Events.SessionLoaded:Subscribe(function() queueLoadRestore('SessionLoaded') end)
end

report('HANDLERS_REGISTERED recipeRoute=v18 scroll=' .. RESOURCE_STAT .. ' revert=' .. REVERSION_STAT .. ' nativeResult=' .. RESULT_STAT .. ' reusable=true rootUUIDs=author-defined')
report('RECIPE_ROUTE_V18 reusable inputs; both native recipes -> OBJ_Scroll_TransmogToken; exact newly generated token retired after verification')
