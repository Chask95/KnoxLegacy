-- KL_HordeDirector.lua
-- Grid-based heat-map tracking gunfire, active generators, and restored power
-- grids; weather-sensitive decay/diffusion; throttled zombie migration pulls.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.HordeDirector = KnoxLegacy.HordeDirector or {}

local KL = KnoxLegacy
local HD = KL.HordeDirector

HD.CELL_SIZE = 150
HD.MAX_HEAT = 500
HD.PRUNE_THRESHOLD = 0.5
HD.MIGRATION_THRESHOLD = 28.0
HD.DIFFUSION_RATE = 0.14
HD.MAX_ZOMBIES_PER_TICK = 80
HD.WAVE_THRESHOLD = 75.0
HD.WAVE_TELEGRAPH_HOURS = 1.5
HD.WAVE_ACTIVE_HOURS = 2.0
HD.WAVE_CLEAR_KILLS = 18
HD.BURNOUT_PEAK_THRESHOLD = 90.0
HD.BURNOUT_REQUIRED_HOURS = 2.0
HD.BURNOUT_CLEAR_THRESHOLD = 20.0
HD.BAFFLE_HEAT_MULT = 0.60
HD._zombieCursor = 1
HD._lastSoundPullMinute = -999
HD._lastHordeAlertMinute = -999
HD._lastGenScanMs = 0
HD._suppressedSounds = {}
HD._soundNowOverride = nil

local function getSoundNowMs()
    if HD._soundNowOverride ~= nil then
        return tonumber(HD._soundNowOverride) or 0
    end
    if type(getTimestampMs) == "function" then
        local ok, ms = pcall(getTimestampMs)
        if ok and type(ms) == "number" then
            return ms
        end
    end
    return 0
end

function HD.suppressWorldSound(x, y, windowMs)
    local nowMs = getSoundNowMs()
    local win = tonumber(windowMs) or 1500
    local list = HD._suppressedSounds
    if type(list) ~= "table" then
        list = {}
        HD._suppressedSounds = list
    end
    for i = #list, 1, -1 do
        if not list[i] or nowMs > (tonumber(list[i].untilMs) or 0) then
            table.remove(list, i)
        end
    end
    list[#list + 1] = {
        x = math.floor(tonumber(x) or 0),
        y = math.floor(tonumber(y) or 0),
        untilMs = nowMs + win,
    }
    while #list > 32 do
        table.remove(list, 1)
    end
end

function HD.isSuppressedWorldSound(x, y)
    local list = HD._suppressedSounds
    if type(list) ~= "table" or #list == 0 then
        return false
    end
    local nowMs = getSoundNowMs()
    local sx = tonumber(x) or 0
    local sy = tonumber(y) or 0
    for i = #list, 1, -1 do
        local e = list[i]
        if not e or nowMs > (tonumber(e.untilMs) or 0) then
            table.remove(list, i)
        elseif KL.Util.dist2D(sx, sy, e.x, e.y) <= 6.0 then
            return true
        end
    end
    return false
end

function HD.emitSafeWorldSound(source, x, y, z, radius, volume)
    local ix = math.floor(tonumber(x) or 0)
    local iy = math.floor(tonumber(y) or 0)
    local iz = math.floor(tonumber(z) or 0)
    HD.suppressWorldSound(ix, iy, 1500)
    if KL.State and KL.State._overrideRoot ~= nil and HD._soundNowOverride == nil then
        return false
    end
    if type(addSound) == "function" then
        pcall(addSound, source, ix, iy, iz, radius, volume)
        return true
    end
    return false
end

HD.SOURCE_PROFILES = {
    vehicle_horn   = { mult = 1.35, label = "Vehicle Horn",   desc = "Sharp metallic blast carrying across open blocks." },
    gunshot        = { mult = 1.00, label = "Gunshot",        desc = "Baseline acoustic report from small-arms fire." },
    generator      = { mult = 0.90, label = "Generator Hum",  desc = "Steady mechanical thrum drawing nearby stragglers." },
    power_grid     = { mult = 1.00, label = "Power Grid",     desc = "Steady substation transformer hum from energized lines." },
    water_pump     = { mult = 0.85, label = "Water Pump",     desc = "Low rhythmic thrum from active municipal pump houses." },
    trade_caravan  = { mult = 0.90, label = "Trade Caravan",  desc = "Supply convoy movement along inter-sector roads." },
    sabotage_siren = { mult = 1.25, label = "Station Siren",  desc = "Sustained alarm wail pulling zombies across the sector." },
    acoustic_decoy = { mult = 1.20, label = "Acoustic Decoy", desc = "Focused chime beacon built to siphon local heat." },
    breaker_arc    = { mult = 1.15, label = "Breaker Arc",    desc = "Sharp electrical pop and hum from tripping relays." },
    utility_repair = { mult = 0.80, label = "Repair Work",    desc = "Hammering and wrench clatter around service gear." },
    fuel_override  = { mult = 1.10, label = "Fuel Override",  desc = "Bypass pump rattling under emergency load." },
    signal_flare   = { mult = 1.00, label = "Signal Flare",   desc = "Bright hissing burn creating a short, focused lure." },
    world_sound    = { mult = 0.85, label = "Ambient Noise",  desc = "General movement, glass breaks, and scattered clatter." },
}

