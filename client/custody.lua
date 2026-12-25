-- Both sides of an arrest: what an officer does to another player, what a cuffed player's own game does, and prison.
local cuffed, escortedBy, seating = false, nil, 0
local escorting -- server id of the player this officer is leading
local acting = false
local IDLE = { dict = 'mp_arresting', clip = 'idle' }

---------------------------------------------------------------- the officer
local function serverIdOf(ped)
    if not ped or ped == 0 or not IsPedAPlayer(ped) then return end
    local p = NetworkGetPlayerIndexFromPed(ped)
    if p and p ~= -1 then return GetPlayerServerId(p) end
end

local function pedOf(id)
    local p = GetPlayerFromServerId(id)
    local ped = p ~= -1 and GetPlayerPed(p) or 0
    return ped ~= 0 and DoesEntityExist(ped) and ped or nil
end

local function isCuffed(id) return Player(id).state.rsg_cuffed == true end

local function nearest(dist, test)
    local me, pos, best = PlayerId(), GetEntityCoords(PlayerPedId()), nil
    for _, p in ipairs(GetActivePlayers()) do
        if p ~= me then
            local id = GetPlayerServerId(p)
            local gap = #(pos - GetEntityCoords(GetPlayerPed(p)))
            if gap <= dist and (not test or test(id)) then best, dist = id, gap end
        end
    end
    return best
end

local function nearestVehicle()
    local pos, best, dist = GetEntityCoords(PlayerPedId()), nil, Config.VehicleDistance
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        local gap = #(pos - GetEntityCoords(veh))
        if gap <= dist and NetworkGetEntityIsNetworked(veh) then best, dist = veh, gap end
    end
    return best
end
P.nearestVehicle = nearestVehicle

-- One action at a time, only on duty.
local function act(fn, ...)
    if acting or not P.state or IsEntityDead(PlayerPedId()) then return end
    acting = true
    local ok, err = pcall(fn, ...)
    acting = false
    if not ok then print(('[rsg-police] %s'):format(err)) end
end

-- The movement of putting cuffs on. True when nothing interrupted it. follow: the ped that has to stay within reach.
function P.cuffMotion(follow)
    local ped, limit = PlayerPedId(), GetGameTimer() + Config.Cuffs.seconds * 1000
    TaskTurnPedToFaceEntity(ped, follow, 500)
    Wait(300)
    if P.loadAnim('mp_arrest_paired') then TaskPlayAnim(ped, 'mp_arrest_paired', 'cop_p2_back_right', 8.0, -8.0, Config.Cuffs.seconds * 1000, 49, 0.0, false, false, false) end
    local ok = true
    while GetGameTimer() < limit do
        Wait(50)
        if IsEntityDead(ped) or IsPedRagdoll(ped) or not DoesEntityExist(follow) or #(GetEntityCoords(ped) - GetEntityCoords(follow)) > Config.Cuffs.distance + 1.0 then ok = false break end
    end
    StopAnimTask(ped, 'mp_arrest_paired', 'cop_p2_back_right', 2.0)
    return ok
end

local function cuff(id)
    if isCuffed(id) then return P.request('uncuff', id) end
    local target = pedOf(id)
    if not target or not P.request('cuffStart', id) then return end
    if P.cuffMotion(target) then P.request('cuffFinish', id) else P.notify('err_got_away', 'warn') end
end

local function escort(id) P.request('escort', id) end

local function putIn(veh)
    local id = escorting or nearest(Config.VehicleDistance, function(p) return isCuffed(p) and not IsPedInAnyVehicle(pedOf(p) or 0, false) end)
    veh = veh or nearestVehicle()
    if not id then return P.notify('err_nobody', 'warn') end
    if not veh then return P.notify('err_vehicle', 'warn') end
    P.request('putIn', id, NetworkGetNetworkIdFromEntity(veh))
end

-- The first cuffed player in a vehicle.
local function cuffedIn(veh)
    for seat = -1, GetVehicleModelNumberOfSeats(GetEntityModel(veh)) - 2 do
        local id = serverIdOf(GetPedInVehicleSeat(veh, seat))
        if id and isCuffed(id) then return id end
    end
end

local function takeOut(veh)
    veh = veh or nearestVehicle()
    local id = veh and cuffedIn(veh)
    if not id then return P.notify('err_nobody', 'warn') end
    P.request('takeOut', id)
end

