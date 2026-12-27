-- The police job: stations, duty and patrol vehicles. The other server files use the table P.
P = {
    core = exports['rsg-core'],
    duty = {}, -- [src] = the officer's shift
}
local core, duty = P.core, P.duty
local busy, startedAt, vehicleAt, backupAt = {}, {}, {}, {} -- cleared on logout: Enhanced reuses server IDs

function P.fail(err) return { ok = false, err = err } end
local fail = P.fail
function P.notify(src, key, kind, icon, ...) core:Notify(src, { description = L(key, ...), type = kind or 'info', icon = icon or 'shield' }) end
local notify = P.notify
function P.log(on, event, data) if on then core:Log('police', event, data) end end

function P.pos(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then return GetEntityCoords(ped) end
end

-- Metres between two players, or nil when they are not in the same world.
function P.gap(a, b)
    if GetPlayerRoutingBucket(a) ~= GetPlayerRoutingBucket(b) then return end
    local x, y = P.pos(a), P.pos(b)
    return x and y and #(x - y)
end

-- A player id sent by a client: somebody else with a character, or nil.
function P.target(src, id)
    if math.type(id) ~= 'integer' or id <= 0 or id == src or not GetPlayerName(id) or not core:GetCitizenId(id) then return end
    return id
end

function P.entity(net, kind)
    if math.type(net) ~= 'integer' or net <= 0 then return end
    local ent = NetworkGetEntityFromNetworkId(net)
    if ent and ent ~= 0 and DoesEntityExist(ent) and GetEntityType(ent) == kind then return ent end
end

function P.nameOf(src)
    local d = core:GetPlayerData(src)
    local ci = d and d.charinfo or {}
    local name = ('%s %s'):format(ci.firstname or '', ci.lastname or ''):gsub('^%s+', ''):gsub('%s+$', '')
    return name ~= '' and name:sub(1, 60) or '-'
end

function P.working(src)
    local job = core:GetJob(src)
    return type(job) == 'table' and job.name == Config.Job, type(job) == 'table' and tonumber(job.grade) or 0
end

-- An officer who can act: on duty, still working the job and not down.
function P.available(src) return duty[src] ~= nil and core:IsDead(src) == false and (P.working(src)) end
function P.boss(src)
    local ok, grade = P.working(src)
    return ok and grade >= Config.BossGrade, grade
end

-- The station whose duty point the player is at. garage: the vehicle point outside counts as well.
function P.stationAt(src, garage)
    local pos = P.pos(src)
    if not pos or GetPlayerRoutingBucket(src) ~= 0 then return end
    for i, s in ipairs(Config.Stations) do
        if #(pos - s.door) <= Config.CounterDistance + 3.0 then return i end
        if garage and s.garage and #(pos - s.garage) <= Config.CounterDistance + 3.0 then return i end
    end
end

function P.atBooking(src)
    local pos = P.pos(src)
    if not pos or GetPlayerRoutingBucket(src) ~= 0 then return false end
    for _, s in ipairs(Config.Stations) do
        for _, b in ipairs(s.booking) do if #(pos - b) <= Config.BookingDistance + 3.0 then return true end end
    end
    return false
end

-- Before a script moves a player by itself.
function P.grace(src, seconds)
    if GetResourceState('rsg-anticheat') == 'started' then exports['rsg-anticheat']:Grace(src, seconds) end
end

-- One request at a time per player: some of them wait for a vehicle or the database.
function P.guarded(name, fn)
    Callback.register(name, function(src, ...)
        if busy[src] then return fail('err_busy') end
        busy[src] = true
        local ok, res = pcall(fn, src, ...)
        busy[src] = nil
        if not ok then print(('^1[rsg-police] %s failed: %s^0'):format(name, res)) return fail('err_generic') end
        return res
    end)
end
local guarded = P.guarded

-- Runs a function that must not stop the loop it is called from.
function P.try(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then print(('^1[rsg-police] %s^0'):format(err)) end
end

-- Pay for police work. Returns what was paid.
function P.pay(src, base)
    local sum = math.floor(tonumber(Economy.Price('fare', math.floor(base))) or 0)
    if sum <= 0 or not core:AddMoney(src, Config.Pay.to, sum, 'job:police') then return 0 end
    local s = duty[src]
    if s then s.total = s.total + sum end
    return sum
end

-- Honest work: reputation through rsg-reputation when it runs. In its own thread, so the job never waits for it.
function P.reputation(src, points)
    Employment.Work(src, Config.Job, points) -- counts for the weekly job report of rsg-jobcentre
    local rep = Config.Reputation
    if not rep or (points or 0) <= 0 or GetResourceState('rsg-reputation') ~= 'started' then return end
    CreateThread(function()
        for _, track in ipairs(rep.tracks) do
            P.try(function() exports['rsg-reputation']:Add(src, track, points, 'job_police') end)
        end
    end)
end

function P.sendDuty(src)
    local s = duty[src]
    if s then TriggerClientEvent('rsg-police:client:duty', src, { callouts = s.callouts, arrests = s.arrests, total = s.total, offers = s.offers }) end
end

---------------------------------------------------------------- patrol vehicles
function P.remove(ent) if ent and DoesEntityExist(ent) then DeleteEntity(ent) end end

local function freeBay(station)
    local vehicles = GetAllVehicles()
    for _, bay in ipairs(Config.Stations[station].bays) do
        local clear = true
        for _, v in ipairs(vehicles) do
            if #(GetEntityCoords(v) - vector3(bay.x, bay.y, bay.z)) < 4.0 then clear = false break end
        end
        if clear then return bay end
    end
end

-- Gives an officer on duty a vehicle; the one they had before goes. Returns an error key when that fails.
local function giveVehicle(src, s, station, index)
    local def = Config.Vehicles[index]
    local _, grade = P.working(src)
    if not def then return 'err_generic' end
    if grade < def.grade then return 'err_grade' end
    if vehicleAt[src] and os.time() - vehicleAt[src] < Config.VehicleCooldown then return 'err_vehicle_cooldown' end
    if s.veh and DoesEntityExist(s.veh) then
        for seat = -1, 2 do if GetPedInVehicleSeat(s.veh, seat) ~= 0 then return 'err_vehicle_used' end end
        P.remove(s.veh)
        s.veh = nil
        Wait(500)
    end
    local bay = freeBay(station)
    if not bay then return 'err_bays' end
    local veh = CreateVehicleServerSetter(joaat(def.model), def.kind or 'automobile', bay.x, bay.y, bay.z + 0.5, bay.w)
    local tries = 0
    while (not veh or veh == 0 or not DoesEntityExist(veh)) and tries < 40 do Wait(50) tries = tries + 1 end
    if not veh or veh == 0 or not DoesEntityExist(veh) then return 'err_generic' end
    if duty[src] ~= s then P.remove(veh) return 'err_generic' end -- went off duty meanwhile
    SetVehicleNumberPlateText(veh, ('%s%04d'):format(Config.Plate:sub(1, 4), math.random(0, 9999)))
    SetVehicleDoorsLocked(veh, 1)
    if GetResourceState('rsg-fuel') == 'started' then exports['rsg-fuel']:SetFuel(veh, Config.VehicleFuel)
    else Entity(veh).state:set('fuel', Config.VehicleFuel, true) end
    s.veh, vehicleAt[src] = veh, os.time()
    TriggerClientEvent('rsg-police:client:vehicle', src, NetworkGetNetworkIdFromEntity(veh))
end

---------------------------------------------------------------- duty
-- now: the player is gone, so nobody has to get out of the vehicle first.
function P.endDuty(src, reason, now)
    local s = duty[src]
    if not s then return false end
    duty[src] = nil
    P.dropCallout(src, s)
    P.dropEscort(src)
    TriggerClientEvent('rsg-police:client:duty', src, nil) -- also at the character screen, where the player stays connected
    if now then
        P.remove(s.veh)
    else
        notify(src, reason, reason == 'duty_ended' and 'success' or 'warn')
        if s.callouts + s.arrests > 0 then notify(src, 'duty_summary', 'info', 'money', s.callouts, s.arrests, s.total) end
        SetTimeout(6000, function() P.remove(s.veh) end)
    end
    P.log(Config.LogDuty, 'duty', { src = src, title = 'Officer went off duty', level = 'info', fields = {
        { name = 'Callouts', value = tostring(s.callouts) }, { name = 'Arrests', value = tostring(s.arrests) }, { name = 'Earned', value = '$' .. s.total },
        { name = 'Minutes', value = tostring((os.time() - s.started) // 60) }, { name = 'End', value = reason } } })
    return true
end

guarded('hire', function(src)
    if not Config.OpenHiring then return fail('err_closed') end
    if core:IsDead(src) ~= false or not P.stationAt(src) then return fail('err_station') end
    if core:HasJob(src, Config.Job) then return fail('err_switch') end
    if Employment.Apply(src, Config.Job) then return { ok = true } end -- rsg-jobcentre decides who gets the job
    if core:JobLimitReached(src, Config.Job) then return fail('err_limit') end
    if not core:SetJob(src, Config.Job, Config.Grade) then return fail('err_generic') end
    P.log(Config.LogHire, 'hire', { src = src, title = 'Joined the police', level = 'info' })
    notify(src, 'hired', 'success', 'briefcase')
    return { ok = true }
end)

guarded('start', function(src)
    if duty[src] then return fail('err_on_duty') end
    if core:IsDead(src) ~= false or P.isJailed(src) or P.isCuffed(src) then return fail('err_generic') end
    if not P.working(src) then return fail(core:HasJob(src, Config.Job) and 'err_switch' or 'err_job') end
    if not P.stationAt(src) then return fail('err_station') end
    local now = os.time()
    if startedAt[src] and now - startedAt[src] < Config.StartCooldown then return fail('err_duty_cooldown') end
    startedAt[src] = now
    duty[src] = { started = now, callouts = 0, arrests = 0, total = 0, offers = Config.Callouts.enabled, nextOffer = now + Config.Callouts.first }
    P.sendDuty(src)
    notify(src, 'duty_started', 'success')
    return { ok = true }
end)

guarded('stop', function(src)
    if not P.endDuty(src, 'duty_ended') then return fail('err_not_on_duty') end
    return { ok = true }
end)

guarded('vehicle', function(src, index)
    if not P.available(src) then return fail('err_not_on_duty') end
    local station = P.stationAt(src, true)
    if not station then return fail('err_station') end
    local err = giveVehicle(src, duty[src], station, index)
    if err then return fail(err) end
    notify(src, 'vehicle_ready', 'success', 'car')
    return { ok = true }
end)

guarded('backup', function(src)
    if not P.available(src) then return fail('err_not_on_duty') end
    local now, pos = os.time(), P.pos(src)
    if not pos then return fail('err_generic') end
    if backupAt[src] and now - backupAt[src] < Config.BackupSeconds then return fail('err_backup_cooldown') end
    backupAt[src] = now
    local name, n = P.nameOf(src), 0
    for id in pairs(duty) do
        if id ~= src and P.available(id) then
            n = n + 1
            notify(id, 'backup_call', 'warn', nil, name)
            TriggerClientEvent('rsg-police:client:backup', id, src, pos)
        end
    end
    notify(src, 'backup_sent', 'info', nil, n)
    return { ok = true }
end)

---------------------------------------------------------------- the stun gun
local function ensureItem()
    local gun, inv = Config.StunGun, exports['rsg-inventory']
    if not gun then return end
    for _ = 1, 60 do
        if GetResourceState('rsg-inventory') == 'started' then
            local ok, items = pcall(function() return inv:Items() end)
            if ok and type(items) == 'table' and next(items) then
                if not items[gun.name] then
                    local added, err = inv:AddItemDefinition(gun.name, gun.item)
                    if not added then print(('^1[rsg-police] item %s was not added: %s^0'):format(gun.name, tostring(err))) end
                end
                return
            end
        end
        Wait(1000)
    end
end

---------------------------------------------------------------- events
AddEventHandler('rsg-core:server:jobChanged', function(src, job)
    if duty[src] and (not job or job.name ~= Config.Job) then P.endDuty(src, 'end_job') end
end)

local function gone(src)
    P.endDuty(src, 'logout', true)
    P.custodyGone(src)
    P.jailGone(src)
    busy[src], startedAt[src], vehicleAt[src], backupAt[src] = nil, nil, nil, nil
end
AddEventHandler('rsg-core:server:playerUnloaded', gone)
AddEventHandler('playerDropped', function() gone(source) end)

AddEventHandler('onResourceStart', function(res)
    if res == GetCurrentResourceName() or res == 'rsg-inventory' then CreateThread(ensureItem) end
end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for src, s in pairs(duty) do
        P.remove(s.veh)
        P.dropCallout(src, s)
    end
end)

exports('IsOnDuty', function(src) return duty[tonumber(src)] ~= nil end)
exports('GetOfficers', function()
    local out = {}
    for src in pairs(duty) do if P.available(src) then out[#out + 1] = src end end
    return out
end)