-------------------------------------------------------------------------------
-- Coordinate Helpers
-------------------------------------------------------------------------------
function HD.getMap()
    local root = KL.State.getRoot()
    return root.hordeHeatMap
end

function HD.worldToCell(x, y)
    local size = HD.getMap().cellSize or HD.CELL_SIZE
    local cx = math.floor((tonumber(x) or 0) / size)
    local cy = math.floor((tonumber(y) or 0) / size)
    return cx, cy
end

function HD.cellKey(cx, cy)
    return tostring(cx) .. "_" .. tostring(cy)
end

function HD.parseCellKey(key)
    local sx, sy = string.match(tostring(key), "^(-?%d+)_(-?%d+)$")
    if not sx or not sy then
        return nil, nil
    end
    return tonumber(sx), tonumber(sy)
end

function HD.cellCenter(cx, cy)
    local size = HD.getMap().cellSize or HD.CELL_SIZE
    return (cx + 0.5) * size, (cy + 0.5) * size
end

-------------------------------------------------------------------------------
-- Weather Modifiers (safe ClimateManager reader)
-------------------------------------------------------------------------------
function HD.getWeatherModifiers()
    local weatherScale = tonumber(KL.Config.get("WeatherHordeFactor")) or 1.0
    local rain = 0
    local fog = 0
    local wind = 0
    local windAngle = 0
    local temp = 20

    if type(getClimateManager) == "function" then
        local ok, cm = pcall(getClimateManager)
        if ok and cm then
            if type(cm.getPrecipitationIntensity) == "function" then
                local ok2, v = pcall(function() return cm:getPrecipitationIntensity() end)
                if ok2 and type(v) == "number" then rain = KL.Util.clamp(v, 0, 1) end
            end
            if type(cm.getFogIntensity) == "function" then
                local ok2, v = pcall(function() return cm:getFogIntensity() end)
                if ok2 and type(v) == "number" then fog = KL.Util.clamp(v, 0, 1) end
            end
            if type(cm.getWindIntensity) == "function" then
                local ok2, v = pcall(function() return cm:getWindIntensity() end)
                if ok2 and type(v) == "number" then wind = KL.Util.clamp(v, 0, 1) end
            end
            if type(cm.getWindAngleDegrees) == "function" then
                local ok2, v = pcall(function() return cm:getWindAngleDegrees() end)
                if ok2 and type(v) == "number" then windAngle = v % 360 end
            end
            if type(cm.getTemperature) == "function" then
                local ok2, v = pcall(function() return cm:getTemperature() end)
                if ok2 and type(v) == "number" then temp = v end
            end
        end
    end

    -- Rain slightly dampens sound carry; storms and wind boost drifting activity;
    -- deep cold slows decay of cluster focus near heated/lit buildings.
    local acousticMult = 1.0 - (rain * 0.22 * weatherScale) + (fog * 0.10 * weatherScale)
    local driftMult = 1.0 + (wind * 0.35 * weatherScale) + (rain * 0.20 * weatherScale)
    if temp < 2 then
        driftMult = driftMult + (0.15 * weatherScale)
    end

    return {
        rain = rain,
        fog = fog,
        wind = wind,
        windAngle = windAngle,
        temp = temp,
        acousticMult = KL.Util.clamp(acousticMult, 0.5, 1.8),
        driftMult = KL.Util.clamp(driftMult, 0.6, 2.2),
    }
end

-------------------------------------------------------------------------------
-- Heat Registration & Inspection
-------------------------------------------------------------------------------
function HD.addHeat(x, y, amount, sourceTag, radiusCells, overrideWeather)
    local rawAmt = tonumber(amount) or 0
    if rawAmt <= 0 then
        return 0
    end
    local intensity = tonumber(KL.Config.get("HordeIntensity"))
    if intensity == nil then
        intensity = 1.0
    end
    if intensity <= 0 then
        return 0
    end

    local weather = overrideWeather or HD.getWeatherModifiers()
    local profile = sourceTag and HD.SOURCE_PROFILES[sourceTag] or nil
    local sourceMult = (profile and tonumber(profile.mult)) or 1.0
    local effective = rawAmt * intensity * sourceMult * (weather.acousticMult or 1.0)
    -- Dead-zone burnout suppresses incoming heat by 65%
    local secId = KL.Util.getSectorForCoords(x, y)
    if secId and HD.isSectorInDeadZone(secId) then
        effective = effective * 0.35
    end
    -- Fortified base-grid compound tier reduces incoming sector heat
    if secId and KL.BaseGrid and KL.Infrastructure and type(KL.BaseGrid.getHeatMultiplier) == "function" then
        local okBg, mult = pcall(KL.BaseGrid.getHeatMultiplier, secId)
        if okBg and type(mult) == "number" and mult > 0 then
            effective = effective * mult
        end
    end
    local cx, cy = HD.worldToCell(x, y)
    local map = HD.getMap()
    local r = math.max(0, math.floor(tonumber(radiusCells) or 0))
    local nowHour = KL.Util.getGameHours()

    for dx = -r, r do
        for dy = -r, r do
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist <= r + 0.01 then
                local falloff = (r == 0) and 1.0 or KL.Util.clamp(1.0 - (dist / (r + 1.0)), 0.25, 1.0)
                local key = HD.cellKey(cx + dx, cy + dy)
                local cell = map.cells[key]
                if not cell then
                    cell = {
                        cx = cx + dx,
                        cy = cy + dy,
                        heat = 0,
                        lastSource = sourceTag or "unknown",
                        lastHour = nowHour,
                    }
                    map.cells[key] = cell
                end
                cell.heat = KL.Util.clamp(cell.heat + effective * falloff, 0, HD.MAX_HEAT)
                cell.lastSource = sourceTag or cell.lastSource
                cell.lastHour = nowHour
            end
        end
    end

    map.totalPulses = (map.totalPulses or 0) + 1
    KL.Log.debug("HORDE", string.format("Heat +%.1f at (%d,%d) [%s]", effective, cx, cy, tostring(sourceTag)))
    return effective