-- An empty car of a player goes to the impound lot of rsg-garages.
local function isPlayerCar(veh) return Entity(veh).state.rsg_owner ~= nil end
local function canImpound(veh) return GetResourceState('rsg-garages') == 'started' and isPlayerCar(veh) and GetVehicleNumberOfPassengers(veh) == 0 and IsVehicleSeatFree(veh, -1) end
local function impound(veh)
    veh = veh or nearestVehicle()
    if not veh or not isPlayerCar(veh) then return P.notify('err_impound', 'warn') end
    P.request('impound', NetworkGetNetworkIdFromEntity(veh))
end

RegisterNetEvent('rsg-police:client:escorting', function(id) escorting = id end)

function P.registerActions()
    local t, D = exports['rsg-target'], Config.Cuffs.distance + 0.5
    local function onFoot(ent) return P.state ~= nil and not IsPedInAnyVehicle(ent, false) end
    t:addGlobalPlayer({
        { name = 'police_cuff', label = L('target_cuff'), icon = 'fa-solid fa-handcuffs', distance = D,
            canInteract = function(ent) local id = onFoot(ent) and serverIdOf(ent) return id and not isCuffed(id) or false end, onSelect = function(d) act(cuff, serverIdOf(d.entity)) end },
        { name = 'police_uncuff', label = L('target_uncuff'), icon = 'fa-solid fa-lock-open', distance = D,
            canInteract = function(ent) local id = onFoot(ent) and serverIdOf(ent) return id and isCuffed(id) or false end, onSelect = function(d) act(cuff, serverIdOf(d.entity)) end },
        { name = 'police_escort', label = L('target_escort'), icon = 'fa-solid fa-people-arrows', distance = D,
            canInteract = function(ent) local id = onFoot(ent) and serverIdOf(ent) return id and isCuffed(id) or false end, onSelect = function(d) act(escort, serverIdOf(d.entity)) end },
        { name = 'police_charge', label = L('target_charge'), icon = 'fa-solid fa-file-invoice-dollar', distance = Config.ChargeDistance,
            canInteract = function() return P.state ~= nil end, onSelect = function(d) local id = serverIdOf(d.entity) Wait(50) P.openTablet(id) end },
    })
    t:addGlobalVehicle({
        { name = 'police_put', label = L('target_put'), icon = 'fa-solid fa-car-side', distance = Config.VehicleDistance,
            canInteract = function() return P.state ~= nil and escorting ~= nil end, onSelect = function(d) act(putIn, d.entity) end },
        { name = 'police_take', label = L('target_take'), icon = 'fa-solid fa-person-walking-arrow-right', distance = Config.VehicleDistance,
            canInteract = function(ent) return P.state ~= nil and cuffedIn(ent) ~= nil end, onSelect = function(d) act(takeOut, d.entity) end },
        { name = 'police_impound', label = L('target_impound'), icon = 'fa-solid fa-warehouse', distance = Config.VehicleDistance,
            canInteract = function(ent) return P.state ~= nil and canImpound(ent) end, onSelect = function(d) act(impound, d.entity) end },
    })
end

local cmd = Config.Commands
local function command(name, fn) if name then RegisterCommand(name, function() act(fn) end, false) end end
command(cmd.cuff, function()
    local id = nearest(Config.Cuffs.distance)
    if id then cuff(id) else P.notify('err_nobody', 'warn') end
end)
command(cmd.escort, function()
    local id = escorting or nearest(Config.Cuffs.distance, isCuffed)
    if id then escort(id) else P.notify('err_nobody', 'warn') end
end)
command(cmd.putIn, function() putIn() end)
command(cmd.takeOut, function() takeOut() end)
command(cmd.impound, function() impound() end)

---------------------------------------------------------------- the one in cuffs
local function detach()
    if not escortedBy then return end
    escortedBy = nil
    DetachEntity(PlayerPedId(), true, false)
end

