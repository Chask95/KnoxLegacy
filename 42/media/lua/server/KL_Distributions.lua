-- KL_Distributions.lua
-- Additive-only loot injection into vanilla ProceduralDistributions containers.

local KL_LOOT_ENTRIES = {
    CrateElectronics = {
        { item = "KnoxLegacy.KL_GridControlRelay",        weight = 2.0 },
        { item = "KnoxLegacy.KL_VoltageRegulator",        weight = 1.2 },
        { item = "KnoxLegacy.KL_EnclaveRadioTransceiver", weight = 0.8 },
        { item = "KnoxLegacy.KL_SubstationSchematic",     weight = 0.9 },
        { item = "KnoxLegacy.KL_BreakerFusePack",         weight = 1.6 },
        { item = "KnoxLegacy.KL_BaseJunctionBox",         weight = 0.4 },
        { item = "KnoxLegacy.KL_PerimeterAlarmKit",       weight = 0.5 },
        { item = "KnoxLegacy.KL_SupplyDropBeacon",        weight = 0.45 },
        { item = "KnoxLegacy.KL_CompoundBlueprint",       weight = 0.5 },
        { item = "KnoxLegacy.KL_AutoTurretKit",           weight = 0.25 },
    },
    ElectronicStoreMisc = {
        { item = "KnoxLegacy.KL_GridControlRelay",        weight = 2.2 },
        { item = "KnoxLegacy.KL_VoltageRegulator",        weight = 1.4 },
        { item = "KnoxLegacy.KL_EnclaveRadioTransceiver", weight = 1.0 },
        { item = "KnoxLegacy.KL_AcousticDecoyBeacon",     weight = 0.7 },
        { item = "KnoxLegacy.KL_BreakerFusePack",         weight = 1.8 },
        { item = "KnoxLegacy.KL_PerimeterAlarmKit",       weight = 0.55 },
        { item = "KnoxLegacy.KL_SupplyDropBeacon",        weight = 0.5 },
    },
    CrateMechanics = {
        { item = "KnoxLegacy.KL_IndustrialPumpSeal",      weight = 2.2 },
        { item = "KnoxLegacy.KL_IndustrialPipeClamp",     weight = 2.5 },
        { item = "KnoxLegacy.KL_PressureGaugeAssembly",   weight = 1.5 },
        { item = "KnoxLegacy.KL_PumpStationManual",       weight = 0.8 },
    },
    GarageTools = {
        { item = "KnoxLegacy.KL_IndustrialPumpSeal",      weight = 1.5 },
        { item = "KnoxLegacy.KL_IndustrialPipeClamp",     weight = 1.8 },
        { item = "KnoxLegacy.KL_ReinforcedConduit",       weight = 1.2 },
        { item = "KnoxLegacy.KL_GeneratorBaffleKit",      weight = 0.6 },
        { item = "KnoxLegacy.KL_FuelBypassKit",           weight = 0.8 },
        { item = "KnoxLegacy.KL_SignalFlarePack",         weight = 1.2 },
        { item = "KnoxLegacy.KL_FloodlightTowerKit",      weight = 0.4 },
    },
    CrateMetalwork = {
        { item = "KnoxLegacy.KL_ReinforcedConduit",       weight = 2.0 },
        { item = "KnoxLegacy.KL_HighPressureImpeller",    weight = 0.9 },
        { item = "KnoxLegacy.KL_IndustrialPipeClamp",     weight = 2.0 },
        { item = "KnoxLegacy.KL_FloodlightTowerKit",      weight = 0.45 },
    },
    ToolStoreTools = {
        { item = "KnoxLegacy.KL_ReinforcedConduit",       weight = 1.5 },
        { item = "KnoxLegacy.KL_PressureGaugeAssembly",   weight = 1.2 },
        { item = "KnoxLegacy.KL_IndustrialPumpSeal",      weight = 1.5 },
        { item = "KnoxLegacy.KL_FloodlightTowerKit",      weight = 0.35 },
    },
    CrateTools = {
        { item = "KnoxLegacy.KL_HeavyDutyTransformer",    weight = 0.35 },
        { item = "KnoxLegacy.KL_WaterFiltrationCore",     weight = 0.9 },
        { item = "KnoxLegacy.KL_HighPressureImpeller",    weight = 0.6 },
        { item = "KnoxLegacy.KL_GeneratorBaffleKit",      weight = 0.5 },
        { item = "KnoxLegacy.KL_AcousticDecoyBeacon",     weight = 0.4 },
        { item = "KnoxLegacy.KL_FuelBypassKit",           weight = 0.6 },
        { item = "KnoxLegacy.KL_SignalFlarePack",         weight = 0.9 },
        { item = "KnoxLegacy.KL_BaseJunctionBox",         weight = 0.3 },
        { item = "KnoxLegacy.KL_FloodlightTowerKit",      weight = 0.35 },
        { item = "KnoxLegacy.KL_AutoTurretKit",           weight = 0.2 },
        { item = "KnoxLegacy.KL_WaterPurifierUnit",       weight = 0.3 },
    },
    ElectricianTools = {
        { item = "KnoxLegacy.KL_GridControlRelay",        weight = 1.8 },
        { item = "KnoxLegacy.KL_VoltageRegulator",        weight = 1.1 },
        { item = "KnoxLegacy.KL_BreakerFusePack",         weight = 1.6 },
        { item = "KnoxLegacy.KL_SubstationSchematic",     weight = 0.7 },
        { item = "KnoxLegacy.KL_BaseJunctionBox",         weight = 0.45 },
        { item = "KnoxLegacy.KL_PerimeterAlarmKit",       weight = 0.4 },
        { item = "KnoxLegacy.KL_CompoundBlueprint",       weight = 0.5 },
    },
    MetalShopTools = {
        { item = "KnoxLegacy.KL_ReinforcedConduit",       weight = 1.6 },
        { item = "KnoxLegacy.KL_HighPressureImpeller",    weight = 0.8 },
        { item = "KnoxLegacy.KL_IndustrialPipeClamp",     weight = 1.8 },
        { item = "KnoxLegacy.KL_CompoundBlueprint",       weight = 0.4 },
        { item = "KnoxLegacy.KL_AutoTurretKit",           weight = 0.25 },
    },
    PlumbingSupplies = {
        { item = "KnoxLegacy.KL_IndustrialPumpSeal",      weight = 2.6 },
        { item = "KnoxLegacy.KL_WaterFiltrationCore",     weight = 1.6 },
        { item = "KnoxLegacy.KL_PressureGaugeAssembly",   weight = 1.8 },
        { item = "KnoxLegacy.KL_IndustrialPipeClamp",     weight = 2.2 },
        { item = "KnoxLegacy.KL_WaterPurifierUnit",       weight = 0.45 },
    },
    BookstoreMisc = {
        { item = "KnoxLegacy.KL_SubstationSchematic",     weight = 0.45 },
        { item = "KnoxLegacy.KL_PumpStationManual",       weight = 0.45 },
        { item = "KnoxLegacy.KL_CompoundBlueprint",       weight = 0.35 },
    },
}

local function hasItemEntry(items, itemType)
    for j = 1, #items, 2 do
        if items[j] == itemType then
            return true
        end
    end
    return false
end

local function injectLootTables()
    if type(ProceduralDistributions) ~= "table" or type(ProceduralDistributions.list) ~= "table" then
        return
    end
    local lists = ProceduralDistributions.list
    for distName, entries in pairs(KL_LOOT_ENTRIES) do
        local dist = lists[distName]
        if type(dist) == "table" and type(dist.items) == "table" then
            for i = 1, #entries do
                local e = entries[i]
                if e and type(e.item) == "string" and type(e.weight) == "number"
                    and not hasItemEntry(dist.items, e.item) then
                    table.insert(dist.items, e.item)
                    table.insert(dist.items, e.weight)
                end
            end
        end
    end
end

if type(Events) == "table" and Events.OnPostDistributionMerge
    and type(Events.OnPostDistributionMerge.Add) == "function" then
    Events.OnPostDistributionMerge.Add(function()
        pcall(injectLootTables)
    end)
end
