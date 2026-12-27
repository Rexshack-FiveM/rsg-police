Config = {}

Config.Job = 'police'       -- job name in rsg-core Config.Jobs
Config.OpenHiring = false   -- true: anyone may sign up at a station. Officers can cuff, fine and jail players, so it is off by default
Config.Grade = 0            -- grade a new officer gets
Config.BossGrade = 2        -- from this grade: hire, promote and dismiss officers in the tablet, and release prisoners
Config.AutoDatabase = true  -- create the tables on start (false: import sql/rsg-police.sql yourself)

Config.CounterDistance = 3.0 -- metres from the duty point in a station (shared/locations.lua)
Config.UseTarget = true      -- rsg-target; without it a marker and the E key are used at the station, and the commands below for players
Config.Command = 'policeduty' -- goes on duty at a station, off duty anywhere (false for none)
Config.Blip = { sprite = 60, colour = 29, scale = 0.8 } -- station blips (false for none)
Config.Garage = { sprite = 225, colour = 29, scale = 0.7, draw = 30.0 } -- vehicle point outside: map icon while on duty, and metres from which the marker shows
Config.StartCooldown = 30    -- seconds between going on duty twice

-- Patrol vehicles. grade: lowest grade that may take it. plate: up to 4 letters, a number is added.
-- An officer whose game is too old for one of the newer cars does not see it in the list.
Config.Vehicles = {
    { model = 'police', label = 'Police Cruiser', grade = 0 },
    { model = 'polbuffalo', label = 'Buffalo Cruiser', grade = 0 },
    { model = 'polterminus', label = 'Terminus Patrol', grade = 0 },
    { model = 'polfaction2', label = 'Outreach Faction', grade = 0 }, -- two seats: a suspect rides in the front
    { model = 'police2', label = 'Police Buffalo', grade = 1 },
    { model = 'police3', label = 'Police Interceptor', grade = 1 },
    { model = 'policeb', label = 'Police Bike', grade = 1, kind = 'bike' },
    { model = 'polbuffalo6', label = 'Buffalo STX Pursuit', grade = 1 },
    { model = 'polcaracara', label = 'Caracara Pursuit', grade = 1 },
    { model = 'polcoquette4', label = 'Coquette D10 Pursuit', grade = 1 }, -- two seats: a suspect rides in the front
    { model = 'police4', label = 'Unmarked Cruiser', grade = 2 },
    { model = 'polignus', label = 'Ignus Pursuit', grade = 2 }, -- two seats: a suspect rides in the front
}
Config.Plate = 'LSPD'
Config.VehicleFuel = 100
Config.VehicleCooldown = 60  -- seconds between two vehicles for the same officer

Config.NoWantedLevel = true  -- the game's own police leave officers on duty alone

-- Handling players. Commands work next to rsg-target; each one acts on the nearest player (false for none).
Config.Commands = { cuff = 'cuff', escort = 'escort', putIn = 'putin', takeOut = 'takeout', impound = 'impound' }
Config.Cuffs = {
    distance = 2.0,   -- metres
    seconds = 3,      -- the suspect can still walk away during this time
    maxMinutes = 30,  -- cuffs come off by themselves after this long, in case the officer has left
}
Config.VehicleDistance = 5.0 -- metres to the vehicle a suspect is put in or taken out of, or that is impounded
Config.ImpoundGrade = 0      -- lowest rank that can send a player's car to the impound lot (needs rsg-garages)

-- The stun gun. It is added to the items when it is missing, and sold in the police armory of rsg-inventory.
Config.StunGun = { name = 'weapon_stungun', item = { label = 'Stun gun', weight = 230, stack = 1, weapon = { hash = 'WEAPON_STUNGUN' },
    description = 'Brings somebody down without killing them.' } }

