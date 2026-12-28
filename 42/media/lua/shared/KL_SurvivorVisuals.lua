-- KL_SurvivorVisuals.lua
-- Living human survivor presentation for Knox Legacy: gender-safe outfit
-- resolution, deterministic appearance, role equipment kits (visible held
-- weapons and worn backpacks), safe spawn square search, and IsoSurvivor
-- instantiation through SurvivorFactory.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.SurvivorVisuals = KnoxLegacy.SurvivorVisuals or {}

local KL = KnoxLegacy
local SV = KL.SurvivorVisuals

-------------------------------------------------------------------------------
-- Outfit tables (Build 42 clothing.xml, grouped by gender compatibility)
-------------------------------------------------------------------------------
SV.OUTFITS_BOTH = {
    "Ranger", "Survivalist", "Survivalist02", "Survivalist03", "Survivalist04",
    "Survivalist05", "ArmyCamoGreen", "Police", "Fireman", "Biker", "Farmer",
    "Camper", "Bandit",
}

SV.OUTFITS_MALE_ONLY = {
    "Mechanic", "Hunter", "ConstructionWorker", "MetalWorker", "PrivateMilitia",
    "Raider", "Security",
}

local BOTH_SET = {}
for i = 1, #SV.OUTFITS_BOTH do
    BOTH_SET[SV.OUTFITS_BOTH[i]] = true
end
local MALE_SET = {}
for i = 1, #SV.OUTFITS_MALE_ONLY do
    MALE_SET[SV.OUTFITS_MALE_ONLY[i]] = true
end

SV.DEFAULT_OUTFIT = "Survivalist"

-- Unisex replacements used when a male-only outfit is drawn for a woman
local FEMALE_REMAP = {
    Mechanic           = "Survivalist02",
    Hunter             = "Camper",
    ConstructionWorker = "Fireman",
    MetalWorker        = "Survivalist02",
    PrivateMilitia     = "ArmyCamoGreen",
    Raider             = "Bandit",
    Security           = "Police",
}

local ARCHETYPE_FEMALE_REMAP = {
    TECHNOCRAT = { ConstructionWorker = "Fireman", Mechanic = "Survivalist02", MetalWorker = "Survivalist02" },
}

local ROLE_OUTFIT_POOLS = {
    guard     = { "Ranger", "Police", "Security" },
    scavenger = { "Survivalist", "Survivalist04", "Survivalist05" },
    engineer  = { "Mechanic", "MetalWorker", "ConstructionWorker" },
    trader    = { "Survivalist02", "Farmer", "Survivalist" },
    scout     = { "Hunter", "Camper", "Survivalist03" },
    caravan   = { "Survivalist02", "Biker", "Farmer" },
    raider    = { "Bandit", "Raider", "Survivalist03", "PrivateMilitia" },
    reinforce = { "Ranger", "Police", "ArmyCamoGreen" },
}

local ARCHETYPE_OUTFITS = {
    TECHNOCRAT = { "ConstructionWorker", "Fireman" },
    HOARDER    = { "Survivalist03", "Survivalist05" },
    SCAVENGER  = { "Survivalist", "Survivalist04" },
}

-------------------------------------------------------------------------------
-- Role equipment kits
-------------------------------------------------------------------------------
local KIT_GUARD = {
    primaries = {
        { item = "Base.Shotgun", twoHanded = true, ranged = true },
        { item = "Base.AssaultRifle", twoHanded = true, ranged = true },
        { item = "Base.HuntingRifle", twoHanded = true, ranged = true },
    },
    backs = { "Base.Bag_ALICEpack" },
}

local KIT_ENGINEER = {
    primaries = {
        { item = "Base.PipeWrench", twoHanded = false, ranged = false },
        { item = "Base.Crowbar", twoHanded = false, ranged = false },
    },
    backs = { "Base.Bag_DuffelBag" },
}

local KIT_SCOUT = {
    primaries = {
        { item = "Base.HuntingRifle", twoHanded = true, ranged = true },
        { item = "Base.Axe", twoHanded = true, ranged = false },
    },
    backs = { "Base.Bag_NormalHikingBag" },
}

