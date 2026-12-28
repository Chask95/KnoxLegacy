-- KL_NPC_Dialogue.lua
-- Context-aware dialogue engine with state/relationship trees, situational
-- overlays, anti-repeat tracking, and optional external provider hooks.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.Dialogue = KnoxLegacy.Dialogue or {}

pcall(require, "KL_Factions")

local KL = KnoxLegacy
local Dlg = KL.Dialogue

local _providers = {}
local _providerOrder = {}
local _history = {}     -- agentId -> { lastLine = "", lastHour = -1 }
local _barkState = {}   -- agentId -> { lastHour = nil, lastPriority = 0, lastRaw = nil, lastLine = nil, lastByKind = {}, lastHourByKind = {} }

Dlg.BARK_COOLDOWN_HOURS = 0.025
Dlg.BARK_GLOBAL_MIN_COOLDOWN_HOURS = 0.01
Dlg.BARK_EVENT_COOLDOWNS = {
    CONTACT_ZOMBIE = 0.025,
    CONTACT_RAIDER = 0.02,
    FLANKING = 0.03,
    KITING_BACK = 0.03,
    COVERING_ALLY = 0.025,
    RESUPPLYING = 0.04,
    PLAYER_SAVED_US = 0.02,
    PLAYER_AIMING_WARN = 0.015,
    NIGHT_WATCH = 0.12,
    STORM_SHELTER = 0.12,
    MORALE_BREAK = 0.02,
    ESCORT_COPY = 0.03,
    SQUAD_REGROUP = 0.025,
    ROAM_AMBIENT = 0.18,
    OUT_OF_AMMO = 0.03,
}
Dlg.BARK_EVENT_PRIORITIES = {
    PLAYER_AIMING_WARN = 3,
    MORALE_BREAK = 3,
    CONTACT_RAIDER = 3,
    OUT_OF_AMMO = 3,
    CONTACT_ZOMBIE = 2,
    COVERING_ALLY = 2,
    FLANKING = 2,
    KITING_BACK = 2,
    SQUAD_REGROUP = 2,
    RESUPPLYING = 2,
    ESCORT_COPY = 2,
    PLAYER_SAVED_US = 1,
    NIGHT_WATCH = 1,
    STORM_SHELTER = 1,
    ROAM_AMBIENT = 1,
}

Dlg.TACTICAL_BARKS = {
    CONTACT_ZOMBIE = {
        "Dead on the line! Drop 'em before they bunch up!",
        "Contact! Walkers pushing in from the road!",
        "Rotters closing fast! Watch your corners!",
        "Got dead in the lane - light 'em up!",
        "Shufflers at the wire! Keep your spacing!",
    },
    CONTACT_RAIDER = {
        "Raiders! Guns up and find hard cover!",
        "Hostile shooters on the perimeter! Take cover!",
        "We got armed raiders moving in! Hold the camp!",
        "Live fire! Raider crew spotted - return fire!",
        "Bandits on the approach! Do not give them the gate!",
    },
    FLANKING = {
        "Swinging wide to hit their flank!",
        "Moving off-axis - keep their heads down!",
        "Taking the side angle! Pin 'em in place!",
        "Pushing left-right around cover! Flanking now!",
    },
    KITING_BACK = {
        "Too close! Stepping back to keep range!",
        "Giving ground - stay off my boots!",
        "Backpedaling for a clean shot! Cover the gap!",
        "Pulling back a few paces - they're right on me!",
    },
    COVERING_ALLY = {
        "I got you! Patch up while I hold this lane!",
        "Covering your six - get behind the wall!",
        "Stay down, buddy! I'm keeping them off you!",
        "Moving to cover our wounded! Hold tight!",
    },
    RESUPPLYING = {
        "Running dry - grabbing fresh mags at camp!",
        "Ammo's low! Cycling back to the stash!",
        "Need shells! Cover me while I hit the supply crate!",
        "Down to fumes - pulling back to reload!",
    },
    PLAYER_SAVED_US = {
        "Nice shooting! You just pulled us out of a bad spot!",
        "Owe you one for that! Camp won't forget it!",
        "Clean takedown - glad you were on our side!",
        "Appreciate the backup! That could've gone ugly fast!",
    },
    PLAYER_AIMING_WARN = {
        "Whoa! Point that barrel somewhere else right now!",
        "Easy with that iron! Drop your aim before somebody gets hurt!",
        "Do not aim at our people - lower your weapon!",
        "Keep your muzzle off camp or we will put you down!",
    },
    NIGHT_WATCH = {
        "Dark as pitch out here. Keep your ears open for footsteps.",
        "Long night watch. Stay near the camp lights.",
        "Shadows moving past the fence - stay sharp till dawn.",
        "Night shift on the wire. Don't burn your flashlight unless you have to.",
    },
    STORM_SHELTER = {
        "Wind's howling loud enough to mask a whole herd. Tighten the line!",
        "Storm's rolling in hard - pull closer to camp shelter!",
        "Rain's blinding out here. Watch the breach points!",
        "Bad weather pushes the dead straight off the highway. Stay tight!",
    },
    MORALE_BREAK = {
        "Too many of them! Fall back to the rally point!",
        "We're getting overrun! Break contact now!",
        "Can't hold this line - pull back to {enclave}!",
        "Squad's bleeding out! Everybody fall back!",
    },
    ESCORT_COPY = {
        "Copy that - right on your six.",
        "Moving with you. Lead the way.",
        "Got your flank covered. Keep pushing.",
        "Staying tight on your pace. Ready when you are.",
    },
    SQUAD_REGROUP = {
        "Form up on camp! Regrouping the line!",
        "Close ranks! Don't let them split us up!",
        "Rally back on {enclave} - tighten the perimeter!",
        "Everyone check in and pull back to formation!",
    },
    ROAM_AMBIENT = {
        "Quiet stretch of road... too quiet.",
        "Just drifting through. Eyes on the treeline.",
        "Nothing left on these shelves. Keep moving.",
        "Wind's shifting off the highway. Stay loose.",
        "Tracks look old. Might be clear ahead.",
        "One more block, then catch a breather.",
    },
    OUT_OF_AMMO = {
        "Dry! Switching to melee!",
        "Out of ammo! Going hand-to-hand!",
        "Empty mag and no spares - grabbing backup!",
        "Click! Nothing left in the chamber - melee!",
    },
}