-- What officers can charge a player with. fine: dollars (rsg-economy's fare multiplier is applied). minutes: time in prison.
-- The name of a charge is the text charge_<id> in the locales.
Config.Charges = {
    { id = 'speeding', fine = 150, minutes = 0 },
    { id = 'reckless', fine = 300, minutes = 0 },
    { id = 'trespass', fine = 200, minutes = 0 },
    { id = 'disorder', fine = 250, minutes = 2 },
    { id = 'evading', fine = 500, minutes = 3 },
    { id = 'theft', fine = 400, minutes = 3 },
    { id = 'car_theft', fine = 750, minutes = 5 },
    { id = 'assault', fine = 600, minutes = 5 },
    { id = 'weapon', fine = 750, minutes = 5 },
    { id = 'drugs', fine = 1000, minutes = 6 },
    { id = 'robbery', fine = 1500, minutes = 8 },
    { id = 'officer', fine = 1500, minutes = 8 },
    { id = 'heist', fine = 5000, minutes = 12 },
    { id = 'murder', fine = 5000, minutes = 15 },
}
Config.ChargeDistance = 5.0  -- metres between the officer and the player
Config.ChargeCooldown = 5    -- seconds between two fines or arrests by the same officer

Config.Jail = {
    maxMinutes = 30,         -- the most one arrest can give
    takeItems = true,        -- belongings are kept (rsg-inventory) and given back on release
    saveSeconds = 30,        -- how often the time left is saved
}

-- The tablet: charges, records, number plates and staff.
Config.Tablet = { command = 'policetab', key = 'F6' } -- key: players can rebind it
Config.BackupCommand = 'backup' -- marks your position for every officer on duty (false for none)
Config.BackupSeconds = 90       -- how long the mark stays, and the wait before the next one

-- The wanted list in the tablet. A police drone (rsg-drone) recognises the people on it. days: entries older than this go (0: never).
Config.Wanted = { days = 14 }

-- AI callouts, offered to officers who are in their patrol vehicle.
Config.Callouts = {
    enabled = true,
    command = 'callouts',    -- turns the offers off and on for yourself
    acceptCommand = 'policeaccept',
    acceptKey = 'G',         -- default key, players can rebind it
    dropCommand = 'policecancel',
    first = 30,              -- seconds after going on duty before the first offer
    every = { 60, 150 },     -- seconds between two offers
    offerSeconds = 30,       -- how long an offer stays open
    distance = { 400.0, 3500.0 }, -- metres from the officer
    minutes = 20,            -- not finished by then: the callout is over
    -- how often each kind comes up. Leave one out or set it to 0 to turn it off.
    chance = { suspect = 35, pursuit = 30, gang = 20, drugs = 15 },
    loseDistance = 350.0,    -- a suspect this far away ...
    loseSeconds = 15,        -- ... for this long has escaped
    runSeconds = 40,         -- somebody who runs is out of breath after this
    chaseSeconds = 150,      -- the driver of a stolen car gives up after this
    armour = 0,              -- armour of armed suspects
    accuracy = 20,           -- how well they shoot (0-100)
}
-- What a suspect does when they notice an officer, in percent. The rest gives up at once.
Config.Moods = { run = 45, fight = 20 }

-- Pay in dollars. rsg-economy's fare multiplier is applied on top. The hourly wage is in rsg-economy Config.Payroll.
Config.Pay = {
    to = 'bank',             -- 'cash' or 'bank'
    base = 40,               -- a finished callout
    perKm = 12,              -- straight line from where it was taken to the place
    suspect = 60,            -- every suspect brought to a station alive
    clean = 50,              -- extra when all of them were
    evidence = 60,           -- drugs brought to a station
    partner = 50,            -- percent of the pay for every other officer on duty who is there at the end
    partnerDistance = 40.0,
    arrest = 75,             -- a player sent to prison
    samePlayerMinutes = 30,  -- the same player gives pay and reputation once in this time
}

-- Reputation for honest work (needs rsg-reputation; its daily limits apply). false for none.
Config.Reputation = { tracks = { 'citizen', 'law' }, callout = 3, arrest = 3 }

Config.PanelPosition = 'right' -- the on-screen panel: 'right', 'left', 'top-left' or 'top'
Config.Ace = 'rsg.admin'       -- staff permission for /unjail

-- Discord log (rsg-core webhook channel "police").
Config.LogHire = true      -- hired, promoted, dismissed
Config.LogDuty = true      -- one entry when an officer goes off duty
Config.LogCuffs = true     -- players cuffed, and players who leave while cuffed
Config.LogCharges = true   -- fines and prison sentences
Config.LogWanted = true    -- put on the wanted list, or taken off by hand
Config.LogImpound = true   -- cars of players sent to the impound lot
Config.LogRelease = true   -- released before the time was up
Config.LogCallouts = false -- finished callouts
