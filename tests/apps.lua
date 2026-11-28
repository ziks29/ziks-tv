-- app registry (server): who may register what, tile order, dropping a resource
TVCore = dofile('shared/core.lua')
local Apps = dofile('server/apps.lua')
local function noop() end

local a = Apps.new()
assert(a:register('ziks-tv-movies', { id = 'movies', scripts = { 'html/collaps.js', 'html/movies.js' }, validate = noop }))
assert(a:register('other-addon', { id = 'games', scripts = { 'html/games.js' }, validate = noop }))
local list = a:list()
assert(#list == 2 and list[1].id == 'movies' and list[2].id == 'games', 'registration order = tile order')
assert(list[1].scripts[1] == 'https://cfx-nui-ziks-tv-movies/html/collaps.js' and list[1].scripts[2] == 'https://cfx-nui-ziks-tv-movies/html/movies.js', 'script urls come from the registering resource')
assert(list[1].validate == nil, 'clients never see the validator')
assert(a:get('movies').validate == noop and a:get('movies').resource == 'ziks-tv-movies')

-- validation
local function refused(res, def) local ok, err = a:register(res, def); assert(not ok and type(err) == 'string', 'should be refused'); end
refused('x', nil); refused('x', 'str')
refused('x', { id = 'link', scripts = { 'html/a.js' }, validate = noop })
refused('x', { id = 'power', scripts = { 'html/a.js' }, validate = noop })
refused('x', { id = 'settings', scripts = { 'html/a.js' }, validate = noop })
refused('x', { id = 'Bad Id', scripts = { 'html/a.js' }, validate = noop })
refused('x', { id = 'okid', scripts = {}, validate = noop })
refused('x', { id = 'okid', scripts = { 'html/a.js' } })
refused('x', { id = 'okid', scripts = { '../a.js' }, validate = noop })
refused('x', { id = 'okid', scripts = { 'html/a.html' }, validate = noop })
refused('x', { id = 'okid', scripts = { 'https://evil.example/a.js' }, validate = noop })
refused('bad name/', { id = 'okid', scripts = { 'html/a.js' }, validate = noop })
refused(nil, { id = 'okid', scripts = { 'html/a.js' }, validate = noop })
local nine = {}; for i = 1, 9 do nine[i] = 'html/a' .. i .. '.js' end
refused('x', { id = 'okid', scripts = nine, validate = noop })
assert(#a:list() == 2, 'refused apps are not added')

-- an id belongs to the resource that took it first; the owner may re-register (restart) and keeps its place
refused('intruder', { id = 'movies', scripts = { 'html/x.js' }, validate = noop })
assert(a:get('movies').resource == 'ziks-tv-movies')
assert(a:register('ziks-tv-movies', { id = 'movies', scripts = { 'html/movies2.js' }, validate = noop }))
assert(a:list()[1].id == 'movies' and a:list()[1].scripts[1]:match('movies2%.js$'), 're-register replaces in place')

-- a funcref from another resource is a callable table: accepted
assert(a:register('r3', { id = 'ref', scripts = { 'html/r.js' }, validate = setmetatable({}, { __call = noop }) }))

-- stopping a resource removes its apps
local gone = a:dropResource('ziks-tv-movies')
assert(#gone == 1 and gone[1] == 'movies' and a:get('movies') == nil and #a:list() == 2)
assert(#a:dropResource('nobody') == 0)
print('apps tests passed')
