-- KL_Radio.lua
-- Automated 94.6 MHz Knox Legacy radio bulletin feed and cross-sector
-- enclave trade caravan simulation.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.Radio = KnoxLegacy.Radio or {}

local KL = KnoxLegacy
local Radio = KL.Radio

Radio.FREQUENCY_MHZ = "94.6"
Radio.FREQUENCY_HZ = 94600
Radio.CHANNEL_NAME = "Knox Legacy Grid & Enclave Net"
Radio.CHANNEL_UUID = "KL-NET-94600"
Radio.MAX_FEED = 40
Radio.CARAVAN_INTERVAL_HOURS = 12.0
Radio.CARAVAN_DURATION_HOURS = 4.0

local RECEIVER_TYPES = {
    "KnoxLegacy.KL_EnclaveRadioTransceiver",
    "Base.WalkieTalkie1",
    "Base.WalkieTalkie2",
    "Base.WalkieTalkie3",
    "Base.WalkieTalkie4",
    "Base.WalkieTalkie5",
    "Base.WalkieTalkieMakeShift",
    "Base.HamRadio1",
    "Base.HamRadio2",
    "Base.HamRadioMakeShift",
    "Base.RadioRed",
    "Base.RadioBlack",
}

local _listeners = {}
local _channelRegistered = false
local _dynamicChannel = nil

Radio.DISTRESS_DURATION_HOURS = 6.0
Radio.MAX_ACTIVE_DISTRESS = 2
Radio.MAX_DISTRESS_HISTORY = 20

local function ensureDistressStore(root)
    if type(root.distressCalls) ~= "table" then
        root.distressCalls = {}
    end
    root.nextDistressNum = tonumber(root.nextDistressNum) or 1
    return root.distressCalls
end

local function ensureAiringBroadcast(ch)
    if ch == nil then
        return nil
    end
    local bc = nil
    local okBc, existing = KL.Util.safeCall(ch, "getAiringBroadcast")
    if okBc and existing ~= nil then
        bc = existing
    end
    if bc == nil and RadioBroadCast ~= nil and KL.Util.hasMethod(ch, "setAiringBroadcast") then
        local okFn, ctor = KL.Util.safeField(RadioBroadCast, "new")
        if okFn and type(ctor) == "function" then
            local okNew, newBc = pcall(ctor, Radio.CHANNEL_UUID .. "-LIVE", -1, -1)
            if okNew and newBc ~= nil then
                local okSet = KL.Util.safeCall(ch, "setAiringBroadcast", newBc)
                if okSet then
                    bc = newBc
                end
            end
        end
    end
    return bc
end

function Radio.registerDynamicChannel()
    if _channelRegistered then
        return true
    end
    if type(getZomboidRadio) ~= "function" then
        return false
    end
    local okRadio, zRadio = pcall(getZomboidRadio)
    if not okRadio or zRadio == nil then
        return false
    end
    local okSm, scriptMgr = KL.Util.safeCall(zRadio, "getScriptManager")
    if not okSm or scriptMgr == nil then
        return false
    end
    local okReg, chan = pcall(function()
        local okE, existing = KL.Util.safeCall(scriptMgr, "getRadioChannel", Radio.CHANNEL_UUID)
        if okE and existing ~= nil then
            ensureAiringBroadcast(existing)
            return existing
        end
        if RadioChannel ~= nil and ChannelCategory ~= nil and KL.Util.hasMethod(scriptMgr, "AddChannel") then
            local okCtor, chCtor = KL.Util.safeField(RadioChannel, "new")
            local okCat, catAmateur = KL.Util.safeField(ChannelCategory, "Amateur")
            if okCtor and type(chCtor) == "function" and okCat and catAmateur ~= nil then
                local okCh, ch = pcall(chCtor, Radio.CHANNEL_NAME, Radio.FREQUENCY_HZ, catAmateur, Radio.CHANNEL_UUID)
                if okCh and ch ~= nil then
                    ensureAiringBroadcast(ch)
                    KL.Util.safeCall(scriptMgr, "AddChannel", ch, false)
                    return ch
                end
            end
        end
        return nil
    end)
    if okReg and chan then
        _dynamicChannel = chan
        _channelRegistered = true
        KL.Log.info("RADIO", string.format("Registered dynamic radio channel %s (%s MHz).",
            Radio.CHANNEL_NAME, Radio.FREQUENCY_MHZ))
        return true
    end
    return false
