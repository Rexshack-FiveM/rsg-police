-- Cuffs, leading somebody along, and putting them in a vehicle. The server keeps the list of who is cuffed; the client of the suspect
-- plays the animation and blocks the controls.
local core, guarded, fail, notify = P.core, P.guarded, P.fail, P.notify
local cuffed = {}   -- [suspect] = { by = officer, at = os.time() }
local trying = {}   -- [officer] = { target, ms }
local escorts = {}  -- [officer] = suspect

function P.isCuffed(src) return cuffed[src] ~= nil end
exports('IsCuffed', function(src) return cuffed[tonumber(src)] ~= nil end)

local function inVehicle(src) return GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 end

local function release(officer)
    local target = escorts[officer]
    escorts[officer] = nil
    if target then
        TriggerClientEvent('rsg-police:client:escort', target, nil)
        TriggerClientEvent('rsg-police:client:escorting', officer, nil)
    end
end
P.dropEscort = release

local function releaseOf(target)
    for officer, t in pairs(escorts) do if t == target then release(officer) end end
end

function P.uncuff(target)
    if not cuffed[target] then return end
    cuffed[target] = nil
    releaseOf(target)
    if GetPlayerName(target) then
        Player(target).state:set('rsg_cuffed', nil, true)
        TriggerClientEvent('rsg-police:client:cuffed', target, false)
    end
end

-- The officer and the player they want to do something with. need: 'cuffed' or 'free'.
local function pair(src, id, dist, need)
    if not P.available(src) then return nil, 'err_not_on_duty' end
    local target = P.target(src, id)
    local gap = target and P.gap(src, target)
    if not gap or gap > dist + 1.5 then return nil, 'err_nobody' end
    if need == 'cuffed' and not cuffed[target] then return nil, 'err_not_cuffed' end
    if need == 'free' and cuffed[target] then return nil, 'err_cuffed' end
    return target
end

guarded('cuffStart', function(src, id)
    local target, err = pair(src, id, Config.Cuffs.distance, 'free')
    if not target then return fail(err) end
    if core:IsDead(target) ~= false then return fail('err_down') end
    if P.duty[target] then return fail('err_officer') end
    if inVehicle(src) or inVehicle(target) then return fail('err_in_vehicle') end
    trying[src] = { target = target, ms = GetGameTimer() }
    notify(target, 'being_cuffed', 'warn')
    return { ok = true }
end)

guarded('cuffFinish', function(src, id)
    local t = trying[src]
    trying[src] = nil
    local target, err = pair(src, id, Config.Cuffs.distance, 'free')
    if not target then return fail(err == 'err_nobody' and 'err_got_away' or err) end
    local took = t and GetGameTimer() - t.ms or 0
    if not t or t.target ~= target or took < Config.Cuffs.seconds * 1000 - 500 or took > Config.Cuffs.seconds * 1000 + 5000 then return fail('err_generic') end
    if core:IsDead(target) ~= false or inVehicle(target) or P.duty[target] then return fail('err_got_away') end
    cuffed[target] = { by = src, at = os.time() }
    Player(target).state:set('rsg_cuffed', true, true)
    TriggerClientEvent('rsg-police:client:cuffed', target, true)
    if GetResourceState('rsg-inventory') == 'started' then exports['rsg-inventory']:CloseInventory(target) end
    notify(target, 'you_cuffed', 'warn')
    P.log(Config.LogCuffs, 'cuff', { src = src, target = target, title = 'Player cuffed', level = 'info' })
    return { ok = true }
end)

guarded('uncuff', function(src, id)
    local target, err = pair(src, id, Config.Cuffs.distance, 'cuffed')
    if not target then return fail(err) end
    P.uncuff(target)
    notify(target, 'you_uncuffed', 'success')
    return { ok = true }
end)

guarded('escort', function(src, id)
    if escorts[src] then release(src) return { ok = true } end
    local target, err = pair(src, id, Config.Cuffs.distance, 'cuffed')
    if not target then return fail(err) end
    if core:IsDead(target) ~= false then return fail('err_down') end
    if inVehicle(src) or inVehicle(target) then return fail('err_in_vehicle') end
    releaseOf(target)
    escorts[src] = target
    TriggerClientEvent('rsg-police:client:escort', target, src)
    TriggerClientEvent('rsg-police:client:escorting', src, target)
    return { ok = true }
end)

