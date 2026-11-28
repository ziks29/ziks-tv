-- Add to ox_inventory/data/items_<category>.lua (Pulse: a new items file, never items.lua).
-- Needs an image tv_remote.png in ox_inventory/web/images.
['tv_remote'] = {
    label = 'TV remote',
    weight = 100,
    stack = false,
    close = true,
    description = 'Controls a TV within 5 metres.',
    client = { event = 'ziks-tv:useRemote' },
},
