-- AI callouts on the officer's side: the offer, the way there, the suspects (made and run by this game) and bringing them in.
local C = Config.Callouts
local offer      -- { kind, spot } while an offer is open
local co         -- the callout as the server sees it, or nil
local run        -- { id, plan, car, peds = { [i] = suspect } } what this game made for it
local goal, goalKey, prop
local led        -- index of the suspect the officer is leading
local working = false
local group = select(2, AddRelationshipGroup('RSG_POLICE_SUSPECTS'))
SetRelationshipBetweenGroups(1, group, group) -- they do not shoot each other

local function spot(i) local s = Config.Spots[i] return vector3(s.x, s.y, s.z), s.w end
local function dist(pos) return #(GetEntityCoords(PlayerPedId()) - pos) end
local function street(pos)
    local name = GetStreetNameFromHashKey((GetStreetNameAtCoord(pos.x, pos.y, pos.z)))
    return name ~= '' and name ~= 'NULL' and name or '-'
end
local function state(i) return co and co.suspects[i] and co.suspects[i].state end
local function alive(ped) return ped and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) end

local function setGoal(key, pos, colour, text)
    if goalKey == key then return end
    P.unblip(goal)
    goal, goalKey = nil, key
    if not pos then return end
    goal = P.blip(pos, 1, colour, text)
    SetBlipRoute(goal, true)
    SetBlipRouteColour(goal, colour)
end

local function clearProp()
    if prop and DoesEntityExist(prop) then DeleteEntity(prop) end
    prop = nil
end

-- Removes what this game made. The server removes its own list too; whoever is first wins.
local function clear()
    if run then
        for _, s in pairs(run.peds) do
            P.unblip(s.blip)
            if DoesEntityExist(s.ped) then
                if IsEntityAttached(s.ped) then DetachEntity(s.ped, true, false) end
                if NetworkHasControlOfEntity(s.ped) then DeleteEntity(s.ped) end
            end
        end
        if run.car and DoesEntityExist(run.car) and NetworkHasControlOfEntity(run.car) and GetVehiclePedIsIn(PlayerPedId(), false) ~= run.car then DeleteEntity(run.car) end
    end
    run, led = nil, nil
    clearProp()
    setGoal(nil)
    P.status = nil
end

function P.endCallout()
    co, offer = nil, nil
    clear()
end

---------------------------------------------------------------- making the suspects
local function netOf(ent)
    local tries = 0
    while not NetworkGetEntityIsNetworked(ent) and tries < 40 do NetworkRegisterEntityAsNetworked(ent) Wait(25) tries = tries + 1 end
    local net = NetworkGetNetworkIdFromEntity(ent)
    SetNetworkIdCanMigrate(net, false) -- this game keeps running them
    return net
end

local function setup(ped, p)
    SetEntityAsMissionEntity(ped, true, true)
    SetPedRelationshipGroupHash(ped, group)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedMoney(ped, 0)
    SetPedConfigFlag(ped, 281, true) -- does not lie on the ground bleeding out
    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAttributes(ped, 5, true)
    SetPedCombatAttributes(ped, 46, true)
    SetPedAccuracy(ped, C.accuracy)
    if p.weapon then
        GiveWeaponToPed(ped, joaat(p.weapon), 120, false, false)
        if C.armour > 0 then SetPedArmour(ped, C.armour) end
    end
end

