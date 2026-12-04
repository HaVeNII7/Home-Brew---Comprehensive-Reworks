-- HomeBrew | Region-scoped XP caps (BG3 Script Extender, server only)
-- Twenty region/area caps use independently configurable float ruleset modifiers.
-- Load once from BootstrapServer.lua: Ext.Require("Server/ActXPLevelCaps.lua")
-- Event-driven: no Tick subscriptions, gameplay polling, or repeating timers.
-- IMPORTANT: This corrects server XP AFTER the vanilla XP award; the combat-log
-- reward message may still appear. Inspect TotalExperience to verify the cap.

local M = { Version = "2.13-GlobalHardCap-Test" }

-- These sliders are RulesetModifierType=2 (FLOAT), Step=1, range 1-20.
-- Their displayed values are whole numbers, but the native Osiris query and
-- change event are GetRulesetModifierFloat / RulesetModifierChangedFloat.
-- Never infer caps from difficulty names or change the ruleset definitions.
-- 20 sliders, ordered by act; each UUID is taken from RulesetModifiers.lsx.
local ACT_MODIFIER = {
    [1] = "MAX_LEVEL_ACT_1_2661c101-4f1f-46f9-86fd-ac21bc85611c", -- WLD_Main_A
    [2] = "MAX_LEVEL_ACT_1_HAG_LAIR_52bd371b-f21e-4f71-b9a4-530f4073e492", -- HAG_HagLair
    [3] = "MAX_LEVEL_ACT_1_GOBLIN_CAMP_f565b072-b127-4f94-976f-256ffa389d9d", -- GOB_GoblinCamp
    [4] = "MAX_LEVEL_ACT_1_PLAINS_41b469a6-6efc-4f47-82c4-f2b6fd233a2e", -- PLA_Plains
    [5] = "MAX_LEVEL_ACT_1_UNDERDARK_9e6c371c-1016-4797-bd35-19c0d44e4027", -- UND_Underdark
    [6] = "MAX_LEVEL_ACT_1.5_ee66ab45-8a8a-40dc-b9c9-ae8aabafd79a", -- UND_KethericCity
    [7] = "MAX_LEVEL_ACT_1_CRECHE_OUTDOORS_b5f7c0db-5ff8-47c2-bfff-4d3f6545458c", -- CRE_Outside
    [8] = "MAX_LEVEL_ACT_1_CRECHE_CAMP_1c076a7f-1553-4962-b22b-7f1beabc7020", -- CRE_GithCreche
    [9] = "MAX_LEVEL_ACT_2_8bfb10d9-de41-4c89-9912-76f22cac71fe", -- SCL_Main_A
    [10] = "MAX_LEVEL_ACT_2_MOONRISE_a05d1a7d-9aa8-4616-a817-d720d54269a0", -- MOO_MoonriseTowers
    [11] = "MAX_LEVEL_ACT_2.5_9791d8f7-4b37-4dc5-a728-95bf5bbf0470", -- SHA_SharTemple
    [12] = "MAX_LEVEL_ACT_2_COLONY_a7baffa9-bf90-4a02-94ec-4f35d7b10d09", -- COL_MindflayerColony
    [13] = "MAX_LEVEL_ACT_3_69c018a6-a20e-4cd2-a18e-d37065097cf9", -- BGO_Main_A
    [14] = "MAX_LEVEL_ACT_3_MURDER_TRIBUNAL_2284f0ca-b1ce-4e82-a45c-480d03489d8e", -- CTY_MurderTribunal
    [15] = "MAX_LEVEL_ACT_3_STEEL_WATCH_ef2f08b2-0760-4541-a5ea-919e79cd524f", -- CTY_SteelWatchLabControlCenter
    [16] = "MAX_LEVEL_ACT_3_WYRMS_LAIR_42065cca-00cd-4dad-abef-3e9e83da4086", -- WYR_WyrmsLair
    [17] = "MAX_LEVEL_ACT_3_CAZADOR_348a4949-1baf-4bfc-a076-cf99ae9d1af5", -- CTY_CazadorPalace
    [18] = "MAX_LEVEL_ACT_3_HOUSE_HOPE_29ee61f4-77fc-4a4c-a433-77ba3960f0f8", -- CTY_HouseOfHope
    [19] = "MAX_LEVEL_ACT_3_SORCEROUS_SUNDRIES_fc1ef52d-1a0d-4f14-8171-64aafeb1d353", -- CTY_SorcerousSundries
    [20] = "MAX_LEVEL_ACT_3_ENDGAME_5d6f4554-eade-45e8-bce4-1750ab6d68f3", -- END_Main
}
local ACT_UUID = {
    [1] = "2661c101-4f1f-46f9-86fd-ac21bc85611c",
    [2] = "52bd371b-f21e-4f71-b9a4-530f4073e492",
    [3] = "f565b072-b127-4f94-976f-256ffa389d9d",
    [4] = "41b469a6-6efc-4f47-82c4-f2b6fd233a2e",
    [5] = "9e6c371c-1016-4797-bd35-19c0d44e4027",
    [6] = "ee66ab45-8a8a-40dc-b9c9-ae8aabafd79a",
    [7] = "b5f7c0db-5ff8-47c2-bfff-4d3f6545458c",
    [8] = "1c076a7f-1553-4962-b22b-7f1beabc7020",
    [9] = "8bfb10d9-de41-4c89-9912-76f22cac71fe",
    [10] = "a05d1a7d-9aa8-4616-a817-d720d54269a0",
    [11] = "9791d8f7-4b37-4dc5-a728-95bf5bbf0470",
    [12] = "a7baffa9-bf90-4a02-94ec-4f35d7b10d09",
    [13] = "69c018a6-a20e-4cd2-a18e-d37065097cf9",
    [14] = "2284f0ca-b1ce-4e82-a45c-480d03489d8e",
    [15] = "ef2f08b2-0760-4541-a5ea-919e79cd524f",
    [16] = "42065cca-00cd-4dad-abef-3e9e83da4086",
    [17] = "348a4949-1baf-4bfc-a076-cf99ae9d1af5",
    [18] = "29ee61f4-77fc-4a4c-a433-77ba3960f0f8",
    [19] = "fc1ef52d-1a0d-4f14-8171-64aafeb1d353",
    [20] = "5d6f4554-eade-45e8-bce4-1750ab6d68f3",
}
local TIER_ACT = {
    [1]=1, [2]=1, [3]=1, [4]=1, [5]=1, [6]=1, [7]=1, [8]=1,
    [9]=2, [10]=2, [11]=2, [12]=2,
    [13]=3, [14]=3, [15]=3, [16]=3, [17]=3, [18]=3, [19]=3, [20]=3,
}
local function validCap(raw)
    local v = tonumber(raw)
    if v and v == v and v >= 1 and v <= 20 and v % 1 == 0 then return v end
    return nil
end
local function changedAct(modifier)
    if modifier == nil then return nil end
    local v = tostring(modifier):lower()
    for tier = 1, #ACT_MODIFIER do
        if v == ACT_MODIFIER[tier]:lower() or v == ACT_UUID[tier] then return tier end
    end
    return nil
end

-- GetRegion returns a broad gameplay region. Special areas need verified
-- native subregion membership, not invented X/Z boundaries.
local REGION_ACT = {
    -- Act 1 (eight independent modifiers)
    WLD_Main_A=1, HAG_HagLair=2, GOB_GoblinCamp=3,
    PLA_Plains=4, UND_Underdark=5, UND_KethericCity=6,
    CRE_Outside=7, CRE_GithCreche=8,
    -- Act 2 (four modifiers)
    SCL_Main_A=9, MOO_MoonriseTowers=10,
    SHA_SharTemple=11, COL_MindflayerColony=12,
    -- Act 3 (eight modifiers)
    BGO_Main_A=13, CTY_MurderTribunal=14,
    CTY_SteelWatchLabControlCenter=15, WYR_WyrmsLair=16,
    CTY_CazadorPalace=17, CTY_HouseOfHope=18,
    CTY_SorcerousSundries=19, END_Main=20,
    -- Historical saved-area aliases are part of the *merged* sliders.
    WYR_WyrmsRock=13, CTY_Main_A=13, CTY_Sewers=13,
    CTY_BhaalsTemple=14,
}

-- GetRegion is a map/level name, never an exact native subregion. The
-- following broader values are safe when no *verified* special trigger is
-- currently active. These are not fabricated coordinate boxes.
local REGION_DEFAULT = {
    WLD_Main_A="WLD_Main_A",
    CRE_Main_A="CRE_Outside",
    SCL_Main_A="SCL_Main_A",
    BGO_Main_A="BGO_Main_A",
    CTY_Main_A="BGO_Main_A", -- Rivington / Wyrm's Rock / Lower City / Sewers
    END_Main="END_Main",
    HAG_HagLair="HAG_HagLair", GOB_GoblinCamp="GOB_GoblinCamp",
    PLA_Plains="PLA_Plains", UND_Underdark="UND_Underdark",
    UND_KethericCity="UND_KethericCity",
    CRE_Outside="CRE_Outside", CRE_GithCreche="CRE_GithCreche",
    MOO_MoonriseTowers="MOO_MoonriseTowers",
    SHA_SharTemple="SHA_SharTemple", COL_MindflayerColony="COL_MindflayerColony",
    WYR_WyrmsRock="BGO_Main_A", CTY_Sewers="BGO_Main_A",
    CTY_MurderTribunal="CTY_MurderTribunal", CTY_BhaalsTemple="CTY_MurderTribunal",
    CTY_SteelWatchLabControlCenter="CTY_SteelWatchLabControlCenter",
    WYR_WyrmsLair="WYR_WyrmsLair", CTY_CazadorPalace="CTY_CazadorPalace",
    CTY_HouseOfHope="CTY_HouseOfHope", CTY_SorcerousSundries="CTY_SorcerousSundries",
}

