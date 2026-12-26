-- The wanted list. Officers put a character on it in the tablet; a charge takes them off again.
-- The drone of rsg-drone asks CheckPerson() who it has in front of its camera.
local core, guarded, fail = P.core, P.guarded, P.fail
local W = Config.Wanted
local list = {}  -- [citizenid] = { name, charges = { id, ... }, officer, created }
local known = {}
for _, c in ipairs(Config.Charges) do known[c.id] = true end

local function valid(w)
    return w ~= nil and (W.days <= 0 or os.time() - w.created < W.days * 86400)
end
function P.isWanted(cid) return cid ~= nil and valid(list[cid]) end

function P.clearWanted(cid)
    if not cid or not list[cid] then return false end
    list[cid] = nil
    MySQL.update('DELETE FROM rsg_police_wanted WHERE citizenid = ?', { cid })
    return true
end

CreateThread(function()
    while not P.ready do Wait(200) end
    if W.days > 0 then MySQL.query.await('DELETE FROM rsg_police_wanted WHERE created < ?', { os.time() - W.days * 86400 }) end
    for _, r in ipairs(MySQL.query.await('SELECT citizenid, name, charges, officer, created FROM rsg_police_wanted') or {}) do
        local ok, charges = pcall(json.decode, r.charges or '')
        if not list[r.citizenid] then
            list[r.citizenid] = { name = r.name, charges = ok and type(charges) == 'table' and charges or {}, officer = r.officer, created = tonumber(r.created) or 0 }
        end
    end
end)

AddEventHandler('rsg-core:server:characterDeleted', function(cid) P.clearWanted(cid) end)

---------------------------------------------------------------- the tablet
local function view()
    local out = {}
    for cid, w in pairs(list) do
        if valid(w) then out[#out + 1] = { cid = cid, name = w.name, charges = w.charges, officer = w.officer, created = w.created } end
    end
    table.sort(out, function(a, b) return a.created > b.created end)
    return { ok = true, wanted = out }
end

guarded('wanted', function(src)
    if not P.available(src) then return fail('err_not_on_duty') end
    return view()
end)

-- name: first and last name in full, so the tablet cannot be used to look through all characters.
guarded('wantedAdd', function(src, name, ids)
    if not P.available(src) then return fail('err_not_on_duty') end
    if type(name) ~= 'string' or #name > 60 then return fail('err_text') end
    name = name:gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s+', ' ')
    if #name < 2 then return fail('err_text') end
    if type(ids) ~= 'table' or #ids < 1 or #ids > #Config.Charges then return fail('err_no_charge') end
    local seen, charges = {}, {}
    for _, id in ipairs(ids) do
        if type(id) ~= 'string' or not known[id] or seen[id] then return fail('err_no_charge') end
        seen[id] = true
        charges[#charges + 1] = id
    end
    local rows = MySQL.query.await([[SELECT citizenid, full FROM (SELECT citizenid, CONCAT(TRIM(JSON_UNQUOTE(JSON_EXTRACT(data, '$.charinfo.firstname'))), ' ',
        TRIM(JSON_UNQUOTE(JSON_EXTRACT(data, '$.charinfo.lastname')))) AS full FROM rsg_characters) c WHERE LOWER(full) = LOWER(?) LIMIT 2]], { name }) or {}
    if #rows == 0 then return fail('err_unknown_person') end
    if #rows > 1 then return fail('err_same_name') end
    local cid = rows[1].citizenid
    if cid == core:GetCitizenId(src) then return fail('err_unknown_person') end
    local w = { name = tostring(rows[1].full):sub(1, 60), charges = charges, officer = P.nameOf(src), created = os.time() }
    MySQL.query.await([[INSERT INTO rsg_police_wanted (citizenid, name, charges, officer, created) VALUES (?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE name = VALUES(name), charges = VALUES(charges), officer = VALUES(officer), created = VALUES(created)]],
        { cid, w.name, json.encode(charges), w.officer, w.created })
    list[cid] = w
    P.log(Config.LogWanted, 'wanted', { src = src, title = 'Put on the wanted list', level = 'info', fields = {
        { name = 'Person', value = w.name }, { name = 'Charges', value = table.concat(charges, ', ') } } })
    return view()
end)

guarded('wantedRemove', function(src, cid)
    if not P.available(src) then return fail('err_not_on_duty') end
    local w = type(cid) == 'string' and list[cid]
    if w then
        P.clearWanted(cid)
        P.log(Config.LogWanted, 'wanted_off', { src = src, title = 'Taken off the wanted list', level = 'info', fields = { { name = 'Person', value = w.name } } })
    end
    return view()
end)

---------------------------------------------------------------- for other resources
-- ped: a ped on the server. Returns { key, name, reason } when that person is wanted, or nil.
exports('CheckPerson', function(ped)
    if type(ped) ~= 'number' or ped == 0 or not DoesEntityExist(ped) or GetEntityType(ped) ~= 1 then return end
    if IsPedAPlayer(ped) then
        for _, id in ipairs(GetPlayers()) do
            if GetPlayerPed(id) == ped then
                local cid = core:GetCitizenId(tonumber(id))
                if not P.isWanted(cid) then return end
                local names = {}
                for i, c in ipairs(list[cid].charges) do names[i] = L('charge_' .. c) end
                return { key = cid, name = list[cid].name, reason = table.concat(names, ', ') }
            end
        end
        return
    end
    -- The suspects of a callout.
    for _, s in pairs(P.duty) do
        local c = s.callout
        for i, x in ipairs(c and c.suspects or {}) do
            if x.state == 'free' and P.entity(x.net, 1) == ped then
                return { key = ('callout:%d:%d'):format(c.id, i), name = L('wanted_suspect'), reason = L('kind_' .. c.kind) }
            end
        end
    end
end)
exports('IsWantedCitizen', function(cid) return type(cid) == 'string' and P.isWanted(cid) end)
exports('IsWanted', function(src) return P.isWanted(core:GetCitizenId(tonumber(src))) end)