end

function HD.getHeatAtWorld(x, y)
    local cx, cy = HD.worldToCell(x, y)
    local key = HD.cellKey(cx, cy)
    local cell = HD.getMap().cells[key]
    return cell and cell.heat or 0
end

function HD.getTopHotspots(limit)
    local map = HD.getMap()
    local list = {}
    for key, cell in pairs(map.cells) do
        if cell.heat >= HD.PRUNE_THRESHOLD then
            local wx, wy = HD.cellCenter(cell.cx, cell.cy)
            list[#list + 1] = {
                key = key,
                cx = cell.cx,
                cy = cell.cy,
                wx = wx,
                wy = wy,
                heat = cell.heat,
                lastSource = cell.lastSource,
                vector = map.vectors[key],
            }
        end
    end
    table.sort(list, function(a, b)
        return a.heat > b.heat
    end)
    local maxN = limit or 10
    if #list > maxN then
        local trimmed = {}
        for i = 1, maxN do
            trimmed[i] = list[i]
        end
        return trimmed
    end
    return list
end

-------------------------------------------------------------------------------
-- Decay, Diffusion & Vector Field Computation
-------------------------------------------------------------------------------
local NEIGHBORS = {
    { dx = 1,  dy = 0 },
    { dx = -1, dy = 0 },
    { dx = 0,  dy = 1 },
    { dx = 0,  dy = -1 },
}

function HD.decayAndDiffuse(deltaMinutes, overrideDecayRate)
    local mins = tonumber(deltaMinutes) or 10
    if mins <= 0 then
        return 0
    end
    local map = HD.getMap()
    local decayRate = overrideDecayRate
    if decayRate == nil then
        decayRate = tonumber(KL.Config.get("HordeDecayRate")) or 0.12
    end
    decayRate = KL.Util.clamp(decayRate, 0.01, 0.85)

    -- Exponential decay over 10-minute blocks plus mild linear floor drain
    local steps = mins / 10.0
    local retention = (1.0 - decayRate) ^ steps
    local additions = {}

    for key, cell in pairs(map.cells) do
        local before = tonumber(cell.heat) or 0
        if before > HD.PRUNE_THRESHOLD then
            local bleed = before * HD.DIFFUSION_RATE * math.min(steps, 1.5)
            local share = bleed * 0.25
            for i = 1, #NEIGHBORS do
                local n = NEIGHBORS[i]
                local nk = HD.cellKey(cell.cx + n.dx, cell.cy + n.dy)
                local entry = additions[nk]
                if not entry then
                    entry = { cx = cell.cx + n.dx, cy = cell.cy + n.dy, add = 0, source = "diffusion" }
                    additions[nk] = entry
                end
                entry.add = entry.add + share
            end
            cell.heat = math.max(0, (before - bleed) * retention)
        else
            cell.heat = 0
        end
    end

    local nowHour = KL.Util.getGameHours()
    for nk, entry in pairs(additions) do
        if entry.add >= HD.PRUNE_THRESHOLD * 0.5 then
            local target = map.cells[nk]
            if not target then
                target = {
                    cx = entry.cx,
                    cy = entry.cy,
                    heat = 0,
                    lastSource = entry.source,
                    lastHour = nowHour,
                }
                map.cells[nk] = target
            end
            target.heat = KL.Util.clamp(target.heat + entry.add, 0, HD.MAX_HEAT)
        end
    end

    -- Prune dead cells
    local activeCount = 0
    for key, cell in pairs(map.cells) do
        if cell.heat < HD.PRUNE_THRESHOLD then
            map.cells[key] = nil
            map.vectors[key] = nil
        else
            activeCount = activeCount + 1
        end
    end

    return activeCount
end