-------------------------------------------------------------------------------
-- Dialogue Trees keyed by state -> relationTier -> list of template strings
-------------------------------------------------------------------------------
Dlg.TREES = {
    PATROL = {
        ALLIED = {
            "{agent}: Perimeter around {enclave} is clear. Watch the north lane.",
            "{agent}: Glad to see a friendly face. Power in {sector} is {powerStatus}.",
            "{agent}: Walking the wire. Sing out if you spot a pack moving in.",
        },
        FRIENDLY = {
            "{agent}: Quiet so far on this sweep. Stay sharp out there.",
            "{agent}: Keep your distance from the treeline, neighbor.",
            "{agent}: Good timing. We just swept past the roadblock.",
        },
        NEUTRAL = {
            "{agent}: Keep moving, stranger. No trouble near {enclave}.",
            "{agent}: Eyes open, weapon down. We're just checking the fence.",
            "{agent}: Don't draw a herd toward camp and we'll get along fine.",
        },
        WARY = {
            "{agent}: You're close enough. State your business or turn back.",
            "{agent}: Keep your hands where I can see them.",
        },
        HOSTILE = {
            "{agent}: Wrong fence, trespasser. Last warning.",
            "{agent}: Back off before I drop you where you stand.",
        },
    },
    SCAVENGE = {
        ALLIED = {
            "{agent}: Grabbing parts for {enclave}. Need a hand hauling?",
            "{agent}: Checking these shelves before the dead drift back in.",
        },
        FRIENDLY = {
            "{agent}: Slim pickings today, but every relay helps.",
            "{agent}: Leaving the light stuff if you want a pass at it.",
        },
        NEUTRAL = {
            "{agent}: First come, first served. Don't crowd my bag.",
            "{agent}: Just scavenging for camp supplies. Keep your distance.",
        },
        WARY = {
            "{agent}: Claimed this block already. Move along.",
        },
        HOSTILE = {
            "{agent}: That loot is ours. Walk away or fight for it.",
        },
    },
    FORTIFY = {
        ALLIED = {
            "{agent}: Driving fresh boards on the perimeter. Hand me a plank if you can.",
            "{agent}: Shoring up the gate before nightfall. You're welcome inside.",
        },
        FRIENDLY = {
            "{agent}: Reinforcing the wall line. Can't trust the quiet for long.",
            "{agent}: Checking nails and latches. Every board buys another hour.",
        },
        NEUTRAL = {
            "{agent}: Busy reinforcing camp. Try not to make noise out there.",
        },
        WARY = {
            "{agent}: Stay outside the work line.",
        },
        HOSTILE = {
            "{agent}: Keep back from the barricade!",
        },
    },
    TRADE = {
        ALLIED = {
            "{agent}: Good to trade with someone reliable. What do you need from {enclave}?",
            "{agent}: Friend discount applies. Let's swap gear before the wind shifts.",
        },
        FRIENDLY = {
            "{agent}: We've got spares to move. Fair trade keeps both camps alive.",
            "{agent}: Always buying wiring, seals, and clean food.",
        },
        NEUTRAL = {
            "{agent}: Keep it quick and honest. Supplies are tight in {sector}.",
            "{agent}: Show me what you brought and I'll tell you what it's worth.",
        },
        WARY = {
            "{agent}: Goods on the ground first. No funny business.",
        },
        HOSTILE = {
            "{agent}: We don't trade with enemies.",
        },
    },
    AMBUSH = {
        ALLIED = {
            "{agent}: Heads down - setting an ambush lane ahead.",
        },
        FRIENDLY = {
            "{agent}: Keep low, we're watching the choke point.",
        },
        NEUTRAL = {
            "{agent}: Freeze! Wrong alley to wander down.",
        },
        WARY = {
            "{agent}: Stop right there. Drop the bag and step back.",
        },
        HOSTILE = {
            "{agent}: Gotcha! Nobody walks out of {enclave} turf!",
        },
    },
    COMBAT = {
        ALLIED = {
            "{agent}: Contact! Cover my flank!",
            "{agent}: Taking fire - watch the crossfire!",
        },
        FRIENDLY = {
            "{agent}: Stay behind cover! I've got this lane!",
        },
        NEUTRAL = {
            "{agent}: Clear out! Things are getting loud!",
        },
        WARY = {
            "{agent}: Get out of my sightline!",
        },
        HOSTILE = {
            "{agent}: Light 'em up!",
            "{agent}: You picked the wrong fight!",
        },
    },
    FLEE = {
        ALLIED = {
            "{agent}: Fall back! Too many of 'em!",
            "{agent}: Breaking contact - regroup at {enclave}!",
        },
        FRIENDLY = {
            "{agent}: Run! We can't hold this corner!",
        },
        NEUTRAL = {
            "{agent}: Outta my way! They're swarming!",
        },
        WARY = {
            "{agent}: Screw this, I'm out!",
        },
        HOSTILE = {
            "{agent}: This isn't over!",
        },
    },
    REST = {
        ALLIED = {
            "{agent}: Catching my breath. Water in {sector} is {waterStatus}.",
            "{agent}: Pull up a crate. You earned a rest.",
        },
        FRIENDLY = {
            "{agent}: Off rotation for a bit. Long watch tonight.",
        },
        NEUTRAL = {
            "{agent}: Just taking five. Keep your voice down.",
        },
        WARY = {
            "{agent}: Leave me be while I rest.",
        },
        HOSTILE = {
            "{agent}: Don't come near me.",
        },
    },
    ESCORT = {
        ALLIED = {
            "{agent}: Right behind you. Say the word and I will clear the lane.",
            "{agent}: Watching your six all the way through {sector}.",
            "{agent}: Lead out - {enclave} trusts you, and so do I.",
        },
        FRIENDLY = {
            "{agent}: Sticking close on your trail. Keep a steady pace.",
            "{agent}: I have your flank. Sing out if we run into a pack.",
        },
        NEUTRAL = {
            "{agent}: Walking with you for now, but keep us out of dumb fights.",
            "{agent}: Keep it moving. I am watching the corners.",
        },
        WARY = {
            "{agent}: Don't try anything funny while my back is turned.",
            "{agent}: I am only tagging along until this block is clear.",
        },
        HOSTILE = {
            "{agent}: Forget escort duty - stay away from me!",
            "{agent}: I am not walking another step with you.",
        },
    },
}

Dlg.OVERLAYS = {
    powerOnline = " Lights humming back on in {sector} lifts morale.",
    waterOnline = " Clean pressure from the pumps helps a ton.",
    stormActive = " This storm is going to pull dead off the highway.",
    nightActive = " Keep your flashlight low - dark out here hides movement.",
    hordeNearby = " Keep it quiet - heat is high in this cell.",
    grudgeActive = " We haven't forgotten what happened last time.",
    memoryGratitude = " Folks at {enclave} remember you had our backs.",
    memorySaved = " Still owe you one for pulling the dead off our fence.",
    memoryRaiders = " Camp still talks about how you dropped those raiders.",
    memorySuspicion = " Watch your muzzle around {enclave} - folks are still on edge.",
    memoryAimed = " Nobody forgot you pointing iron at our people.",
    memoryLured = " Don't drag another pack onto our wire.",
}

Dlg.ARCHETYPE_LINES = {
    TECHNOCRAT = {
        " Check the bus voltage if you swing by the substation.",
        " Spare relays and schematics keep {sector} running.",
        " Our meters caught a clean frequency on 94.6 earlier.",
    },
    HOARDER = {
        " Keep your pack zipped inside the fence.",
        " We count every crate twice before nightfall.",
        " Nobody takes a bolt from {enclave} without paying.",
    },
    SCAVENGER = {
        " Good loot left behind the service docks if you're fast.",
        " Found a working radio fuse down by the highway bend.",
        " Light boots and fast hands beat thick walls out here.",
    },
}

-------------------------------------------------------------------------------
-- Structured Trade Catalog
-------------------------------------------------------------------------------
Dlg.TRADE_CATALOG_ORDER = {
    "food_pack",
    "med_kit",
    "ammo_pack",
    "relay_part",
    "pump_seal",
    "schematic",
    "breaker_fuse",
}

