-- The police job: stations, duty, the panel, backup calls. The other client files use the table P.
P = {
    player = GetResourceState('rsg-core') == 'started' and exports['rsg-core']:GetPlayerData() or nil,
    state = nil,   -- the shift as the server sees it, or nil
    veh = nil,     -- network id of the officer's own vehicle
    status = nil,  -- { text key, rows } for the panel, set by client/callouts.lua
    jail = nil,    -- GetGameTimer() at the end of the sentence, or nil
}
local blips, backups, zones, garageBlips = {}, {}, {}, {}
local panelOn = false

AddEventHandler('rsg-core:client:dataChanged', function(data) P.player = data end)

function P.notify(key, kind) exports['rsg-core']:Notify({ description = L(key), type = kind, icon = 'shield' }) end

function P.help(key, ...)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(L(key, ...))
    EndTextCommandDisplayHelp(0, false, true, -1)
end

function P.request(name, ...)
    local res = Callback.await(name, ...)
    if not res or not res.ok then P.notify(res and res.err or 'err_generic', 'error') return nil end
    return res
end

function P.entity(net)
    if net and NetworkDoesNetworkIdExist(net) then
        local ent = NetworkGetEntityFromNetworkId(net)
        if ent ~= 0 and DoesEntityExist(ent) then return ent end
    end
end

function P.loadAnim(dict)
    RequestAnimDict(dict)
    local limit = GetGameTimer() + 5000
    while not HasAnimDictLoaded(dict) and GetGameTimer() < limit do Wait(0) end
    return HasAnimDictLoaded(dict)
end

function P.loadModel(name)
    local hash = joaat(name)
    if not IsModelInCdimage(hash) then return end
    RequestModel(hash)
    local limit = GetGameTimer() + 10000
    while not HasModelLoaded(hash) and GetGameTimer() < limit do Wait(0) end
    return HasModelLoaded(hash) and hash or nil
end

function P.blip(pos, sprite, colour, key, scale)
    local b = AddBlipForCoord(pos.x, pos.y, pos.z)
    SetBlipSprite(b, sprite)
    SetBlipColour(b, colour)
    SetBlipScale(b, scale or 1.0)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandSetBlipName(b)
    return b
end
function P.unblip(b) if b and DoesBlipExist(b) then RemoveBlip(b) end end

function P.far(m) return m >= 1000 and ('%.1f km'):format(m / 1000) or ('%d m'):format(math.floor(m / 10 + 0.5) * 10) end

function P.nearBooking(pos)
    for _, s in ipairs(Config.Stations) do
        for _, b in ipairs(s.booking) do if #(pos - b) <= Config.BookingDistance then return true end end
    end
    return false
end

function P.useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end

local function hired() return P.player ~= nil and type(P.player.jobs) == 'table' and P.player.jobs[Config.Job] ~= nil end
local function working() return P.player ~= nil and P.player.job ~= nil and P.player.job.name == Config.Job end
function P.grade() return working() and tonumber(P.player.job.grade) or -1 end