function HD.computeMigrationVectors(overrideWeather)
    local map = HD.getMap()
    local weather = overrideWeather or HD.getWeatherModifiers()
    local vectors = {}
    local windStrength = KL.Util.clamp(tonumber(weather.wind) or 0, 0, 1)
    local windBias = KL.Util.clamp(windStrength * 0.28, 0, 0.28)
    local windRad = math.rad(tonumber(weather.windAngle) or 0)
    local windDx = math.cos(windRad)
    local windDy = math.sin(windRad)
    local driftMult = tonumber(weather.driftMult) or 1.0

    for key, cell in pairs(map.cells) do
        if cell.heat >= HD.PRUNE_THRESHOLD then
            local bestDx, bestDy = 0, 0
            local bestPull = 0
            for dx = -2, 2 do
                for dy = -2, 2 do
                    if not (dx == 0 and dy == 0) then
                        local nk = HD.cellKey(cell.cx + dx, cell.cy + dy)
                        local nCell = map.cells[nk]
                        if nCell and nCell.heat >= HD.MIGRATION_THRESHOLD and nCell.heat > cell.heat then
                            local dist = math.sqrt(dx * dx + dy * dy)
                            local pull = (nCell.heat - cell.heat) / dist
                            if pull > bestPull then
                                bestPull = pull
                                bestDx = dx / dist
                                bestDy = dy / dist
                            end
                        end
                    end
                end
            end

            if bestPull > 0 then
                local vdx = bestDx
                local vdy = bestDy
                if windBias > 0 then
                    vdx = vdx + (windDx * windBias)
                    vdy = vdy + (windDy * windBias)
                    local mag = math.sqrt(vdx * vdx + vdy * vdy)
                    if mag > 0.001 then
                        vdx = vdx / mag
                        vdy = vdy / mag
                    end
                end
                vectors[key] = {
                    dx = KL.Util.round(vdx, 3),
                    dy = KL.Util.round(vdy, 3),
                    strength = KL.Util.round(bestPull * driftMult, 2),
                }
            end
        end
    end

    map.vectors = vectors
    return vectors
end

-------------------------------------------------------------------------------
-- Active Generator Scan & Throttled Migration Execution
-------------------------------------------------------------------------------
function HD.scanActiveGenerators(players)
    if type(players) ~= "table" or #players == 0 or type(getCell) ~= "function" then
        return 0
    end
    if (not KL.State or KL.State._overrideRoot == nil) and type(getTimestampMs) == "function" then
        local okT, nowMs = pcall(getTimestampMs)
        if okT and type(nowMs) == "number" then
            if (nowMs - (HD._lastGenScanMs or 0)) < 5000 then
                return 0
            end
            HD._lastGenScanMs = nowMs
        end
    end
    local okCell, cell = pcall(getCell)
    if not okCell or not cell then
        return 0
    end

    local found = 0
    local seen = {}
    for i = 1, #players do
        local p = players[i]
        if p and type(p.getX) == "function" and type(p.getY) == "function" then
            local okX, rpx = pcall(function() return p:getX() end)
            local okY, rpy = pcall(function() return p:getY() end)
            if okX and okY and type(rpx) == "number" and type(rpy) == "number" then
                local px = math.floor(rpx)
                local py = math.floor(rpy)
                local pz = 0
                if type(p.getZ) == "function" then
                    local okZ, rpz = pcall(function() return p:getZ() end)
                    if okZ and type(rpz) == "number" then
                        pz = math.floor(rpz)
                    end
                end
                for dx = -12, 12 do
                    for dy = -12, 12 do
                        local gx = px + dx
                        local gy = py + dy
                        local tKey = tostring(gx) .. "_" .. tostring(gy) .. "_" .. tostring(pz)
                        if not seen[tKey] then
                            seen[tKey] = true
                            local okSq, sq = pcall(function() return cell:getGridSquare(gx, gy, pz) end)
                            if okSq and sq and type(sq.getGenerator) == "function" then
                                local okG, gen = pcall(function() return sq:getGenerator() end)
                                if okG and gen and type(gen.isActivated) == "function" then
                                    local okOn, isOn = pcall(function() return gen:isActivated() end)
                                    if okOn and isOn then
                                        local heatAmt = 12.0 * HD.getGeneratorBaffleMult(gx, gy)
                                        HD.addHeat(gx, gy, heatAmt, "generator", 1)
                                        found = found + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return found
end