RegisterNetEvent('rsg-police:client:escort', function(officer)
    detach()
    local ped, lead = PlayerPedId(), officer and pedOf(officer)
    if not lead or IsPedInAnyVehicle(ped, false) then return end
    escortedBy = officer
    AttachEntityToEntity(ped, lead, 11816, 0.35, 0.45, 0.0, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
end)

RegisterNetEvent('rsg-police:client:seat', function(net)
    local veh, ped = P.entity(net), PlayerPedId()
    if not cuffed or not veh then return end
    detach()
    local seats = GetVehicleModelNumberOfSeats(GetEntityModel(veh))
    for _, seat in ipairs({ 1, 2, 0 }) do -- the back seats first
        if seat <= seats - 2 and IsVehicleSeatFree(veh, seat) then
            seating = GetGameTimer() + 1500
            SetPedIntoVehicle(ped, veh, seat)
            return
        end
    end
end)

RegisterNetEvent('rsg-police:client:unseat', function()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then return end
    seating = GetGameTimer() + 3000
    TaskLeaveVehicle(ped, veh, 16) -- 16: straight out, without the door
end)

-- Everything somebody in cuffs cannot do: fight, aim, change weapons, climb, get in or out of a vehicle, drive.
local BLOCKED = { 21, 22, 23, 24, 25, 37, 44, 45, 47, 58, 59, 63, 64, 68, 69, 70, 71, 72, 75, 91, 92, 114, 140, 141, 142, 143, 257, 263, 264, 331 }
local unarmed = joaat('WEAPON_UNARMED')

local function whileCuffed()
    P.loadAnim(IDLE.dict)
    SetEnableHandcuffs(PlayerPedId(), true)
    local check = 0
    while cuffed do
        Wait(0)
        for _, c in ipairs(BLOCKED) do DisableControlAction(0, c, true) end
        DisablePlayerFiring(PlayerId(), true)
        local now = GetGameTimer()
        if now >= check then
            check = now + 250
            local ped = PlayerPedId()
            if not IsEntityDead(ped) then
                if GetSelectedPedWeapon(ped) ~= unarmed then SetCurrentPedWeapon(ped, unarmed, true) end
                if now > seating and not IsPedRagdoll(ped) and not IsEntityPlayingAnim(ped, IDLE.dict, IDLE.clip, 3) then
                    TaskPlayAnim(ped, IDLE.dict, IDLE.clip, 8.0, -8.0, -1, 49, 0.0, false, false, false)
                end
            end
            if GetResourceState('rsg-phone') == 'started' and exports['rsg-phone']:IsPhoneOpen() then exports['rsg-phone']:ClosePhone() end
            if escortedBy and not pedOf(escortedBy) then detach() end
        end
    end
    local ped = PlayerPedId()
    SetEnableHandcuffs(ped, false)
    StopAnimTask(ped, IDLE.dict, IDLE.clip, 2.0)
end

RegisterNetEvent('rsg-police:client:cuffed', function(on)
    if on == cuffed then return end
    cuffed = on
    if on then CreateThread(whileCuffed) else detach() end
end)
exports('IsCuffed', function() return cuffed end)

---------------------------------------------------------------- prison
local moving = false
local function moveTo(to)
    if moving then return end
    moving = true
    DoScreenFadeOut(400)
    while not IsScreenFadedOut() do Wait(0) end
    local ped = PlayerPedId()
    detach()
    if IsPedInAnyVehicle(ped, false) then ClearPedTasksImmediately(ped) end
    SetEntityCoordsNoOffset(ped, to.x, to.y, to.z + 1.0, false, false, false)
    SetEntityHeading(ped, to.w)
    FreezeEntityPosition(ped, true)
    local limit = GetGameTimer() + 6000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < limit do
        RequestCollisionAtCoord(to.x, to.y, to.z)
        Wait(50)
    end
    FreezeEntityPosition(ped, false)
    DoScreenFadeIn(600)
    moving = false
end

RegisterNetEvent('rsg-police:client:jail', function(seconds)
    P.jail = GetGameTimer() + seconds * 1000
    P.panel()
end)
RegisterNetEvent('rsg-police:client:toPrison', function(i) moveTo(Config.Prison.spots[i] or Config.Prison.spots[1]) end)
RegisterNetEvent('rsg-police:client:free', function()
    P.jail = nil
    P.panel()
    while moving do Wait(100) end
    moveTo(Config.Prison.release)
end)

AddEventHandler('rsg-core:client:dataChanged', function(data)
    if data then return end -- back to the character screen
    P.jail, cuffed, escorting = nil, false, nil
    detach()
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    if cuffed then
        SetEnableHandcuffs(PlayerPedId(), false)
        StopAnimTask(PlayerPedId(), IDLE.dict, IDLE.clip, 2.0)
    end
    detach()
    if moving then FreezeEntityPosition(PlayerPedId(), false) DoScreenFadeIn(0) end
end)
