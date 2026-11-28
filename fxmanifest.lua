fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'ziks-tv'
author 'ziks'
description 'Smart TVs for any prop: synced video on a screen rectangle per model. Standalone.'
version '0.8.0'

shared_scripts {
    'config.lua',
    'shared/locale.lua',
    'shared/core.lua',
    'shared/quad.lua',
    'shared/screener.lua',
    'shared/tooledit.lua',
    'shared/toolstate.lua',
    'shared/view.lua',
}

server_scripts {
    'server/store.lua',
    'server/screens.lua',
    'server/apps.lua',
    'server/accessstore.lua',
    'server/access.lua',
    'server/listsstore.lua',
    'server/lists.lua',
    'server/tvs.lua',
    'server/main.lua',
}

client_scripts {
    'client/dui.lua',
    'client/main.lua',
    'client/playback.lua',
    'client/control.lua',
    'client/studio.lua',
    'client/tvtool.lua',
}

-- NUI = only the invisible input catcher (control mode). The screens themselves are DUI pages.
ui_page 'html/catcher.html'

files {
    'html/catcher.html',
    'html/screen.html',
    'html/tv.css',
    'html/tv.js',
    'html/tvapp.js',
    'html/render.js',
    'html/access.js',
    'html/locale.js',
    'html/player.js',
    'html/youtube.js',
    'html/hls.min.js',
    'html/fonts/*.woff2',
    'html/test.html',
}
