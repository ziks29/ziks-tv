-- ziks-tv configuration. Standalone: no framework, housing or UI library required.
Config = {}

-- Language of the screen UI and notifications: 'en' or 'ru' (see shared/locale.lua and html/locale.js)
Config.Locale = 'ru'

-- Rendering budget (per client)
Config.Range = 12.0             -- metres: a TV screen is considered/drawn within this distance
Config.MaxScreens = 8           -- most screens handled at once, nearest first
Config.ScreenWidth = 1280       -- DUI size. 720p on purpose: a 4K page makes video players pull 4K streams
Config.ScreenHeight = 720
Config.MaxSpareDui = 2          -- parked browsers kept for reuse

-- TV behaviour
Config.UseRange = 5              -- metres: the tv_remote item works on a TV this close (in front of it)
Config.TargetRange = 2.5         -- metres: ox_target eye distance on the TV prop
Config.UseOxLib = true           -- notifications through ox_lib when it is running (optional, falls back to native)
Config.ControlRange = 6.0        -- metres: the server only accepts TV commands from this close
Config.ViewRange = 25.0          -- metres: a TV counts as "watched" while a player is this close
Config.EmptyStopSeconds = 300    -- a TV nobody is near for this long switches itself off (5 min)
Config.DefaultVolume = 0.5       -- one shared volume per TV, set on the TV's own interface
Config.HearDistance = 15.0       -- metres: sound fades out over this distance (an admin can set it per TV in Settings)
Config.MaxActive = 2             -- most TVs with a live video browser at once (performance budget)
Config.KeepSeconds = 5           -- an out-of-budget TV keeps its browser this long (avoids flicker)
Config.RateLimit = 12            -- TV commands per player ...
Config.RatePeriod = 3            -- ... per this many seconds

-- Locked TVs (an admin sets who may control a TV in its Settings app; nothing to configure here for that).
-- Employees hand out a guest PIN; the guest controls that one TV for this long, counted from entering the PIN.
Config.GuestSeconds = 300        -- 5 minutes
Config.PinAttempts = 5           -- wrong PINs in a row before that player must wait ...
Config.PinLockSeconds = 60       -- ... this many seconds

-- Separation: a TV is only shown / heard / controlled by players in the same interior (so not through walls or
-- from the flat above). We never change routing buckets ourselves; if another script moves a player to another
-- bucket we notice and show that bucket's TVs. CrossRoom = false also requires the same room inside an interior.
Config.InteriorGate = true
Config.CrossRoom = true

-- Storage of screen rectangles edited with /tvtool, the per-TV Settings (who may control, draw distance, volume radius) and the playlists + history
--   'auto' = oxmysql if it is running (tables ziks_tv_screens / ziks_tv_access / ziks_tv_lists, created itself), otherwise JSON files in data/
--   'json' = always the JSON files
Config.Storage = 'auto'

-- Who may use /tvtool: ACE permissions (add_ace group.admin ziks_tv.admin allow) and, optionally, QBCore 'admin'.
Config.Admin = {
    ace = { 'ziks_tv.admin', 'command' },
    qbcore = false,
}

-- Screen rectangle per TV model, measured from the prop's origin with the screen facing you
-- (x = right, y = away from you, z = up; metres), tilt/heading in degrees.
-- Rectangles saved with /tvtool win over these. Leave empty until measured: /tvtool prints a ready line (F8).
Config.Screens = {
    -- prop_tv_flat_01 = { x = 0, y = -0.05, z = 0.45, w = 1.4, h = 0.8, tilt = 0, heading = 0 },
}

-- Models /tvtool can name (it matches the prop you aim at by hash). Add yours if one is missing.
Config.Candidates = {
    'prop_tv_flat_01', 'prop_tv_flat_02', 'prop_tv_flat_michael',
    'prop_tv_flat_03b', 'prop_tv_flat_03', 'prop_tv_flat_02b', 'prop_trev_tv_01', 'apa_mp_h_str_avunits_04',
    'apa_mp_h_str_avunits_01',
    'apa_mp_h_str_avunitm_01', 'apa_mp_h_str_avunitm_03', 'apa_mp_h_str_avunitl_04',
    'apa_mp_h_str_avunitl_01_b', 'ex_prop_ex_tv_flat_01', 'prop_tv_02', 'prop_tv_03', 'prop_tv_03_overlay',
    'prop_flatscreen_overlay', 'v_ilev_lest_bigscreen', 'v_ilev_mm_screen2', 'sm_prop_smug_tv_flat_01',
    'xm_prop_x17_tv_flat_01', 'prop_tv_flat_01_screen', 'vw_prop_vw_cinema_tv_01',
    'hei_heist_str_avunitl_03', 'v_ilev_mm_screen',
    'xs_prop_arena_screen_tv_01',
    'tv_square',
    'xm_prop_x17_tv_flat_02',
}
