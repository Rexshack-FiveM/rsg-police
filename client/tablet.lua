-- The tablet: charges, records, number plates, staff and prisoners. The page only asks; the server checks everything.
local isOpen = false

local function close()
    if not isOpen then return end
    isOpen = false
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'closeTablet' })
end
P.closeTablet = close

-- person: server id of the player to start with.
function P.openTablet(person)
    if isOpen or not P.state or IsPauseMenuActive() or IsNuiFocused() or IsEntityDead(PlayerPedId()) then return end
    local data = P.request('tablet')
    if not data or isOpen or not P.state or IsNuiFocused() then return end
    isOpen = true
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    SendNUIMessage({ action = 'openTablet', labels = LocaleTable(), data = data, person = person, cameras = GetResourceState('rsg-cctv') == 'started', anpr = GetResourceState('rsg-anpr') == 'started' })
    CreateThread(function()
        while isOpen do
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true) -- push to talk
            if IsEntityDead(PlayerPedId()) then close() end
            Wait(0)
        end
    end)
end

RegisterNUICallback('close', function(_, cb) close() cb({ ok = true }) end)
-- These pages live in other resources (rsg-cctv, rsg-anpr): this one closes and that one opens.
local function elsewhere(name, open)
    RegisterNUICallback(name, function(_, cb)
        cb({ ok = true })
        if not isOpen then return end
        close()
        CreateThread(function()
            Wait(150)
            pcall(open)
        end)
    end)
end
elsewhere('cameras', function() exports['rsg-cctv']:Open('police') end)
elsewhere('anpr', function() exports['rsg-anpr']:Open() end)
-- While a text box has the cursor the game gets no keys.
RegisterNUICallback('typing', function(data, cb)
    cb({})
    if isOpen then SetNuiFocusKeepInput(not (type(data) == 'table' and data.on == true)) end
end)

local GENERIC = { ok = false, err = 'err_generic' }
-- Requests of the page and the fields each one sends on.
local ASKS = { tablet = {}, person = { 'id' }, charge = { 'id', 'charges', 'jail' }, search = { 'text' }, record = { 'cid' }, plate = { 'plate' },
    wanted = {}, wantedAdd = { 'name', 'charges' }, wantedRemove = { 'cid' },
    staff = {}, recruit = { 'id' }, grade = { 'id', 'grade' }, dismiss = { 'id' }, unjail = { 'id' } }
for name, fields in pairs(ASKS) do
    RegisterNUICallback(name, function(data, cb)
        if not isOpen or type(data) ~= 'table' then return cb(GENERIC) end
        local res = Callback.await(name, data[fields[1]], data[fields[2]], data[fields[3]]) or GENERIC
        if name == 'plate' and res.car then
            local label = GetLabelText(GetDisplayNameFromVehicleModel(joaat(res.car.model)))
            if label ~= 'NULL' then res.car.model = label end
        end
        cb(res)
    end)
end

RegisterCommand(Config.Tablet.command, function()
    if isOpen then return close() end
    if IsNuiFocused() then return end
    if not P.state then
        if P.player and P.player.job and P.player.job.name == Config.Job then P.notify('err_not_on_duty', 'warn') end
        return
    end
    P.openTablet()
end, false)
RegisterKeyMapping(Config.Tablet.command, L('key_tablet'), 'keyboard', Config.Tablet.key or '')

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and isOpen then
        SetNuiFocusKeepInput(false)
        SetNuiFocus(false, false)
    end
end)