function HD.executeMigrationStep()
    if KL.State and KL.State._overrideRoot ~= nil then
        return 0
    end
    local hotspots = HD.getTopHotspots(5)
    if #hotspots == 0 then
        return 0
    end
    local primary = hotspots[1]
    if primary.heat < HD.MIGRATION_THRESHOLD then
        return 0
    end

    local nowMin = math.floor(KL.Util.getGameHours() * 60)

    -- Throttled enclave notification about high heat in their sector
    if (nowMin - (HD._lastHordeAlertMinute or -999)) >= 5
        and KL.NPCBrain and type(KL.NPCBrain.onHordeAlert) == "function" then
        local secId = KL.Util.getSectorForCoords(primary.wx, primary.wy)
        KL.NPCBrain.onHordeAlert(secId, primary.heat, primary.wx, primary.wy)
        HD._lastHordeAlertMinute = nowMin
    end

    -- Issue a throttled world sound pull toward the hotspot
    local moved = 0
    if (nowMin - HD._lastSoundPullMinute) >= 5 then
        local radius = math.floor(KL.Util.clamp(primary.heat * 1.4, 45, 220))
        local volume = math.floor(KL.Util.clamp(primary.heat * 0.9, 30, 140))
        HD.emitSafeWorldSound(nil, primary.wx, primary.wy, 0, radius, volume)
        HD._lastSoundPullMinute = nowMin
    end

    -- Bounded round-robin steering across loaded zombies for smooth perf at 1,000+ zombies
    if type(getCell) == "function" then
        local okCell, cell = pcall(getCell)
        if okCell and cell ~= nil then
            local okL, zList = KL.Util.safeCall(cell, "getZombieList")
            if okL and zList ~= nil then
                local okSz, total = KL.Util.safeCall(zList, "size")
                if okSz and type(total) == "number" and total > 0 then
                    local startIdx = HD._zombieCursor
                    if startIdx > total then
                        startIdx = 1
                    end
                    local processed = 0
                    while processed < HD.MAX_ZOMBIES_PER_TICK and processed < total do
                        local idx = ((startIdx + processed - 1) % total)
                        local okZ, z = KL.Util.safeCall(zList, "get", idx)
                        if okZ and z ~= nil then
                            local okX, zx = KL.Util.safeCall(z, "getX")
                            local okY, zy = KL.Util.safeCall(z, "getY")
                            if okX and okY and type(zx) == "number" and type(zy) == "number"
                                and KL.Util.hasMethod(z, "pathToLocation") then
                                local dist = KL.Util.dist2D(zx, zy, primary.wx, primary.wy)
                                if dist > 18 and dist < 260 then
                                    local okA, tgt = KL.Util.safeCall(z, "getTarget")
                                    if not (okA and tgt ~= nil) then
                                        local tx = math.floor(zx + ((primary.wx - zx) / dist) * 28)
                                        local ty = math.floor(zy + ((primary.wy - zy) / dist) * 28)
                                        KL.Util.safeCall(z, "pathToLocation", tx, ty, 0)
                                        moved = moved + 1
                                    end
                                end
                            end
                        end
                        processed = processed + 1
                    end
                    HD._zombieCursor = ((startIdx + processed - 1) % total) + 1
                end
            end
        end
    end

    return moved
end

-------------------------------------------------------------------------------
-- Acoustic Decoys & Generator Sound Baffles
-------------------------------------------------------------------------------
function HD.deployDecoy(x, y, durationHours)
    local root = KL.State.getRoot()
    local map = HD.getMap()
    local num = root.nextDecoyNum or 1
    root.nextDecoyNum = num + 1
    local id = "KL_Decoy_" .. tostring(num)
    local dur = tonumber(durationHours) or 6.0
    local decoy = {
        id = id,
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        remainingHours = dur,
        totalHours = dur,
        active = true,
    }
    map.decoys[id] = decoy
    KL.Log.info("HORDE", string.format("Acoustic decoy deployed at (%.0f, %.0f) for %.1fh", decoy.x, decoy.y, dur))
    if KL.Radio then
        local sid = KL.Util.getSectorForCoords(decoy.x, decoy.y)
        KL.Radio.broadcast("DECOY", "Acoustic decoy beacon active - bleeding heat nearby.", sid, { x = decoy.x, y = decoy.y })
    end
    return decoy
end

function HD.tickDecoys(deltaHours)
    local dt = math.max(0, tonumber(deltaHours) or 0)
    local map = HD.getMap()
    local drainedTotal = 0
    for id, d in pairs(map.decoys) do
        if d.active then
            local dcx, dcy = HD.worldToCell(d.x, d.y)
            local dKey = HD.cellKey(dcx, dcy)
            local moved = 0
            for dx = -2, 2 do
                for dy = -2, 2 do
                    if not (dx == 0 and dy == 0) then
                        local nk = HD.cellKey(dcx + dx, dcy + dy)
                        local nCell = map.cells[nk]
                        if nCell and nCell.heat > 1.0 then
                            local siphon = nCell.heat * 0.35
                            nCell.heat = math.max(0, nCell.heat - siphon)
                            moved = moved + siphon
                        end
                    end
                end
            end
            if moved > 0 then
                local target = map.cells[dKey]
                if not target then
                    target = { cx = dcx, cy = dcy, heat = 0, lastSource = "acoustic_decoy", lastHour = KL.Util.getGameHours() }
                    map.cells[dKey] = target
                end
                target.heat = KL.Util.clamp(target.heat + moved, 0, HD.MAX_HEAT)
                target.lastSource = "acoustic_decoy"
                drainedTotal = drainedTotal + moved
            end
            HD.emitSafeWorldSound(nil, d.x, d.y, 0, 120, 85)
            d.remainingHours = (d.remainingHours or 0) - dt
            if d.remainingHours <= 0 then
                map.decoys[id] = nil
                KL.Log.info("HORDE", "Acoustic decoy battery depleted: " .. id)
            end
        end
    end
    return drainedTotal