local function make(id)
    local res = Callback.await('scene', id)
    if not res or not res.ok then return end
    local plan, pos, heading = res.plan, spot(co.spot)
    local r = { id = id, plan = plan, peds = {} }
    local nets, failed = {}, false
    if plan.car then
        local model = P.loadModel(plan.car)
        r.car = model and CreateVehicle(model, pos.x, pos.y, pos.z + 0.5, heading, true, true) or 0
        if r.car == 0 then r.car, failed = nil, true
        else
            SetEntityAsMissionEntity(r.car, true, true)
            SetVehicleOnGroundProperly(r.car)
            SetVehicleEngineOn(r.car, true, true, false)
            SetModelAsNoLongerNeeded(model)
        end
    end
    for i, p in ipairs(plan.peds) do
        local model = not failed and P.loadModel(p.model)
        local ped = 0
        if model then
            if r.car then ped = CreatePedInsideVehicle(r.car, 26, model, i - 2, true, true)
            else
                local a = math.rad(i * 120.0)
                ped = CreatePed(26, model, pos.x + math.sin(a) * 2.0, pos.y + math.cos(a) * 2.0, pos.z + 0.2, math.random(0, 359) + 0.0, true, true)
            end
            SetModelAsNoLongerNeeded(model)
        end
        if ped == 0 then failed = true break end
        setup(ped, p)
        if not r.car then TaskStartScenarioInPlace(ped, i % 2 == 0 and 'WORLD_HUMAN_SMOKING' or 'WORLD_HUMAN_HANG_OUT_STREET', 0, true) end
        r.peds[i] = { ped = ped, mood = p.mood, inCar = r.car ~= nil, armed = p.weapon ~= nil }
        nets[i] = netOf(ped)
    end
    if not co or co.id ~= id then -- the callout ended meanwhile
        run = r
        return clear()
    end
    run = r
    if failed then Callback.await('empty', id) return clear() end
    local carNet = r.car and netOf(r.car)
    Wait(400) -- the server needs a moment to see them
    local ok = Callback.await('spawned', id, nets, carNet)
    if not ok or not ok.ok then clear() end
end

---------------------------------------------------------------- what suspects do
local function giveUp(s)
    if s.mode == 'given' then return end
    s.mode = 'given'
    ClearPedTasks(s.ped)
    RemoveAllPedWeapons(s.ped, true)
    TaskHandsUp(s.ped, -1, PlayerPedId(), -1, true)
    P.notify('suspect_gives_up', 'info')
end

local function start(s)
    local me = PlayerPedId()
    s.since = GetGameTimer()
    if s.mood == 'fight' then
        s.mode = 'fight'
        ClearPedTasks(s.ped)
        TaskCombatPed(s.ped, me, 0, 16)
    elseif s.mood == 'run' then
        s.mode = 'run'
        ClearPedTasks(s.ped)
        SetPedKeepTask(s.ped, true)
        TaskSmartFleePed(s.ped, me, 500.0, -1, false, false)
        P.notify('suspect_runs', 'warn')
    else
        giveUp(s)
    end
end

-- Pointing a gun at somebody close by for a while.
local function aimedAt(s, gap)
    if gap < 15.0 and IsPlayerFreeAimingAtEntity(PlayerId(), s.ped) and IsPedArmed(PlayerPedId(), 4) then s.aimed = (s.aimed or 0) + 250
    else s.aimed = 0 end
    if s.aimed < 1500 or s.asked then return false end
    s.asked = true
    return math.random() < 0.5
end

local function onFoot(s, gap, now)
    local ped = s.ped
    if IsPedBeingStunned(ped, 0) then s.stunned = true return end
    if s.stunned and not IsPedRagdoll(ped) and s.mode ~= 'given' then return giveUp(s) end
    if not s.mode then
        if gap < 18.0 or HasEntityBeenDamagedByEntity(ped, PlayerPedId(), true) or (gap < 60.0 and IsPedShooting(PlayerPedId())) then
            for _, o in pairs(run.peds) do if not o.mode and not o.inCar then start(o) end end
        end
        return
    end
    if s.mode == 'given' then
        if gap > 60.0 then -- nobody is watching any more
            s.mood, s.mode, s.stunned, s.asked = 'run', nil, nil, nil
            return start(s)
        end
        local st = GetScriptTaskStatus(ped, `SCRIPT_TASK_HANDS_UP`)
        if st == 7 and not IsPedRagdoll(ped) then TaskHandsUp(ped, -1, PlayerPedId(), -1, true) end
        return
    end
    if aimedAt(s, gap) then return giveUp(s) end
    if s.mode == 'run' then
        if GetEntityHealth(ped) < 140 or (now - s.since > C.runSeconds * 1000 and gap < 30.0) then return giveUp(s) end
        if GetScriptTaskStatus(ped, `SCRIPT_TASK_SMART_FLEE_PED`) == 7 and not IsPedRagdoll(ped) then TaskSmartFleePed(ped, PlayerPedId(), 500.0, -1, false, false) end
    else
        if GetEntityHealth(ped) < 130 and not s.hurt then
            s.hurt = true
            if math.random() < 0.6 then return giveUp(s) end
        end
        if not IsPedInCombat(ped, 0) and not IsPedRagdoll(ped) then TaskCombatPed(ped, PlayerPedId(), 0, 16) end
    end