end

function Radio.isDynamicChannelRegistered()
    return _channelRegistered
end

function Radio.addListener(fn)
    if type(fn) == "function" then
        _listeners[#_listeners + 1] = fn
    end
end

function Radio.broadcast(category, message, sectorId, coords)
    local root = KL.State.getRoot()
    local feed = root.radioFeed
    local entry = {
        hour = KL.Util.round(KL.Util.getGameHours(), 2),
        freq = Radio.FREQUENCY_MHZ,
        category = tostring(category or "NET"),
        sectorId = sectorId,
        message = tostring(message or ""),
        x = coords and coords.x or nil,
        y = coords and coords.y or nil,
    }
    feed[#feed + 1] = entry
    while #feed > Radio.MAX_FEED do
        table.remove(feed, 1)
    end
    KL.Log.info("RADIO", string.format("[%s MHz][%s] %s", Radio.FREQUENCY_MHZ, entry.category, entry.message))
    if _dynamicChannel and type(getZomboidRadio) == "function"
        and (not KL.State or KL.State._overrideRoot == nil) then
        pcall(function()
            if RadioLine ~= nil then
                local okFn, lineCtor = KL.Util.safeField(RadioLine, "new")
                if okFn and type(lineCtor) == "function" then
                    local bc = ensureAiringBroadcast(_dynamicChannel)
                    if bc ~= nil and KL.Util.hasMethod(bc, "AddRadioLine") then
                        local okL, line = pcall(lineCtor,
                            string.format("[%s] %s", entry.category, entry.message),
                            0.70, 0.96, 0.78
                        )
                        if okL and line ~= nil then
                            KL.Util.safeCall(bc, "AddRadioLine", line)
                        end
                    end
                end
            end
        end)
    end
    for i = 1, #_listeners do
        pcall(_listeners[i], entry)
    end
    return entry
end

function Radio.getRecentBulletins(limit)
    local root = KL.State.getRoot()
    local feed = root.radioFeed
    local maxN = tonumber(limit) or 12
    local out = {}
    local startIdx = math.max(1, #feed - maxN + 1)
    for i = #feed, startIdx, -1 do
        out[#out + 1] = feed[i]
    end
    return out
end

function Radio.playerHasReceiver(playerObj)
    if not playerObj or type(playerObj.getInventory) ~= "function" then
        return false
    end
    local ok, inv = pcall(function() return playerObj:getInventory() end)
    if not ok or not inv then
        return false
    end
    for i = 1, #RECEIVER_TYPES do
        local ft = RECEIVER_TYPES[i]
        if type(inv.getCountTypeRecurse) == "function" then
            local ok2, cnt = pcall(function() return inv:getCountTypeRecurse(ft) end)
            if ok2 and type(cnt) == "number" and cnt > 0 then
                return true
            end
        elseif type(inv.getItemCount) == "function" then
            local ok2, cnt = pcall(function() return inv:getItemCount(ft) end)
            if ok2 and type(cnt) == "number" and cnt > 0 then
                return true
            end
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Cross-Sector Trade Caravans
-------------------------------------------------------------------------------
local function findEligibleCaravanPair(playerId)
    if not KL.Infrastructure or not KL.NPCBrain then
        return nil, nil
    end
    local enclaves = KL.NPCBrain.getEnclaves()
    local encBySector = {}
    for _, enc in pairs(enclaves) do
        local tier
        if playerId == nil and KL.Util and type(KL.Util.getBestEnclaveRelationTier) == "function" then
            tier = KL.Util.getBestEnclaveRelationTier(enc, nil)
        else
            tier = KL.NPCBrain.getRelationTier(enc, playerId or "local_player")
        end
        if tier == "FRIENDLY" or tier == "ALLIED" then
            if KL.Infrastructure.isPowerOnline(enc.sectorId) then
                if not encBySector[enc.sectorId] then
                    encBySector[enc.sectorId] = {}
                end
                encBySector[enc.sectorId][#encBySector[enc.sectorId] + 1] = enc
            end
        end
    end

    local adj = KL.Infrastructure.SECTOR_ADJACENCY or {}
    local secIds = KL.Util.sortedKeys(encBySector)
    for i = 1, #secIds do
        local sid = secIds[i]
        local neighbors = adj[sid] or {}
        for j = 1, #neighbors do
            local nid = neighbors[j]
            if encBySector[nid] and #encBySector[nid] > 0 then
                return encBySector[sid][1], encBySector[nid][1]
            end
        end
    end
    return nil, nil
end

function Radio.dispatchCaravan(fromEnc, toEnc)
    if not fromEnc or not toEnc then
        return nil
    end
    local root = KL.State.getRoot()
    local num = root.nextCaravanNum or 1
    root.nextCaravanNum = num + 1
    local cid = "KL_Caravan_" .. tostring(num)
    local caravan = {
        id = cid,
        fromEnclaveId = fromEnc.id,
        fromName = fromEnc.name,
        fromSectorId = fromEnc.sectorId,
        toEnclaveId = toEnc.id,
        toName = toEnc.name,
        toSectorId = toEnc.sectorId,
        startX = fromEnc.x,
        startY = fromEnc.y,
        endX = toEnc.x,
        endY = toEnc.y,
        x = fromEnc.x,
        y = fromEnc.y,
        progress = 0,
        durationHours = Radio.CARAVAN_DURATION_HOURS,
        status = "EN_ROUTE",
        startedHour = KL.Util.getGameHours(),
    }
    root.caravans[cid] = caravan
    root.lastCaravanHour = caravan.startedHour
    Radio.broadcast("CARAVAN", string.format("Supply caravan departed %s toward %s.",
        fromEnc.name, toEnc.name), fromEnc.sectorId, { x = fromEnc.x, y = fromEnc.y })
    return caravan
end

function Radio.getActiveCaravans()
    local root = KL.State.getRoot()
    local out = {}
    for _, c in pairs(root.caravans) do
        if c.status == "EN_ROUTE" then
            out[#out + 1] = c
        end
    end
    return out
end

function Radio.tickCaravans(deltaHours, forceDispatch)
    if not KL.Config.get("EnableCaravans") then
        return 0
    end
    local root = KL.State.getRoot()
    local dt = math.max(0, tonumber(deltaHours) or 0)
    local completed = 0
    local activeCount = 0

    for cid, c in pairs(root.caravans) do
        if c.status == "EN_ROUTE" then
            c.progress = KL.Util.clamp((c.progress or 0) + (dt / (c.durationHours or Radio.CARAVAN_DURATION_HOURS)), 0, 1)
            c.x = KL.Util.round(c.startX + (c.endX - c.startX) * c.progress, 1)
            c.y = KL.Util.round(c.startY + (c.endY - c.startY) * c.progress, 1)

            if KL.HordeDirector and dt > 0 then
                KL.HordeDirector.addHeat(c.x, c.y, 6.0 * dt, "trade_caravan", 0)
            end

            if c.progress >= 1.0 then
                c.status = "ARRIVED"
                local fromEnc = root.enclaves[c.fromEnclaveId]
                local toEnc = root.enclaves[c.toEnclaveId]
                if fromEnc and fromEnc.stockpile then
                    fromEnc.stockpile.parts = (fromEnc.stockpile.parts or 0) + 1
                    fromEnc.stockpile.food = (fromEnc.stockpile.food or 0) + 1
                end
                if toEnc and toEnc.stockpile then
                    toEnc.stockpile.parts = (toEnc.stockpile.parts or 0) + 1
                    toEnc.stockpile.food = (toEnc.stockpile.food or 0) + 2
                end
                Radio.broadcast("CARAVAN", string.format("Caravan from %s reached %s. Supplies exchanged.",
                    c.fromName, c.toName), c.toSectorId, { x = c.endX, y = c.endY })
                if KL.Milestones then
                    KL.Milestones.increment("caravansCompleted", 1)
                end
                completed = completed + 1
            else
                activeCount = activeCount + 1
            end
        end
    end

    -- Clean up arrived caravans once feed moves on
    for cid, c in pairs(root.caravans) do
        if c.status == "ARRIVED" then
            root.caravans[cid] = nil
        end
    end

    local nowHour = KL.Util.getGameHours()
    local elapsed = nowHour - (root.lastCaravanHour or 0)
    if (forceDispatch or elapsed >= Radio.CARAVAN_INTERVAL_HOURS) and activeCount < 3 then
        local a, b = findEligibleCaravanPair(nil)
        if a and b then
            Radio.dispatchCaravan(a, b)
        end
    end

    return completed
end

-------------------------------------------------------------------------------
-- Emergency Distress Calls
-------------------------------------------------------------------------------
local function trimDistressHistory(store)
    local inactive = {}
    for cid, call in pairs(store) do
        if call.status ~= "ACTIVE" then
            inactive[#inactive + 1] = { id = cid, hour = tonumber(call.resolvedHour or call.expiredHour or call.startedHour) or 0 }
        end
    end
    if #inactive <= Radio.MAX_DISTRESS_HISTORY then
        return
    end
    table.sort(inactive, function(a, b) return a.hour < b.hour end)
    local removeCount = #inactive - Radio.MAX_DISTRESS_HISTORY
    for i = 1, removeCount do
        store[inactive[i].id] = nil
    end
end

function Radio.spawnDistressCall(enclave, reason)
    if not enclave then
        return nil
    end
    local root = KL.State.getRoot()
    local store = ensureDistressStore(root)
    local num = root.nextDistressNum
    root.nextDistressNum = num + 1
    local callId = "KL_Distress_" .. tostring(num)
    local rewardItem = (enclave.archetype == "TECHNOCRAT" or (num % 2 == 0))
        and "KnoxLegacy.KL_HeavyDutyTransformer"
        or "KnoxLegacy.KL_GridControlRelay"
    local callReason = tostring(reason or "Perimeter breach reported; immediate assistance requested.")
    local call = {
        id = callId,
        enclaveId = enclave.id,
        enclaveName = enclave.name or "Unknown Enclave",
        sectorId = enclave.sectorId,
        x = enclave.x or 0,
        y = enclave.y or 0,
        reason = callReason,
        remainingHours = Radio.DISTRESS_DURATION_HOURS,
        status = "ACTIVE",
        rewardItem = rewardItem,
        startedHour = KL.Util.getGameHours(),
    }
    store[callId] = call
    Radio.broadcast("DISTRESS", string.format("MAYDAY from %s: %s (%.1fh window)",
        call.enclaveName, call.reason, call.remainingHours), call.sectorId, { x = call.x, y = call.y })
    return call
end

function Radio.getActiveDistressCalls()
    local root = KL.State.getRoot()
    local store = ensureDistressStore(root)
    local keys = KL.Util.sortedKeys(store)
    local out = {}
    for i = 1, #keys do
        local call = store[keys[i]]
        if call and call.status == "ACTIVE" then
            out[#out + 1] = call
        end
    end
    return out
end

function Radio.getActiveDistressForEnclave(enclaveId)
    if not enclaveId then
        return nil
    end
    local active = Radio.getActiveDistressCalls()
    for i = 1, #active do
        if active[i].enclaveId == enclaveId then
            return active[i]
        end
    end
    return nil
end

function Radio.resolveDistressCall(callId, playerObj)
    local root = KL.State.getRoot()
    local store = ensureDistressStore(root)
    local call = store[callId]
    if not call then
        return false, "unknown_call"
    end
    if call.status ~= "ACTIVE" then
        return false, "not_active"
    end

    call.status = "RESOLVED"
    call.remainingHours = 0
    call.resolvedHour = KL.Util.getGameHours()

    local playerId = KL.Util.getPlayerId(playerObj)
    if KL.NPCBrain and type(KL.NPCBrain.adjustRelationship) == "function" and call.enclaveId then
        KL.NPCBrain.adjustRelationship(call.enclaveId, playerId, 25, "distress_resolved")
    end

    if playerObj and type(playerObj.getInventory) == "function" then
        local okInv, inv = pcall(function() return playerObj:getInventory() end)
        if okInv and inv and type(inv.AddItem) == "function" then
            local okAdd, addedItem = pcall(function() return inv:AddItem(call.rewardItem) end)
            if okAdd and addedItem and KL.Util and type(KL.Util.syncAddItem) == "function" then
                KL.Util.syncAddItem(inv, addedItem)
            end
        end
    end

    if KL.Milestones and type(KL.Milestones.increment) == "function" then
        KL.Milestones.increment("distressResolved", 1)
    end

    Radio.broadcast("DISTRESS", string.format("Distress call at %s RESOLVED. Reward dispatched: %s.",
        call.enclaveName, call.rewardItem), call.sectorId, { x = call.x, y = call.y })
    trimDistressHistory(store)
    return true, call.rewardItem
end

function Radio.tickDistressCalls(deltaHours, forceSpawn)
    local root = KL.State.getRoot()
    local store = ensureDistressStore(root)
    local dt = math.max(0, tonumber(deltaHours) or 0)
    local expired = 0
    local activeCount = 0
    local activeByEnclave = {}

    for _, call in pairs(store) do
        if call.status == "ACTIVE" then
            call.remainingHours = KL.Util.round((tonumber(call.remainingHours) or 0) - dt, 2)
            if call.remainingHours <= 0 then
                call.remainingHours = 0
                call.status = "EXPIRED"
                call.expiredHour = KL.Util.getGameHours()
                expired = expired + 1
                Radio.broadcast("DISTRESS", string.format("Distress signal from %s went silent (expired).",
                    call.enclaveName), call.sectorId, { x = call.x, y = call.y })
            else
                activeCount = activeCount + 1
                if call.enclaveId then
                    activeByEnclave[call.enclaveId] = true
                end
            end
        end
    end

    if activeCount < Radio.MAX_ACTIVE_DISTRESS then
        local enclaves = (KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function")
            and KL.NPCBrain.getEnclaves()
            or root.enclaves
        local heatThreshold = (KL.HordeDirector and KL.HordeDirector.WAVE_THRESHOLD) or 75
        local candidate = nil
        local candidateReason = nil
        local fallbackEnc = nil

        local encIds = KL.Util.sortedKeys(enclaves)
        for i = 1, #encIds do
            local enc = enclaves[encIds[i]]
            if enc and not activeByEnclave[enc.id] then
                if not fallbackEnc then
                    fallbackEnc = enc
                end
                local heat = 0
                if KL.HordeDirector and type(KL.HordeDirector.getHeatAtWorld) == "function" then
                    heat = KL.HordeDirector.getHeatAtWorld(enc.x or 0, enc.y or 0)
                end
                local food = (enc.stockpile and tonumber(enc.stockpile.food)) or 10
                if heat >= heatThreshold then
                    candidate = enc
                    candidateReason = string.format("Heavy horde pressure (heat %.0f)", heat)
                    break
                elseif food <= 2 then
                    candidate = enc
                    candidateReason = "Critical ration shortage"
                end
            end
        end

        if candidate and (forceSpawn or dt > 0) then
            Radio.spawnDistressCall(candidate, candidateReason)
        elseif forceSpawn and fallbackEnc then
            Radio.spawnDistressCall(fallbackEnc, "Emergency relay flare triggered")
        end
    end

    trimDistressHistory(store)
    return expired
end

return Radio
