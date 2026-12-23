-- AI callouts. The server picks the kind, the place and the people, and pays. The officer's game makes the suspects and runs them;
-- the server only believes what it can see: the peds, where they are, and where the officer is.
local core, guarded, fail, notify = P.core, P.guarded, P.fail, P.notify
local C, Pay = Config.Callouts, Config.Pay
local nextId = 0
local SCENE = 220.0 -- metres from the place at which the officer's game may make the suspects

-- Model numbers can arrive signed or unsigned, so they are compared as unsigned.
local function isModel(ent, name) return (GetEntityModel(ent) & 0xFFFFFFFF) == (joaat(name) & 0xFFFFFFFF) end
local function pick(list) return list[math.random(#list)] end
local function spotPos(i) local s = Config.Spots[i] return vector3(s.x, s.y, s.z) end
local function delay() return os.time() + math.random(C.every[1], C.every[2]) end

local function view(c)
    local list = {}
    for i, s in ipairs(c.suspects) do list[i] = { net = s.net, state = s.state } end
    return { id = c.id, kind = c.kind, spot = c.spot, state = c.state, suspects = list, evidence = c.evidence }
end
local function send(src, s) TriggerClientEvent('rsg-police:client:callout', src, s.callout and view(s.callout) or nil) end

local function cleanup(c)
    for _, s in ipairs(c.suspects) do P.remove(P.entity(s.net, 1)) end
    P.remove(P.entity(c.car, 2))
end

-- Ends the callout without pay.
function P.dropCallout(src, s, reason)
    s.offer = nil
    local c = s.callout
    if not c then return end
    s.callout, s.nextOffer = nil, delay()
    cleanup(c)
    if not P.duty[src] then return end -- went off duty: the client is told separately
    TriggerClientEvent('rsg-police:client:callout', src, nil)
    if reason then notify(src, reason, 'warn') end
end

---------------------------------------------------------------- offers
local function randomKind()
    local total = 0
    for _, n in pairs(C.chance) do total = total + n end
    if total <= 0 then return end
    local roll = math.random() * total
    for _, kind in ipairs({ 'suspect', 'pursuit', 'gang', 'drugs' }) do
        roll = roll - (C.chance[kind] or 0)
        if roll < 0 then return kind end
    end
end

local function randomSpot(pos)
    local used, near = {}, {}
    for _, s in pairs(P.duty) do
        if s.callout then used[s.callout.spot] = true end
        if s.offer then used[s.offer.spot] = true end
    end
    for i = 1, #Config.Spots do
        local d = #(pos - spotPos(i))
        if not used[i] and d >= C.distance[1] and d <= C.distance[2] then near[#near + 1] = i end
    end
    return #near > 0 and pick(near) or nil
end

local function offer(src, s, now)
    if s.offer then
        if now >= s.offer.till then
            s.offer, s.nextOffer = nil, delay()
            TriggerClientEvent('rsg-police:client:offer', src, nil)
        end
        return
    end
    if s.callout or not s.offers or now < s.nextOffer or not P.available(src) then return end
    if not s.veh or not DoesEntityExist(s.veh) or GetVehiclePedIsIn(GetPlayerPed(src), false) ~= s.veh then return end
    local kind, spot = randomKind(), randomSpot(P.pos(src))
    if not kind or not spot then s.nextOffer = delay() return end
    s.offer = { kind = kind, spot = spot, till = now + C.offerSeconds }
    TriggerClientEvent('rsg-police:client:offer', src, { kind = kind, spot = spot })
    notify(src, 'callout_' .. kind, 'warn')
end

-- Who and what waits at the place.
local function plan(kind)
    local out = { peds = {} }
    local function add(model, weapon, mood) out.peds[#out.peds + 1] = { model = model, weapon = weapon, mood = mood } end
    if kind == 'gang' or kind == 'drugs' then
        local gang = pick(Config.Gangs)
        for _ = 1, kind == 'gang' and 3 or 2 do add(pick(gang), pick(Config.GangWeapons), 'fight') end
        return out
    end
    if kind == 'pursuit' then out.car = pick(Config.StolenCars) end
    for _ = 1, kind == 'pursuit' and math.random() < 0.4 and 2 or 1 do
        local roll = math.random(100)
        local mood = roll <= Config.Moods.run and 'run' or roll <= Config.Moods.run + Config.Moods.fight and 'fight' or 'surrender'
        add(pick(Config.Suspects), mood == 'fight' and pick(Config.SuspectWeapons) or nil, mood)
    end
    return out
end

---------------------------------------------------------------- the end
local function finish(src, s)
    local c = s.callout
    local booked, handled, all = 0, 0, true
    for _, x in ipairs(c.suspects) do
        if x.state == 'booked' then booked = booked + 1 else all = false end
        if x.state ~= 'gone' then handled = handled + 1 end
    end
    s.callout, s.nextOffer = nil, delay()
    cleanup(c)
    TriggerClientEvent('rsg-police:client:callout', src, nil)
    if handled == 0 and c.evidence ~= 'done' then return notify(src, 'callout_failed', 'warn') end

    local base = Pay.base + Pay.perKm * c.km + Pay.suspect * booked + (all and Pay.clean or 0) + (c.evidence == 'done' and Pay.evidence or 0)
    s.callouts = s.callouts + 1
    local sum = P.pay(src, base)
    notify(src, 'callout_done', 'success', 'money', booked, #c.suspects, sum)
    P.reputation(src, Config.Reputation and Config.Reputation.callout)
    P.sendDuty(src)
    if Pay.partner > 0 then
        for id, o in pairs(P.duty) do
            local gap = id ~= src and P.available(id) and P.gap(src, id)
            if gap and gap <= Pay.partnerDistance and not o.callout then
                local part = P.pay(id, base * Pay.partner / 100)
                if part > 0 then notify(id, 'callout_partner', 'success', 'money', part) end
                P.sendDuty(id)
            end
        end
    end
    P.log(Config.LogCallouts, 'callout', { src = src, title = 'Callout finished', level = 'success', fields = {
        { name = 'Kind', value = c.kind }, { name = 'Arrested', value = ('%d of %d'):format(booked, #c.suspects) }, { name = 'Paid', value = '$' .. sum } } })
end

-- Moves the callout on after something changed.
local function advance(src, s)
    local c = s.callout
    local open = false
    for _, x in ipairs(c.suspects) do if x.state == 'free' or x.state == 'cuffed' then open = true end end
    if not open and (not c.evidence or c.evidence == 'done') then return finish(src, s) end
    send(src, s)
end

local function tick(src, s, now)
    offer(src, s, now)
    local c = s.callout
    if not c then return end
    if core:IsDead(src) ~= false then return P.dropCallout(src, s, 'callout_down') end
    if now - c.at > C.minutes * 60 then return P.dropCallout(src, s, 'callout_late') end
    if c.state ~= 'scene' then return end
    local changed = false
    for _, x in ipairs(c.suspects) do
        if x.state == 'free' or x.state == 'cuffed' then
            local ped = P.entity(x.net, 1)
            if not ped then
                x.missing = (x.missing or 0) + 1
                if x.missing >= 10 then x.state, changed = 'gone', true end
            else
                x.missing = 0
                if GetEntityHealth(ped) <= 0 then x.state, changed = 'dead', true end
            end
        end
    end
    if changed then advance(src, s) end
end

CreateThread(function()
    while true do
        Wait(1000)
        local now, list = os.time(), {}
        for src in pairs(P.duty) do list[#list + 1] = src end
        for _, src in ipairs(list) do if P.duty[src] then P.try(tick, src, P.duty[src], now) end end
    end
end)

---------------------------------------------------------------- requests
local function current(src, state)
    if not P.available(src) then return end
    local s = P.duty[src]
    if s.callout and (not state or s.callout.state == state) then return s, s.callout end
end

guarded('offers', function(src)
    local s = P.available(src) and P.duty[src]
    if not s or not C.enabled then return fail('err_not_on_duty') end
    s.offers = not s.offers
    if not s.offers and s.offer then
        s.offer = nil
        TriggerClientEvent('rsg-police:client:offer', src, nil)
    end
    notify(src, s.offers and 'offers_on' or 'offers_off', 'info')
    P.sendDuty(src)
    return { ok = true }
end)

guarded('accept', function(src)
    local s = P.available(src) and P.duty[src]
    if not s or not s.offer or s.callout then return fail('err_no_callout') end
    local o, pos = s.offer, P.pos(src)
    s.offer = nil
    TriggerClientEvent('rsg-police:client:offer', src, nil)
    nextId = nextId + 1
    s.callout = { id = nextId, kind = o.kind, spot = o.spot, state = 'go', at = os.time(), suspects = {}, km = #(pos - spotPos(o.spot)) / 1000 }
    send(src, s)
    return { ok = true }
end)

guarded('drop', function(src)
    local s = P.duty[src]
    if not s or not s.callout then return fail('err_no_callout') end
    P.dropCallout(src, s, 'callout_dropped')
    return { ok = true }
end)

-- The officer is close: their game gets told who to make.
guarded('scene', function(src, id)
    local s, c = current(src, 'go')
    if not s or c.id ~= id or c.plan or #(P.pos(src) - spotPos(c.spot)) > SCENE then return fail('err_generic') end
    c.plan = plan(c.kind)
    return { ok = true, plan = c.plan }
end)

guarded('spawned', function(src, id, nets, car)
    local s, c = current(src, 'go')
    if not s or c.id ~= id or not c.plan or type(nets) ~= 'table' then return fail('err_generic') end
    local spot, list, used = spotPos(c.spot), {}, {}
    for i, p in ipairs(c.plan.peds) do
        local ped = P.entity(nets[i], 1)
        if not ped or used[ped] or IsPedAPlayer(ped) or not isModel(ped, p.model) or NetworkGetEntityOwner(ped) ~= src
            or #(GetEntityCoords(ped) - spot) > 150.0 then
            P.dropCallout(src, s, 'callout_empty')
            return fail('err_generic')
        end
        used[ped] = true
        list[i] = { net = nets[i], state = 'free' }
    end
    local veh = c.plan.car and P.entity(car, 2)
    if veh and isModel(veh, c.plan.car) and NetworkGetEntityOwner(veh) == src then c.car = car end
    c.suspects, c.state, c.sceneAt = list, 'scene', os.time()
    if c.kind == 'drugs' then c.evidence = 'ground' end
    send(src, s)
    return { ok = true }
end)

-- Nothing could be made there (a model that does not load, for example).
guarded('empty', function(src, id)
    local s, c = current(src, 'go')
    if s and c.id == id then P.dropCallout(src, s, 'callout_empty') end
    return { ok = true }
end)

guarded('arrest', function(src, i)
    local s, c = current(src, 'scene')
    local x = s and c.suspects[i]
    local ped = x and x.state == 'free' and P.entity(x.net, 1)
    if not ped or GetEntityHealth(ped) <= 0 or #(GetEntityCoords(ped) - P.pos(src)) > 5.0 then return fail('err_got_away') end
    x.state = 'cuffed'
    send(src, s)
    return { ok = true }
end)

guarded('lost', function(src, i)
    local s, c = current(src, 'scene')
    local x = s and c.suspects[i]
    if not x or x.state ~= 'free' then return fail('err_generic') end
    x.state = 'gone'
    P.remove(P.entity(x.net, 1))
    notify(src, 'suspect_lost', 'warn')
    advance(src, s)
    return { ok = true }
end)

guarded('evidence', function(src)
    local s, c = current(src, 'scene')
    if not s or c.evidence ~= 'ground' or #(P.pos(src) - spotPos(c.spot)) > 6.0 then return fail('err_generic') end
    for _, x in ipairs(c.suspects) do if x.state == 'free' then return fail('err_not_safe') end end
    c.evidence = 'carried'
    advance(src, s)
    return { ok = true }
end)

guarded('book', function(src)
    local s, c = current(src, 'scene')
    if not s then return fail('err_no_callout') end
    if not P.atBooking(src) then return fail('err_booking') end
    if os.time() - c.sceneAt < 20 then return fail('err_busy') end
    local pos, any = P.pos(src), false
    for _, x in ipairs(c.suspects) do
        local ped = x.state == 'cuffed' and P.entity(x.net, 1)
        if ped and #(GetEntityCoords(ped) - pos) <= 12.0 then
            x.state, any = 'booked', true
            P.remove(ped)
        end
    end
    if c.evidence == 'carried' then c.evidence, any = 'done', true end
    if not any then return fail('err_nobody_booked') end
    advance(src, s)
    return { ok = true }
end)

-- Staff: /policetest [suspect|pursuit|gang|drugs] offers a callout at once.
RegisterCommand('policetest', function(src, a)
    if src == 0 then return print('Use this command in game.') end
    if not IsPlayerAceAllowed(src, Config.Ace) then return notify(src, 'err_access', 'error') end
    local s = P.duty[src]
    if not s or s.callout then return notify(src, s and 'err_has_callout' or 'err_not_on_duty', 'warn') end
    local kind = C.chance[a[1] or ''] and a[1] or 'suspect'
    local spot = randomSpot(P.pos(src))
    if not spot then return notify(src, 'err_no_callout', 'warn') end
    s.offer = { kind = kind, spot = spot, till = os.time() + C.offerSeconds }
    TriggerClientEvent('rsg-police:client:offer', src, { kind = kind, spot = spot })
end, false)