end

function HD.registerGeneratorBaffle(x, y)
    local map = HD.getMap()
    local bx = math.floor(tonumber(x) or 0)
    local by = math.floor(tonumber(y) or 0)
    local key = tostring(bx) .. "_" .. tostring(by)
    map.baffles[key] = { x = bx, y = by, mult = HD.BAFFLE_HEAT_MULT }
    KL.Log.info("HORDE", string.format("Generator baffle installed at (%d, %d) (-40%% heat)", bx, by))
    return map.baffles[key]
end

function HD.getGeneratorBaffleMult(x, y)
    local map = HD.getMap()
    local bestMult = 1.0
    for _, b in pairs(map.baffles) do
        if type(b) == "table" and KL.Util.dist2D(x, y, b.x, b.y) <= 4.0 then
            local m = tonumber(b.mult) or HD.BAFFLE_HEAT_MULT
            if m > 0 and m < bestMult then
                bestMult = m
            end
        end
    end
    return bestMult
end

function HD.isGeneratorBaffled(x, y)
    return HD.getGeneratorBaffleMult(x, y) < 1.0
end

-------------------------------------------------------------------------------
-- Dead-Zone / Burnout Mechanic
-------------------------------------------------------------------------------
local function getSectorMaxHeat(sectorId)
    if not KL.Infrastructure then
        return 0, nil
    end
    local sec = KL.Infrastructure.getSector(sectorId)
    if not sec or not sec.bounds then
        return 0, nil
    end
    local b = sec.bounds
    local map = HD.getMap()
    local maxH = 0
    local bestCell = nil
    for _, cell in pairs(map.cells) do
        local wx, wy = HD.cellCenter(cell.cx, cell.cy)
        local inSector = (wx >= b.x1 and wx <= b.x2 and wy >= b.y1 and wy <= b.y2)
        if not inSector and KL.Util and type(KL.Util.getSectorForCoords) == "function" then
            inSector = (KL.Util.getSectorForCoords(wx, wy) == sectorId)
        end
        if inSector then
            if cell.heat > maxH then
                maxH = cell.heat
                bestCell = { wx = wx, wy = wy, cx = cell.cx, cy = cell.cy }
            end
        end
    end
    return maxH, bestCell
end

function HD.getSectorBurnout(sectorId)
    local map = HD.getMap()
    if not map.sectorBurnout[sectorId] then
        map.sectorBurnout[sectorId] = {
            sustainedPeakHours = 0,
            deadZoneHoursRemaining = 0,
        }
    end
    return map.sectorBurnout[sectorId]
end

function HD.isSectorInDeadZone(sectorId)
    local map = HD.getMap()
    local bo = map.sectorBurnout[sectorId]
    return bo ~= nil and (bo.deadZoneHoursRemaining or 0) > 0
end

function HD.recordSectorCleared(sectorId, reason)
    local days = tonumber(KL.Config.get("DeadZoneDays")) or 3
    local bo = HD.getSectorBurnout(sectorId)
    bo.sustainedPeakHours = 0
    bo.deadZoneHoursRemaining = days * 24
    if KL.Milestones then
        KL.Milestones.increment("deadZonesEarned", 1)
    end
    if KL.Radio then
        local sec = KL.Infrastructure and KL.Infrastructure.getSector(sectorId)
        local name = sec and sec.name or sectorId
        KL.Radio.broadcast("HORDE", string.format("%s streets burned quiet (%s). Reduced horde pressure for %d days.",
            name, tostring(reason or "cleared"), days), sectorId, nil)
    end
    KL.Log.info("HORDE", string.format("Dead-zone calm earned in %s for %d days", sectorId, days))
    return bo
end

function HD.tickSectorBurnout(deltaHours)
    if not KL.Infrastructure then
        return 0
    end
    local dt = math.max(0, tonumber(deltaHours) or 0)
    local earned = 0
    for sid in pairs(KL.Infrastructure.getSectors()) do
        local bo = HD.getSectorBurnout(sid)
        if bo.deadZoneHoursRemaining > 0 then
            bo.deadZoneHoursRemaining = math.max(0, bo.deadZoneHoursRemaining - dt)
        else
            local maxH = getSectorMaxHeat(sid)
            if maxH >= HD.BURNOUT_PEAK_THRESHOLD then
                bo.sustainedPeakHours = bo.sustainedPeakHours + dt
            elseif maxH <= HD.BURNOUT_CLEAR_THRESHOLD and bo.sustainedPeakHours >= HD.BURNOUT_REQUIRED_HOURS then
                HD.recordSectorCleared(sid, "burnout_cleared")
                earned = earned + 1
            end
        end
    end
    return earned
end