-- Native Osiris _GLOBAL_Subregions registrations extracted from this exact
-- package's Story/goals.raw. Filtered to dedicated cap zones; ALL ordinary
-- cities, villages, shops, roads, etc. inherit their broad region's cap.
-- Source names are preserved exactly, including TRIGGERGUID_ prefixes.
-- Groups are ordered narrowest to broadest, so nested entry volumes take
-- precedence over their outdoor parent (Grymforge before Underdark, etc.).
local SUBREGION_TRIGGERS = {
    HAG_HagLair = {
        "S_HAG_Swamp_SUB_5bd69370-6b30-4643-8b8f-412a2b837770",
        "S_HAG_House_SUB_a54033ab-fc50-476b-99c6-5d6ad01bcf18",
        "S_HAG_HagLair_f84e3319-4a1d-483c-a718-dee3bff70d07",
        "S_HAG_HagLair_SUB_CombatArea_0ace1ca2-9f1b-44d2-ae49-5bde98e1d251",
        "S_HAG_HagLair_SUB_Workshop_0971db30-b6ff-4f64-af20-f573c5148198",
        "S_HAG_HagLair_SUB_Gallery_ffbdc16e-c00e-4104-9f34-dd286fee05b4",
    },
    GOB_GoblinCamp = {
        "S_GOB_Festivities_SUB_217424e5-f9b7-4441-ab09-715076696a12",
        "S_GOB_ThroneRoom_SUB_bb81678b-641c-43fc-bd41-53295d59be03",
        "S_GOB_PriestDungeon_SUB_d693268c-84c9-44c2-ac7d-11ebc5524764",
        "S_GOB_WolfPens_SUB_a9a4a7c2-87c6-4031-9859-7eddb0528ff6",
        "S_GOB_PainPenance_SUB_3189cec7-0f63-468c-a147-6a5fe426f518",
    },
    UND_KethericCity = {
        "S_UND_KethericCity_SUB_eeb2e8d6-6c21-41d9-aef8-30b6f267a0a5",
        "S_UND_AdamantineForge_SUB_5fd81ed1-b91b-413e-91de-360715aba962",
    },
    UND_Underdark = {
        "S_UND_Underdark_SUB_b379a862-a59f-4e52-9166-23fbe0e8976e",
        "S_UND_DuergarCamp_SUB_05c3bf1f-29a6-437c-9a98-c1ff0ec53a53",
        "TRIGGERGUID_S_UND_MyconidCircle_SUB_4b5cc8fc-88f4-465e-bf82-4c20b055c019",
        "S_UND_ArcaneTower_SUB_9c6c3568-f435-497e-970a-a801a1847b2d",
        "S_UND_ArcaneTower_SUB_Cellar_fa60ce0a-17f1-4336-abc7-303e8a165efd",
        "S_UND_Fort_SUB_1f2c7a25-e48a-4bfa-8c45-ebd0bc2e1784",
        "S_UND_SussurTree_SUB_bf89a26f-7df3-4c8c-89b0-3b7afd38571d",
        "S_UND_ZhentHideout_SUB_b7eaabbb-74d7-44c9-95c0-a055c4d35855",
        "S_UND_GnomeVillage_SUB_7e8b77cc-ccfe-49b5-a789-efbc1eb8ceb6",
        "S_UND_KuoToa_SUB_22b02242-03bd-4463-b076-c31ffb4cb4e9",
        "S_UND_EbonLake_SUB_73302f9b-dc79-48f9-9935-7607fce29e53",
        "S_UND_SharTempleVista_SUB_66e2937f-4f09-49ed-8e3b-be6c95053308",
    },
    PLA_Plains = {
        "TRIGGERGUID_S_PLA_Plains_SUB_bcc3efa5-bfe1-4224-9df1-6758cac764cd",
        "S_PLA_MountainPass_SUB_e0daf9ba-4b75-4482-b73a-b46fc8f62a44",
        "S_PLA_ZhentDungeon_SUB_e9d974cf-01b9-4493-a618-79494cd00fd9",
        "S_PLA_Caravenserai_SUB_e5286b1a-21c3-41be-abbb-9a101d62cf15",
    },
    CRE_GithCreche = {
        "S_CRE_Creche_TopFloor_01f823fe-7363-4f8a-bea3-31755b318738",
        "S_CRE_SecretChamber_SUB_1dda7eb3-5998-491d-a22c-983c5aff9e9d",
        "S_CRE_Infirmary_SUB_2ebec9f8-c9c4-4b8f-9b61-34cf645eb98a",
        "S_CRE_Hatchery_SUB_f6f9d65c-c6e2-4aa6-a3f3-d6ad452298a8",
        "S_CRE_CaptainsQuarters_SUB_db13ba17-5fdf-4684-9c12-d84648d542ab",
        "S_CRE_Classroom_SUB_af0344bf-9d13-40e1-aa80-0781083ae24e",
        "S_CRE_PlanecasterRoom_SUB_9d369d31-002d-46da-915e-a29e3fb1ee88",
        "S_CRE_DoctorsOffice_SUB_b9fb1c9e-64c2-4c87-842d-da6704bf5706",
    },
    COL_MindflayerColony = {
        "S_COL_Colony_SUB_c72269e5-0719-4379-a8ea-ca2ca199d0a3",
        "S_MOO_Oubliette_SUB_c6f54de0-1c8f-4cf8-bcf9-b13c8f53b05b",
        "S_COL_Morgue_SUB_884ab063-7c18-4887-a725-e8b9c6b0100c",
        "S_COL_NecroLab_SUB_d4ed37da-ab88-415d-8131-917f954e4926",
        "S_COL_TadpolingCentre_SUB_89b29154-b146-456f-8be9-3e10bf466844",
        "S_COL_Barracks_SUB_2e97382e-959c-4f45-9f69-56952bda7851",
    },
    SHA_SharTemple = {
        "S_SHA_Mausoleum_SUB_66b74527-67c9-47bf-92a4-b90e1b189739",
        "S_SHA_Temple_SUB_348b76ee-33d8-471b-a95d-7ded0d6cdfd5",
        "S_SHA_NightsongPrison_SUB_0a302268-dd92-4462-99e5-ca7491815ec0",
        "S_SHA_ClonesTrial_SUB_e98be6ee-5dae-469c-b92c-6b3e8577c1fe",
        "S_SHA_SneakTrial_SUB_c6fba1bf-4f07-480b-92a0-c3dda67631e2",
        "S_SHA_PlatformsTrial_SUB_86562f59-7647-4720-a1d3-85ab04b30f1a",
        "S_SHA_SilentLibrary_SUB_961f86d2-b05c-40c5-b2e4-bf40c089f481",
    },
    MOO_MoonriseTowers = {
        "S_MOO_MoonriseTower_SUB_14187ad9-cf83-44f9-81bf-bb46cb4cd8e6",
        "S_MOO_Roof_SUB_77c94e75-2924-4ca3-b7bd-d631b18d6c73",
        "S_MOO_MainFloorInterior_SUB_429a55cc-58d2-4469-9577-852131e1fff3",
        "S_MOO_UpperFloorInterior_SUB_93c522d3-04c4-4f71-a1dc-043478c51301",
        "S_MOO_Kitchen_SUB_b50b8553-0064-41d0-8595-266f69e35c33",
        "S_MOO_Prison_SUB_b262cbea-f40c-47da-9f34-ba8ce5bf782b",
    },
    CTY_MurderTribunal = {
        "S_LOW_BhaalTemple_Temple_SUB_3725bdbc-2e19-4c50-9f0b-2fabaf0eafb5",
        "S_LOW_BhaalTemple_ChosensRoom_SUB_41da3fc8-df4b-4368-a22c-b24502cd2ee9",
        "S_LOW_MurderTribunal_SUB_c7e039a4-d3bf-4303-a392-9311d93e7d9c",
        "S_LOW_MurderTribunal_Crypt_SUB_c1739d1e-2f74-400d-8895-7c6cb42cda45",
    },
    CTY_SteelWatchLabControlCenter = {
        "S_LOW_SteelWatchFoundry_GroundFloor_SUB_aad054dd-9b0e-4054-b411-bcc96a382bd8",
        "S_LOW_SteelWatchFoundry_LabFloor_SUB_65a2f1d8-f8f9-41ae-b9b6-e561b6069af9",
        "S_LOW_SteelWatchFoundry_ControlFloor_SUB_a77da59a-8e16-4d7c-8194-3ebaa89b6342",
    },
    WYR_WyrmsLair = {
        "S_WYR_Wyrmway_SUB_ac5390a3-ced8-477e-80ee-881b2e8372ef",
        "S_WYR_Wyrmway_SUB_Chess_32992fe8-ce2a-4059-b655-ee8ea958afa6",
        "S_WYR_Wyrmway_SUB_Justice_124869b8-51de-4ba2-8bf0-c2c673d3de6a",
        "S_WYR_Wyrmway_SUB_Insight_9b03a309-1dc5-4f73-8746-9bb9cc7692f2",
        "S_WYR_Wyrmway_SUB_Courage_33b6ae56-c6ec-4997-9e87-dd2280c21f00",
        "S_WYR_Wyrmway_SUB_DragonArena_4e0cb53d-8cf6-446c-b86a-7ef480938db9",
    },
    CTY_CazadorPalace = {
        "S_LOW_CazadorsPalace_Dungeon_SUB_53359780-8f59-4aff-9694-566ade37f56a",
        "S_LOW_CazadorsPalace_Mansion_SUB_7cb45c54-bc3f-4277-8563-d3aaf6c1e74a",
    },
    CTY_HouseOfHope = {
        "S_LOW_HouseOfHope_SUB_49462249-7f39-4b91-af1d-ba121c711213",
        "S_LOW_HouseOfHope_Prison_SUB_829b3df1-01b1-4d31-b251-0495c7692bec",
    },
    CTY_SorcerousSundries = {
        "S_LOW_SorcerousSundries_Shop_SUB_da22d284-7b3a-4c6a-884c-685c07d26068",
        "S_LOW_SorcerousSundries_RamazithTower_SUB_97975f02-0bca-4ff2-bfd1-164d2c6e5b48",
        "S_LOW_SorcerousSundries_Cellar_SUB_a3ad0aa6-0b85-495d-9378-ad495d90b8e7",
    },
}

