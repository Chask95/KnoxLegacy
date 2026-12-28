-- KL_CampGenerator.lua
-- Seeded procedural camp layout generator, Build 42 IsoThumpable collision
-- materializer, dynamic navmesh sync, and safe camp lighting manager.
-- Self-contained so alphabetical load before KL_Core.lua is always safe.
-- Author: KnoxLegacyDev

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.CampGenerator = KnoxLegacy.CampGenerator or {}

local KL = KnoxLegacy
local CG = KL.CampGenerator

-- Runtime-only camp lamppost handles keyed by enclaveId (never persisted in ModData)
local _campLights = {}

local CARDINAL_DIRS = { "N", "E", "S", "W" }
local CARDINAL_OFFSETS = {
    { 0, -1 },
    { 1, 0 },
    { 0, 1 },
    { -1, 0 },
}
local DIR_INDEX = { N = 1, E = 2, S = 3, W = 4 }

-------------------------------------------------------------------------------
-- Typed Prop Physics & Collision Profiles (Build 42.23 verified sprites)
-------------------------------------------------------------------------------
CG.PROP_PROFILES = {
    wooden_crate = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = false,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = true,
        isCover = true,
        maxHealth = 200,
        thumpDmg = 2,
        name = "Camp Supply Crate",
        sprite = "carpentry_01_16",
        spriteN = "carpentry_01_16",
        fallback = "carpentry_01_16",
    },
    barricade_wall = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = false,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = true,
        isCover = true,
        maxHealth = 350,
        thumpDmg = 1,
        name = "Camp Barricade Wall",
        sprite = "walls_exterior_wooden_01_24",
        spriteN = "walls_exterior_wooden_01_25",
        fallback = "carpentry_02_100",
    },
    sandbag_cover = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = true,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = false,
        isCover = true,
        maxHealth = 250,
        thumpDmg = 1,
        name = "Sandbag Cover",
        sprite = "carpentry_02_12",
        spriteN = "carpentry_02_12",
        fallback = "carpentry_01_16",
    },
    low_fence = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = true,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = false,
        isCover = true,
        maxHealth = 180,
        thumpDmg = 2,
        name = "Camp Perimeter Fence",
        sprite = "fencing_01_56",
        spriteN = "fencing_01_57",
        fallback = "carpentry_02_12",
    },
    rain_barrel = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = false,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = false,
        isCover = true,
        maxHealth = 150,
        thumpDmg = 2,
        name = "Camp Rain Barrel",
        sprite = "carpentry_02_54",
        spriteN = "carpentry_02_54",
        fallback = "carpentry_01_16",
    },
    workbench = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = false,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = false,
        isCover = true,
        maxHealth = 220,
        thumpDmg = 2,
        name = "Camp Workbench",
        sprite = "carpentry_02_40",
        spriteN = "carpentry_02_41",
        fallback = "carpentry_01_16",
    },
    comms_console = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = false,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = false,
        isCover = true,
        maxHealth = 180,
        thumpDmg = 2,
        name = "Camp Comms Console",
        sprite = "appliances_misc_01_0",
        spriteN = "appliances_misc_01_0",
        fallback = "carpentry_01_16",
    },
    radio_unit = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = false,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = false,
        isCover = true,
        maxHealth = 120,
        thumpDmg = 2,
        name = "Camp Field Radio",
        sprite = "appliances_misc_01_0",
        spriteN = "appliances_misc_01_0",
        fallback = "carpentry_01_16",
    },
    lamp_post = {
        useThumpable = true,
        blockAllTheSquare = true,
        canPassThrough = false,
        isHoppable = false,
        isThumpable = true,
        blocksMovement = true,
        blocksLOS = false,
        isCover = false,
        maxHealth = 160,
        thumpDmg = 2,
        name = "Camp Lamp Post",
        sprite = "carpentry_02_80",
        spriteN = "carpentry_02_81",
        fallback = "fencing_01_56",
    },
    campfire = {
        useThumpable = false,
        blockAllTheSquare = false,
        canPassThrough = true,
        isHoppable = false,
        isThumpable = false,
        blocksMovement = false,
        blocksLOS = false,
        isCover = false,
        maxHealth = 0,
        thumpDmg = 0,
        name = "Campfire",
        sprite = "camping_01_6",
        spriteN = "camping_01_6",
        fallback = "camping_01_6",
    },
}

-------------------------------------------------------------------------------
-- Self-contained Kahlua-safe helpers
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

local function getCellSafe()
    if type(getCell) ~= "function" then
        return nil
    end
    local ok, cell = pcall(getCell)
    if ok and cell then
        return cell
    end
    return nil
end

local function getSquare(cell, x, y)
    if not cell then
        return nil
    end
    local ok, sq = callIf(cell, "getGridSquare", math.floor(x), math.floor(y), 0)
    if ok and sq then
        return sq
    end
    return nil
end

local function getMd(obj)
    local ok, md = callIf(obj, "getModData")
    if ok and type(md) == "table" then
        return md
    end
    return nil
end

local function isServerSide()
    if KL.Util and type(KL.Util.isServerSide) == "function" then
        return KL.Util.isServerSide()
    end
    if type(isServer) == "function" then
        return isServer() == true
    end
    return false
end

local function sortedKeys(tbl)
    local keys = {}
    if type(tbl) ~= "table" then
        return keys
    end
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return keys
end

local function logInfo(msg)
    if KL.Log and type(KL.Log.info) == "function" then
        KL.Log.info("CAMP", msg)
    end
end

local function coordKey(x, y)
    return tostring(x) .. "," .. tostring(y)
end

local function resolveProfileSprite(profile, north)
    if type(profile) ~= "table" then
        return "carpentry_01_16"
    end
    local primary = (north and profile.spriteN) or profile.sprite or "carpentry_01_16"
    local fallback = profile.fallback or "carpentry_01_16"
    if type(getSprite) == "function" then
        local candidates = { primary, profile.sprite, fallback, "carpentry_01_16" }
        for i = 1, #candidates do
            local name = candidates[i]
            if type(name) == "string" and name ~= "" then
                local ok, sp = pcall(getSprite, name)
                if ok and sp ~= nil then
                    return name
                end
            end
        end
        return fallback
    end
    return primary
end