Dlg.TRADE_CATALOG = {
    food_pack = {
        key = "food_pack",
        label = "Ration Pack (Beans + Soda)",
        costDesc = "1 Scrap / Wire",
        costItems = { "Base.ScrapMetal", "Base.ElectricWire", "Base.ElectronicsScrap" },
        costCount = 1,
        rewards = {
            { type = "Base.TinnedBeans", count = 1 },
            { type = "Base.PopBottle", count = 1 },
        },
        stockField = "food",
        stockCost = 1,
    },
    med_kit = {
        key = "med_kit",
        label = "Field Med Kit (Bandage + Disinfectant)",
        costDesc = "2 Scrap / Elec",
        costItems = { "Base.ScrapMetal", "Base.ElectronicsScrap" },
        costCount = 2,
        rewards = {
            { type = "Base.Bandage", count = 1 },
            { type = "Base.Disinfectant", count = 1 },
        },
    },
    ammo_pack = {
        key = "ammo_pack",
        label = "9mm Ammo Box (6 Rounds)",
        costDesc = "1 Scrap / Elec",
        costItems = { "Base.ScrapMetal", "Base.ElectronicsScrap" },
        costCount = 1,
        rewards = {
            { type = "Base.Bullets9mm", count = 6 },
        },
        requirePerk = "ammoTrade",
        stockField = "ammo",
        stockCost = 6,
    },
    relay_part = {
        key = "relay_part",
        label = "Grid Control Relay",
        costDesc = "1 Elec / Scrap",
        costItems = { "Base.ElectronicsScrap", "Base.ScrapMetal" },
        costCount = 1,
        rewards = {
            { type = "KnoxLegacy.KL_GridControlRelay", count = 1 },
        },
        requirePerk = "cheapParts",
        requireArchetype = "TECHNOCRAT",
        perkOrArchetype = true,
    },
    pump_seal = {
        key = "pump_seal",
        label = "Industrial Pump Seal",
        costDesc = "1 Scrap / Wire",
        costItems = { "Base.ScrapMetal", "Base.ElectricWire" },
        costCount = 1,
        rewards = {
            { type = "KnoxLegacy.KL_IndustrialPumpSeal", count = 1 },
        },
    },
    schematic = {
        key = "schematic",
        label = "Substation Schematic",
        costDesc = "2 Elec / Wire",
        costItems = { "Base.ElectronicsScrap", "Base.ElectricWire" },
        costCount = 2,
        rewards = {
            { type = "KnoxLegacy.KL_SubstationSchematic", count = 1 },
        },
        minTiers = { FRIENDLY = true, ALLIED = true },
    },
    breaker_fuse = {
        key = "breaker_fuse",
        label = "Breaker Fuse Pack",
        costDesc = "1 Elec / Scrap",
        costItems = { "Base.ElectronicsScrap", "Base.ScrapMetal" },
        costCount = 1,
        rewards = {
            { type = "KnoxLegacy.KL_BreakerFusePack", count = 1 },
        },
    },
}

