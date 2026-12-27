-- Fines, prison, the records and the tablet.
local core, guarded, fail, notify = P.core, P.guarded, P.fail, P.notify
local J = Config.Jail
local jailed = {}    -- [src] = { cid, left (seconds), items, saveAt }
local jailQueue = {} -- [src] = true while a sentence is being loaded or started
local chargedAt, searchAt = {}, {}
local paidFor = {}   -- [officer citizenid|suspect citizenid] = os.time() of the last paid arrest
local ready = false
local charges = {}
for _, c in ipairs(Config.Charges) do charges[c.id] = c end

MySQL.ready(function()
    if Config.AutoDatabase then
        for query in LoadResourceFile(GetCurrentResourceName(), 'sql/rsg-police.sql'):gmatch('[^;]+') do
            if query:find('%S') then MySQL.query.await(query) end
        end
    end
    ready, P.ready = true, true
end)

function P.isJailed(src) return jailed[src] ~= nil or jailQueue[src] ~= nil end
exports('IsJailed', function(src) return jailed[tonumber(src)] ~= nil end)

---------------------------------------------------------------- prison
local function save(j) MySQL.update('UPDATE rsg_police_jail SET seconds = ? WHERE citizenid = ?', { j.left, j.cid }) end

local function toPrison(src)
    P.grace(src, 15)
    if GetPlayerRoutingBucket(src) ~= 0 then SetPlayerRoutingBucket(src, 0) end
    TriggerClientEvent('rsg-police:client:toPrison', src, math.random(#Config.Prison.spots))
end

local function enter(src, cid, seconds, items)
    jailed[src] = { cid = cid, left = seconds, items = items, saveAt = os.time() + J.saveSeconds, checkAt = os.time() + 15 }
    if P.duty[src] then P.endDuty(src, 'duty_ended') end
    P.uncuff(src)
    TriggerClientEvent('rsg-police:client:jail', src, seconds)
    toPrison(src)
end

-- Starts a sentence. False when it could not be saved.
local function sentence(src, cid, minutes)
    if jailQueue[src] then return false end
    jailQueue[src] = true
    local seconds = minutes * 60
    local items = J.takeItems and GetResourceState('rsg-inventory') == 'started'
    local ok = pcall(MySQL.query.await, 'INSERT INTO rsg_police_jail (citizenid, seconds, items) VALUES (?, ?, 0) ON DUPLICATE KEY UPDATE seconds = VALUES(seconds)', { cid, seconds })
    jailQueue[src] = nil
    if not ok then return false end
    if core:GetCitizenId(src) ~= cid then return true end -- left meanwhile: it starts when they come back
    -- The flag is written after the items are really in storage, so nobody is given back what was never taken.
    if items and exports['rsg-inventory']:ConfiscateInventory(src) then
        MySQL.update('UPDATE rsg_police_jail SET items = 1 WHERE citizenid = ?', { cid })
    else
        items = false
    end
    enter(src, cid, seconds, items)
    return true
end

-- free: released early by somebody, so it is not the end of the sentence.
local function release(src, free)
    local j = jailed[src]
    if not j then return false end
    jailed[src] = nil
    MySQL.update('DELETE FROM rsg_police_jail WHERE citizenid = ?', { j.cid })
    if j.items and GetResourceState('rsg-inventory') == 'started' then exports['rsg-inventory']:ReturnInventory(src) end
    P.grace(src, 15)
    TriggerClientEvent('rsg-police:client:free', src)
    notify(src, free and 'jail_released' or 'jail_over', 'success')
    return true
end

local function resume(src)
    local cid = core:GetCitizenId(src)
    if not cid or jailed[src] or jailQueue[src] then return end
    jailQueue[src] = true
    while not ready do Wait(200) end
    local ok, row = pcall(MySQL.single.await, 'SELECT seconds, items FROM rsg_police_jail WHERE citizenid = ?', { cid })
    jailQueue[src] = nil
    if ok and row and core:GetCitizenId(src) == cid then
        enter(src, cid, math.max(1, tonumber(row.seconds) or 1), row.items == true or tonumber(row.items) == 1)
    end
end
AddEventHandler('rsg-core:server:playerSpawned', function(src) P.try(resume, src) end)
-- Somebody who dies in prison respawns at the hospital: straight back.
AddEventHandler('rsg-core:server:respawned', function(src)
    if not jailed[src] then return end
    SetTimeout(1500, function() if jailed[src] then toPrison(src) end end)
end)
AddEventHandler('rsg-core:server:characterDeleted', function(cid)
    MySQL.update('DELETE FROM rsg_police_jail WHERE citizenid = ?', { cid })
    MySQL.update('DELETE FROM rsg_police_records WHERE citizenid = ?', { cid })
end)

function P.jailGone(src)
    if jailed[src] then save(jailed[src]) end
    jailed[src], jailQueue[src], chargedAt[src], searchAt[src] = nil, nil, nil, nil
end

local function tickPrisoner(src, j, now)
    j.left = j.left - 1
    if j.left <= 0 then return release(src) end
    if now >= j.saveAt then
        j.saveAt = now + J.saveSeconds
        save(j)
    end
    if now < j.checkAt then return end
    j.checkAt = now + 5
    local pos = P.pos(src)
    if core:IsDead(src) == false and pos and (GetPlayerRoutingBucket(src) ~= 0 or #(pos - Config.Prison.centre) > Config.Prison.radius) then
        j.checkAt = now + 15
        notify(src, 'jail_back', 'warn')
        toPrison(src)
    end
end

CreateThread(function()
    while true do
        Wait(1000)
        local now, list = os.time(), {}
        for src in pairs(jailed) do list[#list + 1] = src end
        for _, src in ipairs(list) do if jailed[src] then P.try(tickPrisoner, src, jailed[src], now) end end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, j in pairs(jailed) do save(j) end
end)

-- After a restart of this resource. Clients need a moment to load their half.
CreateThread(function()
    Wait(3000)
    for _, id in ipairs(GetPlayers()) do P.try(resume, tonumber(id)) end
end)

---------------------------------------------------------------- charges
local function fineOf(c) return math.floor(tonumber(Economy.Price('fare', c.fine, 'cost')) or c.fine) end

-- Takes a fine from the bank and then from cash. Returns what could be taken.
local function take(target, amount)
    local paid = 0
    for _, account in ipairs({ 'bank', 'cash' }) do
        local part = math.min(amount - paid, math.floor(tonumber(core:GetMoney(target, account)) or 0))
        if part > 0 and core:RemoveMoney(target, account, part, 'fine:police') then paid = paid + part end
    end
    if paid > 0 then Economy.Deposit(paid, 'fine:police') end
    return paid
end

-- The same two players cannot earn money with arrests over and over.
local function mayPay(cid, targetCid)
    local now, keep = os.time(), Config.Pay.samePlayerMinutes * 60
    for k, at in pairs(paidFor) do if now - at >= keep then paidFor[k] = nil end end
    local key = cid .. '|' .. targetCid
    if paidFor[key] then return false end
    paidFor[key] = now
    return true
end

local function suspect(src, id)
    if not P.available(src) then return nil, 'err_not_on_duty' end
    local target = P.target(src, id)
    local gap = target and P.gap(src, target)
    if not gap or gap > Config.ChargeDistance + 2.0 then return nil, 'err_nobody' end
    return target
end

guarded('charge', function(src, id, list, jail)
    local target, err = suspect(src, id)
    if not target then return fail(err) end
    if type(list) ~= 'table' or #list < 1 or #list > #Config.Charges then return fail('err_no_charge') end
    if P.isJailed(target) then return fail('err_jailed') end
    local now = os.time()
    if chargedAt[src] and now - chargedAt[src] < Config.ChargeCooldown then return fail('err_busy') end
    local seen, fine, minutes, names = {}, 0, 0, {}
    for _, cid in ipairs(list) do
        local c = type(cid) == 'string' and charges[cid]
        if not c or seen[cid] then return fail('err_no_charge') end
        seen[cid] = true
        fine, minutes = fine + fineOf(c), minutes + c.minutes
        names[#names + 1] = cid
    end
    minutes = jail == true and math.min(minutes, J.maxMinutes) or 0
    if jail == true then
        if minutes < 1 then return fail('err_no_time') end
        if not P.isCuffed(target) then return fail('err_not_cuffed') end
        if not P.atBooking(src) then return fail('err_booking') end
        if core:IsDead(target) ~= false then return fail('err_down') end
    end
    chargedAt[src] = now

    local targetCid, cid, name, officer = core:GetCitizenId(target), core:GetCitizenId(src), P.nameOf(target), P.nameOf(src)
    local paid = take(target, fine) -- first: in prison their cash is in storage with everything else
    local asked = minutes
    if minutes > 0 and not sentence(target, targetCid, minutes) then minutes = 0 end
    MySQL.insert('INSERT INTO rsg_police_records (citizenid, name, officer, charges, fine, paid, minutes, created) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        { targetCid, name, officer, json.encode(names), fine, paid, minutes, now })
    P.clearWanted(targetCid) -- caught
    if paid > 0 then notify(target, 'you_fined', 'warn', 'money', paid) end
    if minutes > 0 then notify(target, 'you_jailed', 'warn', 'lock', minutes) end
    notify(src, 'charged', 'success', nil, name, paid, fine)
    if minutes > 0 and cid and mayPay(cid, targetCid) then
        local s, sum = P.duty[src], P.pay(src, Config.Pay.arrest)
        if s then s.arrests = s.arrests + 1 end
        if sum > 0 then notify(src, 'paid_arrest', 'success', 'money', sum) end
        P.reputation(src, Config.Reputation and Config.Reputation.arrest)
        P.sendDuty(src)
    end
    P.log(Config.LogCharges, minutes > 0 and 'jail' or 'fine', { src = src, target = target, title = minutes > 0 and 'Player sent to prison' or 'Player fined', level = 'warn', fields = {
        { name = 'Charges', value = table.concat(names, ', ') }, { name = 'Fine', value = ('$%d of $%d'):format(paid, fine) }, { name = 'Minutes', value = tostring(minutes) } } })
    if minutes < asked then return fail('err_generic') end -- fined, but the sentence could not be saved
    return { ok = true, paid = paid, minutes = minutes }
end)

local function unjail(src, target)
    if not jailed[target] then return false end
    release(target, true)
    P.log(Config.LogRelease, 'release', { src = src > 0 and src or nil, target = target, title = 'Released from prison early', level = 'admin' })
    return true
end

-- Staff: /unjail [id]
RegisterCommand('unjail', function(src, a)
    if src ~= 0 and not IsPlayerAceAllowed(src, Config.Ace) then return notify(src, 'err_access', 'error') end
    local target = math.tointeger(tonumber(a[1]))
    local ok = target ~= nil and unjail(src, target)
    if src == 0 then print(L(ok and 'done' or 'err_not_jailed')) else notify(src, ok and 'done' or 'err_not_jailed', ok and 'success' or 'warn') end
end, false)

---------------------------------------------------------------- the tablet
local function decode(raw)
    local ok, t = pcall(json.decode, raw or '')
    return ok and type(t) == 'table' and t or {}
end

local function history(cid)
    local rows = MySQL.query.await('SELECT officer, charges, fine, paid, minutes, created FROM rsg_police_records WHERE citizenid = ? ORDER BY id DESC LIMIT 25', { cid }) or {}
    for _, r in ipairs(rows) do r.charges = decode(r.charges) end
    return rows
end

-- What the first page shows: who is close enough to charge, and what for.
guarded('tablet', function(src)
    if not P.available(src) then return fail('err_not_on_duty') end
    local near = {}
    for _, id in ipairs(GetPlayers()) do
        local other = P.target(src, tonumber(id))
        local gap = other and P.gap(src, other)
        if gap and gap <= Config.ChargeDistance and not jailed[other] then
            near[#near + 1] = { id = other, name = P.nameOf(other), cuffed = P.isCuffed(other), wanted = P.isWanted(core:GetCitizenId(other)) }
        end
    end
    local list = {}
    for i, c in ipairs(Config.Charges) do list[i] = { id = c.id, fine = fineOf(c), minutes = c.minutes } end
    local boss = P.boss(src)
    return { ok = true, near = near, charges = list, booking = P.atBooking(src), boss = boss == true, maxMinutes = J.maxMinutes }
end)

guarded('person', function(src, id)
    local target, err = suspect(src, id)
    if not target then return fail(err) end
    return { ok = true, name = P.nameOf(target), records = history(core:GetCitizenId(target)) }
end)

local function mayLook(src)
    if not P.available(src) then return 'err_not_on_duty' end
    local now = GetGameTimer()
    if searchAt[src] and now - searchAt[src] < 800 then return 'err_busy' end
    searchAt[src] = now
end

guarded('search', function(src, text)
    local err = mayLook(src)
    if err then return fail(err) end
    if type(text) ~= 'string' then return fail('err_text') end
    text = text:gsub('^%s+', ''):gsub('%s+$', '')
    if #text < 2 or #text > 60 then return fail('err_text') end
    local like = '%' .. text:gsub('[\\%%_]', '\\%0') .. '%'
    return { ok = true, people = MySQL.query.await('SELECT citizenid, MAX(name) AS name, COUNT(*) AS entries, MAX(created) AS last FROM rsg_police_records WHERE name LIKE ? GROUP BY citizenid ORDER BY last DESC LIMIT 20', { like }) or {} }
end)

guarded('record', function(src, cid)
    local err = mayLook(src)
    if err then return fail(err) end
    if type(cid) ~= 'string' or #cid > 12 then return fail('err_generic') end
    return { ok = true, records = history(cid) }
end)

guarded('plate', function(src, plate)
    local err = mayLook(src)
    if err then return fail(err) end
    plate = type(plate) == 'string' and plate:upper():gsub('^%s+', ''):gsub('%s+$', '') or ''
    if #plate < 2 or #plate > 8 then return fail('err_text') end
    if GetResourceState('rsg-dealership') ~= 'started' then return { ok = true, plate = plate } end
    -- Also a plate the car had before, and one typed without its spaces (rsg-dealership 1.15.0).
    local found, now = pcall(function() return exports['rsg-dealership']:FindPlate(plate) end)
    local asked = plate
    if found and type(now) == 'string' then plate = now end
    local row = MySQL.single.await('SELECT v.plate, v.model, v.status, c.data FROM rsg_dealership_vehicles v LEFT JOIN rsg_characters c ON c.citizenid = v.citizenid WHERE v.plate = ?', { plate })
    if not row then return { ok = true, plate = plate } end
    local ci = decode(row.data).charinfo or {}
    local was = asked:gsub(' ', '') ~= plate:gsub(' ', '') and asked or nil
    return { ok = true, plate = plate, was = was, car = { model = row.model, owner = ('%s %s'):format(ci.firstname or '-', ci.lastname or '') } }
end)

---------------------------------------------------------------- staff and prisoners (for the boss)
local function gradeOf(src)
    for _, j in ipairs(core:GetPlayerJobs(src) or {}) do if j.name == Config.Job then return j.grade, j.gradeLabel end end
end

guarded('staff', function(src)
    if not P.boss(src) then return fail('err_grade') end
    local officers, near, prisoners = {}, {}, {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if core:GetCitizenId(id) then
            local grade, label = gradeOf(id)
            if grade then officers[#officers + 1] = { id = id, name = P.nameOf(id), grade = grade, label = label, duty = P.duty[id] ~= nil, me = id == src }
            elseif id ~= src then
                local gap = P.gap(src, id)
                if gap and gap <= Config.ChargeDistance then near[#near + 1] = { id = id, name = P.nameOf(id) } end
            end
        end
    end
    for id, j in pairs(jailed) do prisoners[#prisoners + 1] = { id = id, name = P.nameOf(id), left = j.left } end
    local grades = {}
    for g, label in pairs((core:GetJobs()[Config.Job] or {}).grades or {}) do grades[#grades + 1] = { grade = tonumber(g), label = label } end
    table.sort(grades, function(a, b) return a.grade < b.grade end)
    return { ok = true, officers = officers, near = near, prisoners = prisoners, grades = grades }
end)

guarded('recruit', function(src, id)
    if not P.boss(src) then return fail('err_grade') end
    local target = P.target(src, id)
    local gap = target and P.gap(src, target)
    if not gap or gap > Config.ChargeDistance + 2.0 then return fail('err_nobody') end
    if core:HasJob(target, Config.Job) then return fail('err_has_job') end
    if core:JobLimitReached(target, Config.Job) then return fail('err_target_limit') end
    if not core:AddJob(target, Config.Job, Config.Grade) then return fail('err_generic') end
    notify(target, 'hired_by', 'success', 'briefcase', P.nameOf(src))
    P.log(Config.LogHire, 'hire', { src = src, target = target, title = 'Hired for the police', level = 'info' })
    return { ok = true }
end)

-- Somebody of a lower grade than the boss who asks.
local function subordinate(src, id)
    local ok, mine = P.boss(src)
    local target = ok and P.target(src, id)
    local grade = target and gradeOf(target)
    if not grade or grade >= mine then return end
    return target, mine
end

guarded('grade', function(src, id, grade)
    local target, mine = subordinate(src, id)
    if not target or math.type(grade) ~= 'integer' or grade < 0 or grade > mine then return fail('err_grade') end
    if not core:AddJob(target, Config.Job, grade) then return fail('err_generic') end
    local _, label = gradeOf(target)
    notify(target, 'new_grade', 'info', 'briefcase', label or grade)
    P.log(Config.LogHire, 'grade', { src = src, target = target, title = 'Police grade changed', level = 'info', fields = { { name = 'Grade', value = tostring(label or grade) } } })
    return { ok = true }
end)

guarded('dismiss', function(src, id)
    local target = subordinate(src, id)
    if not target then return fail('err_grade') end
    if not core:RemoveJob(target, Config.Job) then return fail('err_generic') end
    notify(target, 'dismissed', 'warn', 'briefcase')
    P.log(Config.LogHire, 'dismiss', { src = src, target = target, title = 'Dismissed from the police', level = 'warn' })
    return { ok = true }
end)

guarded('unjail', function(src, id)
    if not P.boss(src) or not P.available(src) then return fail('err_grade') end
    if math.type(id) ~= 'integer' or id == src or not unjail(src, id) then return fail('err_not_jailed') end
    return { ok = true }
end)