local NATIVE_BY_REGION = {
    WLD_Main_A={
        "HAG_HagLair", "GOB_GoblinCamp", "UND_KethericCity",
        "UND_Underdark", "PLA_Plains",
    },
    CRE_Main_A={"CRE_GithCreche"},
    SCL_Main_A={"COL_MindflayerColony", "SHA_SharTemple", "MOO_MoonriseTowers"},
    BGO_Main_A={"WYR_WyrmsLair"},
    CTY_Main_A={
        "CTY_MurderTribunal", "CTY_SteelWatchLabControlCenter",
        "WYR_WyrmsLair", "CTY_CazadorPalace", "CTY_HouseOfHope",
        "CTY_SorcerousSundries",
    },
}

-- Optional source aliases when GetRegion reports an area or indoor region
-- rather than one of the main map IDs. No coordinate extrapolation.
NATIVE_BY_REGION.UND_Underdark = {"UND_KethericCity"}
NATIVE_BY_REGION.WYR_WyrmsRock = NATIVE_BY_REGION.BGO_Main_A
NATIVE_BY_REGION.CTY_Sewers = NATIVE_BY_REGION.CTY_Main_A

local COLLECT_MS = 60
local VERIFY_MS = 90
local MAX_VERIFY_RETRIES = 1
-- Keep only a short-lived record of an actual positive XP award immediately
-- preceding a level unlock. Do not mistake level-up UI/respec for an XP award.
local CAP_AWARD_EVIDENCE_MS = 2000
local CAP_OVERFLOW_SETTLE_MS = 110
local CAP_OVERFLOW_RETRY_MS = 130
local CAP_OVERFLOW_MAX_RETRIES = 2