-------------------------------------------------------------------------------
-- Dynamic Navigation Mesh Synchronization
-------------------------------------------------------------------------------
local function syncSingleSquare(sq)
    if not sq then
        return
    end
    callIf(sq, "RecalcProperties")
    callIf(sq, "RecalcAllWithNeighbours", true)
    callIf(sq, "InvalidateSpecialObjectPaths")

    if PolygonalMap2 ~= nil and (type(PolygonalMap2) == "table" or type(sq) ~= "table") then
        local okP, pm = pcall(function() return PolygonalMap2.instance end)
        if okP and pm ~= nil and safeIndex(pm, "squareChanged") then
            pcall(pm.squareChanged, pm, sq)
        end
    end
    if PathfindNative ~= nil and (type(PathfindNative) == "table" or type(sq) ~= "table") then
        local okN, pn = pcall(function() return PathfindNative.instance end)
        if okN and pn ~= nil and safeIndex(pn, "squareChanged") then
            pcall(pn.squareChanged, pn, sq)
        end
    end
end

function CG.syncSquareNavigation(cell, sq, x, y)
    local targetSq = sq
    if not targetSq and cell and x ~= nil and y ~= nil then
        targetSq = getSquare(cell, x, y)
    end
    if not targetSq then
        return false
    end

    local ix = (x ~= nil) and math.floor(tonumber(x) or 0) or nil
    local iy = (y ~= nil) and math.floor(tonumber(y) or 0) or nil
    if ix == nil or iy == nil then
        local okX, sx = callIf(targetSq, "getX")
        local okY, sy = callIf(targetSq, "getY")
        if okX and okY and type(sx) == "number" and type(sy) == "number" then
            ix = math.floor(sx)
            iy = math.floor(sy)
        end
    end

    syncSingleSquare(targetSq)

    if cell and ix ~= nil and iy ~= nil then
        for i = 1, 4 do
            local d = CARDINAL_OFFSETS[i]
            local nsq = getSquare(cell, ix + d[1], iy + d[2])
            if nsq then
                syncSingleSquare(nsq)
            end
        end
    end
    return true
end

-------------------------------------------------------------------------------
-- Deterministic Seeded PRNG (Lua 5.1 / Kahlua pure arithmetic, Park-Miller)
-------------------------------------------------------------------------------
local function deriveSeed(enclave)
    if type(enclave) == "table" and tonumber(enclave.layoutSeed) ~= nil then
        local s = math.floor(math.abs(tonumber(enclave.layoutSeed))) % 2147483646
        if s < 1 then
            s = 1
        end
        return s
    end
    local h = 216613
    if type(enclave) == "table" then
        local idStr = tostring(enclave.id or enclave.name or "camp")
        for i = 1, string.len(idStr) do
            h = (h * 31 + string.byte(idStr, i)) % 2147483646
        end
        local ex = math.floor(tonumber(enclave.x) or 0)
        local ey = math.floor(tonumber(enclave.y) or 0)
        h = (h * 37 + math.abs(ex) * 131 + math.abs(ey) * 977) % 2147483646
        local archStr = tostring(enclave.archetype or "SCAVENGER")
        for i = 1, string.len(archStr) do
            h = (h * 17 + string.byte(archStr, i)) % 2147483646
        end
    end
    if h < 1 then
        h = 1337
    end
    if type(enclave) == "table" then
        enclave.layoutSeed = h
    end
    return h
end

local function makeRng(seed)
    local state = math.floor(math.abs(tonumber(seed) or 1337)) % 2147483647
    if state < 1 then
        state = 1337
    end
    local rng = {}
    function rng:nextFloat()
        state = (state * 48271) % 2147483647
        return state / 2147483647
    end
    function rng:nextInt(lo, hi)
        if hi <= lo then
            return lo
        end
        return lo + math.floor(self:nextFloat() * (hi - lo + 1))
    end
    function rng:chance(p)
        return self:nextFloat() < p
    end
    function rng:shuffle(list)
        local n = #list
        for i = n, 2, -1 do
            local j = self:nextInt(1, i)
            local tmp = list[i]
            list[i] = list[j]
            list[j] = tmp
        end
        return list
    end
    return rng
end

-------------------------------------------------------------------------------
-- Rotation & Terrain Walkability Helpers
-------------------------------------------------------------------------------
local function rotXY(lx, ly, orient)
    if orient == "E" then
        return -ly, lx
    elseif orient == "S" then
        return -lx, -ly
    elseif orient == "W" then
        return ly, -lx
    end
    return lx, ly
end

local function rotDir(dir, orient)
    local base = DIR_INDEX[dir] or 1
    local shift = (DIR_INDEX[orient] or 1) - 1
    local idx = ((base - 1 + shift) % 4) + 1
    return CARDINAL_DIRS[idx]
end

local function rotNorth(isHoriz, orient)
    if orient == "E" or orient == "W" then
        return not isHoriz
    end
    return isHoriz == true
end

local function squareHasEnclaveProp(sq, enclaveId, propKey)
    if not sq or enclaveId == nil then
        return false
    end
    local okO, objs = callIf(sq, "getObjects")
    if not okO or not objs then
        return false
    end
    local okS, total = callIf(objs, "size")
    if not okS or type(total) ~= "number" or total <= 0 then
        return false
    end
    for i = 0, total - 1 do
        local okG, o = callIf(objs, "get", i)
        if okG and o then
            local md = getMd(o)
            if md and md.KL_EnclaveProp == enclaveId then
                if propKey == nil or md.KL_EnclavePropKey == propKey then
                    return true
                end
            end
        end
    end
    return false
end

local function isTerrainWalkable(cell, x, y, enclaveId)
    if not cell then
        return true
    end
    local sq = getSquare(cell, x, y)
    if not sq then
        return false
    end
    if safeIndex(sq, "getFloor") then
        local okFl, floor = callIf(sq, "getFloor")
        if not okFl or floor == nil then
            return false
        end
    end
    if safeIndex(sq, "hasWater") then
        local okW, isWater = callIf(sq, "hasWater")
        if okW and isWater then
            return false
        end
    elseif IsoFlagType ~= nil then
        local okF, waterFlag = pcall(function() return IsoFlagType.water end)
        if okF and waterFlag ~= nil and safeIndex(sq, "Is") then
            local okW, isWater = callIf(sq, "Is", waterFlag)
            if okW and isWater then
                return false
            end
        end
    end
    -- If this square already holds a prop from the same enclave, do not confuse
    -- our own previously materialized thumpable with pre-existing world terrain.
    if enclaveId ~= nil and squareHasEnclaveProp(sq, enclaveId, nil) then
        return true
    end
    local okSol, solid = callIf(sq, "isSolid")
    if okSol and solid then
        return false
    end
    local okST, solidTrans = callIf(sq, "isSolidTrans")
    if okST and solidTrans then
        return false
    end
    return true
end

