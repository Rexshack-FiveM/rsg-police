fx_version 'cerulean'
game 'gta5'
name 'rsg-police'
author 'RexShack'
version '1.2.1'
repository 'https://github.com/Rexshack-FiveM/rsg-police'
description 'RSG police job for FiveM for GTA V Enhanced: duty, patrol cars, cuffs, fines, jail, a records tablet and AI callouts'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua', 'shared/locations.lua' }
client_scripts { 'client/main.lua', 'client/custody.lua', 'client/callouts.lua', 'client/tablet.lua' }
server_scripts { '@oxmysql/lib/MySQL.lua', '@rsg-core/shared/economy.lua', '@rsg-core/shared/employment.lua', 'server/main.lua', 'server/custody.lua', 'server/justice.lua', 'server/callouts.lua', 'server/wanted.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core', 'oxmysql' }