local saved = {}  -- UUID -> last settled, observed Experience state
local session = 0
local subscribed = false
local regionAtCamp = nil
local lastGameplayArea = {}
local warned = {}
-- Native change events are authoritative during a live difficulty edit. They
-- bridge the interval before GetRulesetModifierFloat exposes the new setting.
-- Cleared on SessionLoading; never persisted into the save or to disk.
local eventCaps = {}
local eventRate
local eventHardCap
local HARD_UUID = "1abe503f-0945-4da6-b99a-ce69d40f6d8f"
local HARD_MODIFIER = "LEVEL_CAP_HARD_CAP_" .. HARD_UUID
local RATE_UUID = "18d52a2a-f29c-449c-955a-7f45444ac797"
local RATE_MODIFIER = "LEVEL_CAP_MODIFIER_" .. RATE_UUID
local modifierEventCount = 0
local lastModifierChange = nil
local confirmRefreshGeneration = 0
local STATUS_ID = "LEVEL_CAP_REACHED"
-- Only a newly observed cap-level unlock produces a diagnostic. Normal XP,
-- status checks, and travel never write to disk.
local OVERFLOW_REPORT = "HomeBrew/Diagnostics/HB_ActXP_Overflow_Diagnostics.txt"
local boundaryReport = {}
local boundaryReportQueued = false
local function recordBoundary(message)
    if #boundaryReport >= 40 then return end
    boundaryReport[#boundaryReport + 1] = tostring(message)
    if boundaryReportQueued then return end
    boundaryReportQueued = true
    local generation = session
    Ext.Timer.WaitFor(850, function()
        if generation ~= session then return end
        boundaryReportQueued = false
        if Ext.IO and Ext.IO.SaveFile then
            pcall(Ext.IO.SaveFile, OVERFLOW_REPORT,
                "HomeBrew XP cap unlock diagnostic v2.3\n" .. table.concat(boundaryReport, "\n") .. "\n")
        end
        boundaryReport = {}
    end)
end
local function formatXP(x)
    if not x then return "nil" end
    return "total=" .. tostring(x.total) .. " current=" .. tostring(x.current)
        .. " next=" .. tostring(x.nextXP) .. " available=" .. tostring(x.available)
        .. " spent=" .. tostring(x.spent)
end

local function warnOnce(id, message)
    if warned[id] then return end
    warned[id] = true
    if Ext and Ext.Log and Ext.Log.PrintWarning then
        Ext.Log.PrintWarning("[HB_ActXPLevelCaps] " .. message)
    end
end

local function attempt(fn, ...)
    if type(fn) ~= "function" and type(fn) ~= "userdata" then return nil end
    local ok, result = pcall(fn, ...)
    if ok then return result end
    return nil
end

local function regionOf(uuid)
    local r = uuid and attempt(Osi.GetRegion, uuid)
    return r and tostring(r) or nil
end

local function positionOf(uuid)
    if not (Osi and Osi.GetPosition and uuid) then return nil end
    -- Query exactly once, preserving all three Osiris out-parameters.
    local ok, x, y, z = pcall(Osi.GetPosition, uuid)
    if not ok then return nil end
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if x and y and z and x == x and y == y and z == z then
        return x, y, z
    end
    return nil
end

-- Check membership directly so a missed banner event, save load, or
-- teleport cannot leave a stale location. Does not consult DB_Subregion_Current,
-- which the game's own exit handler can leave stale. Boolean 0 is an
-- authoritative negative result; an absent query is NEVER a positive match.
local function classifyArea(uuid, region)
    local fallback = REGION_DEFAULT[region]
    if not fallback then return nil, "unknown-region" end
    local groups = NATIVE_BY_REGION[region]
    if not groups then return fallback, "parent-fallback" end
    if not uuid or not Osi or not Osi.IsInTrigger then
        return fallback, "native-query-unavailable-fallback"
    end
    local hadValidResult = false
    for _, area in ipairs(groups) do
        local triggers = SUBREGION_TRIGGERS[area]
        for _, trigger in ipairs(triggers) do
            local ok, inside = pcall(Osi.IsInTrigger, uuid, trigger)
            if ok and (inside == true or inside == 1) then
                return area, "native-subregion", trigger
            elseif ok and (inside == false or inside == 0) then
                hadValidResult = true
            end
        end
    end
    return fallback, hadValidResult and "parent-fallback"
        or "native-query-unavailable-fallback"
end

local function findRegion(uuid)
    local here = regionOf(uuid)
    if REGION_DEFAULT[here] ~= nil then
        local area = classifyArea(uuid, here)
        if uuid then lastGameplayArea[tostring(uuid)] = area end
        return area
    end
    -- Characters in camp inherit the currently known main campaign region;
    -- camp coordinates must never be classified as Grymforge/Shar/Colony.
    if type(here) == "string" and here:sub(1, 4) == "CMP_" then
        local host = attempt(Osi.GetHostCharacter)
        local last = lastGameplayArea[tostring(uuid)] or (host and lastGameplayArea[tostring(host)])
        if REGION_ACT[last] ~= nil then return last end
        local hostRegion = regionOf(host)
        if REGION_DEFAULT[hostRegion] ~= nil then return classifyArea(host, hostRegion) end
        if REGION_DEFAULT[regionAtCamp] ~= nil then return REGION_DEFAULT[regionAtCamp] end
    end
    return nil -- unknown is deliberately uncapped
end

local function partyEntity(entity)
    return entity ~= nil and entity.PartyMember ~= nil and entity.Experience ~= nil
end

local function entityFor(uuid)
    local e = attempt(Ext.Entity.Get, uuid)
    return partyEntity(e) and e or nil
end

local function entityUuid(entity)
    local ok, value = pcall(function() return entity.Uuid.EntityUuid end)
    return ok and value ~= nil and tostring(value) or nil
end

local function num(value)
    local n = tonumber(value)
    if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    return nil
end

-- Resolve either form of the Osiris RULESETMODIFIER identifier. Query the
-- typed name first (used elsewhere in HomeBrew), then the bare UUID if needed.
-- Never use a preset name, guessed level, or global hardcoded default.
local function nativeActCap(act)
    local token = ACT_MODIFIER[act]
    if not token then return nil, "unknown-tier" end
    local value = validCap(attempt(Osi.GetRulesetModifierFloat, token))
    if value then return value, "name-uuid" end
    value = validCap(attempt(Osi.GetRulesetModifierFloat, ACT_UUID[act]))
    if value then return value, "bare-uuid" end
    return nil, "unavailable"
end

local function readRegionCap(region)
    local act = REGION_ACT[region]
    if not act then return nil end
    local live = nativeActCap(act)
    local reported = eventCaps[act]
    if reported and reported.generation == session then
        -- If the Osiris query has caught up, return to using it exclusively.
        if live == reported.value then
            eventCaps[act] = nil
            return live
        end
        -- The engine has explicitly reported a changed float modifier, but
        -- its Get query can lag during difficulty confirmation. Use the native
        -- event value until a matching live read or another event arrives.
        return reported.value
    end
    if live then return live end
    warnOnce("ruleset_cap_" .. tostring(act),
        "Could not read valid 1-20 ruleset cap for tier " .. tostring(act)
        .. " (" .. ACT_MODIFIER[act] .. "); XP is left unchanged until it is available")
    return nil
end

-- The slider specifies retained XP, not XP removed. Normalize float32
-- representations of the ten-percent increments before integer arithmetic.
local function validRate(raw)
    local v = num(raw)
    if not v or v < -0.000001 or v > 1.000001 then return nil end
    return math.max(0, math.min(10, math.floor(v * 10 + 0.5)))
end
local function readRate()
    local live = validRate(attempt(Osi.GetRulesetModifierFloat, RATE_MODIFIER))
    if live == nil then live = validRate(attempt(Osi.GetRulesetModifierFloat, RATE_UUID)) end
    if eventRate ~= nil then
        if live == eventRate then eventRate = nil else return eventRate end
    end
    if live ~= nil then return live end
    warnOnce("ruleset_xp_rate", "Could not read LEVEL_CAP_MODIFIER; using its configured default of 50%")
    return 5
end
-- Read the campaign's native hard cap independently of regional settings.
local function validHardCap(raw)
    if tonumber(raw) == 0 then return 20 end -- optional unrestricted slider value
    return validCap(raw)
end
local function readHardCap()
    local live = validHardCap(attempt(Osi.GetRulesetModifierFloat, HARD_MODIFIER))
    if not live then live = validHardCap(attempt(Osi.GetRulesetModifierFloat, HARD_UUID)) end
    if eventHardCap then
        if live == eventHardCap then eventHardCap = nil else return eventHardCap end
    end
    if live then return live end
    warnOnce("hard_cap_query", "Could not read LEVEL_CAP_HARD_CAP; using configured default 12")
    return 12
end

-- ExtraData stores the incremental cost of each level. Read the active
-- campaign curve, not vanilla XP or a hardcoded HomeBrew table.
local function xpThreshold(level)
    if not validCap(level) then return nil end
    local ok, total = pcall(function()
        local data = Ext.Stats.GetStatsManager().ExtraData
        local sum = 0
        for i = 1, level - 1 do
            local n = num(data["Level" .. i])
            assert(n and n > 0 and n % 1 == 0, "Invalid XP threshold")
            sum = sum + n
        end
        return sum
    end)
    if ok then return total end
    warnOnce("hard_cap_curve", "Could not read active XP curve; cannot clip crossing reward safely")
end

local function scaledTarget(base, total, rate)
    return base + math.floor(math.max(0, total - base) * rate / 10)
end

local function snapshot(e)
    local exp = e.Experience
    return {
        total = num(exp.TotalExperience),
        current = num(exp.CurrentLevelExperience),
        nextXP = num(exp.NextLevelExperience),
        available = num(e.AvailableLevel and e.AvailableLevel.Level),
        spent = num(e.EocLevel and e.EocLevel.Level),
        canLevel = e.CanLevelUp ~= nil,
    }
end

local function remember(uuid, entity)
    local now = snapshot(entity)
    if not now.total then return nil end
    local state = { xp = now, generation = session }
    saved[uuid] = state
    return state
end

-- This is presentation/status state only. It does not change the tested XP
-- correction path and never creates a repeating watcher. A character is
-- considered capped as soon as the capped level is available (even before
-- completing the native level-up UI), matching _onExperience below.
local function syncCapStatus(uuid, entity)
    if not partyEntity(entity) then return end
    -- PartyMember can include temporary followers/summons; mark actual players
    -- and playable companions only, not creatures attached to the party.
    if attempt(Osi.IsPlayer, uuid) ~= 1 then return end
    local xp = snapshot(entity)
    local region = findRegion(uuid)
    local cap = region and readRegionCap(region)
    local level = math.max(xp.spent or 0, xp.available or 0)
    -- Level 20 is HomeBrew's configured absolute game maximum, not an
    -- artificial regional restriction. Do not display a redundant cap status.
    local hard = readHardCap()
    local required = (hard < 20 and level >= hard) or (type(cap) == "number" and cap < 20 and level >= cap and readRate() < 10)

    local active = attempt(Osi.HasActiveStatus, uuid, STATUS_ID)
    if active == nil then
        warnOnce("status_query", "Could not check " .. STATUS_ID .. " status")
        return
    end
    if required then
        if active == 1 then return end
        -- The user supplies StatusData. Do not spam invalid status applications
        -- or invent a status definition when it is not installed yet.
        if not attempt(Ext.Stats.Get, STATUS_ID) then
            warnOnce("status_missing", STATUS_ID .. " is not defined in StatusData yet")
            return
        end
        local ok, err = pcall(Osi.ApplyStatus, uuid, STATUS_ID, -1.0, 1)
        if not ok then warnOnce("status_apply", "Could not apply " .. STATUS_ID .. ": " .. tostring(err)) end
    elseif active == 1 then
        local ok, err = pcall(Osi.RemoveStatus, uuid, STATUS_ID)
        if not ok then warnOnce("status_remove", "Could not remove " .. STATUS_ID .. ": " .. tostring(err)) end
    end
end

local function syncPartyCapStatuses()
    local list = attempt(Ext.Entity.GetAllEntitiesWithComponent, "PartyMember")
    if not list then return end
    for _, entity in pairs(list) do
        if partyEntity(entity) then
            local uuid = entityUuid(entity)
            if uuid then syncCapStatus(uuid, entity) end
        end
    end
end

local function syncCharacterCapStatus(uuid)
    local e = uuid and entityFor(uuid)
    if e then syncCapStatus(tostring(uuid), e) end
end

local statusRefreshQueued = false
local function scheduleCapStatusRefresh(delay)
    -- Coalesce multiple companions transferring together into ONE refresh.
    if statusRefreshQueued then return end
    statusRefreshQueued = true
    local generation = session
    Ext.Timer.WaitFor(delay or 120, function()
        if generation ~= session then return end
        statusRefreshQueued = false
        syncPartyCapStatuses()
    end)
end

local function seedParty()
    local list = attempt(Ext.Entity.GetAllEntitiesWithComponent, "PartyMember")
    if not list then return end
    for _, entity in pairs(list) do
        if partyEntity(entity) then
            local uuid = entityUuid(entity)
            if uuid and not saved[uuid] then remember(uuid, entity) end
        end
    end
end

local function ensureSubscription()
    if subscribed then return end
    local ok, result = pcall(Ext.Entity.Subscribe, "Experience", function(entity)
        local success, err = pcall(M._onExperience, entity)
        if not success then warnOnce("callback", "XP component listener failed: " .. tostring(err)) end
    end)
    if not ok or result == nil then
        warnOnce("subscribe", "Could not attach to Experience component: " .. tostring(result))
        return
    end
    subscribed = true
end

local function start()
    ensureSubscription()
    seedParty()
    syncPartyCapStatuses()
end

-- A small, precise component correction is preferable to calling
-- AddExplorationExperience(-n) for each party member: that Osiris call has
-- party-wide effects and must not be invoked once per companion.
-- A lowered cap must never erase previously earned XP. The baseline is
-- the pre-award total, including a saved respec restoration floor.
local function hardLimit(before, baseline, cap)
    if (before.spent or 0) >= cap then return baseline end
    local threshold = xpThreshold(cap)
    if threshold then return math.max(baseline, threshold) end
    if (before.available or 0) >= cap then return baseline end
end

local function repairExperience(e, target, state)
    local old = state.xp
    local now = snapshot(e)
    if not now.total or now.total <= target then return true end
    local removed = now.total - target
    state.writtenTotal = target
    state.observedTotal = target
    local fullReversal = target == old.total
    -- If the adjusted total no longer earns the next available level,
    -- restore the previous level metadata as in a full reversal. Only use
    -- the cumulative threshold when it is consistent with the observed award.
    local oldLevel = math.max(old.available or 0, old.spent or 0)
    local newLevel = math.max(now.available or 0, now.spent or 0)
    local allowedLevel = oldLevel
    if state.hardCap then
        for level = math.max(1, oldLevel + 1), state.hardCap do
            local threshold = xpThreshold(level)
            if not threshold or target < threshold then break end
            allowedLevel = level
        end
        allowedLevel = math.max(allowedLevel, now.spent or 0)
    end
    local rollbackLevel = fullReversal or (old.nextXP and old.nextXP > old.total
        and old.nextXP <= now.total and target < old.nextXP and newLevel > oldLevel
        and (now.spent or 0) <= oldLevel)


    local ok, err = pcall(function()
        e.Experience.TotalExperience = target
        if fullReversal then
            if old.current then e.Experience.CurrentLevelExperience = old.current end
            if old.nextXP then e.Experience.NextLevelExperience = old.nextXP end
        elseif rollbackLevel then
            if old.current then e.Experience.CurrentLevelExperience = old.current + (target - old.total) end
            if old.nextXP then e.Experience.NextLevelExperience = old.nextXP end
        elseif state.hardCap then
            local reached = xpThreshold(allowedLevel)
            local original = xpThreshold(newLevel)
            if reached and original then
                if now.current == original then
                    e.Experience.CurrentLevelExperience = reached
                elseif now.current == now.total - original then
                    e.Experience.CurrentLevelExperience = math.max(0, target - reached)
                else
                    warnOnce("hard_current_layout", "Unrecognized XP counter layout; retained native current XP field")
                end
                if allowedLevel < 20 and newLevel < 20 and now.nextXP == xpThreshold(newLevel + 1) then
                    e.Experience.NextLevelExperience = xpThreshold(allowedLevel + 1)
                end
            end
        elseif now.current then
            -- For the one reward that crosses the threshold, remove only the
            -- overshoot from the game's currently observed level XP counter.
            if not (now.current == old.current and now.current > 0 and now.current <= old.total) then
                e.Experience.CurrentLevelExperience = math.max(0, now.current - removed)
            end
        end
        e:Replicate("Experience")
    end)
    if not ok then
        warnOnce("experience_write", "Could not correct XP component: " .. tostring(err))
        return false
    end

    if not state.hardCap and not rollbackLevel and newLevel > oldLevel and old.nextXP
       and target < old.nextXP and not (old.nextXP <= old.total) then
        warnOnce("partial_unlock_" .. tostring(entityUuid(e)), "Adjusted XP may require native level-up reconciliation")
    end
    if rollbackLevel and old.available and e.AvailableLevel then
        local available = num(e.AvailableLevel.Level)
        if available and available ~= old.available then
            local levelOK, levelErr = pcall(function()
                e.AvailableLevel.Level = old.available
                e:Replicate("AvailableLevel")
            end)
            if not levelOK then
                warnOnce("level_write", "Could not restore available level: " .. tostring(levelErr))
            end
        end
        -- Do not reset EocLevel: the script must never de-level a character.
        if old.canLevel == false and e.CanLevelUp ~= nil then
            local removeOK, removeErr = pcall(function() e:RemoveComponent("CanLevelUp") end)
            if not removeOK then warnOnce("level_marker", "Could not remove extra level-up marker: " .. tostring(removeErr)) end
        elseif old.canLevel == true and e.CanLevelUp == nil then
            local createOK, createErr = pcall(function() e:CreateComponent("CanLevelUp") end)
            if not createOK then warnOnce("level_marker", "Could not restore level-up marker: " .. tostring(createErr)) end
        end
    end
    -- An oversized reward can unlock more than one level. Only retract newly
    -- offered (unspent) levels above the hard cap, never completed levels.
    if state.hardCap and not rollbackLevel and e.AvailableLevel then
        local allowed = allowedLevel
        if newLevel > allowed and (now.spent or 0) <= allowed then
            local levelOK, levelErr = pcall(function()
                e.AvailableLevel.Level = allowed
                e:Replicate("AvailableLevel")
            end)
            if not levelOK then warnOnce("hard_level_write", tostring(levelErr)) end
            if levelOK and allowed <= (now.spent or 0) and e.CanLevelUp ~= nil then
                local markerOK, markerErr = pcall(function() e:RemoveComponent("CanLevelUp") end)
                if not markerOK then warnOnce("hard_level_marker", tostring(markerErr)) end
            end
        end
    end
    return true
end

local function finish(uuid, state)
    if saved[uuid] ~= state or state.generation ~= session then return end
    local wasHard = state.hardCap ~= nil
    state.pending = false
    state.target = nil
    state.rate = nil
    state.hardCap = nil
    state.hardCeiling = nil
    state.observedTotal = nil
    state.writtenTotal = nil
    local e = entityFor(uuid)
    if e then
        state.xp = snapshot(e)
        if wasHard then syncCapStatus(uuid, e) end
    else
        saved[uuid] = nil
    end
end

local function verify(uuid, state, tries)
    if saved[uuid] ~= state or state.generation ~= session then return end
    local e = entityFor(uuid)
    if not e then return finish(uuid, state) end
    local actual = num(e.Experience.TotalExperience)
    if actual and state.target and actual > state.target then
        if tries < MAX_VERIFY_RETRIES and repairExperience(e, state.target, state) then
            Ext.Timer.WaitFor(VERIFY_MS, function() verify(uuid, state, tries + 1) end)
            return
        end
        warnOnce("verify_" .. uuid, "XP correction was not retained by the engine for " .. uuid)
    end
    if state.hardCap and state.target and e.AvailableLevel then
        local old = state.xp
        local spent = num(e.EocLevel and e.EocLevel.Level) or 0
        local allowed = math.max(old.available or 0, old.spent or 0, spent)
        for level = math.max(1, allowed + 1), state.hardCap do
            local threshold = xpThreshold(level)
            if not threshold or state.target < threshold then break end
            allowed = level
        end
        local available = num(e.AvailableLevel.Level)
        if available and available > allowed then
            local ok, err = pcall(function()
                e.AvailableLevel.Level = allowed
                e:Replicate("AvailableLevel")
                if allowed <= spent and e.CanLevelUp ~= nil then e:RemoveComponent("CanLevelUp") end
            end)
            if not ok then warnOnce("hard_verify_level", tostring(err)) end
        end
    end
    finish(uuid, state)
end

-- A native LeveledUp event can arrive before or after the Experience
-- component notification. Only its combination with a recent positive XP
-- change from cap-1 qualifies for a one-time overflow correction.
local queueOverflowCheck

local function recordNearCapAward(uuid, state, before, after, cap, region, rate)
    local previousLevel = math.max(before.spent or 0, before.available or 0)
    if previousLevel ~= cap - 1 or after.total <= before.total then return end
    local record = {
        before = before,
        gainedTotal = after.total,
        rate = rate,
        cap = cap,
        region = region,
    }
    state.capAward = record
    local generation = session
    Ext.Timer.WaitFor(CAP_AWARD_EVIDENCE_MS, function()
        if generation == session and saved[uuid] == state and state.capAward == record then
            state.capAward = nil
            state.capUnlockEvent = nil
        end
    end)
    if state.capUnlockEvent and state.capUnlockEvent.cap == cap then
        queueOverflowCheck(uuid, state)
    end
end

local function process(uuid, state)
    if saved[uuid] ~= state or state.generation ~= session then return end
    local e = entityFor(uuid)
    if not e then return finish(uuid, state) end
    local now = snapshot(e)
    if not now.total or now.total <= state.target then return finish(uuid, state) end
    if not repairExperience(e, state.target, state) then return finish(uuid, state) end
    Ext.Timer.WaitFor(VERIFY_MS, function() verify(uuid, state, 0) end)
end

function M._onExperience(entity)
    if not partyEntity(entity) then return end
    local uuid = entityUuid(entity)
    if not uuid then return end
    local now = snapshot(entity)
    if not now.total then return end
    syncCapStatus(uuid, entity)
    local state = saved[uuid]
    if not state then
        -- This should be rare: party seeding occurs at load and on joining.
        -- Never subtract unknown pre-existing XP without a trustworthy baseline.
        remember(uuid, entity)
        return
    end
    if state.pending then
        -- Our own correction is not a new reward. During the bounded collection
        -- window, incorporate subsequent positive awards rather than deleting
        -- them wholesale. The verifier will apply the revised target.
        if state.rate and state.observedTotal and now.total > state.observedTotal then
            state.target = state.target + math.floor((now.total - state.observedTotal) * state.rate / 10)
            local hard = readHardCap()
            local ceiling = hardLimit(state.xp, state.xp.total, hard)
            if ceiling and attempt(Osi.IsPlayer, uuid) == 1 then
                ceiling = math.min(ceiling, state.hardCeiling or ceiling)
                if state.target >= ceiling or state.hardCap then
                    state.target = math.min(state.target, ceiling)
                    state.hardCap, state.hardCeiling = hard, ceiling
                end
            end
            state.observedTotal = now.total
        end
        return
    end

    local before = state.xp
    if not before.total then state.xp = now; return end
    if now.total < before.total then
        -- HomeBrew respec/level restoration may temporarily drop then restore XP.
        state.restorationFloor = math.max(state.restorationFloor or 0, before.total)
        state.xp = now
        return
    end
    if now.total == before.total then
        if state.overflowQueued and state.capAward and state.capUnlockEvent then state.xp = now; return end
        -- If the available level updates before the XP award, retain the
        -- original lower-level baseline for the immediately following event.
        -- This is not itself evidence of an XP reward.
        local region = findRegion(uuid)
        local cap = region and readRegionCap(region)
        if type(cap) == "number"
           and math.max(before.available or 0, before.spent or 0) == cap - 1
           and math.max(now.available or 0, now.spent or 0) >= cap then
            local candidate = {cap = cap, region = region, before = before}
            state.preUnlockBaseline = candidate
            local generation = session
            Ext.Timer.WaitFor(CAP_AWARD_EVIDENCE_MS, function()
                if generation == session and saved[uuid] == state
                   and state.preUnlockBaseline == candidate then
                    state.preUnlockBaseline = nil
                end
            end)
        end
        -- Some engine updates publish AvailableLevel separately, without an
        -- additional XP delta or reliably ordered Osiris event. We have a
        -- recent real positive award from the previous level, so this is an
        -- independent authoritative indication that the cap was unlocked.
        if state.capAward and type(cap) == "number"
           and state.capAward.cap == cap and state.capAward.region == region
           and math.max(before.available or 0, before.spent or 0) == cap - 1
           and math.max(now.available or 0, now.spent or 0) >= cap then
            state.capUnlockEvent = {cap = cap, source = "component-no-delta"}
            recordBoundary("AvailableLevel changed without XP delta for " .. uuid
                .. " now[" .. formatXP(now) .. "]")
            queueOverflowCheck(uuid, state)
        end
        state.xp = now
        return
    end
    local baseline = before.total
    if state.restorationFloor then
        if now.total <= state.restorationFloor then
            state.xp = now
            if now.total == state.restorationFloor then state.restorationFloor = nil end
            return
        end
        -- XP beyond the restored snapshot is potentially a new reward.
        baseline = state.restorationFloor
        state.restorationFloor = nil
    end

    local region = findRegion(uuid)
    local cap = region and readRegionCap(region)
    local hard = readHardCap()
    local hardBefore, hardBaseline = before, baseline
    if state.overflowQueued and state.capAward and state.capUnlockEvent and state.capAward.before then
        hardBefore = state.capAward.before
        hardBaseline = hardBefore.total
    end
    local ceiling = hardLimit(hardBefore, hardBaseline, hard)
    if ceiling and now.total > ceiling and attempt(Osi.IsPlayer, uuid) == 1 then
        -- If a regional reduction already applies, preserve it as well.
        -- A hard cap can only reduce the result, never increase a reward.
        local target = ceiling
        local rate = 10
        if cap and cap < hard then
            rate = readRate()
            local regionalThreshold = xpThreshold(cap)
            if math.max(hardBefore.available or 0, hardBefore.spent or 0) >= cap then
                regionalThreshold = hardBaseline
            end
            if regionalThreshold then
                target = math.min(target, scaledTarget(math.max(hardBaseline, regionalThreshold), now.total, rate))
            end
        end
        state.capAward, state.capUnlockEvent, state.preUnlockBaseline = nil, nil, nil
        state.xp = hardBefore
        state.pending = true
        state.target = target
        state.rate = rate
        state.hardCap, state.hardCeiling = hard, ceiling
        state.observedTotal = now.total
        Ext.Timer.WaitFor(COLLECT_MS, function() process(uuid, state) end)
        return
    end
    if state.overflowQueued and state.capAward and state.capUnlockEvent then
        state.xp = now
        return
    end
    if not cap or cap >= 20 then state.xp = now; return end
    local rate = readRate()
    if rate == 10 then
        state.capAward, state.capUnlockEvent, state.preUnlockBaseline = nil, nil, nil
        state.xp = now
        return
    end
    -- Preserve evidence of the actual award even if BG3 updates AvailableLevel
    -- and emits LeveledUp AFTER this XP component callback. If the level event
    -- arrived first AND a separate zero-XP component update already replaced
    -- our baseline, recover the pre-unlock snapshot from that event.
    local unlock = state.capUnlockEvent
    local crossingBefore = before
    if unlock and unlock.cap == cap and unlock.before and not state.capAward
       and math.max(before.available or 0, before.spent or 0) >= cap
       and now.total > unlock.before.total then
        crossingBefore = unlock.before
    end
    -- Never record a respec replay: restoration-floor handling above exits first.
    recordNearCapAward(uuid, state, crossingBefore, now, cap, region, rate)

    -- In BG3 the Experience subscriber can already see AvailableLevel at the
    -- newly unlocked cap before either Osiris event is delivered. Treat that
    -- verified cap-1 -> cap XP transition as the unlock signal itself. The
    -- earlier v2.2 handler waited for an Osiris event, letting real overflow
    -- remain if no subsequent event was observed in its short evidence window.
    local crossingLevel = math.max(crossingBefore.spent or 0, crossingBefore.available or 0)
    local newLevel = math.max(now.spent or 0, now.available or 0)
    if state.capAward and state.capAward.cap == cap
       and crossingLevel == cap - 1 and newLevel == cap then
        state.capUnlockEvent = {cap = cap, source = "experience-crossing"}
        recordBoundary("Cap level observed in XP callback for " .. uuid
            .. " now[" .. formatXP(now) .. "]")
        -- Do not perform the ordinary already-capped full-award reversal on
        -- the *first* unlock: that could remove XP needed to earn the level.
        state.xp = now
        queueOverflowCheck(uuid, state)
        return
    end

    local reachedCapBefore = (before.spent or 0) >= cap or (before.available or 0) >= cap
    if crossingBefore ~= before then reachedCapBefore = false end
    local reachedCapNow = (now.spent or 0) >= cap
    local target = nil
    if reachedCapBefore or reachedCapNow then
        target = scaledTarget(baseline, now.total, rate) -- retain the configured share
    elseif (now.available or 0) >= cap then
        -- Reward that FIRST unlocks the capped level: clip only the overflow.
        -- NextLevelExperience on the PRE-reward component provides the next
        -- threshold for characters one level below the cap, including custom
        -- XP curves. Never assume vanilla 6500/42000 thresholds.
        if (crossingBefore.available or crossingBefore.spent or 0) == cap - 1
           and crossingBefore.nextXP and crossingBefore.nextXP > crossingBefore.total
           and crossingBefore.nextXP <= now.total then
            target = scaledTarget(crossingBefore.nextXP, now.total, rate)
        end
        -- When the component does not expose a trustworthy crossing threshold,
        -- leave this ONE reward untouched; subsequent XP at the cap is blocked.
        -- Guessing a threshold could damage a custom XP progression.
    end

    if target == nil or now.total <= target then
        state.xp = now
        return
    end
    state.pending = true
    state.target = target
    state.rate = rate
    state.observedTotal = now.total
    Ext.Timer.WaitFor(COLLECT_MS, function() process(uuid, state) end)
end

-- The engine can report the level unlock before its Experience component
-- has settled. A bounded one-shot check gives it time to normalize.
-- We never rewrite AvailableLevel, EocLevel, NextLevelExperience or XPData.
local function attemptCapOverflow(uuid, state, retries)
    if saved[uuid] ~= state or state.generation ~= session then return end
    local reward = state.capAward
    local unlock = state.capUnlockEvent
    if not reward or not unlock or reward.cap ~= unlock.cap then
        if reward then recordBoundary("Overflow check has no matching unlock for " .. uuid) end
        return
    end
    local region = findRegion(uuid)
    local cap = region and readRegionCap(region)
    if region ~= reward.region or cap ~= reward.cap then
        recordBoundary("Overflow check region/cap changed for " .. uuid)
        return
    end
    if state.pending then
        if retries < CAP_OVERFLOW_MAX_RETRIES then
            Ext.Timer.WaitFor(CAP_OVERFLOW_RETRY_MS, function()
                attemptCapOverflow(uuid, state, retries + 1)
            end)
        end
        return
    end
    local e = entityFor(uuid)
    if not e or attempt(Osi.IsPlayer, uuid) ~= 1 then return end
    local now = snapshot(e)
    local available = math.max(now.available or 0, now.spent or 0)
    if available < cap or now.total == nil then
        recordBoundary("Waiting for cap availability " .. uuid .. " now[" .. formatXP(now) .. "]")
        if retries < CAP_OVERFLOW_MAX_RETRIES then
            Ext.Timer.WaitFor(CAP_OVERFLOW_RETRY_MS, function()
                attemptCapOverflow(uuid, state, retries + 1)
            end)
        end
        return
    end
    -- Never try to fix a multi-level unlock or a character already beyond
    -- the cap. That would require changing AvailableLevel and is not safe.
    if available ~= cap then return end
    local prior = reward.before
    if math.max(prior.available or 0, prior.spent or 0) ~= cap - 1
       or not prior.total or now.total <= prior.total then return end

    -- CurrentLevelExperience may describe either XP gained toward the next
    -- level or the cumulative XP required to reach the current level. Check
    -- both possibilities against the pre-award TotalExperience and the exact
    -- positive XP delta. Never zero a cumulative level threshold.
    local current = now.current
    local earned = now.total - prior.total
    local target, mode, rewriteCurrent
    if current ~= nil and current > 0 and current <= earned then
        local threshold = now.total - current
        if threshold > prior.total and threshold <= now.total then
            target, mode, rewriteCurrent = threshold, "progress", true
        end
    end
    if not target and current ~= nil and current > prior.total and current <= now.total then
        target, mode, rewriteCurrent = current, "cumulative-threshold", false
    end
    if not target then
        recordBoundary("Overflow component fields not yet interpretable for " .. uuid
            .. " prior[" .. formatXP(prior) .. "] now[" .. formatXP(now)
            .. "] earned=" .. tostring(earned))
        if retries < CAP_OVERFLOW_MAX_RETRIES then
            Ext.Timer.WaitFor(CAP_OVERFLOW_RETRY_MS, function()
                attemptCapOverflow(uuid, state, retries + 1)
            end)
        end
        return
    end
    if target == now.total then
        recordBoundary("Overflow already zero for " .. uuid)
        state.capAward, state.capUnlockEvent = nil, nil
        return
    end
    if prior.nextXP and prior.nextXP > prior.total and prior.nextXP <= now.total
       and prior.nextXP ~= target then
        -- A stale NextLevelExperience hint does not override an actual
        -- post-unlock reading validated by the observed positive XP award.
        recordBoundary("Pre-award NextLevelExperience disagrees for " .. uuid
            .. " hint=" .. tostring(prior.nextXP) .. " target=" .. tostring(target))
    end
    local threshold = target
    target = scaledTarget(threshold, now.total, reward.rate or readRate())
    local hard = readHardCap()
    local ceiling = hardLimit(prior, prior.total, hard)
    if ceiling then target = math.min(target, ceiling) end
    recordBoundary("CORRECT " .. uuid .. " cap=" .. tostring(cap)
        .. " mode=" .. mode .. " excess=" .. tostring(now.total - target)
        .. " total=" .. tostring(now.total) .. " target=" .. tostring(target)
        .. " via=" .. tostring(unlock.source))
    state.capAward = nil
    state.capUnlockEvent = nil
    state.pending = true
    state.target = target
    state.rate = reward.rate or readRate()
    state.observedTotal = target
    state.writtenTotal = target
    local ok, err = pcall(function()
        e.Experience.TotalExperience = target
        if rewriteCurrent then e.Experience.CurrentLevelExperience = target - threshold end
        e:Replicate("Experience")
    end)
    if not ok then
        warnOnce("overflow_write_" .. uuid,
            "Could not clear XP carryover for " .. uuid .. ": " .. tostring(err))
        return finish(uuid, state)
    end
    Ext.Timer.WaitFor(VERIFY_MS, function() verify(uuid, state, 0) end)
end

queueOverflowCheck = function(uuid, state)
    if state.overflowQueued then return end
    state.overflowQueued = true
    local generation = session
    Ext.Timer.WaitFor(CAP_OVERFLOW_SETTLE_MS, function()
        if generation ~= session or saved[uuid] ~= state then return end
        state.overflowQueued = false
        attemptCapOverflow(uuid, state, 0)
    end)
end

local function onCapUnlockEvent(uuid, oldLevel, newLevel)
    local e = uuid and entityFor(uuid)
    if not e or attempt(Osi.IsPlayer, uuid) ~= 1 then return end
    local region = findRegion(uuid)
    local cap = region and readRegionCap(region)
    if type(cap) ~= "number" or cap >= 20 then return end
    local state = saved[tostring(uuid)]
    if not state or state.generation ~= session then return end
    local award = state.capAward
    local now = snapshot(e)
    local observed = math.max(now.available or 0, now.spent or 0)
    local crossing = oldLevel ~= nil and newLevel ~= nil
        and oldLevel == cap - 1 and newLevel == cap
    if crossing or award then
        recordBoundary("Osiris cap event " .. tostring(uuid)
            .. " old=" .. tostring(oldLevel) .. " new=" .. tostring(newLevel)
            .. " evidence=" .. tostring(award ~= nil) .. " now[" .. formatXP(now) .. "]")
    end
    if not crossing then
        -- LeveledUp has no old/new parameters in BG3; accept it only when
        -- there is evidence of a recent award made while exactly cap-1.
        -- This event may precede the ECS AvailableLevel write. Its exact
        -- timing is not proof of a cap unlock, so the deferred correction
        -- still requires AvailableLevel == cap and a real pre-cap XP award.
        crossing = award ~= nil and award.cap == cap
            and math.max(award.before.available or 0, award.before.spent or 0) == cap - 1
    end
    if not crossing then return end
    local unlock = {cap = cap, source = oldLevel and "ObjectAvailableLevelChanged" or "LeveledUp"}
    local pre = state.preUnlockBaseline
    if crossing and pre and pre.cap == cap and pre.region == region then
        unlock.before = pre.before
    elseif crossing and state.xp and math.max(state.xp.available or 0, state.xp.spent or 0) == cap - 1 then
        unlock.before = state.xp
    end
    state.capUnlockEvent = unlock
    -- When a level becomes available without an XP award (e.g. respec), do
    -- not leave a permanent trigger that could affect a later restoration.
    local generation = session
    local id = tostring(uuid)
    Ext.Timer.WaitFor(CAP_AWARD_EVIDENCE_MS, function()
        if generation == session and saved[id] == state and state.capUnlockEvent == unlock then
            state.capUnlockEvent = nil
        end
    end)
    if award and award.cap == cap then queueOverflowCheck(id, state) end
end

-- Manual verification from server console (no routine console spam):
-- _D(Mods["HomeBrew - Comprehensive Reworks_486d1526-3505-4b09-9790-0f6a60f5ac0f"].HB_ActXPLevelCaps.Status())
function M.Status(uuid)
    local requested = uuid or attempt(Osi.GetHostCharacter)
    local e = requested and entityFor(requested)
    local data = e and snapshot(e)
    local region = requested and findRegion(requested)
    local state = requested and saved[tostring(requested)]
    return {
        loaded = true,
        version = M.Version,
        subscribed = subscribed,
        region = region or "unrecognized",
        cap = region and readRegionCap(region) or nil,
        act = region and TIER_ACT[REGION_ACT[region]] or nil,
        tier = region and REGION_ACT[region] or nil,
        parentRegion = requested and regionOf(requested) or nil,
        position = (function()
            local x,y,z = positionOf(requested)
            return x and {x=x,y=y,z=z} or nil
        end)(),
        areaDetection = "20-region-native-subregions; no-coordinate-overrides",
        rulesetModifier = region and ACT_MODIFIER[REGION_ACT[region]] or nil,
        rulesetRead = region and select(2, nativeActCap(REGION_ACT[region])) or nil,
        rulesetQueryType = "Float",
        hardCap = readHardCap(),
        hardCapXP = xpThreshold(readHardCap()),
        cappedXPMultiplier = readRate() / 10,
        cappedXPModifier = RATE_MODIFIER,
        rulesetLiveCap = region and select(1, nativeActCap(REGION_ACT[region])) or nil,
        rulesetEventCap = region and eventCaps[REGION_ACT[region]] and eventCaps[REGION_ACT[region]].value or nil,
        rulesetEventsSeen = modifierEventCount,
        lastRulesetEvent = lastModifierChange,
        totalXP = data and data.total,
        currentXP = data and data.current,
        nextXP = data and data.nextXP,
        spentLevel = data and data.spent,
        availableLevel = data and data.available,
        trackedXP = state and state.xp and state.xp.total,
        pendingCorrection = state and state.pending or false,
        capStatus = STATUS_ID,
        capStatusActive = requested and attempt(Osi.HasActiveStatus, requested, STATUS_ID) == 1 or false,
        capOverflowEvidence = state and state.capAward ~= nil or false,
        capOverflowUnlockSeen = state and state.capUnlockEvent ~= nil or false,
        overflowVersion = "2.3-CapUnlockComponent",
    }
end

-- Optional, event-scoped ruleset diagnostic. No polling or writes during XP
-- changes, travel, combat, rest, or ordinary status reconciliation.
-- The file is replaced after a confirmed difficulty-related event, or only
-- when explicitly requested from the server console.
local RULESET_DIAGNOSTIC_PATH = "HomeBrew/Diagnostics/HB_ActXP_Ruleset_Diagnostics.txt"
local diagnosticSnapshots = {}
local function rulesetReadForDiagnostics(identifier)
    if not (Osi and Osi.GetRulesetModifierFloat) then return "unavailable" end
    local ok, value, extra = pcall(Osi.GetRulesetModifierFloat, identifier)
    if not ok then return "ERROR:" .. tostring(value) end
    return tostring(value) .. (extra ~= nil and (" / " .. tostring(extra)) or "")
end
local function diagnosticSnapshot(label)
    local out = {"--- " .. tostring(label) .. " ---",
        "script=" .. tostring(M.Version),
        "session=" .. tostring(session),
        "experienceSubscribed=" .. tostring(subscribed),
        "rulesetChangeEvents=" .. tostring(modifierEventCount),
        "lastModifierEvent=" .. tostring(lastModifierChange),
        "difficultyRefreshGeneration=" .. tostring(confirmRefreshGeneration)}
    for act = 1, #ACT_MODIFIER do
        local reported = eventCaps[act]
        local live, source = nativeActCap(act)
        local effective = (reported and reported.generation == session
            and live ~= reported.value) and reported.value or live
        out[#out + 1] = ("tier=%d token=%s typedRaw=%s uuidRaw=%s live=%s liveSource=%s event=%s effective=%s")
            :format(act, ACT_MODIFIER[act],
                rulesetReadForDiagnostics(ACT_MODIFIER[act]),
                rulesetReadForDiagnostics(ACT_UUID[act]),
                tostring(live), tostring(source),
                tostring(reported and reported.value or nil), tostring(effective))
    end
    local list = attempt(Ext.Entity.GetAllEntitiesWithComponent, "PartyMember")
    local count = 0
    if list then
        for _, entity in pairs(list) do
            if partyEntity(entity) then
                local uuid = entityUuid(entity)
                if uuid then
                    local isPlayer = attempt(Osi.IsPlayer, uuid)
                    if isPlayer == 1 then
                        count = count + 1
                        local xp = snapshot(entity)
                        local region = findRegion(uuid)
                        local tier = region and REGION_ACT[region]
                        local act = tier and TIER_ACT[tier]
                        local reported = tier and eventCaps[tier]
                        local live = tier and select(1, nativeActCap(tier)) or nil
                        local cap = (reported and reported.generation == session
                            and live ~= reported.value) and reported.value or live
                        local level = math.max(xp.spent or 0, xp.available or 0)
                        local actual = attempt(Osi.HasActiveStatus, uuid, STATUS_ID)
                        local x, y, z = positionOf(uuid)
                        out[#out + 1] = ("player=%s region=%s parent=%s xyz=%s,%s,%s tier=%s act=%s level=%s spent=%s available=%s cap=%s expectedStatus=%s actualStatus=%s totalXP=%s currentXP=%s")
                            :format(uuid, tostring(region), tostring(regionOf(uuid)),
                                tostring(x), tostring(y), tostring(z), tostring(tier), tostring(act), tostring(level),
                                tostring(xp.spent), tostring(xp.available), tostring(cap),
                                tostring(type(cap) == "number" and cap < 20 and level >= cap and readRate() < 10),
                                tostring(actual), tostring(xp.total), tostring(xp.current))
                    end
                end
            end
        end
    end
    out[#out + 1] = "playablePartyCount=" .. tostring(count)
    return table.concat(out, "\n")
end
local function rememberDiagnosticSnapshot(label)
    -- A diagnostic must never prevent a ruleset update or status refresh.
    local ok, captured = pcall(diagnosticSnapshot, label)
    diagnosticSnapshots[#diagnosticSnapshots + 1] = ok and captured
        or ("--- " .. tostring(label) .. " ---\nDiagnosticCaptureError=" .. tostring(captured))
    if #diagnosticSnapshots > 8 then table.remove(diagnosticSnapshots, 1) end
end
local function writeRulesetDiagnostic(label)
    rememberDiagnosticSnapshot(label)
    if not (Ext.IO and (type(Ext.IO.SaveFile) == "function" or type(Ext.IO.SaveFile) == "userdata")) then
        return {ok = false, reason = "Ext.IO.SaveFile unavailable", path = RULESET_DIAGNOSTIC_PATH}
    end
    local body = "HomeBrew Regional XP Cap Ruleset Diagnostic\n"
        .. "Diagnostic only: XP and statuses unchanged by capture.\n"
        .. "No repeating timers or XP-event log writes.\n\n"
        .. table.concat(diagnosticSnapshots, "\n\n") .. "\n"
    local ok, result = pcall(Ext.IO.SaveFile, RULESET_DIAGNOSTIC_PATH, body)
    return {ok = ok and result ~= false, reason = ok and tostring(result) or tostring(result),
        path = RULESET_DIAGNOSTIC_PATH, snapshots = #diagnosticSnapshots}
end
-- Manual fallback when BG3 does not emit either modifier/difficulty event:
-- _D(Mods["HomeBrew - Comprehensive Reworks_486d1526-3505-4b09-9790-0f6a60f5ac0f"].HB_ActXPLevelCaps.WriteDiagnostic())
function M.WriteDiagnostic()
    return writeRulesetDiagnostic("manual-server-console")
end

-- Read-only live membership probe, without earning XP. The matched
-- trigger is the exact game-registered volume (or nil on a parent fallback).
function M.AreaProbe(uuid)
    local who = uuid or attempt(Osi.GetHostCharacter)
    local parent = who and regionOf(who) or nil
    local x,y,z = positionOf(who)
    local area, detection, trigger
    if who and REGION_DEFAULT[parent] then
        area, detection, trigger = classifyArea(who, parent)
    end
    local zone = who and findRegion(who) or nil
    return {uuid=who, region=parent, x=x, y=y, z=z, area=zone,
        tier=zone and REGION_ACT[zone] or nil,
        modifier=zone and ACT_MODIFIER[REGION_ACT[zone]] or nil,
        cap=zone and readRegionCap(zone) or nil,
        detection=detection or "unknown-region", matchedNativeTrigger=trigger,
        nativeVerified=(detection == "native-subregion"),
        parentFallback=(detection == "parent-fallback"),
        regionCount=#ACT_MODIFIER,
    }
end

-- The old positional preview is intentionally non-authoritative now.
-- It reports only GetRegion's broad fallback; live membership needs a
-- character UUID and Osi.IsInTrigger, which a coordinate cannot supply.
function M.PreviewArea(region, x, z, y)
    local area = REGION_DEFAULT[region]
    return {area=area, detection=area and "parent-only-preview" or "unknown-region",
        tier=area and REGION_ACT[area] or nil,
        modifier=area and ACT_MODIFIER[REGION_ACT[area]] or nil,
        nativeMembershipRequiresCharacter=true}
end

Ext.Events.SessionLoading:Subscribe(function()
    session = session + 1
    saved = {}
    regionAtCamp = nil
    lastGameplayArea = {}
    warned = {}
    eventCaps = {}
    eventRate = nil
    eventHardCap = nil
    modifierEventCount = 0
    lastModifierChange = nil
    confirmRefreshGeneration = 0
    diagnosticSnapshots = {}
    statusRefreshQueued = false
    boundaryReport = {}
    boundaryReportQueued = false
end)
Ext.Events.SessionLoaded:Subscribe(start)
Ext.Events.ResetCompleted:Subscribe(start)
Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function(region)
    if REGION_DEFAULT[region] ~= nil then regionAtCamp = region end
    start()
    -- At this early point the player's Osiris region may still be the old one.
    -- Check once more after transfer finishes, with no ongoing timer.
    scheduleCapStatusRefresh(120)
end)
Ext.Osiris.RegisterListener("LevelGameplayReady", 2, "after", function(region)
    if REGION_DEFAULT[region] ~= nil then regionAtCamp = region end
    syncPartyCapStatuses()
end)
Ext.Osiris.RegisterListener("TeleportedToFromCamp", 1, "after", function(uuid)
    -- This also fires for nonparty NPCs. Don't scan the party for those.
    local e = entityFor(uuid)
    if e and attempt(Osi.IsPlayer, uuid) == 1 then
        syncCapStatus(tostring(uuid), e)
        scheduleCapStatusRefresh(120)
    end
end)
Ext.Osiris.RegisterListener("Teleported", 9, "after", function(uuid)
    -- Handles waypoints, scripted teleports, and intra-level transfers. Only
    -- queued for actual playable party members, never for NPC movements.
    if entityFor(uuid) and attempt(Osi.IsPlayer, uuid) == 1 then
        scheduleCapStatusRefresh(120)
    end
end)
Ext.Osiris.RegisterListener("EnteredTrigger", 2, "after", function(uuid)
    -- Area interiors often fire native trigger-entry events. Do not scan the
    -- entire party for every trigger: reconcile only the entering character.
    if entityFor(uuid) and attempt(Osi.IsPlayer, uuid) == 1 then
        local generation = session
        Ext.Timer.WaitFor(85, function()
            if generation == session then syncCharacterCapStatus(uuid) end
        end)
    end
end)
Ext.Osiris.RegisterListener("LeftTrigger", 2, "after", function(uuid)
    if entityFor(uuid) and attempt(Osi.IsPlayer, uuid) == 1 then
        local generation = session
        Ext.Timer.WaitFor(85, function()
            if generation == session then syncCharacterCapStatus(uuid) end
        end)
    end
end)
Ext.Osiris.RegisterListener("ObjectAvailableLevelChanged", 3, "after", function(uuid, oldLevel, newLevel)
    syncCharacterCapStatus(uuid)
    onCapUnlockEvent(uuid, num(oldLevel), num(newLevel))
end)
Ext.Osiris.RegisterListener("LeveledUp", 1, "after", function(uuid)
    syncCharacterCapStatus(uuid)
    onCapUnlockEvent(uuid)
end)
Ext.Osiris.RegisterListener("RespecCompleted", 1, "after", function(uuid)
    syncCharacterCapStatus(uuid)
    local generation = session
    Ext.Timer.WaitFor(120, function()
        if generation == session then syncCharacterCapStatus(uuid) end
    end)
end)
-- On a Custom Mode commit, native RulesetModifierChangedFloat provides the
-- *new* cap, which may arrive before the corresponding Get query is updated.
-- Capture that exact event value, apply status promptly, and run one bounded
-- post-commit reconciliation. XP correction still consults readRegionCap.
local function scheduleCommittedDifficultyRefresh()
    confirmRefreshGeneration = confirmRefreshGeneration + 1
    local ticket = confirmRefreshGeneration
    local generation = session
    Ext.Timer.WaitFor(600, function()
        if generation ~= session or ticket ~= confirmRefreshGeneration then return end
        syncPartyCapStatuses()
        writeRulesetDiagnostic("post-confirm-600ms")
    end)
end
Ext.Osiris.RegisterListener("RulesetModifierChangedFloat", 3, "after", function(modifier, oldValue, newValue)
    local id = tostring(modifier):lower()
    if id == HARD_MODIFIER:lower() or id == HARD_UUID then
        local cap = validHardCap(newValue)
        if not cap then
            warnOnce("invalid_hard_cap", "Invalid LEVEL_CAP_HARD_CAP event: " .. tostring(newValue))
            return
        end
        eventHardCap = cap
        syncPartyCapStatuses()
        scheduleCommittedDifficultyRefresh()
        return
    end
    if id == RATE_MODIFIER:lower() or id == RATE_UUID then
        local rate = validRate(newValue)
        if rate == nil then
            warnOnce("invalid_xp_rate", "Invalid LEVEL_CAP_MODIFIER event: " .. tostring(newValue))
            return
        end
        eventRate = rate
        syncPartyCapStatuses()
        scheduleCommittedDifficultyRefresh()
        return
    end
    local act = changedAct(modifier)
    if not act then return end
    local newCap = validCap(newValue)
    if not newCap then
        warnOnce("invalid_rule_change_" .. tostring(act),
            "Ruleset event for tier " .. tostring(act) .. " supplied invalid cap " .. tostring(newValue))
        return
    end
    modifierEventCount = modifierEventCount + 1
    lastModifierChange = "tier=" .. tostring(act) .. " old=" .. tostring(oldValue)
        .. " new=" .. tostring(newCap) .. " id=" .. tostring(modifier)
    rememberDiagnosticSnapshot("modifier-event-before-override")
    eventCaps[act] = {value = newCap, generation = session}
    -- This event has the correct committed value, so do not wait for a second
    -- gameplay XP event to show the status. Avoid duplicate status changes.
    syncPartyCapStatuses()
    rememberDiagnosticSnapshot("modifier-event-after-sync")
    scheduleCommittedDifficultyRefresh()
end)
Ext.Osiris.RegisterListener("DifficultyChanged", 1, "after", function()
    rememberDiagnosticSnapshot("difficulty-changed-event")
    scheduleCapStatusRefresh(120)
    scheduleCommittedDifficultyRefresh()
end)

-- One-off, explicit server-console diagnostic. Never writes during ordinary XP
-- rewards, traveling, or rest. If a live difficulty change is not reflected,
-- server console: _D(Mods["HomeBrew - Comprehensive Reworks_486d1526-3505-4b09-9790-0f6a60f5ac0f"].HB_ActXPLevelCaps.Status())
function M.Refresh()
    syncPartyCapStatuses()
    return M.Status()
end

Ext.Osiris.RegisterListener("LongRestFinished", 0, "after", function()
    syncPartyCapStatuses()
end)
Ext.Osiris.RegisterListener("CharacterJoinedParty", 1, "after", function(uuid)
    local e = entityFor(uuid)
    if e then
        remember(tostring(uuid), e)
        syncCapStatus(tostring(uuid), e)
    end
end)
Ext.Osiris.RegisterListener("CharacterLeftParty", 1, "after", function(uuid)
    saved[tostring(uuid)] = nil
    if attempt(Osi.HasActiveStatus, uuid, STATUS_ID) == 1 then
        attempt(Osi.RemoveStatus, uuid, STATUS_ID)
    end
end)

-- Export only for explicit, one-off server-console inspection.
_G.HB_ActXPLevelCaps = M
return M