end

-- The stolen car: it drives off when the police come close, and stops when it is wrecked, boxed in or the driver has had enough.
local function chase(now)
    local car = run.car
    local driver = run.peds[1]
    if not driver or not driver.inCar then return end
    local gap = DoesEntityExist(car) and dist(GetEntityCoords(car))
    if not gap then for _, s in pairs(run.peds) do s.inCar = false end return end
    if not run.fleeing then
        if gap < 80.0 then
            run.fleeing, run.fleeAt = true, now
            SetDriverAbility(driver.ped, 1.0)
            TaskVehicleMissionPedTarget(driver.ped, car, PlayerPedId(), 8, 38.0, 786468, 500.0, 0.0, true) -- 8: flee
            P.notify('suspect_drives', 'warn')
        end
        return
    end
    if GetEntitySpeed(car) < 2.5 and gap < 35.0 and now - run.fleeAt > 5000 then run.stopped = (run.stopped or 0) + 250 else run.stopped = 0 end
    local worn = now - run.fleeAt > C.chaseSeconds * 1000 and gap < 60.0
    if not alive(driver.ped) or run.stopped >= 3000 or worn or GetVehicleEngineHealth(car) < 200 or not IsVehicleDriveable(car, false) or IsEntityUpsidedown(car) then
        SetVehicleEngineOn(car, false, true, true)
        for _, s in pairs(run.peds) do
            s.inCar = false
            if alive(s.ped) then
                ClearPedTasks(s.ped)
                TaskLeaveVehicle(s.ped, car, 256)
                s.wait = now + 1800
            end
        end
    end
end

local function think()
    local now = GetGameTimer()
    if run.car then chase(now) end
    for i, s in pairs(run.peds) do
        if state(i) == 'free' and alive(s.ped) then
            local gap = dist(GetEntityCoords(s.ped))
            if not s.inCar and now > (s.wait or 0) then
                if s.wait and not s.mode then start(s) end
                s.wait = nil
                onFoot(s, gap, now)
            end
            if gap > C.loseDistance and (s.mode or run.fleeing) then
                s.away = s.away or now
                if now - s.away > C.loseSeconds * 1000 and not s.reported then
                    s.reported = true
                    CreateThread(function()
                        local res = Callback.await('lost', i)
                        if not res or not res.ok then Wait(2000) s.reported = false end -- busy with something else: ask again
                    end)
                end
            else
                s.away = nil
            end
        end
    end
end

---------------------------------------------------------------- arresting and bringing in
local function idle(ped)
    if P.loadAnim('mp_arresting') then TaskPlayAnim(ped, 'mp_arresting', 'idle', 8.0, -8.0, -1, 49, 0.0, false, false, false) end
end

local function letGo()
    local s = led and run and run.peds[led]
    led = nil
    if s and DoesEntityExist(s.ped) then
        DetachEntity(s.ped, true, false)
        idle(s.ped)
    end
end