local KIT_SCAVENGER = {
    primaries = {
        { item = "Base.Crowbar", twoHanded = false, ranged = false },
        { item = "Base.BaseballBat", twoHanded = true, ranged = false },
    },
    backs = { "Base.Bag_BigHikingBag", "Base.Bag_NormalHikingBag" },
}

local KIT_RAIDER = {
    primaries = {
        { item = "Base.Shotgun", twoHanded = true, ranged = true },
        { item = "Base.BaseballBat", twoHanded = true, ranged = false },
        { item = "Base.Crowbar", twoHanded = false, ranged = false },
    },
    backs = { "Base.Bag_DuffelBag" },
}

SV.ROLE_KITS = {
    guard     = KIT_GUARD,
    reinforce = KIT_GUARD,
    engineer  = KIT_ENGINEER,
    scout     = KIT_SCOUT,
    scavenger = KIT_SCAVENGER,
    trader    = KIT_SCAVENGER,
    caravan   = KIT_SCAVENGER,
    raider    = KIT_RAIDER,
}

local GEN_FEMALE_FIRST = { "Jessa", "Rhea", "Tamsin", "Lorna", "Dana", "Iris", "Joan", "Celia" }
local GEN_MALE_FIRST = { "Vince", "Dale", "Rourke", "Colt", "Briggs", "Kane", "Wade", "Silas" }
local GEN_LAST = { "Harlan", "Croft", "Tolliver", "Maddox", "Ridley", "Pruitt", "Garvey", "Stroud", "Lowry", "Easton" }

local FEMALE_NAME_SET = {}
local MALE_NAME_SET = {}
do
    local fem = { "Elena", "Hannah", "Tessa", "Nadia", "Priya", "Miriam", "Jodie", "Sonia",
        "Keiko", "Lydia", "Gwen", "Maya", "Ruth", "Claire", "Naomi", "Tara" }
    local mal = { "Marcus", "Devon", "Owen", "Caleb", "Grant", "Isaac", "Victor", "Ben",
        "Trevor", "Rafael", "Arthur", "Dennis", "Hector", "Warren", "Simon", "Leon" }
    for i = 1, #fem do
        FEMALE_NAME_SET[fem[i]] = true
    end
    for i = 1, #mal do
        MALE_NAME_SET[mal[i]] = true
    end
    for i = 1, #GEN_FEMALE_FIRST do
        FEMALE_NAME_SET[GEN_FEMALE_FIRST[i]] = true
    end
    for i = 1, #GEN_MALE_FIRST do
        MALE_NAME_SET[GEN_MALE_FIRST[i]] = true
    end
end

local HAIR_MALE = { "Short", "CrewCut", "Fresh", "LeftParting", "Messy" }
local HAIR_FEMALE = { "Bob", "Long", "Long2", "Bun", "Kate" }
local BEARD_MALE = { "", "Goatee", "Full", "Moustache", "Chops" }

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------
local function safeIndex(obj, name)
    if obj == nil then
        return nil
    end
    local ok, fn = pcall(function() return obj[name] end)
    if ok and type(fn) == "function" then
        return fn
    end
    return nil
end

local function callIf(obj, name, ...)
    local fn = safeIndex(obj, name)
    if not fn then
        return false, nil
    end
    return pcall(fn, obj, ...)
end
SV.callIf = callIf

local function hashString(s)
    local h = 5381
    local str = tostring(s or "")
    for i = 1, #str do
        h = (h * 33 + string.byte(str, i)) % 2147483647
    end
    return h
end
SV.hashString = hashString