-------------------------------------------------------------------------------
-- Optional External Provider Hooks
-------------------------------------------------------------------------------
function Dlg.registerProvider(name, fn)
    if type(name) ~= "string" or name == "" or type(fn) ~= "function" then
        return false
    end
    if not _providers[name] then
        _providerOrder[#_providerOrder + 1] = name
    end
    _providers[name] = fn
    KL.Log.info("DLG", "Registered dialogue provider: " .. name)
    return true
end

function Dlg.unregisterProvider(name)
    if not _providers[name] then
        return false
    end
    _providers[name] = nil
    for i = #_providerOrder, 1, -1 do
        if _providerOrder[i] == name then
            table.remove(_providerOrder, i)
        end
    end
    return true
end

function Dlg.clearProviders()
    _providers = {}
    _providerOrder = {}
end

-------------------------------------------------------------------------------
-- Template Interpolation & Selection
-------------------------------------------------------------------------------
local function interpolate(template, vars)
    local out = tostring(template or "")
    out = string.gsub(out, "{([%w_]+)}", function(key)
        local val = vars[key]
        if val == nil then
            return "{" .. key .. "}"
        end
        return tostring(val)
    end)
    return out
end

local function normalizeTier(tier)
    local t = string.upper(tostring(tier or "NEUTRAL"))
    if t == "ALLIED" or t == "FRIENDLY" or t == "NEUTRAL" or t == "WARY" or t == "HOSTILE" then
        return t
    end
    return "NEUTRAL"
end

function Dlg.resetBarkState()
    _barkState = {}
end

local function cloneTableDeep(t, depth)
    if type(t) ~= "table" then
        return t
    end
    local d = (tonumber(depth) or 0) + 1
    if d > 8 then
        return nil
    end
    local out = {}
    for k, v in pairs(t) do
        if type(v) == "table" then
            out[k] = cloneTableDeep(v, d)
        else
            out[k] = v
        end
    end
    return out
end

function Dlg.snapshotRuntimeState()
    return {
        barkState = cloneTableDeep(_barkState, 0) or {},
        history = cloneTableDeep(_history, 0) or {},
    }
end

function Dlg.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        _barkState = {}
        _history = {}
        return
    end
    _barkState = cloneTableDeep(snap.barkState, 0) or {}
    _history = cloneTableDeep(snap.history, 0) or {}
end

local function getNowHourSafe(ctx)
    if type(ctx) == "table" and type(ctx.nowHour) == "number" then
        return ctx.nowHour
    end
    if KL.Util and type(KL.Util.getGameHours) == "function" then
        local ok, h = pcall(KL.Util.getGameHours)
        if ok and type(h) == "number" then
            return h
        end
    end
    return 0
end

local function getSafeRandInt(lo, hi)
    if KL.Util and type(KL.Util.randInt) == "function" then
        local ok, val = pcall(KL.Util.randInt, lo, hi)
        if ok and type(val) == "number" then
            return math.max(lo, math.min(hi, math.floor(val)))
        end
    end
    return math.random(lo, hi)
end

function Dlg.getTacticalBark(eventKind, agent, enclave, ctx)
    if type(eventKind) ~= "string" or eventKind == "" then
        return nil
    end
    local kind = string.upper(eventKind)
    local pool = Dlg.TACTICAL_BARKS[kind]
    if type(pool) ~= "table" or #pool == 0 then
        return nil
    end

    local c = (type(ctx) == "table") and ctx or {}
    local agentKey = tostring((agent and agent.id) or c.agentId or "global")
    local entry = _barkState[agentKey]
    if not entry then
        entry = {
            lastHour = nil,
            lastPriority = 0,
            lastRaw = nil,
            lastLine = nil,
            lastByKind = {},
            lastHourByKind = {},
        }
        _barkState[agentKey] = entry
    end
    entry.lastByKind = entry.lastByKind or {}
    entry.lastHourByKind = entry.lastHourByKind or {}

    local nowHour = getNowHourSafe(c)
    local prio = Dlg.BARK_EVENT_PRIORITIES[kind] or 2
    if c.ignoreCooldown ~= true then
        local cd = (type(c.cooldownHours) == "number") and c.cooldownHours
            or (Dlg.BARK_EVENT_COOLDOWNS[kind] or Dlg.BARK_COOLDOWN_HOURS)
        -- Always enforce per-event-kind cooldown
        local lastKindHour = entry.lastHourByKind[kind]
        if lastKindHour ~= nil then
            local kindElapsed = nowHour - lastKindHour
            if kindElapsed >= 0 and kindElapsed < cd then
                return nil
            end
        end
        -- Cross-kind anti-spam only throttles low-priority ambient/social barks
        -- (priority 1) that do not outrank the previous bark; urgent and active
        -- tactical/combat barks use their own per-kind cooldowns independently.
        if entry.lastHour ~= nil and prio <= 1 and prio <= (entry.lastPriority or 0) then
            local globalCd = math.min(cd, Dlg.BARK_GLOBAL_MIN_COOLDOWN_HOURS or 0.01)
            local globalElapsed = nowHour - entry.lastHour
            if globalElapsed >= 0 and globalElapsed < globalCd then
                return nil
            end
        end
    end

    local lastKindRaw = entry.lastByKind[kind]
    local chosenIdx = 1
    if #pool > 1 then
        if type(c.seed) == "number" then
            chosenIdx = (math.floor(math.abs(c.seed)) % #pool) + 1
        else
            chosenIdx = getSafeRandInt(1, #pool)
        end
        if pool[chosenIdx] == lastKindRaw or pool[chosenIdx] == entry.lastRaw then
            for step = 1, #pool - 1 do
                local alt = ((chosenIdx - 1 + step) % #pool) + 1
                if pool[alt] ~= lastKindRaw and pool[alt] ~= entry.lastRaw then
                    chosenIdx = alt
                    break
                end
            end
        end
    end

    local raw = pool[chosenIdx]
    local vars = {
        agent = (agent and agent.name) or c.agent or "Survivor",
        enclave = (enclave and enclave.name) or c.enclave or "camp",
        ally = c.ally or "buddy",
        role = (agent and (agent.tacticalRole or agent.role)) or c.role or "survivor",
        sector = c.sector or "Knox County",
    }
    local line = interpolate(raw, vars)

    entry.lastHour = nowHour
    entry.lastPriority = prio
    entry.lastRaw = raw
    entry.lastLine = line
    entry.lastByKind[kind] = raw
    entry.lastHourByKind[kind] = nowHour
    return line
end

function Dlg.buildContext(agent, enclave, playerId, extraCtx)
    local secId = (enclave and enclave.sectorId) or KL.Util.getSectorForCoords(
        agent and agent.x or 0, agent and agent.y or 0)
    local secName = secId or "Knox County"
    local powerOn = false
    local waterOn = false
    if KL.Infrastructure and secId then
        local sec = KL.Infrastructure.getSector(secId)
        if sec then
            secName = sec.name
            powerOn = KL.Infrastructure.isPowerOnline(secId)
            waterOn = KL.Infrastructure.isWaterOnline(secId)
        end
    end

    local stormActive = false
    if KL.HordeDirector then
        local w = KL.HordeDirector.getWeatherModifiers()
        stormActive = (w.rain >= 0.45 or w.wind >= 0.55)
    end

    local isNight = false
    local isStorm = stormActive
    local hourOfDay = nil
    if KL.AITactics and type(KL.AITactics.getEnvironmentContext) == "function" then
        local okEnv, env = pcall(KL.AITactics.getEnvironmentContext)
        if okEnv and type(env) == "table" then
            if env.isNight == true then
                isNight = true
            end
            if env.isStorm == true then
                isStorm = true
                stormActive = true
            end
            if type(env.hourOfDay) == "number" then
                hourOfDay = env.hourOfDay
            end
        end
    end

    local hordeNearby = false
    if KL.HordeDirector and agent then
        hordeNearby = KL.HordeDirector.getHeatAtWorld(agent.x, agent.y) >= KL.HordeDirector.MIGRATION_THRESHOLD
    end

    local pid = playerId or "local_player"
    local tier = "NEUTRAL"
    if enclave and KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function" then
        tier = KL.NPCBrain.getRelationTier(enclave, pid)
    end

    local grudgeActive = false
    if agent and agent.memory and agent.memory.grudges and playerId then
        grudgeActive = (agent.memory.grudges[playerId] or 0) > 0
    end

    local memGratitude = 0
    local memSuspicion = 0
    local memRecentDeed = nil
    local memRecentDeedAgeHours = nil
    local memCount = 0
    if enclave and KL.AITactics and type(KL.AITactics.getMemorySummary) == "function" then
        local okMem, mem = pcall(KL.AITactics.getMemorySummary, enclave, pid)
        if okMem and type(mem) == "table" then
            memGratitude = tonumber(mem.gratitude) or 0
            memSuspicion = tonumber(mem.suspicion) or 0
            memRecentDeed = mem.recentDeed
            memRecentDeedAgeHours = tonumber(mem.recentDeedAgeHours)
            memCount = tonumber(mem.count) or 0
        end
    end

    local archLabel = (enclave and KL.NPCBrain and KL.NPCBrain.getArchetypeLabel and KL.NPCBrain.getArchetypeLabel(enclave)) or "Survivors"
    local reqSummary = (enclave and enclave.activeRequest and not enclave.activeRequest.completed) and enclave.activeRequest.summary or ""

    local compAffinity = 20
    local compThreshold = (KL.NPCBrain and tonumber(KL.NPCBrain.RECRUIT_AFFINITY_THRESHOLD)) or 60
    local compCanRecruit = false
    local compActive = nil
    local compFactionHostile = false
    if KL.NPCBrain then
        if agent and type(KL.NPCBrain.getAgentAffinity) == "function" then
            compAffinity = KL.NPCBrain.getAgentAffinity(agent, pid)
        end
        if agent and type(KL.NPCBrain.canRecruitCompanion) == "function" then
            local elig, _, cInfo = KL.NPCBrain.canRecruitCompanion(agent, pid)
            compCanRecruit = (elig == true)
            if type(cInfo) == "table" then
                compFactionHostile = (cInfo.factionHostile == true)
                compActive = cInfo.existingCompanion
            end
        end
        if not compActive and type(KL.NPCBrain.getActiveEscort) == "function" then
            compActive = KL.NPCBrain.getActiveEscort(pid)
        end
    end

    local ammoMagRounds = (agent and tonumber(agent.magRounds)) or 0
    local ammoMagCap = (agent and tonumber(agent.magCapacity)) or 0
    local ammoReserve = (agent and tonumber(agent.reserveAmmo)) or 0
    local ammoMaxReserve = (agent and tonumber(agent.maxReserveAmmo)) or 0
    local ammoOut = (agent and agent.outOfAmmo == true) or false
    if agent and KL.NPCBrain and type(KL.NPCBrain.getAgentAmmoInfo) == "function" then
        local okAmmo, ammoInfo = pcall(KL.NPCBrain.getAgentAmmoInfo, agent)
        if okAmmo and type(ammoInfo) == "table" then
            ammoMagRounds = tonumber(ammoInfo.magRounds) or ammoMagRounds
            ammoMagCap = tonumber(ammoInfo.magCapacity) or ammoMagCap
            ammoReserve = tonumber(ammoInfo.reserveAmmo) or ammoReserve
            ammoMaxReserve = tonumber(ammoInfo.maxReserveAmmo) or ammoMaxReserve
            ammoOut = (ammoInfo.outOfAmmo == true)
        end
    end

    local built = {
        agent = (agent and agent.name) or "Survivor",
        agentId = (agent and agent.id) or "unknown",
        enclave = (enclave and enclave.name) or "the camp",
        archetype = archLabel,
        requestSummary = reqSummary,
        role = (agent and agent.role) or "survivor",
        tacticalRole = (agent and agent.tacticalRole) or nil,
        state = (agent and agent.state) or "PATROL",
        relationTier = normalizeTier(tier),
        sector = secName,
        sectorPowerOnline = powerOn,
        sectorWaterOnline = waterOn,
        powerStatus = powerOn and "online" or "offline",
        waterStatus = waterOn and "online" or "offline",
        stormActive = stormActive,
        isStorm = isStorm,
        isNight = isNight,
        hourOfDay = hourOfDay,
        hordeNearby = hordeNearby,
        grudgeActive = grudgeActive,
        memGratitude = memGratitude,
        memSuspicion = memSuspicion,
        memRecentDeed = memRecentDeed,
        memRecentDeedAgeHours = memRecentDeedAgeHours,
        memCount = memCount,
        affinity = compAffinity,
        recruitThreshold = compThreshold,
        canRecruit = compCanRecruit,
        factionHostile = compFactionHostile,
        activeCompanionName = compActive and compActive.name or nil,
        activeCompanionId = compActive and compActive.id or nil,
        companionMode = (agent and agent.companionMode) or "FOLLOW",
        companionStance = (agent and agent.companionStance) or "AGGRESSIVE",
        magRounds = ammoMagRounds,
        magCapacity = ammoMagCap,
        reserveAmmo = ammoReserve,
        maxReserveAmmo = ammoMaxReserve,
        outOfAmmo = ammoOut,
    }

    if type(extraCtx) == "table" then
        if extraCtx.isNight ~= nil then built.isNight = (extraCtx.isNight == true) end
        if extraCtx.isStorm ~= nil then
            built.isStorm = (extraCtx.isStorm == true)
            built.stormActive = built.stormActive or built.isStorm
        end
        if extraCtx.stormActive ~= nil then built.stormActive = (extraCtx.stormActive == true) end
        if extraCtx.hordeNearby ~= nil then built.hordeNearby = (extraCtx.hordeNearby == true) end
        if extraCtx.grudgeActive ~= nil then built.grudgeActive = (extraCtx.grudgeActive == true) end
        if type(extraCtx.memGratitude) == "number" then built.memGratitude = extraCtx.memGratitude
        elseif type(extraCtx.gratitude) == "number" then built.memGratitude = extraCtx.gratitude end
        if type(extraCtx.memSuspicion) == "number" then built.memSuspicion = extraCtx.memSuspicion
        elseif type(extraCtx.suspicion) == "number" then built.memSuspicion = extraCtx.suspicion end
        if extraCtx.memRecentDeed ~= nil then built.memRecentDeed = extraCtx.memRecentDeed
        elseif extraCtx.recentDeed ~= nil then built.memRecentDeed = extraCtx.recentDeed end
    end

    return built
end

function Dlg.getLine(agent, enclave, playerId, forceFresh, extraCtx)
    if type(forceFresh) == "table" and extraCtx == nil then
        extraCtx = forceFresh
        forceFresh = (extraCtx.forceFresh ~= false)
    end
    local ctx = Dlg.buildContext(agent, enclave, playerId, extraCtx)
    local hist = _history[ctx.agentId]
    local nowHour = getNowHourSafe(extraCtx)
    if not forceFresh and hist and (nowHour - hist.lastHour) < 0.02 and hist.lastLine then
        return hist.lastLine, "cached"
    end

    -- Optional external text provider (strictly sandboxed via pcall)
    if KL.Config.get("EnableInferenceBridge") and #_providerOrder > 0 then
        for i = 1, #_providerOrder do
            local name = _providerOrder[i]
            local fn = _providers[name]
            if type(fn) == "function" then
                local ok, result = pcall(fn, ctx)
                if ok and type(result) == "string" and result ~= "" then
                    local clean = string.sub(result, 1, 220)
                    _history[ctx.agentId] = { lastLine = clean, lastHour = nowHour }
                    return clean, "provider:" .. name
                else
                    KL.Log.warn("DLG", "Provider '" .. name .. "' failed or returned invalid output; using fallback.")
                end
            end
        end
    end

    local stateTree = Dlg.TREES[ctx.state] or Dlg.TREES.PATROL
    local pool = stateTree[ctx.relationTier] or stateTree.NEUTRAL or Dlg.TREES.PATROL.NEUTRAL
    local chosen = pool[1]
    if #pool > 1 then
        local idx = getSafeRandInt(1, #pool)
        chosen = pool[idx]
        if hist and chosen == hist.lastLine then
            chosen = pool[(idx % #pool) + 1]
        end
    end

    local line = interpolate(chosen, ctx)
    local crisisOverlay = false
    local memoryOverlayAdded = false

    -- Episodic memory overlay (suspicion takes precedence over gratitude when strong)
    if (ctx.memSuspicion >= 0.25 or ctx.grudgeActive) and ctx.relationTier ~= "ALLIED" then
        if ctx.memRecentDeed == "aimed_weapon_at_camp" then
            line = line .. interpolate(Dlg.OVERLAYS.memoryAimed, ctx)
        elseif ctx.memRecentDeed == "lured_horde_to_camp" then
            line = line .. interpolate(Dlg.OVERLAYS.memoryLured, ctx)
        elseif ctx.memSuspicion >= 0.25 then
            line = line .. interpolate(Dlg.OVERLAYS.memorySuspicion, ctx)
        else
            line = line .. interpolate(Dlg.OVERLAYS.grudgeActive, ctx)
        end
        crisisOverlay = true
        memoryOverlayAdded = true
    elseif ctx.memGratitude >= 0.25 and ctx.relationTier ~= "HOSTILE" and ctx.state ~= "COMBAT" and ctx.state ~= "FLEE" then
        if ctx.memRecentDeed == "saved_from_zombies" then
            line = line .. interpolate(Dlg.OVERLAYS.memorySaved, ctx)
        elseif ctx.memRecentDeed == "killed_raiders" then
            line = line .. interpolate(Dlg.OVERLAYS.memoryRaiders, ctx)
        else
            line = line .. interpolate(Dlg.OVERLAYS.memoryGratitude, ctx)
        end
        memoryOverlayAdded = true
    end

    -- Environmental & world-state overlay (horde / storm / night / grid)
    if ctx.hordeNearby then
        line = line .. interpolate(Dlg.OVERLAYS.hordeNearby, ctx)
        crisisOverlay = true
    elseif ctx.stormActive or ctx.isStorm then
        line = line .. interpolate(Dlg.OVERLAYS.stormActive, ctx)
        crisisOverlay = true
    elseif ctx.isNight then
        line = line .. interpolate(Dlg.OVERLAYS.nightActive, ctx)
        crisisOverlay = true
    elseif not memoryOverlayAdded and ctx.sectorPowerOnline and ctx.state ~= "COMBAT" and ctx.state ~= "FLEE" then
        line = line .. interpolate(Dlg.OVERLAYS.powerOnline, ctx)
    elseif not memoryOverlayAdded and ctx.sectorWaterOnline and ctx.state == "REST" then
        line = line .. interpolate(Dlg.OVERLAYS.waterOnline, ctx)
    end

    if not crisisOverlay and not memoryOverlayAdded and ctx.state ~= "COMBAT" and ctx.state ~= "FLEE" and enclave and enclave.archetype then
        local archPool = Dlg.ARCHETYPE_LINES[string.upper(tostring(enclave.archetype))]
        if archPool and #archPool > 0 then
            local aIdx = getSafeRandInt(1, #archPool)
            line = line .. interpolate(archPool[aIdx], ctx)
        end
    end

    _history[ctx.agentId] = { lastLine = line, lastHour = nowHour }
    return line, "fallback"
end

-------------------------------------------------------------------------------
-- Inventory Helpers & Interactive Conversation Options
-------------------------------------------------------------------------------
local function getInv(playerObj)
    if not playerObj or type(playerObj.getInventory) ~= "function" then
        return nil
    end
    local ok, inv = pcall(function() return playerObj:getInventory() end)
    if ok then
        return inv
    end
    return nil
end

local function consumeOneOf(playerObj, itemList)
    local inv = getInv(playerObj)
    if not inv then
        return true, nil -- allow headless unit tests without player inventory
    end
    for i = 1, #itemList do
        local ft = itemList[i]
        if type(inv.getFirstTypeRecurse) == "function" then
            local ok, item = pcall(function() return inv:getFirstTypeRecurse(ft) end)
            if ok and item and type(item.getContainer) == "function" then
                local okC, c = pcall(function() return item:getContainer() end)
                if okC and c and type(c.Remove) == "function" then
                    local okR = pcall(function() c:Remove(item) end)
                    if okR then
                        return true, ft
                    end
                end
            end
        end
    end
    return false, nil
end

local function giveItemToPlayer(playerObj, fullType, count)
    local inv = getInv(playerObj)
    if not inv or type(inv.AddItem) ~= "function" then
        return false
    end
    local n = count or 1
    for _ = 1, n do
        pcall(function() inv:AddItem(fullType) end)
    end
    return true
end

local function speakOverhead(agent, text, okFlag)
    if agent and KL.EnclaveWorld and type(KL.EnclaveWorld.sayOverhead) == "function" then
        if okFlag == false then
            pcall(KL.EnclaveWorld.sayOverhead, agent.id, text, 1.0, 0.55, 0.45)
        else
            pcall(KL.EnclaveWorld.sayOverhead, agent.id, text, 0.90, 0.96, 0.78)
        end
    end
end

local function consumeMultipleOf(playerObj, itemList, count)
    local needed = tonumber(count) or 1
    local inv = getInv(playerObj)
    if not inv then
        return true, nil -- allow headless unit tests without player inventory
    end
    local found = {}
    for i = 1, #itemList do
        local ft = itemList[i]
        if type(inv.getAllTypeRecurse) == "function" then
            local ok, list = pcall(function() return inv:getAllTypeRecurse(ft) end)
            if ok and list and type(list.size) == "function" and type(list.get) == "function" then
                local okSz, sz = pcall(function() return list:size() end)
                if okSz and type(sz) == "number" then
                    for j = 0, sz - 1 do
                        local okIt, item = pcall(function() return list:get(j) end)
                        if okIt and item then
                            found[#found + 1] = item
                            if #found >= needed then break end
                        end
                    end
                end
            end
        elseif type(inv.getFirstTypeRecurse) == "function" then
            local ok, item = pcall(function() return inv:getFirstTypeRecurse(ft) end)
            if ok and item then
                found[#found + 1] = item
            end
        end
        if #found >= needed then
            break
        end
    end
    if #found < needed then
        return false, nil
    end
    local lastType = nil
    for i = 1, needed do
        local item = found[i]
        if item and type(item.getContainer) == "function" then
            local okC, c = pcall(function() return item:getContainer() end)
            if okC and c and type(c.Remove) == "function" then
                pcall(function() c:Remove(item) end)
            end
        end
        if item and type(item.getFullType) == "function" then
            local okT, ft = pcall(function() return item:getFullType() end)
            if okT then lastType = ft end
        end
    end
    return true, lastType
end

local function checkCatalogAvailability(enclave, entry, playerId)
    if not enclave or not entry then
        return false, "Unavailable"
    end
    local tier = "NEUTRAL"
    if KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function" then
        tier = normalizeTier(KL.NPCBrain.getRelationTier(enclave, playerId or "local_player"))
    end
    if tier == "HOSTILE" then
        return false, "Hostile enclave"
    end
    local perks = enclave.unlockedPerks or {}
    if entry.perkOrArchetype then
        local hasPerk = entry.requirePerk and perks[entry.requirePerk] == true
        local hasArch = entry.requireArchetype and string.upper(tostring(enclave.archetype or "")) == entry.requireArchetype
        if not (hasPerk or hasArch) then
            return false, "Requires " .. tostring(entry.requirePerk) .. " or " .. tostring(entry.requireArchetype)
        end
    elseif entry.requirePerk and not perks[entry.requirePerk] then
        return false, "Requires perk: " .. tostring(entry.requirePerk)
    end
    if entry.minTiers and not entry.minTiers[tier] then
        return false, "Requires Friendly or Allied trust"
    end
    if entry.stockField and entry.stockCost then
        local stock = (enclave.stockpile and tonumber(enclave.stockpile[entry.stockField])) or 0
        if stock < entry.stockCost then
            return false, "Out of stock"
        end
    end
    return true, "Available"
end

function Dlg.getTradeCatalog(enclave, playerId)
    local rows = {}
    for i = 1, #Dlg.TRADE_CATALOG_ORDER do
        local key = Dlg.TRADE_CATALOG_ORDER[i]
        local entry = Dlg.TRADE_CATALOG[key]
        if entry then
            local avail, reason = checkCatalogAvailability(enclave, entry, playerId)
            rows[#rows + 1] = {
                key = entry.key,
                label = entry.label,
                costDesc = entry.costDesc,
                available = avail,
                reason = reason,
            }
        end
    end
    return rows
end

function Dlg.executeCatalogTrade(enclave, playerObj, itemKey, opts)
    local suppressOverhead = (type(opts) == "table" and opts.suppressOverhead == true)
    if not enclave then
        return false, "Invalid enclave."
    end
    local entry = Dlg.TRADE_CATALOG[itemKey]
    if not entry then
        return false, "Unknown catalog item."
    end
    local playerId = KL.Util.getPlayerId(playerObj)
    local avail, reason = checkCatalogAvailability(enclave, entry, playerId)
    local speaker = nil
    if enclave.memberIds and enclave.memberIds[1] and KL.NPCBrain and type(KL.NPCBrain.getAgent) == "function" then
        speaker = KL.NPCBrain.getAgent(enclave.memberIds[1])
    end

    if not avail then
        local failMsg = (speaker and (speaker.name .. ": ") or "") .. "Trade unavailable (" .. tostring(reason) .. ")."
        if not suppressOverhead then
            speakOverhead(speaker, failMsg, false)
        end
        return false, failMsg
    end

    local paid = consumeMultipleOf(playerObj, entry.costItems, entry.costCount or 1)
    if not paid then
        local failMsg = (speaker and (speaker.name .. ": ") or "") .. "Bring " .. tostring(entry.costDesc) .. " for that trade."
        if not suppressOverhead then
            speakOverhead(speaker, failMsg, false)
        end
        return false, failMsg
    end

    if entry.stockField and entry.stockCost and enclave.stockpile then
        enclave.stockpile[entry.stockField] = math.max(0, (tonumber(enclave.stockpile[entry.stockField]) or 0) - entry.stockCost)
    end
    if enclave.stockpile then
        enclave.stockpile.parts = (tonumber(enclave.stockpile.parts) or 0) + (entry.costCount or 1)
    end

    for i = 1, #entry.rewards do
        local rw = entry.rewards[i]
        giveItemToPlayer(playerObj, rw.type, rw.count or 1)
    end

    if KL.NPCBrain and type(KL.NPCBrain.adjustRelationship) == "function" then
        KL.NPCBrain.adjustRelationship(enclave.id, playerId, 4, "catalog_trade")
    end
    if speaker and KL.NPCBrain and type(KL.NPCBrain.adjustAgentAffinity) == "function" then
        KL.NPCBrain.adjustAgentAffinity(speaker, playerId, 8, "catalog_trade")
    end

    local okMsg = (speaker and (speaker.name .. ": ") or "") .. "Traded " .. tostring(entry.label) .. ". Pleasure doing business."
    if not suppressOverhead then
        speakOverhead(speaker, okMsg, true)
    end
    return true, okMsg
end

function Dlg.getDialogueOptions(agent, enclave, playerId)
    if type(agent) == "table" and agent.dead == true then
        return {}
    end
    local pid = (type(playerId) == "string" and playerId ~= "") and playerId or "local_player"
    local ctx = Dlg.buildContext(agent, enclave, pid)
    local isHostile = (ctx.relationTier == "HOSTILE" or ctx.factionHostile == true)
    local options = {
        { id = "hail", label = "Ask for local status", enabled = true },
    }
    if not isHostile then
        options[#options + 1] = { id = "inspect_request",     label = "Ask about camp request",        enabled = true }
        if enclave and enclave.activeRequest and not enclave.activeRequest.completed then
            options[#options + 1] = { id = "fulfill_request", label = "Fulfill active request",        enabled = true }
        end
        options[#options + 1] = { id = "trade_supplies",      label = "Trade scrap for food & drink",  enabled = true }
        if enclave and enclave.unlockedPerks and enclave.unlockedPerks.ammoTrade then
            options[#options + 1] = { id = "trade_ammo",      label = "Trade scrap for 6x 9mm ammo",   enabled = true }
        end
        if enclave and enclave.unlockedPerks and enclave.unlockedPerks.cheapParts then
            options[#options + 1] = { id = "trade_utility_parts", label = "Trade scrap for utility part", enabled = true }
        end
        options[#options + 1] = { id = "donate_parts",        label = "Donate scrap/wire (+Trust)",    enabled = true }
        options[#options + 1] = { id = "share_intel",         label = "Request horde & grid intel",    enabled = true }
    end
    if ctx.relationTier == "ALLIED" or ctx.relationTier == "FRIENDLY" then
        options[#options + 1] = { id = "request_patrol", label = "Request sector patrol", enabled = true }
    end
    local isMyCompanion = (agent ~= nil and agent.escortPlayerId ~= nil and agent.escortPlayerId == pid)
    if isMyCompanion then
        local modeLabel = (ctx.companionMode == "WAIT") and "Follow Me" or "Wait Here"
        local stanceLabel = (ctx.companionStance == "PASSIVE") and "Set Aggressive" or "Set Passive"
        options[#options + 1] = { id = "companion_toggle_mode",   label = modeLabel,                        enabled = true }
        options[#options + 1] = { id = "companion_toggle_stance", label = stanceLabel,                      enabled = true }
        options[#options + 1] = { id = "companion_share_med",     label = "Give Bandage (+Heal/+Affinity)", enabled = true }
        options[#options + 1] = { id = "companion_share_food",    label = "Give Rations (+Affinity)",       enabled = true }
        options[#options + 1] = { id = "companion_share_ammo",    label = "Give Ammo (+12 rds)",            enabled = true }
        options[#options + 1] = { id = "dismiss_escort",          label = "Dismiss companion",              enabled = true }
    else
        if not isHostile then
            options[#options + 1] = { id = "chat_bond", label = "Share stories / Build rapport", enabled = true }
        end
        if ctx.canRecruit and agent and not agent.escortPlayerId then
            if ctx.activeCompanionId and ctx.activeCompanionId ~= agent.id then
                options[#options + 1] = {
                    id = "swap_companion",
                    label = "Swap companion (dismiss " .. tostring(ctx.activeCompanionName or "current") .. ")",
                    enabled = true,
                }
            else
                options[#options + 1] = { id = "recruit_escort", label = "Recruit as companion", enabled = true }
            end
        end
    end
    if not isHostile and enclave and KL.Radio and type(KL.Radio.getActiveDistressForEnclave) == "function" then
        local call = KL.Radio.getActiveDistressForEnclave(enclave.id)
        if call then
            options[#options + 1] = { id = "answer_distress", label = "Answer distress call (+25 Trust)", enabled = true }
        end
    end
    return options
end

function Dlg.executeDialogueOption(agent, enclave, playerObj, optionId, opts)
    local suppressOverhead = (type(opts) == "table" and opts.suppressOverhead == true)
    local playerId = KL.Util.getPlayerId(playerObj)
    if not agent or not enclave then
        return false, "Invalid enclave contact."
    end
    if agent.dead == true then
        return false, tostring(agent.name or "Survivor") .. " is no longer alive."
    end

    local ok, msg = false, "Unknown dialogue action."

    if optionId == "hail" then
        local nowHour = getNowHourSafe()
        local lastHail = tonumber(agent.lastHailAffinityHour) or -100
        if KL.NPCBrain and type(KL.NPCBrain.adjustAgentAffinity) == "function"
            and ((nowHour - lastHail) < 0 or (nowHour - lastHail) >= 0.5) then
            KL.NPCBrain.adjustAgentAffinity(agent, playerId, 5, "hail")
            agent.lastHailAffinityHour = nowHour
        end
        msg = Dlg.getLine(agent, enclave, playerId, true)
        ok = true
    elseif optionId == "chat_bond" then
        local tier = (KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function")
            and KL.NPCBrain.getRelationTier(enclave, playerId) or "NEUTRAL"
        local factionHostile = false
        if KL.Factions and type(KL.Factions.isHostile) == "function" then
            local agentFac = (type(KL.Factions.getFactionForAgent) == "function")
                and KL.Factions.getFactionForAgent(agent, enclave)
                or (agent.faction or enclave.archetype or "SCAVENGER")
            local okH, isH = pcall(KL.Factions.isHostile, "PLAYER", agentFac)
            factionHostile = (okH and isH == true)
        end
        if tier == "HOSTILE" or factionHostile then
            ok, msg = false, agent.name .. ": Save your breath. We are not friends."
        else
            local nowHour = getNowHourSafe()
            local lastBond = tonumber(agent.lastChatBondHour) or -100
            if (nowHour - lastBond) >= 0 and (nowHour - lastBond) < 1.0 then
                ok, msg = false, agent.name .. ": Let's catch up again later - still got watch duty."
            else
                agent.lastChatBondHour = nowHour
                local newAff = 0
                if KL.NPCBrain and type(KL.NPCBrain.adjustAgentAffinity) == "function" then
                    newAff = KL.NPCBrain.adjustAgentAffinity(agent, playerId, 10, "chat_bond")
                end
                if agent.needs then
                    agent.needs.morale = KL.Util.clamp((agent.needs.morale or 0.7) + 0.05, 0, 1)
                end
                ok, msg = true, string.format("%s: Good talking with you. Always helps to share stories out here. (Affinity: %.0f/100)",
                    agent.name, tonumber(newAff) or 0)
            end
        end
    elseif optionId == "inspect_request" then
        local req = KL.NPCBrain and KL.NPCBrain.refreshServiceRequest(enclave) or enclave.activeRequest
        if req and not req.completed then
            ok, msg = true, agent.name .. ": " .. req.summary
        else
            ok, msg = true, agent.name .. ": We're squared away for the moment. Check back after the next storm."
        end
    elseif optionId == "fulfill_request" then
        if KL.NPCBrain and type(KL.NPCBrain.fulfillServiceRequest) == "function" then
            local fOk, res = KL.NPCBrain.fulfillServiceRequest(enclave.id, playerObj, false)
            if fOk then
                ok, msg = true, agent.name .. ": Deal's honored. Reward handed over (" .. tostring(res) .. ")."
            else
                ok, msg = false, agent.name .. ": Can't close that out yet (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Request system unavailable."
        end
    elseif optionId == "trade_ammo" then
        if not (enclave.unlockedPerks and enclave.unlockedPerks.ammoTrade) then
            ok, msg = false, agent.name .. ": Help us with a camp request before we crack the ammo locker."
        elseif (enclave.stockpile.ammo or 0) < 6 then
            ok, msg = false, agent.name .. ": Ammo box is light right now."
        else
            local paid = consumeOneOf(playerObj, { "Base.ScrapMetal", "Base.ElectronicsScrap", "Base.ElectricWire" })
            if not paid then
                ok, msg = false, agent.name .. ": Bring 1 Scrap Metal or Electronics Scrap for 6 rounds."
            else
                enclave.stockpile.ammo = enclave.stockpile.ammo - 6
                enclave.stockpile.parts = (enclave.stockpile.parts or 0) + 1
                giveItemToPlayer(playerObj, "Base.Bullets9mm", 6)
                ok, msg = true, agent.name .. ": Six 9mm rounds traded straight up. Aim clean."
            end
        end
    elseif optionId == "trade_utility_parts" then
        local paid = consumeOneOf(playerObj, { "Base.ElectronicsScrap", "Base.ScrapMetal" })
        if not paid then
            ok, msg = false, agent.name .. ": Bring 1 Electronics Scrap or Scrap Metal for a spare part."
        else
            local rewardItem = (enclave.archetype == "TECHNOCRAT")
                and "KnoxLegacy.KL_GridControlRelay"
                or "KnoxLegacy.KL_IndustrialPumpSeal"
            giveItemToPlayer(playerObj, rewardItem, 1)
            ok, msg = true, agent.name .. ": Lineman discount - tossed a spare " .. rewardItem .. " in your bag."
        end
    elseif optionId == "share_intel" then
        local hotspots = KL.HordeDirector and KL.HordeDirector.getTopHotspots(1) or {}
        if #hotspots > 0 then
            local h = hotspots[1]
            ok, msg = true, string.format("%s: Word on the radio is heavy horde heat near cell (%d,%d) - source: %s (%.0f).",
                agent.name, h.cx, h.cy, tostring(h.lastSource), h.heat)
        else
            ok, msg = true, agent.name .. ": Heat maps are quiet right now. Good window to haul utility parts."
        end
    elseif optionId == "donate_parts" then
        local paid = consumeOneOf(playerObj, { "Base.ScrapMetal", "Base.ElectronicsScrap", "Base.ElectricWire", "KnoxLegacy.KL_GridControlRelay", "KnoxLegacy.KL_IndustrialPumpSeal" })
        if not paid then
            ok, msg = false, agent.name .. ": You don't have any scrap or wire to spare right now."
        else
            if KL.NPCBrain and type(KL.NPCBrain.adjustRelationship) == "function" then
                KL.NPCBrain.adjustRelationship(enclave.id, playerId, 15, "donated_parts")
            end
            if KL.NPCBrain and type(KL.NPCBrain.adjustAgentAffinity) == "function" then
                KL.NPCBrain.adjustAgentAffinity(agent, playerId, 12, "donated_parts")
            end
            enclave.stockpile.parts = (enclave.stockpile.parts or 0) + 2
            agent.needs.morale = KL.Util.clamp((agent.needs.morale or 0.5) + 0.12, 0, 1)
            ok, msg = true, agent.name .. ": Appreciate the parts. " .. enclave.name .. " won't forget it."
        end
    elseif optionId == "trade_supplies" then
        local tier = KL.NPCBrain and KL.NPCBrain.getRelationTier(enclave, playerId) or "NEUTRAL"
        if tier == "HOSTILE" then
            ok, msg = false, agent.name .. ": We don't trade with hostiles."
        elseif enclave.stockpile.food <= 0 then
            ok, msg = false, agent.name .. ": We're running dry on rations right now. Check back after a scavenge run."
        else
            local paid = consumeOneOf(playerObj, { "Base.ScrapMetal", "Base.ElectronicsScrap", "Base.ElectricWire" })
            if not paid then
                ok, msg = false, agent.name .. ": Bring 1 Scrap Metal, Wire, or Electronics Scrap to barter."
            else
                enclave.stockpile.food = enclave.stockpile.food - 1
                enclave.stockpile.parts = (enclave.stockpile.parts or 0) + 1
                giveItemToPlayer(playerObj, "Base.TinnedBeans", 1)
                giveItemToPlayer(playerObj, "Base.PopBottle", 1)
                if KL.NPCBrain and type(KL.NPCBrain.adjustRelationship) == "function" then
                    KL.NPCBrain.adjustRelationship(enclave.id, playerId, 5, "trade")
                end
                if KL.NPCBrain and type(KL.NPCBrain.adjustAgentAffinity) == "function" then
                    KL.NPCBrain.adjustAgentAffinity(agent, playerId, 6, "trade_supplies")
                end
                ok, msg = true, agent.name .. ": Fair trade - tinned beans and a soda for the scrap."
            end
        end
    elseif optionId == "request_patrol" then
        agent.state = "PATROL"
        agent.btNode = "Action:Patrol"
        if playerObj and type(playerObj.getX) == "function" and type(playerObj.getY) == "function" then
            local okX, px = pcall(function() return playerObj:getX() end)
            local okY, py = pcall(function() return playerObj:getY() end)
            if okX and okY and type(px) == "number" and type(py) == "number" then
                agent.targetX = px
                agent.targetY = py
            end
        end
        ok, msg = true, agent.name .. ": Copy that. Rotating patrol toward your coordinates."
    elseif optionId == "recruit_escort" then
        if KL.NPCBrain and type(KL.NPCBrain.recruitEscort) == "function" then
            local rOk, res = KL.NPCBrain.recruitEscort(agent.id, playerObj)
            if rOk then
                ok, msg = true, agent.name .. ": Watching your six. Lead the way."
            else
                ok, msg = false, agent.name .. ": Can't join you right now (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Escort system unavailable."
        end
    elseif optionId == "swap_companion" then
        if KL.NPCBrain and type(KL.NPCBrain.recruitEscort) == "function" then
            local rOk, res = KL.NPCBrain.recruitEscort(agent.id, playerObj, { forceSwap = true })
            if rOk then
                ok, msg = true, agent.name .. ": I've got your back now. Lead the way."
            else
                ok, msg = false, agent.name .. ": Can't swap in right now (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Companion system unavailable."
        end
    elseif optionId == "companion_toggle_mode" then
        if KL.NPCBrain and type(KL.NPCBrain.setCompanionCommand) == "function" then
            local nextMode = (agent.companionMode == "WAIT") and "FOLLOW" or "WAIT"
            local cOk, res = KL.NPCBrain.setCompanionCommand(agent.id, playerObj, "MODE", nextMode)
            if cOk then
                ok, msg = true, (nextMode == "WAIT")
                    and (agent.name .. ": Copy that. Holding position here.")
                    or (agent.name .. ": Moving out - right behind you.")
            else
                ok, msg = false, agent.name .. ": Can't update orders (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Companion command system unavailable."
        end
    elseif optionId == "companion_toggle_stance" then
        if KL.NPCBrain and type(KL.NPCBrain.setCompanionCommand) == "function" then
            local nextStance = (agent.companionStance == "PASSIVE") and "AGGRESSIVE" or "PASSIVE"
            local cOk, res = KL.NPCBrain.setCompanionCommand(agent.id, playerObj, "STANCE", nextStance)
            if cOk then
                ok, msg = true, (nextStance == "PASSIVE")
                    and (agent.name .. ": Holding fire unless attacked.")
                    or (agent.name .. ": Engaging hostiles on sight.")
            else
                ok, msg = false, agent.name .. ": Can't update stance (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Companion command system unavailable."
        end
    elseif optionId == "companion_share_med" then
        if KL.NPCBrain and type(KL.NPCBrain.shareCompanionSupplies) == "function" then
            local sOk, res = KL.NPCBrain.shareCompanionSupplies(agent.id, playerObj, "GIVE_MED")
            if sOk then
                ok, msg = true, agent.name .. ": Thanks for patching me up. Means a lot."
            else
                ok, msg = false, agent.name .. ": No bandage or disinfectant to spare (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Supply sharing unavailable."
        end
    elseif optionId == "companion_share_food" then
        if KL.NPCBrain and type(KL.NPCBrain.shareCompanionSupplies) == "function" then
            local sOk, res = KL.NPCBrain.shareCompanionSupplies(agent.id, playerObj, "GIVE_FOOD")
            if sOk then
                ok, msg = true, agent.name .. ": Appreciate the rations - really needed that."
            else
                ok, msg = false, agent.name .. ": No spare food or drink in your pack (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Supply sharing unavailable."
        end
    elseif optionId == "companion_share_ammo" then
        if KL.NPCBrain and type(KL.NPCBrain.shareCompanionSupplies) == "function" then
            local sOk, res = KL.NPCBrain.shareCompanionSupplies(agent.id, playerObj, "GIVE_AMMO")
            if sOk then
                ok, msg = true, agent.name .. ": Thanks for the ammo - locking and loading!"
            else
                ok, msg = false, agent.name .. ": No spare rounds in your pack (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Supply sharing unavailable."
        end
    elseif optionId == "dismiss_escort" then
        if KL.NPCBrain and type(KL.NPCBrain.dismissEscort) == "function" then
            local dOk, res = KL.NPCBrain.dismissEscort(agent.id, playerObj)
            if dOk then
                ok, msg = true, agent.name .. ": Heading back to patrol at " .. enclave.name .. "."
            else
                ok, msg = false, agent.name .. ": Unable to stand down (" .. tostring(res) .. ")."
            end
        else
            ok, msg = false, "Escort system unavailable."
        end
    elseif optionId == "answer_distress" then
        if KL.Radio and type(KL.Radio.getActiveDistressForEnclave) == "function" and type(KL.Radio.resolveDistressCall) == "function" then
            local call = KL.Radio.getActiveDistressForEnclave(enclave.id)
            if call then
                local cOk, reward = KL.Radio.resolveDistressCall(call.id, playerObj)
                if cOk then
                    if KL.NPCBrain and type(KL.NPCBrain.adjustAgentAffinity) == "function" then
                        local rewardedAgent = false
                        if type(enclave.memberIds) == "table" then
                            for i = 1, #enclave.memberIds do
                                local mid = enclave.memberIds[i]
                                KL.NPCBrain.adjustAgentAffinity(mid, playerId, 18, "answer_distress")
                                if mid == agent.id then
                                    rewardedAgent = true
                                end
                            end
                        end
                        if not rewardedAgent then
                            KL.NPCBrain.adjustAgentAffinity(agent, playerId, 18, "answer_distress")
                        end
                    end
                    ok, msg = true, agent.name .. ": You saved us! Take this " .. tostring(reward) .. "."
                else
                    ok, msg = false, agent.name .. ": Could not close distress call (" .. tostring(reward) .. ")."
                end
            else
                ok, msg = false, agent.name .. ": No active distress signal here."
            end
        else
            ok, msg = false, "Radio distress system unavailable."
        end
    end

    if not suppressOverhead then
        speakOverhead(agent, msg, ok)
    end
    return ok, msg
end

return Dlg