local function nearVehicle(src, net)
    local veh, pos = P.entity(net, 2), P.pos(src)
    return veh and pos and #(GetEntityCoords(veh) - pos) <= Config.VehicleDistance + 3.0 and veh or nil
end

guarded('putIn', function(src, id, net)
    local target, err = pair(src, id, Config.VehicleDistance, 'cuffed')
    if not target then return fail(err) end
    if core:IsDead(target) ~= false then return fail('err_down') end
    if inVehicle(target) then return fail('err_in_vehicle') end
    local veh = nearVehicle(src, net)
    if not veh then return fail('err_vehicle') end
    releaseOf(target)
    TriggerClientEvent('rsg-police:client:seat', target, net)
    for _ = 1, 15 do -- the suspect's own game finds the free seat
        Wait(200)
        if GetVehiclePedIsIn(GetPlayerPed(target), false) == veh then return { ok = true } end
    end
    return fail('err_seat')
end)

guarded('takeOut', function(src, id)
    local target, err = pair(src, id, Config.VehicleDistance, 'cuffed')
    if not target then return fail(err) end
    if inVehicle(src) or not inVehicle(target) then return fail('err_vehicle') end
    TriggerClientEvent('rsg-police:client:unseat', target)
    return { ok = true }
end)

CreateThread(function()
    while true do
        Wait(1000)
        for officer, target in pairs(escorts) do
            local gap = GetPlayerName(target) and P.gap(officer, target)
            if not P.available(officer) or not cuffed[target] or not gap or gap > 15.0 or inVehicle(officer) or core:IsDead(target) ~= false then release(officer) end
        end
        local now = os.time()
        for target, c in pairs(cuffed) do
            if now - c.at > Config.Cuffs.maxMinutes * 60 then P.uncuff(target) end
        end
    end
end)

-- With their hands behind their back nobody reaches for their pockets.
local function hookInventory()
    if GetResourceState('rsg-inventory') ~= 'started' then return end
    for _, event in ipairs({ 'openInventory', 'swapItems', 'usingItem', 'buyItem', 'craftItem' }) do
        P.try(function()
            exports['rsg-inventory']:RegisterHook(event, function(d) if d and cuffed[d.source] then return false end end)
        end)
    end
end
AddEventHandler('onResourceStart', function(res)
    if res == GetCurrentResourceName() then hookInventory()
    elseif res == 'rsg-inventory' then SetTimeout(2000, hookInventory) end
end)

function P.custodyGone(src)
    release(src)
    trying[src] = nil
    if cuffed[src] then
        P.log(Config.LogCuffs, 'cuff_left', { src = src, title = 'Player left while cuffed', level = 'warn' })
        P.uncuff(src)
    end
end

---------------------------------------------------------------- impounding
guarded('impound', function(src, net)
    if not P.available(src) then return fail('err_not_on_duty') end
    local _, grade = P.working(src)
    if grade < Config.ImpoundGrade then return fail('err_grade') end
    if inVehicle(src) then return fail('err_in_vehicle') end
    if GetResourceState('rsg-garages') ~= 'started' or GetResourceState('rsg-dealership') ~= 'started' then return fail('err_no_lot') end
    local veh, pos = P.entity(net, 2), P.pos(src)
    if not veh or not pos or GetEntityRoutingBucket(veh) ~= GetPlayerRoutingBucket(src) or #(GetEntityCoords(veh) - pos) > Config.VehicleDistance + 3.0 then return fail('err_vehicle') end
    local plate, label = exports['rsg-dealership']:ImpoundCar(net, 'police')
    if not plate then return fail(label == 'err_occupied' and 'err_vehicle_used' or label == 'err_vehicle' and 'err_impound' or 'err_generic') end
    notify(src, 'impounded', 'success', 'car', label, plate)
    P.log(Config.LogImpound, 'impound', { src = src, title = 'Car impounded', level = 'info', fields = { { name = 'Car', value = label }, { name = 'Plate', value = plate } } })
    return { ok = true }
end)
