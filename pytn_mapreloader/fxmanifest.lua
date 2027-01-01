fx_version 'cerulean'
game 'gta5'

author 'PYTN'
description 'Controlled map and MLO reloads for development servers'
version '1.0.0'

shared_scripts {
    'config.lua',
    'src/shared/timing.lua'
}

client_scripts {
    'src/client/locale.lua',
    'src/client/profile.lua',
    'src/client/browser.lua',
    'src/client/streaming.lua',
    'src/client/reload.lua',
    'src/client/exports.lua'
}

server_scripts {
    'version_check.lua',
    'src/server/scanner.lua',
    'src/server/registry.lua',
    'src/server/browser.lua',
    'src/server/reload.lua',
    'src/server/exports.lua'
}

ui_page 'web/index.html'

files {
    'locales/*.json',
    'web/index.html',
    'web/style.css',
    'web/app.js'
}