-------------------------------------------------------------------------------
-- Procedural Enclave Layout Generation
-------------------------------------------------------------------------------
local function buildGateCorridors(cx, cy, R, orient, gateDirs, gateShift)
    local reserved = {}
    local walkways = {}
    local walkwaySeen = {}
    local entryGates = {}

    local function markWalk(lx, ly)
        local dx, dy = rotXY(lx, ly, orient)
        local wx, wy = cx + dx, cy + dy
        local k = coordKey(wx, wy)
        reserved[k] = true
        if not walkwaySeen[k] then
            walkwaySeen[k] = true
            walkways[#walkways + 1] = { x = wx, y = wy }
        end
        return wx, wy
    end

    -- Always reserve 3x3 central courtyard
    for ly = -1, 1 do
        for lx = -1, 1 do
            markWalk(lx, ly)
        end
    end

    -- Reserve 2-tile-wide gate openings and 2-tile-wide walkways to courtyard
    for i = 1, #gateDirs do
        local gd = gateDirs[i]
        local gx1, gy1, gx2, gy2
        if gd == "S" then
            for ly = 1, R + 1 do
                local wx1, wy1 = markWalk(gateShift, ly)
                local wx2, wy2 = markWalk(gateShift + 1, ly)
                if ly == R then
                    gx1, gy1, gx2, gy2 = wx1, wy1, wx2, wy2
                end
            end
        elseif gd == "N" then
            for ly = -R - 1, -1 do
                local wx1, wy1 = markWalk(gateShift, ly)
                local wx2, wy2 = markWalk(gateShift + 1, ly)
                if ly == -R then
                    gx1, gy1, gx2, gy2 = wx1, wy1, wx2, wy2
                end
            end
        elseif gd == "E" then
            for lx = 1, R + 1 do
                local wx1, wy1 = markWalk(lx, gateShift)
                local wx2, wy2 = markWalk(lx, gateShift + 1)
                if lx == R then
                    gx1, gy1, gx2, gy2 = wx1, wy1, wx2, wy2
                end
            end
        elseif gd == "W" then
            for lx = -R - 1, -1 do
                local wx1, wy1 = markWalk(lx, gateShift)
                local wx2, wy2 = markWalk(lx, gateShift + 1)
                if lx == -R then
                    gx1, gy1, gx2, gy2 = wx1, wy1, wx2, wy2
                end
            end
        end
        entryGates[#entryGates + 1] = {
            x = gx1,
            y = gy1,
            dir = rotDir(gd, orient),
            x2 = gx2,
            y2 = gy2,
            width = 2,
        }
    end

    return reserved, walkways, entryGates
end

local function makeLayoutBuilder(ctx)
    local b = {
        props = {},
        occupied = {},
        lights = {},
        keySeq = 0,
    }

    function b:tryPlace(lx, ly, propType, isHoriz, keyTag)
        local profile = CG.PROP_PROFILES[propType]
        if not profile then
            return nil
        end
        local dx, dy = rotXY(lx, ly, ctx.orient)
        local wx, wy = ctx.cx + dx, ctx.cy + dy
        local k = coordKey(wx, wy)
        if ctx.reserved[k] or self.occupied[k] then
            return nil
        end
        if not isTerrainWalkable(ctx.cell, wx, wy, ctx.enclaveId) then
            return nil
        end
        self.keySeq = self.keySeq + 1
        local north = rotNorth(isHoriz, ctx.orient)
        local sprite = resolveProfileSprite(profile, north)
        local prop = {
            dx = dx,
            dy = dy,
            x = wx,
            y = wy,
            propType = propType,
            sprite = sprite,
            north = north,
            key = tostring(keyTag or (ctx.archKey .. "_" .. propType .. "_" .. tostring(self.keySeq))),
        }
        self.props[#self.props + 1] = prop
        self.occupied[k] = prop
        return prop
    end

    function b:tryPlaceFirst(slots, propType, isHoriz, keyTag)
        for i = 1, #slots do
            local s = slots[i]
            local placed = self:tryPlace(s[1], s[2], propType, isHoriz, keyTag)
            if placed then
                return placed
            end
        end
        return nil
    end

    function b:addLight(dx, dy, r, g, bCol, radius)
        local wx, wy = ctx.cx + dx, ctx.cy + dy
        self.lights[#self.lights + 1] = {
            dx = dx,
            dy = dy,
            x = wx,
            y = wy,
            r = r,
            g = g,
            b = bCol,
            radius = radius,
        }
    end

    return b
end

local function populatePerimeter(b, ctx, gateDirSet, gateShift)
    local R = ctx.R
    local arch = ctx.arch
    local rng = ctx.rng

    -- Flank every open 2-tile entry gate with low sandbag cover
    local flkA = gateShift - 1
    local flkB = gateShift + 2
    if gateDirSet.S then
        b:tryPlace(flkA, R, "sandbag_cover", true, "gate_s_flank_a")
        b:tryPlace(flkB, R, "sandbag_cover", true, "gate_s_flank_b")
    end
    if gateDirSet.N then
        b:tryPlace(flkA, -R, "sandbag_cover", true, "gate_n_flank_a")
        b:tryPlace(flkB, -R, "sandbag_cover", true, "gate_n_flank_b")
    end
    if gateDirSet.E then
        b:tryPlace(R, flkA, "sandbag_cover", false, "gate_e_flank_a")
        b:tryPlace(R, flkB, "sandbag_cover", false, "gate_e_flank_b")
    end
    if gateDirSet.W then
        b:tryPlace(-R, flkA, "sandbag_cover", false, "gate_w_flank_a")
        b:tryPlace(-R, flkB, "sandbag_cover", false, "gate_w_flank_b")
    end

    if arch == "SCAVENGER" then
        local corners = { { -R, -R }, { R, -R }, { -R, R }, { R, R } }
        for i = 1, #corners do
            local c = corners[i]
            local kind = rng:chance(0.55) and "sandbag_cover" or "low_fence"
            b:tryPlace(c[1], c[2], kind, (i <= 2), "scav_corner_" .. tostring(i))
        end
        local span = { -2, 0, 2 }
        for i = 1, #span do
            local t = span[i]
            if not gateDirSet.N then
                b:tryPlace(t, -R, (t == 0) and "sandbag_cover" or "low_fence", true, "scav_n_" .. tostring(i))
            end
            if not gateDirSet.S then
                b:tryPlace(t, R, (t == 0) and "sandbag_cover" or "low_fence", true, "scav_s_" .. tostring(i))
            end
            if not gateDirSet.E then
                b:tryPlace(R, t, (t == 0) and "sandbag_cover" or "low_fence", false, "scav_e_" .. tostring(i))
            end
            if not gateDirSet.W then
                b:tryPlace(-R, t, (t == 0) and "sandbag_cover" or "low_fence", false, "scav_w_" .. tostring(i))
            end
        end
    elseif arch == "TECHNOCRAT" then
        local lp1 = b:tryPlace(-R, R, "lamp_post", true, "tech_lamp_sw")
        local lp2 = b:tryPlace(R, -R, "lamp_post", true, "tech_lamp_ne")
        b:tryPlace(-R, -R, "barricade_wall", true, "tech_corner_nw")
        b:tryPlace(R, R, "barricade_wall", true, "tech_corner_se")
        local span = { -3, -2, 0, 2, 3 }
        for i = 1, #span do
            local t = span[i]
            local kind = (math.abs(t) == 3) and "low_fence" or "barricade_wall"
            if not gateDirSet.N then
                b:tryPlace(t, -R, kind, true, "tech_n_" .. tostring(i))
            elseif math.abs(t) == 3 then
                b:tryPlace(t, -R, "low_fence", true, "tech_ng_" .. tostring(i))
            end
            if not gateDirSet.S then
                b:tryPlace(t, R, kind, true, "tech_s_" .. tostring(i))
            elseif math.abs(t) == 3 then
                b:tryPlace(t, R, "low_fence", true, "tech_sg_" .. tostring(i))
            end
            if not gateDirSet.E then
                b:tryPlace(R, t, kind, false, "tech_e_" .. tostring(i))
            elseif math.abs(t) == 3 then
                b:tryPlace(R, t, "low_fence", false, "tech_eg_" .. tostring(i))
            end
            if not gateDirSet.W then
                b:tryPlace(-R, t, kind, false, "tech_w_" .. tostring(i))
            elseif math.abs(t) == 3 then
                b:tryPlace(-R, t, "low_fence", false, "tech_wg_" .. tostring(i))
            end
        end
        if lp1 then
            b:addLight(lp1.dx, lp1.dy, 0.85, 0.92, 1.0, 8)
        elseif lp2 then
            b:addLight(lp2.dx, lp2.dy, 0.85, 0.92, 1.0, 8)
        end
    else
        -- HOARDER: heavily fortified outer walls + inner fallback sandbags behind gates
        local lpSW = b:tryPlace(-R, R, "lamp_post", true, "hoard_lamp_sw")
        local lpNE = b:tryPlace(R, -R, "lamp_post", true, "hoard_lamp_ne")
        b:tryPlace(-R, -R, "lamp_post", true, "hoard_lamp_nw")
        b:tryPlace(R, R, "lamp_post", true, "hoard_lamp_se")

        for t = -(R - 1), (R - 1) do
            local kind = (math.abs(t) == (R - 1)) and "low_fence" or "barricade_wall"
            b:tryPlace(t, -R, kind, true, "hoard_n_" .. tostring(t))
            b:tryPlace(t, R, kind, true, "hoard_s_" .. tostring(t))
            b:tryPlace(R, t, kind, false, "hoard_e_" .. tostring(t))
            b:tryPlace(-R, t, kind, false, "hoard_w_" .. tostring(t))
        end

        -- Inner fallback firing sandbags behind open gates (offset outside walkways)
        if gateDirSet.S then
            b:tryPlace(flkA, R - 2, "sandbag_cover", true, "hoard_inner_s_a")
            b:tryPlace(flkB, R - 2, "sandbag_cover", true, "hoard_inner_s_b")
        end
        if gateDirSet.N then
            b:tryPlace(flkA, -(R - 2), "sandbag_cover", true, "hoard_inner_n_a")
            b:tryPlace(flkB, -(R - 2), "sandbag_cover", true, "hoard_inner_n_b")
        end
        if gateDirSet.E then
            b:tryPlace(R - 2, flkA, "sandbag_cover", false, "hoard_inner_e_a")
            b:tryPlace(R - 2, flkB, "sandbag_cover", false, "hoard_inner_e_b")
        end
        if gateDirSet.W then
            b:tryPlace(-(R - 2), flkA, "sandbag_cover", false, "hoard_inner_w_a")
            b:tryPlace(-(R - 2), flkB, "sandbag_cover", false, "hoard_inner_w_b")
        end

        if lpSW then
            b:addLight(lpSW.dx, lpSW.dy, 0.96, 0.72, 0.38, 8)
        elseif lpNE then
            b:addLight(lpNE.dx, lpNE.dy, 0.96, 0.72, 0.38, 8)
        end
    end
end

local function populateInteriorZones(b, ctx)
    local arch = ctx.arch
    local m = ctx.mirrorX

    -- 1. Central-rim campfire (non-blocking warm light focal point)
    local fireSlots = {
        { 0, 2 }, { 0, -2 }, { 2 * m, 0 }, { -2 * m, 0 },
        { 2 * m, 2 }, { -2 * m, 2 }, { 2 * m, -2 }, { -2 * m, -2 },
    }
    local fireProp = b:tryPlaceFirst(fireSlots, "campfire", false, ctx.archKey .. "_campfire")
    if fireProp then
        local fr, fg, fb, frad = 1.0, 0.62, 0.30, 10
        if arch == "TECHNOCRAT" then
            fr, fg, fb, frad = 1.0, 0.66, 0.36, 9
        elseif arch == "HOARDER" then
            fr, fg, fb, frad = 1.0, 0.55, 0.25, 9
        end
        b:addLight(fireProp.dx, fireProp.dy, fr, fg, fb, frad)
    end

    -- 2. Archetype-tailored storage & operations zones
    if arch == "SCAVENGER" then
        local crateSlots = {
            { -2 * m, -2 }, { -3 * m, -2 }, { -2 * m, -3 },
            { -2 * m, 2 }, { -3 * m, 2 }, { 2 * m, -2 },
        }
        local placedCrates = 0
        for i = 1, #crateSlots do
            if placedCrates >= 3 then
                break
            end
            if b:tryPlace(crateSlots[i][1], crateSlots[i][2], "wooden_crate", false, "scav_crate_" .. tostring(i)) then
                placedCrates = placedCrates + 1
            end
        end
        b:tryPlaceFirst({ { -3 * m, -1 }, { -3 * m, 2 }, { -2 * m, 3 }, { 2 * m, 3 } }, "rain_barrel", false, "scav_barrel")
        b:tryPlaceFirst({ { 2 * m, -2 }, { 3 * m, -2 }, { 2 * m, 2 }, { 3 * m, 2 } }, "radio_unit", false, "scav_radio")
        b:tryPlaceFirst({ { 2 * m, 2 }, { 3 * m, 2 }, { 2 * m, -3 }, { -3 * m, 3 } }, "comms_console", false, "scav_comms")
    elseif arch == "TECHNOCRAT" then
        -- Ops hub wing (workbench + comms console + radio)
        local consoleProp = b:tryPlaceFirst({
            { 2 * m, -3 }, { 3 * m, -3 }, { 2 * m, -2 }, { 3 * m, 2 },
        }, "comms_console", true, "tech_console")
        b:tryPlaceFirst({
            { 3 * m, -3 }, { 3 * m, -2 }, { 2 * m, -3 }, { 3 * m, 3 },
        }, "workbench", true, "tech_workbench")
        b:tryPlaceFirst({
            { 3 * m, -2 }, { 2 * m, 2 }, { 3 * m, 2 }, { -2 * m, 3 },
        }, "radio_unit", false, "tech_radio")
        if consoleProp then
            b:addLight(consoleProp.dx, consoleProp.dy, 0.82, 0.90, 1.0, 8)
        end

        -- Supply wing (crates + rain barrel)
        local crateSlots = {
            { -3 * m, -2 }, { -3 * m, -3 }, { -2 * m, -3 },
            { -3 * m, 2 }, { -2 * m, 2 }, { 2 * m, 3 },
        }
        local placedCrates = 0
        for i = 1, #crateSlots do
            if placedCrates >= 4 then
                break
            end
            if b:tryPlace(crateSlots[i][1], crateSlots[i][2], "wooden_crate", false, "tech_crate_" .. tostring(i)) then
                placedCrates = placedCrates + 1
            end
        end
        b:tryPlaceFirst({ { -4 * m, 2 }, { -3 * m, 3 }, { -4 * m, -2 }, { 2 * m, 3 } }, "rain_barrel", false, "tech_barrel")
    else
        -- HOARDER: double-clustered storage crates & rain barrels + workbench/radio
        local clusterA = {
            { -2 * m, -2 }, { -3 * m, -2 }, { -2 * m, -3 }, { -3 * m, -3 },
            { -4 * m, -2 }, { -4 * m, -3 },
        }
        local placedA = 0
        for i = 1, #clusterA do
            if placedA >= 3 then
                break
            end
            if b:tryPlace(clusterA[i][1], clusterA[i][2], "wooden_crate", false, "hoard_crate_a_" .. tostring(i)) then
                placedA = placedA + 1
            end
        end
        b:tryPlaceFirst({ { -3 * m, -3 }, { -4 * m, -2 }, { -4 * m, -3 }, { -2 * m, -4 } }, "rain_barrel", false, "hoard_barrel_a")

        local clusterB = {
            { 2 * m, 2 }, { 3 * m, 2 }, { 2 * m, 3 }, { 3 * m, 3 },
            { 4 * m, 2 }, { 4 * m, 3 },
        }
        local placedB = 0
        for i = 1, #clusterB do
            if placedB >= 3 then
                break
            end
            if b:tryPlace(clusterB[i][1], clusterB[i][2], "wooden_crate", false, "hoard_crate_b_" .. tostring(i)) then
                placedB = placedB + 1
            end
        end
        b:tryPlaceFirst({ { 3 * m, 3 }, { 4 * m, 2 }, { 4 * m, 3 }, { 2 * m, 4 } }, "rain_barrel", false, "hoard_barrel_b")

        b:tryPlaceFirst({ { 3 * m, -2 }, { 2 * m, -3 }, { 3 * m, -3 }, { -3 * m, 2 } }, "workbench", true, "hoard_workbench")
        b:tryPlaceFirst({ { -3 * m, 2 }, { -2 * m, 3 }, { -3 * m, 3 }, { 2 * m, -2 } }, "radio_unit", false, "hoard_radio")
        b:tryPlaceFirst({ { 2 * m, -2 }, { 2 * m, -3 }, { -2 * m, 2 }, { -3 * m, 3 } }, "comms_console", false, "hoard_comms")
    end

    -- Guarantee at least one camp light (and >= 2 for TECHNOCRAT)
    if #b.lights == 0 then
        b:addLight(0, 0, 1.0, 0.62, 0.30, 9)
    end
    if arch == "TECHNOCRAT" and #b.lights < 2 then
        b:addLight(0, -2, 0.82, 0.90, 1.0, 7)
    end
end

-------------------------------------------------------------------------------
-- BFS Reachability, Auto-Repair, Cover, Stash & Spawn Pad Derivation
-------------------------------------------------------------------------------
local function buildBlockingMap(props)
    local blocked = {}
    for i = 1, #props do
        local p = props[i]
        local prof = CG.PROP_PROFILES[p.propType]
        if prof and prof.blocksMovement == true then
            blocked[coordKey(p.x, p.y)] = i
        end
    end
    return blocked
end

local function runBfs(cx, cy, bound, cell, enclaveId, blockingMap)
    local startX, startY = cx, cy
    local startKey = coordKey(startX, startY)
    if blockingMap[startKey] ~= nil or not isTerrainWalkable(cell, startX, startY, enclaveId) then
        local found = false
        for r = 1, 2 do
            for dy = -r, r do
                for dx = -r, r do
                    local tx, ty = cx + dx, cy + dy
                    local tk = coordKey(tx, ty)
                    if blockingMap[tk] == nil and isTerrainWalkable(cell, tx, ty, enclaveId) then
                        startX, startY, startKey = tx, ty, tk
                        found = true
                        break
                    end
                end
                if found then
                    break
                end
            end
            if found then
                break
            end
        end
    end

    local visited = {}
    local qx = { startX }
    local qy = { startY }
    visited[startKey] = true
    local head = 1
    local tail = 1
    local minX, maxX = cx - bound, cx + bound
    local minY, maxY = cy - bound, cy + bound

    while head <= tail do
        local curX = qx[head]
        local curY = qy[head]
        head = head + 1
        for i = 1, 4 do
            local d = CARDINAL_OFFSETS[i]
            local nx = curX + d[1]
            local ny = curY + d[2]
            if nx >= minX and nx <= maxX and ny >= minY and ny <= maxY then
                local nk = coordKey(nx, ny)
                if not visited[nk] and blockingMap[nk] == nil
                    and isTerrainWalkable(cell, nx, ny, enclaveId) then
                    visited[nk] = true
                    tail = tail + 1
                    qx[tail] = nx
                    qy[tail] = ny
                end
            end
        end
    end

    return visited, startX, startY
end

local function dropPropAt(props, occupied, x, y)
    local k = coordKey(x, y)
    if not occupied[k] then
        return false
    end
    occupied[k] = nil
    for i = #props, 1, -1 do
        if props[i].x == x and props[i].y == y then
            table.remove(props, i)
            return true
        end
    end
    return false
end

local function carveCorridorToCenter(props, occupied, tx, ty, cx, cy)
    local x, y = tx, ty
    local dropped = 0
    local steps = 0
    while (x ~= cx or y ~= cy) and steps < 32 do
        steps = steps + 1
        if dropPropAt(props, occupied, x, y) then
            dropped = dropped + 1
        end
        local dx = cx - x
        local dy = cy - y
        if math.abs(dx) >= math.abs(dy) then
            x = x + ((dx > 0) and 1 or -1)
        else
            y = y + ((dy > 0) and 1 or -1)
        end
    end
    return dropped
end

local function computeCoverPositions(cx, cy, props, occupied, visited, cell, enclaveId)
    local lowCovers = {}
    local tallCovers = {}
    local usedStand = {}

    local function considerProp(p, prof, dest)
        local vx = p.x - cx
        local vy = p.y - cy
        local primaries = {}
        if math.abs(vx) >= math.abs(vy) then
            local nx1 = (vx >= 0) and 1 or -1
            primaries[#primaries + 1] = { nx1, 0 }
            if vy ~= 0 then
                primaries[#primaries + 1] = { 0, (vy >= 0) and 1 or -1 }
            end
        else
            local ny1 = (vy >= 0) and 1 or -1
            primaries[#primaries + 1] = { 0, ny1 }
            if vx ~= 0 then
                primaries[#primaries + 1] = { (vx >= 0) and 1 or -1, 0 }
            end
        end
        for i = 1, #primaries do
            local nx = primaries[i][1]
            local ny = primaries[i][2]
            local sx = p.x - nx
            local sy = p.y - ny
            local sk = coordKey(sx, sy)
            if not usedStand[sk] and not occupied[sk] and visited[sk]
                and isTerrainWalkable(cell, sx, sy, enclaveId) then
                usedStand[sk] = true
                dest[#dest + 1] = {
                    x = sx,
                    y = sy,
                    coverX = p.x,
                    coverY = p.y,
                    nx = nx,
                    ny = ny,
                }
                return true
            end
        end
        return false
    end

    -- Prioritize low ballistic cover first (sandbag_cover, rain_barrel, low_fence)
    local priorityOrder = {
        sandbag_cover = 1,
        rain_barrel = 2,
        low_fence = 3,
        workbench = 4,
        wooden_crate = 5,
    }
    for pass = 1, 5 do
        for i = 1, #props do
            local p = props[i]
            local prof = CG.PROP_PROFILES[p.propType]
            if prof and prof.isCover == true and priorityOrder[p.propType] == pass then
                if prof.blocksLOS == false then
                    considerProp(p, prof, lowCovers)
                else
                    considerProp(p, prof, tallCovers)
                end
            end
        end
    end

    local result = {}
    for i = 1, #lowCovers do
        result[#result + 1] = lowCovers[i]
    end
    for i = 1, #tallCovers do
        result[#result + 1] = tallCovers[i]
    end
    return result
end

local function computeStashPoint(cx, cy, props, occupied, visited, cell, enclaveId)
    local best = nil
    local bestScore = 999999

    local function scanPropType(wantType)
        for i = 1, #props do
            local p = props[i]
            if wantType == nil or p.propType == wantType then
                for d = 1, 4 do
                    local off = CARDINAL_OFFSETS[d]
                    local sx = p.x + off[1]
                    local sy = p.y + off[2]
                    local sk = coordKey(sx, sy)
                    if not occupied[sk] and visited[sk]
                        and isTerrainWalkable(cell, sx, sy, enclaveId) then
                        local distSq = (sx - cx) * (sx - cx) + (sy - cy) * (sy - cy)
                        if distSq < bestScore then
                            bestScore = distSq
                            best = { x = sx, y = sy }
                        end
                    end
                end
            end
        end
    end

    scanPropType("wooden_crate")
    if not best then
        scanPropType("rain_barrel")
    end
    if not best then
        scanPropType(nil)
    end
    if best then
        return best
    end
    return { x = cx, y = cy }
end

local function computeSpawnPads(cx, cy, R, occupied, visited, cell, enclaveId, rng)
    local minSepSq = 2.1 * 2.1
    local pads = {}

    local function canAddPad(x, y)
        local k = coordKey(x, y)
        if occupied[k] or not visited[k] then
            return false
        end
        if not isTerrainWalkable(cell, x, y, enclaveId) then
            return false
        end
        for i = 1, #pads do
            local dx = x - pads[i].x
            local dy = y - pads[i].y
            if (dx * dx + dy * dy) < minSepSq then
                return false
            end
        end
        return true
    end

    -- Seed with courtyard center if valid, then scan concentric rings outward
    if canAddPad(cx, cy) then
        pads[#pads + 1] = { x = cx, y = cy }
    end

    local maxRing = R + 3
    for ring = 2, maxRing do
        local ringCoords = {}
        for dy = -ring, ring do
            for dx = -ring, ring do
                if math.max(math.abs(dx), math.abs(dy)) == ring then
                    ringCoords[#ringCoords + 1] = { cx + dx, cy + dy }
                end
            end
        end
        if rng then
            rng:shuffle(ringCoords)
        end
        for i = 1, #ringCoords do
            local c = ringCoords[i]
            if canAddPad(c[1], c[2]) then
                pads[#pads + 1] = { x = c[1], y = c[2] }
                if #pads >= 8 then
                    return pads
                end
            end
        end
    end

    return pads
end

function CG.generateLayout(enclave, cell)
    local enc = (type(enclave) == "table") and enclave or {}
    local seed = deriveSeed(enc)
    local rng = makeRng(seed)

    local cx = math.floor(tonumber(enc.x) or 0)
    local cy = math.floor(tonumber(enc.y) or 0)
    local arch = tostring(enc.archetype or "SCAVENGER")
    if arch ~= "SCAVENGER" and arch ~= "TECHNOCRAT" and arch ~= "HOARDER" then
        arch = "SCAVENGER"
    end

    local orient = CARDINAL_DIRS[rng:nextInt(1, 4)]
    local mirrorX = rng:chance(0.5) and -1 or 1
    local R = (arch == "SCAVENGER") and 4 or 5

    -- Select 2 or 3 open 2-tile-wide entry gates
    local gateCount = 2
    if arch == "HOARDER" then
        gateCount = rng:chance(0.35) and 3 or 2
    else
        gateCount = rng:chance(0.50) and 3 or 2
    end
    local extraPool = rng:shuffle({ "N", "E", "W" })
    local gateDirs = { "S" }
    local gateDirSet = { S = true }
    for i = 1, gateCount - 1 do
        local gd = extraPool[i]
        gateDirs[#gateDirs + 1] = gd
        gateDirSet[gd] = true
    end
    local gateShift = rng:chance(0.5) and 0 or -1

    local reserved, walkways, entryGates = buildGateCorridors(cx, cy, R, orient, gateDirs, gateShift)

    local ctx = {
        cx = cx,
        cy = cy,
        R = R,
        arch = arch,
        archKey = string.lower(arch),
        orient = orient,
        mirrorX = mirrorX,
        reserved = reserved,
        cell = cell,
        enclaveId = enc.id,
        rng = rng,
    }
    local builder = makeLayoutBuilder(ctx)
    populatePerimeter(builder, ctx, gateDirSet, gateShift)
    populateInteriorZones(builder, ctx)

    -- BFS connectivity verification & auto-repair
    local bound = R + 4
    local visited = nil
    local blockingMap = nil
    for _ = 1, 6 do
        blockingMap = buildBlockingMap(builder.props)
        visited = runBfs(cx, cy, bound, cell, enc.id, blockingMap)
        local repaired = 0
        for i = 1, #entryGates do
            local g = entryGates[i]
            if not visited[coordKey(g.x, g.y)] then
                repaired = repaired + carveCorridorToCenter(builder.props, builder.occupied, g.x, g.y, cx, cy)
            end
            if g.x2 and g.y2 and not visited[coordKey(g.x2, g.y2)] then
                repaired = repaired + carveCorridorToCenter(builder.props, builder.occupied, g.x2, g.y2, cx, cy)
            end
        end
        if repaired == 0 then
            break
        end
    end

    local coverPositions = computeCoverPositions(cx, cy, builder.props, builder.occupied, visited, cell, enc.id)
    local stashPoint = computeStashPoint(cx, cy, builder.props, builder.occupied, visited, cell, enc.id)
    local spawnPads = computeSpawnPads(cx, cy, R, builder.occupied, visited, cell, enc.id, rng)

    local reachableOk = (#entryGates >= 2) and (#spawnPads >= 6)
    if reachableOk then
        for i = 1, #entryGates do
            local g = entryGates[i]
            if not visited[coordKey(g.x, g.y)] then
                reachableOk = false
                break
            end
            if g.x2 and g.y2 and not visited[coordKey(g.x2, g.y2)] then
                reachableOk = false
                break
            end
        end
    end
    if reachableOk and not visited[coordKey(stashPoint.x, stashPoint.y)] then
        reachableOk = false
    end
    if reachableOk then
        for i = 1, #spawnPads do
            if not visited[coordKey(spawnPads[i].x, spawnPads[i].y)] then
                reachableOk = false
                break
            end
        end
    end
    if reachableOk then
        for i = 1, #coverPositions do
            if not visited[coordKey(coverPositions[i].x, coverPositions[i].y)] then
                reachableOk = false
                break
            end
        end
    end

    return {
        seed = seed,
        archetype = arch,
        orientation = orient,
        centerOffset = { dx = 0, dy = 0 },
        props = builder.props,
        lights = builder.lights,
        entryGates = entryGates,
        spawnPads = spawnPads,
        stashPoint = stashPoint,
        coverPositions = coverPositions,
        walkways = walkways,
        reachableOk = reachableOk,
    }
end

-------------------------------------------------------------------------------
-- Camp Lighting (Build 42.23 safe 1-arg cell:removeLamppost(handle) ONLY)
-------------------------------------------------------------------------------
local function isCampLightAlive(cell, e)
    if type(e) ~= "table" then
        return false
    end
    if cell and safeIndex(cell, "getLightSourceAt") then
        local okAt, found = callIf(cell, "getLightSourceAt", e.x, e.y, e.z)
        if okAt and found == nil then
            return false
        end
    end
    if e.light then
        if safeIndex(e.light, "isInBounds") then
            local okB, inB = callIf(e.light, "isInBounds")
            if okB and inB == false then
                return false
            end
        end
        if safeIndex(e.light, "isActive") then
            local okA, act = callIf(e.light, "isActive")
            if okA and act == false then
                return false
            end
        end
    end
    return true
end

function CG.removeCampLights(enclaveId)
    local entries = _campLights[enclaveId]
    if type(entries) ~= "table" then
        _campLights[enclaveId] = nil
        return
    end
    local cell = getCellSafe()
    for i = 1, #entries do
        local e = entries[i]
        local light = e and e.light or nil
        if light == nil and cell and e and safeIndex(cell, "getLightSourceAt") then
            local okL, found = callIf(cell, "getLightSourceAt", e.x, e.y, e.z)
            if okL and found then
                light = found
            end
        end
        if light ~= nil then
            callIf(light, "setActive", false)
            if cell then
                callIf(cell, "removeLamppost", light)
            end
        end
    end
    _campLights[enclaveId] = nil
end

local function ensureCampLights(cell, enclave, layout)
    if not cell or not enclave or enclave.id == nil then
        return false
    end
    local existing = _campLights[enclave.id]
    if type(existing) == "table" and #existing > 0 then
        local allAlive = true
        for i = 1, #existing do
            if not isCampLightAlive(cell, existing[i]) then
                allAlive = false
                break
            end
        end
        if allAlive then
            return false
        end
        CG.removeCampLights(enclave.id)
    end
    if not layout or type(layout.lights) ~= "table" or not safeIndex(cell, "addLamppost") then
        return false
    end
    local cx = math.floor(tonumber(enclave.x) or 0)
    local cy = math.floor(tonumber(enclave.y) or 0)
    local entries = {}
    for i = 1, #layout.lights do
        local l = layout.lights[i]
        local lx = math.floor(tonumber(l.x) or (cx + (tonumber(l.dx) or 0)))
        local ly = math.floor(tonumber(l.y) or (cy + (tonumber(l.dy) or 0)))
        if getSquare(cell, lx, ly) then
            local ok, light = callIf(cell, "addLamppost", lx, ly, 0,
                l.r or 1.0, l.g or 0.62, l.b or 0.30, l.radius or 9)
            if ok then
                entries[#entries + 1] = { x = lx, y = ly, z = 0, light = light }
            end
        end
    end
    if #entries == 0 then
        return false
    end
    _campLights[enclave.id] = entries
    return true
end

function CG.getCampLightCount(enclaveId)
    local entries = _campLights[enclaveId]
    return type(entries) == "table" and #entries or 0
end

-------------------------------------------------------------------------------
-- Camp Materialization (IsoThumpable + Navmesh Sync + ModData Stamping)
-------------------------------------------------------------------------------
local function stampPropModData(obj, enclaveId, prop, profile)
    local md = getMd(obj)
    if not md then
        return
    end
    md.KL_EnclaveProp = enclaveId
    md.KL_EnclavePropKey = prop.key
    md.KL_CampPropType = prop.propType
    md.KL_BlocksMovement = profile.blocksMovement == true
    md.KL_BlocksLOS = profile.blocksLOS == true
    md.KL_IsCover = profile.isCover == true
end

local function placeCampProp(cell, enclaveId, prop, profile)
    local sq = getSquare(cell, prop.x, prop.y)
    if not sq then
        return false
    end
    if squareHasEnclaveProp(sq, enclaveId, prop.key) then
        return true
    end
    local okSol, solid = callIf(sq, "isSolid")
    if okSol and solid then
        return false
    end

    local spriteName = prop.sprite or resolveProfileSprite(profile, prop.north)
    local fallback = profile.fallback or "carpentry_01_16"

    if profile.useThumpable ~= false and IsoThumpable ~= nil and safeIndex(IsoThumpable, "new")
        and (type(IsoThumpable) == "table" or (type(cell) ~= "table" and type(sq) ~= "table")) then
        local okNew, obj = pcall(IsoThumpable.new, cell, sq, spriteName, prop.north == true, {})
        if (not okNew or not obj) and fallback ~= spriteName then
            okNew, obj = pcall(IsoThumpable.new, cell, sq, fallback, prop.north == true, {})
        end
        if okNew and obj then
            callIf(obj, "setBlockAllTheSquare", profile.blockAllTheSquare == true)
            callIf(obj, "setCanPassThrough", profile.canPassThrough == true)
            callIf(obj, "setIsHoppable", profile.isHoppable == true)
            callIf(obj, "setIsThumpable", profile.isThumpable == true)
            local maxHp = tonumber(profile.maxHealth) or 200
            callIf(obj, "setMaxHealth", maxHp)
            callIf(obj, "setHealth", maxHp)
            callIf(obj, "setThumpDmg", tonumber(profile.thumpDmg) or 2)
            callIf(obj, "setName", tostring(profile.name or prop.propType))
            stampPropModData(obj, enclaveId, prop, profile)

            local added = false
            if safeIndex(sq, "AddSpecialObject") then
                added = callIf(sq, "AddSpecialObject", obj)
            else
                added = callIf(sq, "AddTileObject", obj)
            end
            if added then
                if isServerSide() and safeIndex(obj, "transmitCompleteItemToClients") then
                    callIf(obj, "transmitCompleteItemToClients")
                end
                CG.syncSquareNavigation(cell, sq, prop.x, prop.y)
                return true
            end
        end
        return false
    end

    -- Ground-level non-blocking prop (campfire) or headless mock fallback
    if IsoObject == nil or not safeIndex(IsoObject, "new") then
        return false
    end
    local usedSprite = spriteName
    local okNew, obj = pcall(IsoObject.new, sq, spriteName)
    if (not okNew or not obj) and fallback ~= spriteName then
        usedSprite = fallback
        okNew, obj = pcall(IsoObject.new, sq, fallback)
    end
    if okNew and obj then
        if type(usedSprite) == "string" and usedSprite ~= "" then
            local resolvedSp = nil
            if type(getSprite) == "function" then
                local okSp, sp = pcall(getSprite, usedSprite)
                if okSp and sp ~= nil then
                    resolvedSp = sp
                end
            end
            if safeIndex(obj, "setSpriteFromName") then
                callIf(obj, "setSpriteFromName", usedSprite)
            elseif resolvedSp ~= nil and safeIndex(obj, "setSprite") then
                callIf(obj, "setSprite", resolvedSp)
            end
            if resolvedSp ~= nil and safeIndex(obj, "getSprite") and safeIndex(obj, "setSprite") then
                local okCur, curSp = callIf(obj, "getSprite")
                local curName = nil
                if okCur and curSp ~= nil and safeIndex(curSp, "getName") then
                    local okN, nm = callIf(curSp, "getName")
                    if okN then
                        curName = nm
                    end
                end
                if curName == nil or curName == "" then
                    callIf(obj, "setSprite", resolvedSp)
                end
            end
        end
        stampPropModData(obj, enclaveId, prop, profile)
        local added = callIf(sq, "AddTileObject", obj)
        if added then
            if isServerSide() and safeIndex(obj, "transmitCompleteItemToClients") then
                callIf(obj, "transmitCompleteItemToClients")
            end
            if profile.blocksMovement == true then
                CG.syncSquareNavigation(cell, sq, prop.x, prop.y)
            end
            return true
        end
    end
    return false
end

function CG.materializeCamp(enclave, cell)
    if not enclave then
        return false
    end
    local activeCell = cell or getCellSafe()
    if not activeCell then
        return false
    end
    local cx = math.floor(tonumber(enclave.x) or 0)
    local cy = math.floor(tonumber(enclave.y) or 0)
    if not getSquare(activeCell, cx, cy) then
        return false
    end

    local layout = CG.generateLayout(enclave, activeCell)
    enclave.layoutMeta = {
        seed = layout.seed,
        orientation = layout.orientation,
        spawnPads = layout.spawnPads,
        stashPoint = layout.stashPoint,
        coverPositions = layout.coverPositions,
        entryGates = layout.entryGates,
        reachableOk = layout.reachableOk,
    }

    ensureCampLights(activeCell, enclave, layout)

    if enclave.campBuilt then
        return false
    end

    local placed = 0
    for i = 1, #layout.props do
        local p = layout.props[i]
        local prof = CG.PROP_PROFILES[p.propType] or CG.PROP_PROFILES.wooden_crate
        if placeCampProp(activeCell, enclave.id, p, prof) then
            placed = placed + 1
        end
    end

    enclave.campBuilt = true
    logInfo("Materialized procedural " .. tostring(layout.archetype)
        .. " camp (" .. tostring(layout.orientation) .. ", " .. tostring(placed)
        .. " props) for " .. tostring(enclave.name or enclave.id))
    return true
end

-------------------------------------------------------------------------------
-- Runtime State Isolation (Tests & Session Reset)
-------------------------------------------------------------------------------
function CG.snapshotRuntimeState()
    local snap = { campLights = _campLights }
    _campLights = {}
    return snap
end

function CG.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    _campLights = (type(snap.campLights) == "table") and snap.campLights or {}
end

function CG.clearCache()
    local ids = sortedKeys(_campLights)
    for i = 1, #ids do
        CG.removeCampLights(ids[i])
    end
    _campLights = {}
end

return CG
