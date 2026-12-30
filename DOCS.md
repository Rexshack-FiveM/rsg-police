# rsg-police documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
The server keeps who is on duty, who is in cuffs and who is in prison, sets the fines and moves the money. For callouts it picks the kind, the place and the people; the officer's game makes the suspects and runs them, and the server checks what it can see before it pays.

## Requirements
rsg-core (job `police`; 2.15.1 for the Discord channel) and oxmysql. Optional: rsg-inventory 2.12.0, rsg-target, rsg-dealership, rsg-fuel, rsg-economy, rsg-reputation, rsg-phone, rsg-anticheat.

## Duty
- On duty at a station, off duty anywhere. Going down does not end a shift; switching jobs, prison and leaving do.
- Vehicles are chosen at the duty point or at the station's `garage` point outside, which has a ground marker, a hint and a map icon while on duty (`Config.Garage`). Without rsg-target, G takes the next vehicle there.
- One vehicle per officer. Taking another one removes the first, unless somebody sits in it.
- While on duty the game's own police ignore the officer (`NoWantedLevel`).
- The other RSG resources look at the working job, not at duty: crime alerts, the armory and blocked crimes are the same on and off duty.

## Cuffs
- The officer has to stay within reach for `Cuffs.seconds`; the other player can walk away in that time. Officers on duty and players who are down cannot be cuffed.
- In cuffs a player cannot fight, drive, get into vehicles, use the phone or use the inventory. rsg-inventory lets officers search players.
- Cuffs come off by the officer, in prison, when the player leaves, or after `Cuffs.maxMinutes`.
- The player state `rsg_cuffed` is true while somebody is in cuffs.

## Charges and prison
- A fine can be written anywhere within `ChargeDistance`. It is taken from the bank, then from cash. What somebody does not have is not owed later; the record shows both amounts.
- Fines go to the rsg-economy treasury. Ledger reason `fine:police`.
- Prison needs the player in cuffs and the officer at a booking point. Minutes of all charges are added up, up to `Jail.maxMinutes`.
- Time only runs while the player is in the game, and is saved every `Jail.saveSeconds`.
- Prisoners who get further than `Prison.radius` from the centre, or respawn at a hospital, are brought back.
- `Jail.takeItems` keeps belongings with rsg-inventory until release.
- An arrest pays `Pay.arrest`. The same officer and player count once per `Pay.samePlayerMinutes`.

## Callouts
Offered to an officer who sits in their own patrol vehicle.
| Kind | What happens |
|---|---|
| `suspect` | One person who runs, fights or gives up |
| `pursuit` | A stolen car with one or two people. Box it in or wreck it; the driver also gives up after `chaseSeconds` |
| `gang` | Three armed gang members |
| `drugs` | Two armed people and a package to bring in |

- A suspect gives up when stunned, badly hurt, out of breath, or sometimes when a gun is aimed at them.
- Bring suspects and evidence to a booking point and press E. This also works from inside the vehicle.
- Pay: `Pay.base` + `perKm` + `suspect` for each one brought in + `clean` when that is all of them + `evidence`, times rsg-economy's fare multiplier. Other officers on duty close by at the end get `Pay.partner` percent. Ledger reason `job:police`.
- A callout where every suspect got away pays nothing. A callout ends when the officer goes down or after `minutes`.
- The places are the ones the game uses for its tow truck work, because the police missions in the game's scripts do not list theirs.

## Tablet
`/policetab` or F6, on duty only. Push-to-talk works while it is open, except while typing.
- **Charge**: people within `ChargeDistance`, the charges, and earlier entries.
- **Records**: search by name; look up a number plate (cars sold by rsg-dealership).
- **Wanted**: people the police look for. The full name has to be right, so nobody can look through all characters.
- **Cameras**: only while rsg-cctv is running; opens its page.
- **Staff** (from `BossGrade`): hire somebody nearby, change ranks up to your own, dismiss officers of a lower rank who are online, and release prisoners.

## Reputation
Needs rsg-reputation. `Config.Reputation`: 3 points per finished callout and per player sent to prison, in the Citizen and Law tracks, reason `job_police`. Set it to `false` for none.

## Configuration
`shared/config.lua`:
| Option | Purpose |
|---|---|
| `Job`, `Grade`, `BossGrade`, `OpenHiring` | Job name in rsg-core, grade of new officers, grade that manages staff, and whether anyone may sign up |
| `AutoDatabase` | Create the tables on start |
| `CounterDistance`, `UseTarget`, `Command`, `Blip`, `StartCooldown` | The station, rsg-target, the duty command and the map icons |
| `Vehicles`, `Plate`, `VehicleFuel`, `VehicleCooldown` | Patrol vehicles by grade |
| `Commands`, `Cuffs`, `VehicleDistance`, `StunGun` | Handling players |
| `Charges`, `ChargeDistance`, `ChargeCooldown` | Fines and minutes. A new charge needs a text `charge_<id>` in every locale |
| `Jail` | Longest sentence, belongings, saving |
| `Tablet`, `BackupCommand`, `BackupSeconds` | Tablet key and backup calls |
| `Wanted` | Days an entry on the wanted list lasts (0: no end) |
| `Callouts`, `Moods` | Kinds, timing, distances and difficulty |
| `Pay`, `Reputation`, `PanelPosition`, `Ace` | Pay, reputation, the panel and the staff permission |
| `Log...` | Discord log switches |

`shared/locations.lua`: stations, prison, suspects, gangs, weapons, stolen cars and callout places.