local function pickFrom(list, seed)
    if type(list) ~= "table" or #list == 0 then
        return nil
    end
    local idx = (math.floor(tonumber(seed) or 0) % #list) + 1
    return list[idx]
end

local function seedFor(agent)
    if type(agent) ~= "table" then
        return hashString("knox")
    end
    local id = agent.id or agent.agentId or agent.name or "knox"
    return hashString(tostring(id) .. "|" .. tostring(agent.name or ""))
end
SV.seedFor = seedFor

local function logDebug(msg)
    if KL.Log and type(KL.Log.debug) == "function" then
        pcall(KL.Log.debug, "NPC", msg)
    end
end

-------------------------------------------------------------------------------
-- Outfit / gender resolution
-------------------------------------------------------------------------------
function SV.isOutfitValidForGender(outfit, isFemale)
    if type(outfit) ~= "string" then
        return false
    end
    if BOTH_SET[outfit] then
        return true
    end
    if MALE_SET[outfit] then
        return not isFemale
    end
    return false
end

function SV.sanitizeOutfit(outfit, isFemale, archetype)
    if SV.isOutfitValidForGender(outfit, isFemale) then
        return outfit
    end
    if isFemale and type(outfit) == "string" then
        local archMap = archetype and ARCHETYPE_FEMALE_REMAP[archetype] or nil
        local mapped = (archMap and archMap[outfit]) or FEMALE_REMAP[outfit]
        if mapped and SV.isOutfitValidForGender(mapped, true) then
            return mapped
        end
    end
    return SV.DEFAULT_OUTFIT
end

local function firstNameOf(name)
    if type(name) ~= "string" then
        return nil
    end
    return string.match(name, "^%s*(%S+)")
end

function SV.resolveGender(agent)
    if type(agent) == "table" and type(agent.isFemale) == "boolean" then
        return agent.isFemale
    end
    if type(agent) == "table" then
        local first = firstNameOf(agent.name)
        if first then
            if FEMALE_NAME_SET[first] then
                return true
            end
            if MALE_NAME_SET[first] then
                return false
            end
        end
    end
    return (seedFor(agent) % 2) == 1
end

function SV.generateName(seedKey)
    local seed = hashString(seedKey)
    local isFemale = (seed % 2) == 1
    local pool = isFemale and GEN_FEMALE_FIRST or GEN_MALE_FIRST
    local first = pickFrom(pool, math.floor(seed / 3))
    local last = pickFrom(GEN_LAST, math.floor(seed / 17))
    return first .. " " .. last, isFemale
end

function SV.resolveOutfitAndGender(agent, enclave, overrideRole)
    local seed = seedFor(agent)
    local isFemale = SV.resolveGender(agent)
    local role = overrideRole or (type(agent) == "table" and agent.role) or nil
    local archetype = type(enclave) == "table" and enclave.archetype or nil
    if not archetype and type(agent) == "table" then
        archetype = agent.archetype
    end

    local outfit = nil
    if type(agent) == "table" and type(agent.outfit) == "string" and agent.outfit ~= "" then
        outfit = agent.outfit
    elseif role and ROLE_OUTFIT_POOLS[role] then
        outfit = pickFrom(ROLE_OUTFIT_POOLS[role], math.floor(seed / 2))
    elseif archetype and ARCHETYPE_OUTFITS[archetype] then
        outfit = pickFrom(ARCHETYPE_OUTFITS[archetype], math.floor(seed / 2))
    end
    if not outfit then
        outfit = SV.DEFAULT_OUTFIT
    end
    outfit = SV.sanitizeOutfit(outfit, isFemale, archetype)
    return outfit, isFemale
end

function SV.getKit(role, seed)
    local kit = SV.ROLE_KITS[role or ""] or KIT_SCAVENGER
    local s = math.floor(tonumber(seed) or 0)
    local primary = pickFrom(kit.primaries, math.floor(s / 7))
    local back = pickFrom(kit.backs, math.floor(s / 11))
    return {
        primary = primary and primary.item or nil,
        twoHanded = primary and primary.twoHanded or false,
        ranged = primary and primary.ranged or false,
        back = back,
    }
end

-------------------------------------------------------------------------------
-- Safe spawn square search
-------------------------------------------------------------------------------
local function squareHasEnclaveProp(sq)
    local okObjs, objs = callIf(sq, "getObjects")
    if not okObjs or not objs then
        return false
    end
    local okSize, n = callIf(objs, "size")
    if not okSize or type(n) ~= "number" then
        return false
    end
    for i = 0, n - 1 do
        local okO, o = pcall(function() return objs:get(i) end)
        if okO and o then
            local okM, md = callIf(o, "getModData")
            if okM and type(md) == "table" and (md.KL_EnclaveProp ~= nil or md.KL_WorldProp ~= nil) then
                return true
            end
        end
    end
    return false
end

local function isSquareOutsideClean(sq)
    if not sq then
        return false
    end
    if safeIndex(sq, "isOutside") then
        local okOut, isOut = callIf(sq, "isOutside")
        if okOut and isOut ~= true then
            return false
        end
    end
    if safeIndex(sq, "getRoom") then
        local okRm, rm = callIf(sq, "getRoom")
        if okRm and rm ~= nil then
            return false
        end
    end
    return true
end

local function isCrampedDeadEnd(cell, sq, x, y)
    if not cell or not sq then
        return false
    end
    local blocked = 0
    local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    local hasBlockedTo = safeIndex(sq, "isBlockedTo") ~= nil
    for i = 1, 4 do
        local okN, nsq = callIf(cell, "getGridSquare", x + dirs[i][1], y + dirs[i][2], 0)
        if not okN or not nsq then
            blocked = blocked + 1
        else
            local isBlk = false
            if hasBlockedTo then
                local okB, b = callIf(sq, "isBlockedTo", nsq)
                if okB and b == true then
                    isBlk = true
                end
            end
            if not isBlk then
                local okSol, sol = callIf(nsq, "isSolid")
                local okST, st = callIf(nsq, "isSolidTrans")
                if (okSol and sol == true) or (okST and st == true) then
                    isBlk = true
                end
            end
            if isBlk then
                blocked = blocked + 1
            end
        end
    end
    return blocked >= 3
end

function SV.isSquareSafe(sq, requireOutside)
    if not sq then
        return false
    end
    if safeIndex(sq, "getFloor") then
        local ok, floor = callIf(sq, "getFloor")
        if not ok or floor == nil then
            return false
        end
    end
    local okS, solid = callIf(sq, "isSolid")
    if okS and solid then
        return false
    end
    local okT, solidTrans = callIf(sq, "isSolidTrans")
    if okT and solidTrans then
        return false
    end
    if safeIndex(sq, "hasWater") then
        local okW, isWater = callIf(sq, "hasWater")
        if okW and isWater then
            return false
        end
    elseif type(sq) == "table" and IsoFlagType ~= nil then
        local okFlag, waterFlag = pcall(function() return IsoFlagType.water end)
        if okFlag and waterFlag ~= nil and safeIndex(sq, "Is") then
            local okW, isWater = callIf(sq, "Is", waterFlag)
            if okW and isWater then
                return false
            end
        end
    end
    if requireOutside == true and not isSquareOutsideClean(sq) then
        return false
    end
    if safeIndex(sq, "isFree") then
        local okF, free = callIf(sq, "isFree", true)
        if okF and free == false then
            return false
        end
    end
    if squareHasEnclaveProp(sq) then
        return false
    end
    return true
end

function SV.findSafeSpawnSquare(cell, cx, cy, maxRadius, requireOutside)
    if not cell or tonumber(cx) == nil or tonumber(cy) == nil then
        return nil, nil, nil
    end
    local bx = math.floor(tonumber(cx))
    local by = math.floor(tonumber(cy))
    local maxR = math.floor(tonumber(maxRadius) or 10)
    if maxR < 0 then
        maxR = 0
    end

    local function searchPass(wantOut, avoidCramped)
        for r = 0, maxR do
            for dy = -r, r do
                for dx = -r, r do
                    if math.max(math.abs(dx), math.abs(dy)) == r then
                        local x = bx + dx
                        local y = by + dy
                        local okSq, sq = callIf(cell, "getGridSquare", x, y, 0)
                        if okSq and sq and SV.isSquareSafe(sq, wantOut) then
                            if not avoidCramped or not isCrampedDeadEnd(cell, sq, x, y) then
                                return sq, x, y
                            end
                        end
                    end
                end
            end
        end
        return nil, nil, nil
    end

    local sq, sx, sy = searchPass(true, true)
    if sq then
        return sq, sx, sy
    end
    sq, sx, sy = searchPass(true, false)
    if sq then
        return sq, sx, sy
    end
    if requireOutside == true then
        return nil, nil, nil
    end
    sq, sx, sy = searchPass(false, true)
    if sq then
        return sq, sx, sy
    end
    return searchPass(false, false)
end

-------------------------------------------------------------------------------
-- Equipment
-------------------------------------------------------------------------------
local function makeItem(inv, fullType)
    if not inv or type(fullType) ~= "string" then
        return nil
    end
    local item = nil
    if type(instanceItem) == "function" then
        local ok, it = pcall(instanceItem, fullType)
        if ok and it then
            item = it
            local okAdd = callIf(inv, "AddItem", item)
            if not okAdd then
                item = nil
            end
        end
    end
    if not item then
        local ok, it = callIf(inv, "AddItem", fullType)
        if ok and it then
            item = it
        end
    end
    return item
end

local function refreshModel(actor)
    callIf(actor, "OnEquipmentUpdated")
    callIf(actor, "onWornItemsChanged")
    if safeIndex(actor, "resetModelNextFrame") then
        callIf(actor, "resetModelNextFrame")
    else
        callIf(actor, "resetModel")
    end
end
SV.refreshModel = refreshModel

local function wearBag(actor, bag)
    if not actor or not bag then
        return false
    end
    if safeIndex(actor, "setClothingItem_Back") then
        local ok = callIf(actor, "setClothingItem_Back", bag)
        if ok then
            return true
        end
    end
    if safeIndex(actor, "setWornItem") then
        local okLoc, loc = callIf(bag, "canBeEquipped")
        if okLoc and type(loc) == "string" and loc ~= "" then
            local ok = callIf(actor, "setWornItem", loc, bag)
            if ok then
                return true
            end
        end
        local okBack = callIf(actor, "setWornItem", "Back", bag)
        if okBack then
            return true
        end
    end
    return false
end

function SV.equipKit(actor, role, seed)
    if not actor then
        return false
    end
    local okInv, inv = callIf(actor, "getInventory")
    if not okInv or not inv then
        return false
    end
    local kit = SV.getKit(role, seed)
    local equipped = false

    if kit.primary then
        local weapon = makeItem(inv, kit.primary)
        if weapon then
            local twoHanded = kit.twoHanded
            local okTH, th = callIf(weapon, "isTwoHandWeapon")
            if okTH and type(th) == "boolean" then
                twoHanded = th
            end
            callIf(actor, "setPrimaryHandItem", weapon)
            if twoHanded then
                callIf(actor, "setSecondaryHandItem", weapon)
            end
            equipped = true
        end
    end

    if kit.back then
        local bag = makeItem(inv, kit.back)
        if bag and wearBag(actor, bag) then
            equipped = true
        end
    end

    refreshModel(actor)
    return equipped, kit
end

-------------------------------------------------------------------------------
-- Appearance
-------------------------------------------------------------------------------
local function cleanVisual(hv, isFemale, seed, applyStyle)
    if not hv then
        return
    end
    callIf(hv, "removeBlood")
    callIf(hv, "removeDirt")
    if applyStyle then
        local s = math.floor(tonumber(seed) or 0)
        callIf(hv, "setSkinTextureIndex", math.floor(s / 3) % 5)
        if isFemale then
            callIf(hv, "setHairModel", pickFrom(HAIR_FEMALE, math.floor(s / 5)))
            callIf(hv, "setBeardModel", "")
        else
            callIf(hv, "setHairModel", pickFrom(HAIR_MALE, math.floor(s / 5)))
            callIf(hv, "setBeardModel", pickFrom(BEARD_MALE, math.floor(s / 13)))
        end
    end
end

local function splitName(name)
    local parts = {}
    for w in string.gmatch(tostring(name or ""), "%S+") do
        parts[#parts + 1] = w
    end
    local first = parts[1] or "Survivor"
    local last = ""
    if #parts > 1 then
        last = table.concat(parts, " ", 2)
    end
    return first, last
end
SV.splitName = splitName

local function resolveSurvivorType(spec)
    local wanted = spec.survivorType
    if type(wanted) ~= "string" or wanted == "" then
        wanted = spec.isHostile and "Aggressive" or "Friendly"
    end
    if SurvivorFactory == nil then
        return nil
    end
    local ok, enumTable = pcall(function() return SurvivorFactory.SurvivorType end)
    if not ok or enumTable == nil then
        return nil
    end
    local okV, val = pcall(function() return enumTable[wanted] end)
    if okV and val ~= nil then
        return val
    end
    return nil
end

local function createDesc(spec, isFemale)
    local desc = nil
    if SurvivorFactory ~= nil then
        local sType = resolveSurvivorType(spec)
        local createFn = safeIndex(SurvivorFactory, "CreateSurvivor")
        if createFn then
            if sType ~= nil then
                local ok, d = pcall(createFn, sType, isFemale)
                if ok and d then
                    desc = d
                end
            end
            if not desc then
                local ok, d = pcall(createFn)
                if ok and d then
                    desc = d
                    callIf(desc, "setFemale", isFemale)
                end
            end
        end
    end
    if not desc and SurvivorDesc ~= nil then
        local newFn = safeIndex(SurvivorDesc, "new")
        if newFn then
            local ok, d = pcall(newFn)
            if ok and d then
                desc = d
                callIf(desc, "setFemale", isFemale)
            end
        end
    end
    return desc
end

local function instantiate(desc, cell, x, y, z)
    if IsoPlayer ~= nil then
        local newFn = safeIndex(IsoPlayer, "new")
        if newFn then
            local prevInst = nil
            local getInstFn = safeIndex(IsoPlayer, "getInstance")
            if getInstFn then
                local okPrev, p = pcall(getInstFn)
                if okPrev and p ~= nil then
                    prevInst = p
                end
            end
            local ok, a = pcall(newFn, cell, desc, x, y, z)
            if prevInst ~= nil then
                local setInstFn = safeIndex(IsoPlayer, "setInstance")
                if setInstFn then
                    pcall(setInstFn, prevInst)
                end
            end
            if ok and a then
                return a, true, true
            end
        end
    end
    if SurvivorFactory ~= nil then
        local instFn = safeIndex(SurvivorFactory, "InstansiateInCell")
        if instFn then
            local ok, a = pcall(instFn, desc, cell, x, y, z)
            if ok and a then
                return a, false, false
            end
        end
    end
    if IsoSurvivor ~= nil then
        local newFn = safeIndex(IsoSurvivor, "new")
        if newFn then
            local ok, a = pcall(newFn, desc, cell, x, y, z)
            if ok and a then
                return a, true, false
            end
        end
    end
    return nil, false, false
end

local function ensureInObjectList(cell, actor)
    if not cell or not actor then
        return
    end
    if safeIndex(cell, "addMovingObject") then
        local ok = callIf(cell, "addMovingObject", actor)
        if ok then
            return
        end
    end
    local okL, list = callIf(cell, "getObjectList")
    if not okL or not list then
        return
    end
    local okC, contains = callIf(list, "contains", actor)
    if okC and contains == false then
        callIf(list, "add", actor)
    end
end

function SV.isAvailable()
    return IsoPlayer ~= nil or SurvivorFactory ~= nil or IsoSurvivor ~= nil
end

function SV.tagActor(actor, spec)
    if not actor or type(spec) ~= "table" then
        return false
    end
    local ok, md = callIf(actor, "getModData")
    if not ok or type(md) ~= "table" then
        return false
    end
    md.KL_IsSurvivor = true
    md.KL_IsLivingModel = true
    md.KL_DisplayName = spec.name
    md.KL_Role = spec.role
    md.KL_EnclaveId = spec.enclaveId
    if spec.agentId ~= nil then
        md.KL_AgentId = spec.agentId
    end
    if spec.caravanId ~= nil then
        md.KL_CaravanId = spec.caravanId
    end
    if spec.raidId ~= nil then
        md.KL_RaidId = spec.raidId
    end
    if spec.reinforceId ~= nil then
        md.KL_ReinforceId = spec.reinforceId
    end
    md.KL_IsRaider = spec.isHostile and true or nil
    if spec.outfit ~= nil then
        md.KL_Outfit = spec.outfit
    end
    md.KL_IsFemale = spec.isFemale and true or false
    return true
end

-------------------------------------------------------------------------------
-- Living survivor creation
-------------------------------------------------------------------------------
function SV.createLivingSurvivor(cell, x, y, z, spec)
    if not cell or tonumber(x) == nil or tonumber(y) == nil then
        return nil
    end
    if not SV.isAvailable() then
        return nil
    end
    spec = type(spec) == "table" and spec or {}
    local ix = math.floor(tonumber(x))
    local iy = math.floor(tonumber(y))
    local iz = math.floor(tonumber(z) or 0)

    local seedSrc = {
        id = spec.agentId or spec.caravanId or spec.raidId or spec.reinforceId or spec.name,
        name = spec.name,
        role = spec.role,
        archetype = spec.archetype,
    }
    if type(spec.isFemale) == "boolean" then
        seedSrc.isFemale = spec.isFemale
    end
    local seed = seedFor(seedSrc)
    local isFemale = SV.resolveGender(seedSrc)
    local outfit
    if type(spec.outfit) == "string" and spec.outfit ~= "" then
        outfit = SV.sanitizeOutfit(spec.outfit, isFemale, spec.archetype)
    else
        outfit = SV.resolveOutfitAndGender(seedSrc, { archetype = spec.archetype }, spec.role)
    end
    spec.isFemale = isFemale
    spec.outfit = outfit

    local desc = createDesc(spec, isFemale)
    if not desc then
        return nil
    end

    local first, last = splitName(spec.name)
    callIf(desc, "setForename", first)
    callIf(desc, "setSurname", last)
    callIf(desc, "dressInNamedOutfit", outfit)

    local okHv, hv = callIf(desc, "getHumanVisual")
    if okHv and hv then
        cleanVisual(hv, isFemale, seed, true)
    end

    local actor, viaNew, isIsoPlayer = instantiate(desc, cell, ix, iy, iz)
    if not actor then
        return nil
    end
    if viaNew then
        ensureInObjectList(cell, actor)
    end

    local cx, cy = ix + 0.5, iy + 0.5
    callIf(actor, "setX", cx)
    callIf(actor, "setY", cy)
    callIf(actor, "setZ", iz)
    if not callIf(actor, "setLastX", cx) and type(actor) == "table" then
        callIf(actor, "setLx", cx)
    end
    if not callIf(actor, "setLastY", cy) and type(actor) == "table" then
        callIf(actor, "setLy", cy)
    end
    callIf(actor, "setCurrentSquareFromPosition")
    callIf(actor, "ensureOnTile")
    callIf(actor, "setMovingSquareNow")

    local okSq, sq = callIf(cell, "getGridSquare", ix, iy, iz)
    if okSq and sq then
        local okMo, mo = callIf(sq, "getMovingObjects")
        if okMo and mo then
            local okHas, has = callIf(mo, "contains", actor)
            if okHas and has == false then
                callIf(mo, "add", actor)
            end
        end
    end

    if not callIf(actor, "setNpc", true) and type(actor) == "table" then
        callIf(actor, "setNPC", true)
    end
    callIf(actor, "setGhostMode", false)
    callIf(actor, "setInvisible", false)
    callIf(actor, "setGodMod", false)
    callIf(actor, "setAvoidDamage", not spec.isHostile)
    callIf(actor, "setBlockMovement", false)
    callIf(actor, "setShowTag", false)
    callIf(actor, "setDoRender", true)
    callIf(actor, "setPath2", nil)
    callIf(actor, "setVariable", "bPathfind", false)
    callIf(actor, "setAlpha", 1.0)
    callIf(actor, "setTargetAlpha", 1.0)
    callIf(actor, "setAlpha", 0, 1.0)
    callIf(actor, "setTargetAlpha", 0, 1.0)
    if isIsoPlayer then
        callIf(actor, "setSceneCulled", false)
    end

    local okWorn, worn = callIf(actor, "getWornItems")
    if okWorn and worn then
        local okSz, n = callIf(worn, "size")
        if okSz and n == 0 then
            callIf(actor, "dressInNamedOutfit", outfit)
        end
    end

    local okAhv, ahv = callIf(actor, "getHumanVisual")
    if okAhv and ahv then
        cleanVisual(ahv, isFemale, seed, false)
    end

    local _, kit = SV.equipKit(actor, spec.role, seed)
    SV.tagActor(actor, spec)
    local okMd, md = callIf(actor, "getModData")
    if okMd and type(md) == "table" then
        md.KL_KitApplied = true
        md.KL_KitRanged = (kit and kit.ranged) and true or false
    end
    refreshModel(actor)

    logDebug(string.format("Living survivor %s [%s/%s] at (%d,%d)",
        tostring(spec.name), tostring(outfit), isFemale and "F" or "M", ix, iy))
    return actor
end

return SV