---------------------------------------------------------------- panel
local function clock(ms)
    local s = math.max(0, math.ceil(ms / 1000))
    return ('%d:%02d'):format(s // 60, s % 60)
end

local function panel()
    local d
    if IsPauseMenuActive() then d = nil
    elseif P.jail then
        d = { title = L('panel_jail'), status = L('jail_status'), rows = { { L('panel_left'), clock(P.jail - GetGameTimer()) } } }
    elseif P.state then
        local st = P.status or {}
        d = { title = L('panel_title'), status = L(st.key or (P.state.offers and 'status_wait' or 'status_off')), rows = st.rows or {}, hint = st.hint }
        d.foot = { { L('panel_callouts'), tostring(P.state.callouts) }, { L('panel_arrests'), tostring(P.state.arrests) }, { L('panel_total'), '$' .. P.state.total } }
    end
    if d then
        d.action, d.position = 'panel', Config.PanelPosition
        SendNUIMessage(d)
    elseif panelOn then
        SendNUIMessage({ action = 'hide' })
    end
    panelOn = d ~= nil
end
P.panel = panel

CreateThread(function()
    while true do
        Wait(500)
        if P.state or P.jail or panelOn then panel() end
    end
end)

---------------------------------------------------------------- duty
local function wanted(off) -- the game's own police leave officers alone
    if not Config.NoWantedLevel then return end
    if off then ClearPlayerWantedLevel(PlayerId()) end
    SetMaxWantedLevel(off and 0 or 5)
    SetPoliceIgnorePlayer(PlayerId(), off)
end

-- The vehicle points are only on the map while on duty.
local function markGarages(on)
    for i, b in pairs(garageBlips) do P.unblip(b) garageBlips[i] = nil end
    if not on or not Config.Garage then return end
    for i, s in ipairs(Config.Stations) do
        if s.garage then
            garageBlips[i] = P.blip(s.garage, Config.Garage.sprite, Config.Garage.colour, 'blip_garage', Config.Garage.scale)
            SetBlipAsShortRange(garageBlips[i], true)
        end
    end
end

RegisterNetEvent('rsg-police:client:duty', function(new)
    local was = P.state ~= nil
    P.state = new
    if (new ~= nil) ~= was then wanted(new ~= nil) markGarages(new ~= nil) end
    if not new then
        local veh = P.entity(P.veh)
        P.veh = nil
        if veh and IsPedInVehicle(PlayerPedId(), veh, false) then TaskLeaveVehicle(PlayerPedId(), veh, 0) end
        P.endCallout()
        P.closeTablet()
        for id, b in pairs(backups) do P.unblip(b) backups[id] = nil end
    end
    panel()
end)

RegisterNetEvent('rsg-police:client:vehicle', function(net) P.veh = net end)

RegisterNetEvent('rsg-police:client:backup', function(id, pos)
    if type(pos) ~= 'vector3' then return end
    P.unblip(backups[id])
    local b = P.blip(pos, 161, 38, 'blip_backup', 1.1)
    backups[id] = b
    SetTimeout(Config.BackupSeconds * 1000, function()
        if backups[id] == b then P.unblip(b) backups[id] = nil end
    end)
end)

-- The vehicle is made by the server and the game does not always start its engine by itself.
CreateThread(function()
    local tries = 0
    while true do
        local wait = 500
        local veh = P.entity(P.veh)
        if veh and GetPedInVehicleSeat(veh, -1) == PlayerPedId() then
            wait = 200
            if GetIsVehicleEngineRunning(veh) then
                tries = 15 -- started; from now on the driver may switch it off
            elseif tries < 15 or IsControlPressed(0, 71) then -- 71: accelerate
                tries = tries + 1
                local fuel = tonumber(Entity(veh).state.fuel)
                if not (fuel and fuel <= 0) and GetVehicleEngineHealth(veh) > 0 then
                    SetVehicleNeedsToBeHotwired(veh, false)
                    SetVehicleUndriveable(veh, false)
                    SetVehicleEngineOn(veh, true, false, false)
                end
            end
        else
            tries = 0
        end
        Wait(wait)
    end
end)

-- The stun gun uses no ammo items, so it must never run empty.
if Config.StunGun then
    CreateThread(function()
        local gun = joaat(Config.StunGun.item.weapon.hash)
        while true do
            Wait(1000)
            local ped = PlayerPedId()
            if HasPedGotWeapon(ped, gun, false) then
                if GetAmmoInPedWeapon(ped, gun) < 1 then SetPedAmmo(ped, gun, 10) end
                SetPedInfiniteAmmo(ped, true, gun)
            end
        end
    end)
end

---------------------------------------------------------------- the station
local function hire() P.request('hire') end
local function startDuty() P.request('start') end
local function endDuty() P.request('stop') end
local function getVehicle(i) P.request('vehicle', i) end
local function mayTake(v) return P.grade() >= v.grade and IsModelInCdimage(joaat(v.model)) end -- an older game does not have the newest cars

local function removeZones()
    if GetResourceState('rsg-target') == 'started' then
        for _, z in ipairs(zones) do exports['rsg-target']:removeZone(z) end
    end
    zones = {}
end

local function registerTarget()
    if not P.useTarget() then return end
    removeZones()
    local dist = Config.CounterDistance
    for i, s in ipairs(Config.Stations) do
        local options = {
            { name = 'police_hire', label = L('target_hire'), icon = 'fa-solid fa-briefcase', distance = dist, canInteract = function() return Config.OpenHiring and not hired() end, onSelect = hire },
            { name = 'police_start', label = L('target_start'), icon = 'fa-solid fa-shield-halved', distance = dist, canInteract = function() return hired() and not P.state end, onSelect = startDuty },
        }
        local cars = {}
        for n, v in ipairs(Config.Vehicles) do
            cars[n] = { name = 'police_vehicle' .. n, label = L('target_vehicle', v.label), icon = 'fa-solid fa-car', distance = dist,
                canInteract = function() return P.state ~= nil and mayTake(v) end, onSelect = function() getVehicle(n) end }
            options[#options + 1] = cars[n]
        end
        if s.garage then
            zones[#zones + 1] = exports['rsg-target']:addSphereZone({ coords = s.garage, radius = 2.0, name = 'rsg-police:garage' .. i, options = cars })
        end
        options[#options + 1] = { name = 'police_stop', label = L('target_stop'), icon = 'fa-solid fa-flag-checkered', distance = dist, canInteract = function() return P.state ~= nil end, onSelect = endDuty }
        zones[#zones + 1] = exports['rsg-target']:addSphereZone({ coords = s.door, radius = 1.5, name = 'rsg-police:door' .. i, options = options })
    end
    P.registerActions()
end
AddEventHandler('onClientResourceStart', function(res) if res == 'rsg-target' then zones = {} registerTarget() end end)

-- Without rsg-target: E goes on and off duty, G takes the next vehicle of the list.
local choice = 0
local function nextVehicle()
    for _ = 1, #Config.Vehicles do
        choice = choice % #Config.Vehicles + 1
        if mayTake(Config.Vehicles[choice]) then return getVehicle(choice) end
    end
end

CreateThread(function()
    if Config.Blip then
        for i, s in ipairs(Config.Stations) do
            blips[i] = P.blip(s.door, Config.Blip.sprite, Config.Blip.colour, 'blip_station', Config.Blip.scale)
            SetBlipAsShortRange(blips[i], true)
        end
    end
    local tries = 0
    while Config.UseTarget and GetResourceState('rsg-target') ~= 'started' and tries < 100 do Wait(100) tries = tries + 1 end
    if #zones == 0 then registerTarget() end
    while true do
        local wait, ped = 1000, PlayerPedId()
        if not P.useTarget() and not IsEntityDead(ped) then
            local pos = GetEntityCoords(ped)
            for _, s in ipairs(Config.Stations) do
                local gap, d = #(pos - s.door), s.door
                if gap < 20.0 then
                    wait = 0
                    DrawMarker(1, d.x, d.y, d.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.2, 1.2, 0.6, 96, 165, 250, 140, false, false, 2, false, nil, nil, false)
                    if gap < Config.CounterDistance and not IsPedInAnyVehicle(ped, false) and not IsNuiFocused() and (hired() or Config.OpenHiring) then
                        P.help(P.state and 'prompt_stop' or working() and 'prompt_start' or hired() and 'err_switch' or 'prompt_hire')
                        if IsControlJustPressed(0, 38) then
                            CreateThread(P.state and endDuty or hired() and startDuty or hire)
                        elseif P.state and IsControlJustPressed(0, 47) then -- G
                            CreateThread(nextVehicle)
                        end
                    end
                end
            end
        end
        Wait(wait)
    end
end)

-- The vehicle point outside: a marker on the ground with a hint, for officers on duty.
CreateThread(function()
    local floor = {}
    while true do
        local wait, ped = 1000, PlayerPedId()
        if P.state and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) then
            local pos = GetEntityCoords(ped)
            for i, s in ipairs(Config.Stations) do
                local g = s.garage
                local gap = g and #(pos - g) or 1000.0
                if gap < (Config.Garage and Config.Garage.draw or 30.0) then
                    wait = 0
                    if not floor[i] then
                        local found, z = GetGroundZFor_3dCoord(g.x, g.y, g.z + 1.5, false)
                        if found and math.abs(z - g.z) < 2.5 then floor[i] = z end
                    end
                    local z = floor[i] or g.z - 0.9
                    DrawMarker(1, g.x, g.y, z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.6, 1.6, 0.5, 96, 165, 250, 150, false, false, 2, false, nil, nil, false)
                    DrawMarker(36, g.x, g.y, z + 1.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.9, 0.9, 0.9, 96, 165, 250, 220, false, true, 2, false, nil, nil, false)
                    if gap < Config.CounterDistance and not IsNuiFocused() then
                        if P.useTarget() then
                            P.help('prompt_garage')
                        else
                            P.help('prompt_garage_key')
                            if IsControlJustPressed(0, 47) then CreateThread(nextVehicle) end -- G
                        end
                    end
                end
            end
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- commands
if Config.Command then RegisterCommand(Config.Command, function() if P.state then endDuty() else startDuty() end end, false) end
if Config.BackupCommand then RegisterCommand(Config.BackupCommand, function() if P.state then P.request('backup') end end, false) end

exports('IsOnDuty', function() return P.state ~= nil end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, b in pairs(blips) do P.unblip(b) end
    for _, b in pairs(backups) do P.unblip(b) end
    removeZones()
    if P.state then wanted(false) end
end)