local function lead(i)
    local s = run.peds[i]
    led = i
    ClearPedTasks(s.ped)
    idle(s.ped)
    AttachEntityToEntity(s.ped, PlayerPedId(), 11816, 0.35, 0.45, 0.0, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
end

local function arrest(i)
    local s = run.peds[i]
    if P.cuffMotion(s.ped) and P.request('arrest', i) then
        SetEnableHandcuffs(s.ped, true)
        ClearPedTasksImmediately(s.ped)
        lead(i)
    end
end

local function freeSeat(veh)
    local seats = GetVehicleModelNumberOfSeats(GetEntityModel(veh))
    for _, seat in ipairs({ 1, 2, 0 }) do if seat <= seats - 2 and IsVehicleSeatFree(veh, seat) then return seat end end
end

local function load(veh)
    local s, seat = run.peds[led], freeSeat(veh)
    if not seat then return P.notify('err_seat', 'warn') end
    DetachEntity(s.ped, true, false)
    led = nil
    ClearPedTasksImmediately(s.ped)
    SetPedIntoVehicle(s.ped, veh, seat)
    SetPedCanBeDraggedOut(s.ped, false)
    SetPedConfigFlag(s.ped, 292, true) -- stays in the seat
end

-- The vehicle to put a suspect in. This is asked every frame, so the search runs four times a second.
local beside, besideAt = nil, -1000
local function vehicleBeside()
    if GetGameTimer() - besideAt >= 250 then beside, besideAt = P.nearestVehicle(), GetGameTimer() end
    return beside and DoesEntityExist(beside) and beside or nil
end

-- What E does right now: returns a help text, a function and its argument.
local function action(ped, pos)
    if P.nearBooking(pos) then
        if co.evidence == 'carried' then return 'help_book', function() letGo() P.request('book') end end
        for i, s in pairs(run.peds) do
            if state(i) == 'cuffed' and DoesEntityExist(s.ped) and #(pos - GetEntityCoords(s.ped)) < 10.0 then
                return 'help_book', function() letGo() P.request('book') end
            end
        end
    end
    if IsPedInAnyVehicle(ped, false) then return end
    if led then
        local veh = vehicleBeside()
        if veh and freeSeat(veh) then return 'help_load', load, veh end
        return 'help_release', letGo
    end
    for i, s in pairs(run.peds) do
        local st = state(i)
        if (st == 'free' or st == 'cuffed') and alive(s.ped) and not IsPedInAnyVehicle(s.ped, false) and #(pos - GetEntityCoords(s.ped)) < Config.Cuffs.distance then
            if st == 'cuffed' then return 'help_lead', lead, i end
            if s.mode == 'given' or IsPedBeingStunned(s.ped, 0) or (s.stunned and IsPedRagdoll(s.ped)) then return 'help_arrest', arrest, i end
        end
    end
    if co.evidence == 'ground' and #(pos - spot(co.spot)) < 2.0 then
        for i in pairs(run.peds) do if state(i) == 'free' then return end end
        return 'help_evidence', function() P.request('evidence') end
    end
end

CreateThread(function()
    while true do
        local wait = 500
        if co and co.state == 'scene' and run then
            local ped = PlayerPedId()
            if not IsEntityDead(ped) then
                wait = 0
                if co.evidence == 'ground' then
                    local p = spot(co.spot)
                    if dist(p) < 40.0 then DrawMarker(2, p.x, p.y, p.z + 1.0, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.3, 0.3, 0.3, 96, 165, 250, 170, true, false, 2, false, nil, nil, false) end
                end
                if led and IsPedInAnyVehicle(ped, false) then letGo() end
                if not working and not IsNuiFocused() then
                    local key, fn, arg = action(ped, GetEntityCoords(ped))
                    if key then
                        P.help(key)
                        if IsControlJustPressed(0, 38) then
                            working = true
                            CreateThread(function()
                                local ok, err = pcall(fn, arg)
                                if not ok then print(('[rsg-police] %s'):format(err)) end
                                Wait(300)
                                working = false
                            end)
                        end
                    end
                end
            elseif led then letGo() end
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- the way there, the panel and the map
local function nearestStation(pos)
    local best, gap
    for _, s in ipairs(Config.Stations) do
        local b = s.booking[#s.booking]
        local d = #(pos - b)
        if not gap or d < gap then best, gap = b, d end
    end
    return best
end

-- Icons for the suspects, and what the officer has to do now.
local function guide()
    local pos = GetEntityCoords(PlayerPedId())
    local free, cuffedCount, total = 0, 0, #co.suspects
    for i, s in pairs(run and run.peds or {}) do
        local st = state(i)
        if (st == 'free' or st == 'cuffed') and DoesEntityExist(s.ped) then
            if st == 'free' then free = free + 1 else cuffedCount = cuffedCount + 1 end
            if not s.blip or not DoesBlipExist(s.blip) then
                s.blip = AddBlipForEntity(s.ped)
                SetBlipScale(s.blip, 0.8)
                BeginTextCommandSetBlipName('STRING')
                AddTextComponentSubstringPlayerName(L('blip_suspect'))
                EndTextCommandSetBlipName(s.blip)
            end
            SetBlipColour(s.blip, st == 'free' and 47 or 3) -- orange: free, blue: in cuffs
        else
            P.unblip(s.blip)
            s.blip = nil
        end
    end
    local here = spot(co.spot)
    local rows = { { L('panel_kind'), L('kind_' .. co.kind) } }
    if co.state == 'go' then
        setGoal('go' .. co.id, here, 5, 'blip_callout')
        rows[2], rows[3] = { L('panel_place'), street(here) }, { L('panel_distance'), P.far(#(pos - here)) }
        P.status = { key = 'status_go', rows = rows }
        return
    end
    rows[2] = { L('panel_suspects'), ('%d / %d'):format(total - free, total) }
    local key
    if free > 0 then
        key = run and run.peds[1] and run.peds[1].inCar and 'status_chase' or 'status_arrest'
        setGoal('scene' .. co.id)
    elseif co.evidence == 'ground' then
        key = 'status_evidence'
        setGoal('evidence' .. co.id, here, 5, 'blip_evidence')
    else
        local b = nearestStation(pos)
        key = 'status_station'
        setGoal(('book%d'):format(math.floor(b.x)), b, 3, 'blip_booking')
        rows[3] = { L('panel_distance'), P.far(#(pos - b)) }
    end
    P.status = { key = key, rows = rows }
end

CreateThread(function()
    local making = false
    while true do
        Wait(250)
        if co then
            local here = spot(co.spot)
            if co.state == 'go' and not run and not making and dist(here) < 150.0 then
                making = true
                local id = co.id
                CreateThread(function()
                    local ok, err = pcall(make, id)
                    if not ok then
                        print(('[rsg-police] %s'):format(err))
                        clear()
                        Callback.await('empty', id)
                    end
                    Wait(3000)
                    making = false
                end)
            end
            if co and co.state == 'scene' and run then think() end
            if co and co.evidence == 'ground' and not prop and dist(here) < 60.0 then
                local model = P.loadModel(Config.Evidence)
                if model and co then
                    prop = CreateObject(model, here.x, here.y, here.z, false, false, false)
                    PlaceObjectOnGroundProperly(prop)
                    FreezeEntityPosition(prop, true)
                    SetModelAsNoLongerNeeded(model)
                end
            elseif prop and (not co or co.evidence ~= 'ground') then clearProp() end
            if co then guide() end
        elseif offer then
            local here = spot(offer.spot)
            P.status = { key = 'status_offer', hint = L('hint_accept', C.acceptKey),
                rows = { { L('panel_kind'), L('kind_' .. offer.kind) }, { L('panel_place'), street(here) }, { L('panel_distance'), P.far(dist(here)) } } }
        elseif P.status then
            P.status = nil
        end
    end
end)

---------------------------------------------------------------- server messages and commands
RegisterNetEvent('rsg-police:client:offer', function(new) offer = new end)

RegisterNetEvent('rsg-police:client:callout', function(new)
    if not new or (co and co.id ~= new.id) then clear() end
    co = new
    if new then
        for i, s in ipairs(new.suspects) do
            if led == i and s.state ~= 'cuffed' then letGo() end
        end
    end
end)

RegisterCommand(C.acceptCommand, function()
    if not P.state or not offer or IsNuiFocused() or IsEntityDead(PlayerPedId()) or LocalPlayer.state.gizmoActive then return end
    P.request('accept')
end, false)
RegisterKeyMapping(C.acceptCommand, L('key_accept'), 'keyboard', C.acceptKey)
if C.dropCommand then RegisterCommand(C.dropCommand, function() if P.state then P.request('drop') end end, false) end
if C.command then RegisterCommand(C.command, function() if P.state then P.request('offers') end end, false) end

AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then clear() end end)
