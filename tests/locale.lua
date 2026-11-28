-- Lua locale: English passthrough, Russian translations, unknown strings untouched
Config = { Locale = 'en' }
local L = dofile('shared/locale.lua')
assert(L.t('No TV in range') == 'No TV in range' and L.lang() == 'en', 'en = as written')
Config.Locale = 'ru'
assert(L.t('No TV in range') == 'Рядом нет телевизора' and L.lang() == 'ru')
assert(L.t('Too far from the TV.') == 'Слишком далеко от телевизора.')
assert(L.t('Saved prop_tv') == 'Saved prop_tv', 'unknown strings pass through')
Config.Locale = 'xx'; assert(L.lang() == 'en' and L.t('No TV in range') == 'No TV in range', 'unknown language -> English')
Config.Locale = 'ru'; L.add('ru', { ['Hello'] = 'Привет' }); assert(L.t('Hello') == 'Привет')

-- every message the server can send has a Russian translation
local missing = {}
for _, f in ipairs({ 'server/tvs.lua', 'server/screens.lua', 'server/access.lua', 'server/lists.lua' }) do
    local src = assert(io.open(f)):read('*a')
    for msg in src:gmatch("result%(false, '([^']+)'%)") do if L.t(msg) == msg then missing[#missing + 1] = msg end end
    for msg in src:gmatch("return nil, '([^']+)'") do if L.t(msg) == msg then missing[#missing + 1] = msg end end
end
assert(#missing == 0, 'untranslated server messages: ' .. table.concat(missing, ' | '))
print('locale tests passed')
