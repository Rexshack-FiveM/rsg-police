# rsg-police

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

A police job. Officers go on duty at a station, take a patrol vehicle, cuff and arrest players, write fines and send people to prison. When it is quiet, AI callouts keep a patrol busy: wanted people, stolen cars, armed gangs and drug deals.

## For officers
1. Go to the police station in **Mission Row** or **Paleto Bay** and choose **Go on duty**. Police has to be your working job (`/jobs`).
2. Take a **vehicle** at the car marker outside the station (on the map while on duty), or at the duty point. Hold Left Alt, aim at the marker, click and choose. A higher rank can choose from more vehicles. Going off duty puts the vehicle away.
3. **Callouts** come while you sit in your patrol vehicle. Press **G** to accept, and follow the route.
4. Suspects run, fight or give up. Aim at them, use the stun gun or wear them out. When they give up, put them in cuffs with **E**, lead them to your vehicle and bring them to a station.
5. **Players**: aim at them with rsg-target (Left Alt) to cuff, lead, put in a vehicle or charge.
6. **F6** opens the tablet: charges, earlier records, number plates, the wanted list and, for the chief, staff and prisoners.
7. `/backup` shows your position to every officer on duty. Go off duty at the station, or anywhere with `/policeduty`.

Crimes in the other RSG resources already alert everybody who works for the police.

## Prison
A player in cuffs can be sent to Bolingbroke from the booking point of a station. A panel shows the time left. Belongings are kept and given back on release. Leaving the server does not shorten the time: only time spent in the game counts.

## Becoming an officer
With rsg-jobcentre, players apply at the job centre and need citizen reputation level 2. Without it nobody can sign up by themselves, because officers can fine and jail other players. Hire the first chief with `/setjob [id] police 2`. The chief hires, promotes and dismisses officers in the tablet. To let everybody join at a station, set `Config.OpenHiring = true`.

## Install
1. Requires oxmysql and rsg-core. rsg-core 2.15.1 adds the Discord channel. Add `ensure rsg-police` to server.cfg after rsg-core and rsg-inventory.
2. The three tables are created on the first start. To do it yourself, import `sql/rsg-police.sql` and set `Config.AutoDatabase = false`.
3. Used when they run: rsg-inventory 2.12.0 (stun gun in the police armory, belongings of prisoners), rsg-target, rsg-dealership (owners of number plates), rsg-fuel, rsg-economy, rsg-reputation 1.2.16 (history text), rsg-phone and rsg-anticheat.

The item `weapon_stungun` (230 g) is added by itself when it is missing.

Settings: `shared/config.lua`; places, suspects and cars: `shared/locations.lua`. Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

See DOCS.md for details.

## Discord log
Uses the shared webhook system of rsg-core, channel `police`. Set `set rsg_webhook_police "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Logged: hiring, promotions and dismissals (`Config.LogHire`), going off duty (`Config.LogDuty`), players cuffed or leaving while cuffed (`Config.LogCuffs`), fines and prison (`Config.LogCharges`), early releases (`Config.LogRelease`) and, off by default, finished callouts (`Config.LogCallouts`).

## 1.1.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0. Officers apply at the job centre and need citizen reputation level 2; the chief is still appointed by staff.

## 1.2.0: wanted list
The tablet has a new page, **Wanted**. Officers put somebody on it with their full name and the charges. The next fine or arrest takes them off again, and entries end after `Config.Wanted.days` (14). The police drone of rsg-drone recognises these people, and the suspects of AI callouts. The new table `rsg_police_wanted` is created on start. Discord: `Config.LogWanted`.

## 1.3.0: impounding
An officer on duty can send an empty car that belongs to a player to the impound lot of rsg-garages: aim at it with rsg-target and choose **Impound**, or stand next to it and use `/impound`. The owner gets a message and pays to get it back. `Config.ImpoundGrade` is the lowest rank that can do it, `Config.LogImpound` logs it to Discord. Needs rsg-garages 1.0.0 and rsg-dealership 1.12.0.

## 1.4.0: security cameras
The tablet has a page **Cameras** while rsg-cctv is running. It closes the tablet and opens the camera page: public cameras, evidence, and private cameras with the owner's permission or a warrant (`exports['rsg-cctv']:Open('police')`).

## 1.5.0: new patrol cars
Three cars from the newest game updates: **Buffalo Cruiser** (every rank), **Buffalo STX Pursuit** (from Officer) and **Ignus Pursuit** (Chief only). The Ignus has two seats, so a suspect rides in the front. An officer whose game does not have a car does not see it in the list. The Ignus needs game build 3889, the Buffalos 3751.

## 1.6.0: four more patrol cars
**Terminus Patrol** and **Outreach Faction** (every rank), **Caracara Pursuit** and **Coquette D10 Pursuit** (from Officer). None of them has a mounted weapon. The Faction and the Coquette have two seats, so a suspect rides in the front. They need game build 3407; an officer whose game does not have a car does not see it in the list. Change the ranks in `Config.Vehicles`. For the separate lights and siren keys, use rsg-sirens 1.0.1.

## 1.7.0: number plate recognition
With rsg-anpr running, the tablet has a page **ANPR**: the watch list of number plates and the cameras along the roads. rsg-anpr also puts a plate reader in patrol cars, and warns officers about cars whose owner is on the wanted list.

## Lights and siren
With rsg-sirens running: **Q** lights, **,** siren, **.** next tone, hold **E** for the air horn. Without it, the horn key switches lights and siren together.

## 1.8.1: custom number plates
The number plate search of the tablet also finds a car by the plate it had before (for 30 days, `Config.Plates.KeepDays` in rsg-dealership 1.15.0), and shows both. Spaces in a plate no longer matter.

## 1.8.2: object gizmo
The accept key does nothing while the player places a prop with rsg-gizmo, which uses the same key.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## License
Copyright (C) 2026 RexShack. Released under the [GNU General Public License v3.0](LICENSE) (GPLv3).