-------------------------------------------------------------------------------
-- Escalating Migration Waves with Telegraphing
-------------------------------------------------------------------------------
function HD.getActiveWaves()
    local map = HD.getMap()
    local out = {}
    for _, w in pairs(map.waves) do
        out[#out + 1] = w
    end
    return out
end

function HD.hasWaveForSector(sectorId)
    local map = HD.getMap()
    for _, w in pairs(map.waves) do
        if w.sectorId == sectorId then
            return w
        end
    end
    return nil
end

function HD.tickMigrationWaves(deltaHours)
    if not KL.Infrastructure then
        return 0
    end
    local dt = math.max(0, tonumber(deltaHours) or 0)
    local root = KL.State.getRoot()
    local map = HD.getMap()
    local transitioned = 0

    for wid, w in pairs(map.waves) do
        w.remainingHours = (w.remainingHours or 0) - dt
        if w.remainingHours <= 0 then
            if w.phase == "TELEGRAPH" then
                w.phase = "ACTIVE"
                w.remainingHours = HD.WAVE_ACTIVE_HOURS
                w.kills = tonumber(w.kills) or 0
                transitioned = transitioned + 1
                if KL.Radio then
                    KL.Radio.broadcast("WAVE", string.format("Migration wave hitting %s! Heavy movement reported.",
                        w.sectorName), w.sectorId, { x = w.x, y = w.y })
                end
                HD.executeMigrationStep()
            else
                map.waves[wid] = nil
                transitioned = transitioned + 1
                if KL.Milestones then
                    KL.Milestones.increment("wavesSurvived", 1)
                end
                if KL.Radio then
                    KL.Radio.broadcast("WAVE", string.format("Migration wave in %s has dispersed.",
                        w.sectorName), w.sectorId, { x = w.x, y = w.y })
                end
            end
        end
    end

    for sid, sec in pairs(KL.Infrastructure.getSectors()) do
        if not HD.isSectorInDeadZone(sid) and not HD.hasWaveForSector(sid) then
            local maxH, bestCell = getSectorMaxHeat(sid)
            if maxH >= HD.WAVE_THRESHOLD and bestCell then
                local num = root.nextWaveNum or 1
                root.nextWaveNum = num + 1
                local wid = "KL_Wave_" .. tostring(num)
                map.waves[wid] = {
                    id = wid,
                    sectorId = sid,
                    sectorName = sec.name,
                    phase = "TELEGRAPH",
                    remainingHours = HD.WAVE_TELEGRAPH_HOURS,
                    peakHeat = maxH,
                    kills = 0,
                    x = bestCell.wx,
                    y = bestCell.wy,
                }
                transitioned = transitioned + 1
                if KL.Radio then
                    KL.Radio.broadcast("WAVE", string.format("Radio static & distant moans drifting toward %s (~%.1fh warning).",
                        sec.name, HD.WAVE_TELEGRAPH_HOURS), sid, { x = bestCell.wx, y = bestCell.wy })
                end
                KL.Log.warn("HORDE", string.format("Migration wave telegraphing in %s (heat=%.0f)", sec.name, maxH))
            end
        end
    end

    return transitioned
end

function HD.onZombieKilled(zombie)
    if not zombie then
        return false, "no_zombie"
    end
    if type(zombie.getModData) == "function" then
        local okMd, md = pcall(function() return zombie:getModData() end)
        if okMd and type(md) == "table" and md.KL_IsSurvivor == true then
            return false, "survivor_ignored"
        end
    end
    if type(zombie.getX) ~= "function" or type(zombie.getY) ~= "function" then
        return false, "no_coords"
    end
    local okX, x = pcall(function() return zombie:getX() end)
    local okY, y = pcall(function() return zombie:getY() end)
    if not okX or not okY or type(x) ~= "number" or type(y) ~= "number" then
        return false, "bad_coords"
    end

    local map = HD.getMap()
    local cx, cy = HD.worldToCell(x, y)
    local key = HD.cellKey(cx, cy)
    local cell = map.cells[key]
    if cell then
        cell.heat = math.max(0, (tonumber(cell.heat) or 0) - 1.5)
        if cell.heat < HD.PRUNE_THRESHOLD then
            map.cells[key] = nil
            map.vectors[key] = nil
        end
    end

    local sid = KL.Util.getSectorForCoords(x, y)
    if sid then
        local wave = HD.hasWaveForSector(sid)
        if wave and wave.phase == "ACTIVE" then
            wave.kills = (tonumber(wave.kills) or 0) + 1
            if wave.kills >= HD.WAVE_CLEAR_KILLS then
                local killsDone = wave.kills
                local wName = wave.sectorName or sid
                map.waves[wave.id] = nil
                if KL.Milestones then
                    KL.Milestones.increment("wavesSurvived", 1)
                end
                HD.recordSectorCleared(sid, "wave_defended")
                KL.Log.info("HORDE", string.format("Wave defended in %s (%d kills) - Dead-Zone calm earned.",
                    tostring(wName), killsDone))
                return true, "wave_defended", killsDone
            end
            return true, "wave_progress", wave.kills
        end
    end
    return true, "heat_trimmed", 0
end

function HD.getWaveSummary()
    local map = HD.getMap()
    local lines = {}
    local ids = KL.Util.sortedKeys(map.waves)
    for i = 1, #ids do
        local w = map.waves[ids[i]]
        if w then
            local rem = math.max(0, tonumber(w.remainingHours) or 0)
            local name = tostring(w.sectorName or w.sectorId or "Unknown")
            if w.phase == "ACTIVE" then
                local kills = tonumber(w.kills) or 0
                lines[#lines + 1] = string.format("%s: WAVE ACTIVE (%.1fh left, %d/%d cleared)",
                    name, rem, kills, HD.WAVE_CLEAR_KILLS)
            else
                lines[#lines + 1] = string.format("%s: WAVE INBOUND (~%.1fh warning)",
                    name, rem)
            end
        end
    end
    if #lines == 0 then
        lines[#lines + 1] = "No active migration waves."
    end
    return lines
end

function HD.triggerSignalFlare(x, y)
    local fx = tonumber(x) or 0
    local fy = tonumber(y) or 0
    local added = HD.addHeat(fx, fy, 65, "signal_flare", 1)
    HD.computeMigrationVectors()
    HD.emitSafeWorldSound(nil, fx, fy, 0, 140, 100)
    local sid = KL.Util.getSectorForCoords(fx, fy)
    if KL.Radio then
        local sec = sid and KL.Infrastructure and KL.Infrastructure.getSector(sid) or nil
        local label = sec and sec.name or "the perimeter"
        KL.Radio.broadcast("FLARE", string.format("Signal flare fired near %s - brief horde pull active.", label),
            sid, { x = fx, y = fy })
    end
    KL.Log.info("HORDE", string.format("Signal flare triggered at (%.0f, %.0f) (+%.1f heat)", fx, fy, added))
    return true, { x = fx, y = fy, heatAdded = added, sectorId = sid }
end

function HD.getSectorThreatBand(sectorId)
    if HD.isSectorInDeadZone(sectorId) then
        return "DEAD-ZONE CALM"
    end
    local wave = HD.hasWaveForSector(sectorId)
    if wave then
        return (wave.phase == "ACTIVE") and "WAVE ACTIVE" or "WAVE INBOUND"
    end
    local maxH = getSectorMaxHeat(sectorId)
    if maxH >= HD.WAVE_THRESHOLD * 0.75 then
        return "HIGH ACTIVITY"
    elseif maxH >= HD.MIGRATION_THRESHOLD then
        return "ELEVATED"
    end
    return "QUIET"
end

function HD.triggerHordeDrift(x, y, intensity)
    local amt = tonumber(intensity) or 140
    local tx = tonumber(x) or 0
    local ty = tonumber(y) or 0
    HD.addHeat(tx, ty, amt, "debug_drift", 2)
    HD.computeMigrationVectors()
    local moved = HD.executeMigrationStep()
    local map = HD.getMap()
    local cx, cy = HD.worldToCell(tx, ty)
    map.lastDrift = {
        x = tx,
        y = ty,
        cx = cx,
        cy = cy,
        intensity = amt,
        moved = moved,
        hour = KL.Util.getGameHours(),
    }
    KL.Log.info("HORDE", string.format("Triggered horde drift at (%.0f, %.0f) intensity=%.0f moved=%d", tx, ty, amt, moved))
    KL.State.transmit()
    return true, map.lastDrift
end

function HD.snapshotRuntimeState()
    local snap = {
        suppressedSounds = HD._suppressedSounds,
        soundNowOverride = HD._soundNowOverride,
        zombieCursor = HD._zombieCursor,
        lastSoundPullMinute = HD._lastSoundPullMinute,
        lastHordeAlertMinute = HD._lastHordeAlertMinute,
        lastGenScanMs = HD._lastGenScanMs,
    }
    HD._suppressedSounds = {}
    HD._soundNowOverride = nil
    HD._zombieCursor = 1
    HD._lastSoundPullMinute = -999
    HD._lastHordeAlertMinute = -999
    HD._lastGenScanMs = 0
    return snap
end

function HD.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    HD._suppressedSounds = (type(snap.suppressedSounds) == "table") and snap.suppressedSounds or {}
    HD._soundNowOverride = snap.soundNowOverride
    HD._zombieCursor = tonumber(snap.zombieCursor) or 1
    HD._lastSoundPullMinute = tonumber(snap.lastSoundPullMinute) or -999
    HD._lastHordeAlertMinute = tonumber(snap.lastHordeAlertMinute) or -999
    HD._lastGenScanMs = tonumber(snap.lastGenScanMs) or 0
end

function HD.tick(deltaMinutes, players)
    local dtHours = (tonumber(deltaMinutes) or 10) / 60.0
    HD.scanActiveGenerators(players)
    HD.tickDecoys(dtHours)
    HD.decayAndDiffuse(deltaMinutes)
    HD.computeMigrationVectors()
    HD.tickMigrationWaves(dtHours)
    HD.tickSectorBurnout(dtHours)
    return HD.executeMigrationStep()
end

return HD