## Commands
| Command | Who | What |
|---|---|---|
| `/policeduty` | Officers | On duty at a station, off duty anywhere |
| `/cuff`, `/escort`, `/putin`, `/takeout` | On duty | Act on the nearest player. `/cuff` also takes cuffs off |
| `/impound` | On duty | Sends the nearest empty car of a player to the impound lot |
| `/policetab` (F6) | On duty | The tablet |
| `/backup` | On duty | Show your position to the others |
| `/callouts` | On duty | Turn callouts off and on for yourself |
| `/policeaccept` (G), `/policecancel` | On duty | Accept or drop a callout |
| `/unjail [id]` | `rsg.admin`, console | Release a prisoner |
| `/policetest [suspect\|pursuit\|gang\|drugs]` | `rsg.admin`, on duty | Offer a callout at once |

Without rsg-target, E at the station goes on and off duty and G takes the next vehicle. The tablet lists the people close enough to charge.

## Exports
Server: `IsOnDuty(src)`, `GetOfficers()` (ids of officers on duty who are not down), `IsCuffed(src)`, `IsJailed(src)`, `IsWanted(src)`, `CheckPerson(ped)` (`{ key, name, reason }` for a wanted player or a callout suspect who is still free, otherwise nil). Client: `IsOnDuty()`, `IsCuffed()`.

## Database
`rsg_police_records`: every fine and sentence. `rsg_police_jail`: seconds left for each prisoner. `rsg_police_wanted`: the wanted list. All are cleaned when a character is deleted.

## Security
- Every request checks duty, grade, distance and routing bucket on the server, and one request per player runs at a time.
- Fines, minutes and pay come from the config, never from the client.
- Suspects have to be the models the server chose, made by the officer's game, near the place, and each one counts once.
- Before a player is moved, rsg-anticheat is told.

## Discord log
Channel `police` (`set rsg_webhook_police`).
| Event | Switch | Default |
|---|---|---|
| `hire`, `grade`, `dismiss` | `LogHire` | on |
| `duty` (going off duty) | `LogDuty` | on |
| `cuff`, `cuff_left` | `LogCuffs` | on |
| `fine`, `jail` | `LogCharges` | on |
| `wanted`, `wanted_off` | `LogWanted` | on |
| `release` | `LogRelease` | on |
| `callout` | `LogCallouts` | off |

## Check in game
None of this has been seen in the game yet.
- Stations: duty points, vehicle points outside (`garage`, both are estimates), vehicle bays (the third one in Mission Row is an estimate) and booking points.
- Prison: places in the yard, the radius and the release point.
- Cuffs: animations, how the led person walks along, and which seat is used.
- Callouts: how hard the chase and the fights are, and whether suspects stand well at the places.
- Ammo of the stun gun.

## 1.1.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0. Officers apply at the job centre and need citizen reputation level 2; the chief is still appointed by staff.

## 1.2.0: wanted list
- Only officers on duty see and change the list. An officer cannot add themselves. When two characters share a name, neither can be added.
- Any fine or arrest from the tablet clears the entry. The player is not told that they are wanted.
- rsg-drone uses `CheckPerson` for its scanner. Nothing else changes for people on the list.

## 1.2.1: automatic balance
Fines do not follow the automatic balance of rsg-economy 1.4.0, which can change what the police job pays.

## 1.3.0: impounding
An officer on duty can send an empty car that belongs to a player to the impound lot of rsg-garages: aim at it with rsg-target and choose **Impound**, or stand next to it and use `/impound`. The owner gets a message and pays to get it back. `Config.ImpoundGrade` is the lowest rank that can do it, `Config.LogImpound` logs it to Discord. Needs rsg-garages 1.0.0 and rsg-dealership 1.12.0.

## 1.4.0: security cameras
The tablet has a page **Cameras** while rsg-cctv is running. It closes the tablet and opens the camera page: public cameras, evidence, and private cameras with the owner's permission or a warrant (`exports['rsg-cctv']:Open('police')`).

## 1.5.0: new patrol cars
Three cars from the newest game updates: **Buffalo Cruiser** (every rank), **Buffalo STX Pursuit** (from Officer) and **Ignus Pursuit** (Chief only). The Ignus has two seats, so a suspect rides in the front. An officer whose game does not have a car does not see it in the list. The Ignus needs game build 3889, the Buffalos 3751.

## 1.6.0: four more patrol cars
**Terminus Patrol** and **Outreach Faction** (every rank), **Caracara Pursuit** and **Coquette D10 Pursuit** (from Officer). None of them has a mounted weapon. The Faction and the Coquette have two seats, so a suspect rides in the front. They need game build 3407; an officer whose game does not have a car does not see it in the list. Change the ranks in `Config.Vehicles`. For the separate lights and siren keys, use rsg-sirens 1.0.1.

## 1.7.0: number plate recognition
With rsg-anpr running, the tablet has a page **ANPR**: the watch list of number plates and the cameras along the roads. rsg-anpr also puts a plate reader in patrol cars, and warns officers about cars whose owner is on the wanted list. New server export `IsWantedCitizen(citizenid)`.

## 1.8.1: custom number plates
The number plate search of the tablet also finds a car by the plate it had before (for 30 days, `Config.Plates.KeepDays` in rsg-dealership 1.15.0), and shows both. Spaces in a plate no longer matter.

## 1.8.2: object gizmo
The accept key does nothing while the player places a prop with rsg-gizmo, which uses the same key.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store
