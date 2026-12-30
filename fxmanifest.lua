fx_version 'cerulean'
game 'gta5'

author 'PYTN'
description 'Controlled map and MLO reloads for development servers'
version '1.0.0'

shared_script 'config.lua'
server_script 'server.lua'
client_scripts { 'locale.lua', 'client.lua' }
files { 'locales/*.json' }
