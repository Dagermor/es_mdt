local _ENV = ESAPP('mdt'); -- es_mdt 2.0.8: the MDT's settings page in /whip > Settings > MDT (Whip.configPage)
-- mdt/config.lua stays the defaults: a fresh install works as before, and what an admin saves on the page is written over
-- Config on both sides as the resource starts and the moment it is changed. apply = 'restart': saved now, used from the
-- next restart (commands, keys, chat suggestions are registered once at start). Keys stay in GTA Settings > Key Bindings >
-- FiveM for each player; the page holds their DEFAULTS only.
if not (Whip and Whip.configPage) then return end

-- The page's root: Config (the MDT part's), plus `Suite` for EsSuite (shared/suite.lua). Reads and writes go straight
-- through to Config, so 'Dispatch.cooldownSec' is Config.Dispatch.cooldownSec.
-- 2.0.10: the Departments and DOJ parts' own Config tables too ('Dept.Health.note', 'Doj.Fees.appeal'), so their simple
-- settings live on this one page (WHIP gives a resource one page). Ranks, permissions, rosters, hiring, colours, logos and
-- the health view stay in /departments: they belong to one department each, not to the server.
local DEPT = (ESPART('departments') or {}).Config
local DOJC = (ESPART('doj') or {}).Config
-- a value config.lua leaves nil has no default to capture: give it its "off" value (0 = the top rank, as nil was)
if DEPT and DEPT.Health and DEPT.Health.headLevel == nil then DEPT.Health.headLevel = 0 end
-- 2.0.11: the radar's settings. A config.lua from before 2.0.11 has none of the new keys: give them the values the radar
-- used before, so the page has a default for each and nothing changes until an admin does.
do
    Config.Radar = Config.Radar or {}
    local RC = Config.Radar
    local function setOf(t) local o = {} for k, v in pairs(type(t) == 'table' and t or {}) do if v == true then o[#o + 1] = k end end table.sort(o, function(a, b) return tostring(a) < tostring(b) end) return o end
    if RC.enabled == nil then RC.enabled = true end
    if RC.units ~= 'kmh' then RC.units = 'mph' end
    if RC.lawTypeList == nil then RC.lawTypeList = RC.lawTypes and setOf(RC.lawTypes) or { 'police', 'sheriff', 'state' } end
    if RC.classList == nil then RC.classList = RC.classes and setOf(RC.classes) or { 18 } end
    RC.models = RC.models or {}
    local defaults = { range = 110.0, angle = 18.0, plateRange = 30.0, fastLimit = 70, recheckSec = 60, scanMs = 250, parkedScanMs = 500,
        hitSound = true, autoLockAllowed = true, keepHitsDays = 30 }
    for k, v in pairs(defaults) do if RC[k] == nil then RC[k] = v end end
    RC.hits = RC.hits or {}
    for k, v in pairs({ bolo = 'high', stolen = 'high', warrant = 'high', unregistered = 'low', dl_suspended = 'high', dl_none = 'low' }) do
        if RC.hits[k] == nil then RC.hits[k] = v elseif RC.hits[k] == false then RC.hits[k] = 'off' end
    end
    RC.keys = RC.keys or {}
end
-- 2.0.13: controller support. A config.lua from before 2.0.13 has no Controller table: everything on, as the defaults.
do
    Config.Controller = Config.Controller or {}
    local CC = Config.Controller
    for k, v in pairs({ enabled = true, buttons = true, navigation = true, keyboard = true, hints = true,
        panicHoldMs = 1500, dismissHoldMs = 600, remoteHoldMs = 600 }) do
        if CC[k] == nil then CC[k] = v end
    end
end
-- 2.0.15: backup asked on a call goes onto that call (an older config.lua has no `merge`)
if type(Config.Dispatch) == 'table' and type(Config.Dispatch.backup) == 'table' and Config.Dispatch.backup.merge == nil then Config.Dispatch.backup.merge = true end
-- 2.7.0: the Dispatch center (an older config.lua has no `center`) and the DOJ routing group
if type(Config.Dispatch) == 'table' then
    local DC = type(Config.Dispatch.center) == 'table' and Config.Dispatch.center or {}
    Config.Dispatch.center = DC
    for k, v in pairs({ enabled = true, acceptSeconds = 45, mergeRadius = 250, mergeMinutes = 10 }) do if DC[k] == nil then DC[k] = v end end
    local R = Config.Dispatch.routing
    if type(R) == 'table' and type(R.groups) == 'table' and next(R.groups) and R.groups.doj == nil then R.groups.doj = { 'doj' } end
end
-- 2.1.0: tickets, invoices, impound, texts. A config.lua from before 2.1.0 has none of them: the 2.1.0 defaults.
do
    local function fill(name, defaults)
        Config[name] = type(Config[name]) == 'table' and Config[name] or {}
        for k, v in pairs(defaults) do if Config[name][k] == nil then Config[name][k] = v end end
        return Config[name]
    end
    fill('Invoices', { enabled = true, dueDays = 3, autoCollect = true, reminderHours = 24, checkMinutes = 5 })
    fill('Tickets', { enabled = true, command = 'ticket', range = 12.0, categories = { 'infraction', 'misdemeanor' }, maxCharges = 6, signSeconds = 45,
        paper = true, contests = true, statementDays = 2, contestLapseDays = 5, contestWarnDays = 1 })
    local I = fill('Impound', { enabled = true, command = 'mdtimpound', range = 8.0, fee = 500, maxFee = 5000, dailyFee = 100, storageCap = 1500,
        releaseTo = 'lot', maxHoldDays = 30, photoHosts = {}, resolveBolos = true,
        reasons = { 'Parking violation', 'Evidence / investigation', 'No insurance / unregistered', 'Abandoned', 'Driver arrested', 'Stolen vehicle recovered', 'Reckless driving', 'Other' },
        lots = { { key = 'es_mdt_impound', label = 'LS Impound Lot', coords = vector3(409.3, -1623.1, 29.3), heading = 230.0 } } })
    I.unowned = type(I.unowned) == 'table' and I.unowned or {}
    for k, v in pairs({ enabled = true, payout = 150, payFrom = 'department', cooldownSec = 120, perShift = 10, ownerRange = 60.0 }) do if I.unowned[k] == nil then I.unowned[k] = v end end
    fill('Texts', { enabled = true, sender = 'San Andreas Gov', loreKey = 'es_mdt_gov' })
    -- 2.6.0: driver licenses (a config.lua from before 2.6.0 has none)
    fill('Licenses', { enabled = true, authority = 'San Andreas County Clerk', office = 'LOS SANTOS · ROCKFORD HILLS', validDays = 90, renewDays = 14,
        renewFee = 250, replaceFee = 100, payMethods = { 'cash', 'bank' }, showRange = 3.0, showSeconds = 15, pointsWindowDays = 30, suspendAt = 12, suspendDays = 7,
        classes = { { key = 'C', label = 'Class C', desc = 'Cars, pickups, vans and SUVs', fee = 500, test = true, requires = '' },
            { key = 'M', label = 'Class M', desc = 'Motorcycles and scooters', fee = 350, test = true, requires = '' },
            { key = 'B', label = 'Class B', desc = 'Buses and box trucks', fee = 1000, test = false, requires = 'C' },
            { key = 'A', label = 'Class A', desc = 'Semi trucks and trailers', fee = 1500, test = false, requires = 'B' } },
        points = { { code = 'I-101', points = 1 }, { code = 'I-102', points = 2 }, { code = 'I-103', points = 4 }, { code = 'I-104', points = 2 },
            { code = 'I-106', points = 2 }, { code = 'I-107', points = 1 }, { code = 'I-108', points = 1 }, { code = 'M-201', points = 6 },
            { code = 'M-202', points = 4 }, { code = 'F-301', points = 12 }, { code = 'F-302', points = 12 } },
        test = { enabled = true, questions = 5, pass = 4 }, questions = {}, desks = {} })
end
local ROOT = setmetatable({ Suite = EsSuite, Dept = DEPT, Doj = DOJC }, {
    __index = function(_, k) return Config[k] end,
    __newindex = function(_, k, v) Config[k] = v end,
})

local function restart(e, why)
    e.apply, e.why = 'restart', why or 'Registered when the resource starts'
    return e
end
local function on(path) return { path = path, equals = true } end

local A = 'Dispatch.alerts.'
--- an automatic alert's card: on / off, then its numbers (shown only while it is on)
local function alertRows(k, label, extra)
    local rows = {
        { key = A .. k .. '.enabled', type = 'bool', label = label },
        { key = A .. k .. '.chance', type = 'number', min = 0, max = 1, step = 0.05, label = label .. ': chance a witness calls it in',
          help = '0 = never, 1 = always.', shownWhen = on(A .. k .. '.enabled') },
        { key = A .. k .. '.cooldown', type = 'int', min = 5, max = 3600, unit = 's', label = label .. ': per player, at most once every',
          shownWhen = on(A .. k .. '.enabled') },
        { key = A .. k .. '.priority', type = 'int', min = 1, max = 3, label = label .. ': priority (1 = highest)', shownWhen = on(A .. k .. '.enabled') },
    }
    for _, e in ipairs(extra or {}) do e.shownWhen = e.shownWhen or on(A .. k .. '.enabled') rows[#rows + 1] = e end
    return rows
end
local function join(...)
    local out = {}
    for _, l in ipairs({ ... }) do for _, e in ipairs(l) do out[#out + 1] = e end end
    return out
end

local D = 'Dispatch.'
Whip.configPage({
    label = 'MDT',
    config = ROOT,
    groups = {
        { id = 'calls', label = 'Calls', settings = {
            { key = D .. 'cooldownSec', type = 'int', min = 0, max = 600, unit = 's', label = '911 / 311: one call per player every',
              help = '911, 311 and the medical line together.' },
            { key = D .. 'routing.shared', type = 'bool', label = 'Every department sees every call',
              help = 'In the Dispatch tab. Cards, sounds and blips still go only where the call is routed.' },
            { key = D .. 'autoCloseMinutes', type = 'int', min = 0, max = 1440, unit = 'min', label = 'Auto-close calls after',
              help = 'Silent: no popup or sound, the call stays in the history. 0 = never.' },
            { key = D .. 'autoCloseAttached', type = 'bool', label = 'Auto-close calls with a unit on them too' },
            { key = D .. 'callTTLMin', type = 'int', min = 0, max = 2880, unit = 'min', label = 'Close any call after (hard cap)',
              help = 'Even with units on it. A panic with a unit on it is never auto-closed. 0 = never.' },
            { key = D .. 'sweepSeconds', type = 'int', min = 15, max = 600, unit = 's', label = 'Check for calls to close every' },
            { key = D .. 'keepClosedDays', type = 'int', min = 0, max = 3650, unit = 'days', label = 'Delete closed calls after',
              help = 'Daily. Never an open call or one linked to a report, warrant or case. 0 = keep every call.' },
            { key = D .. 'escalate.enabled', type = 'bool', label = 'Unanswered calls go up a priority' },
            { key = D .. 'escalate.minutes', type = 'int', min = 1, max = 120, unit = 'min', label = 'Go up after', shownWhen = on(D .. 'escalate.enabled') },
            { key = D .. 'escalate.top', type = 'int', min = 1, max = 3, label = 'Never above priority', shownWhen = on(D .. 'escalate.enabled') },
            { key = D .. 'escalate.realert', type = 'bool', label = 'Re-alert the units when it goes up', shownWhen = on(D .. 'escalate.enabled') },
            { key = D .. 'backup.enabled', type = 'bool', label = 'Request backup (MDT button, /backup)' },
            { key = D .. 'backup.priority', type = 'int', min = 1, max = 3, label = 'Backup call priority', shownWhen = on(D .. 'backup.enabled') },
            { key = D .. 'backup.urgentPriority', type = 'int', min = 1, max = 3, label = 'Backup priority on a panic / P1 call', shownWhen = on(D .. 'backup.enabled') },
            { key = D .. 'backup.cooldown', type = 'int', min = 0, max = 600, unit = 's', label = 'One backup request per officer every', shownWhen = on(D .. 'backup.enabled') },
            { key = D .. 'backup.merge', type = 'bool', label = 'Backup on a call joins that call (no new call)', shownWhen = on(D .. 'backup.enabled'),
              help = 'On: the call is marked "Backup requested" with who and when, goes up to the backup priority, its units are alerted again and a marker follows the officer who asked. Off: a separate backup call, as before. Backup on no call is always its own call.' },
            { key = 'Panic.cooldown', type = 'int', min = 0, max = 300, unit = 's', label = 'Panic button: once every' },
        } },
        { id = 'dispatchcenter', label = 'Dispatch center', settings = {   -- 2.7.0
            { key = D .. 'center.enabled', type = 'bool', label = 'Dispatch center on',
              help = 'Ranks with the "Dispatch center" permission (/departments > Ranks) see every call and unit and assign units. Staff always can. With nobody dispatching, units attach themselves as before.' },
            { key = D .. 'center.acceptSeconds', type = 'int', min = 10, max = 600, unit = 's', label = 'A unit has this long to accept an assignment',
              help = 'Their card asks Accept (attach + GPS) or Decline. No answer in time counts as declined and dispatch sees "No answer".', shownWhen = on(D .. 'center.enabled') },
            { key = D .. 'center.mergeRadius', type = 'int', min = 25, max = 2000, unit = 'm', label = 'Offer to merge calls of the same kind within',
              help = '"Looks like the same incident" on the board. Merging is always the dispatcher\'s choice.', shownWhen = on(D .. 'center.enabled') },
            { key = D .. 'center.mergeMinutes', type = 'int', min = 1, max = 120, unit = 'min', label = '…filed this close in time', shownWhen = on(D .. 'center.enabled') },
        } },
        { id = 'alerts', label = 'Alerts on screen', settings = {
            { key = D .. 'popup.enabled', type = 'bool', label = 'Call card on screen for new calls', help = 'For officers on duty with the MDT closed.' },
            { key = D .. 'popup.seconds', type = 'int', min = 3, max = 120, unit = 's', label = 'Card hides after', shownWhen = on(D .. 'popup.enabled') },
            { key = D .. 'popup.panicSeconds', type = 'int', min = 3, max = 300, unit = 's', label = 'Panic card hides after', shownWhen = on(D .. 'popup.enabled') },
            { key = D .. 'popup.sound', type = 'bool', label = 'Sound with the card', shownWhen = on(D .. 'popup.enabled') },
            { key = D .. 'sounds.engine', type = 'enum', label = 'Alert sounds', options = {
                { value = 'nui', label = 'MDT tones (each player sets the volume)' }, { value = 'game', label = 'GTA sounds (mute only)' } } },
            { key = D .. 'sounds.defaultVolume', type = 'int', min = 0, max = 100, unit = '%', label = 'Default alert volume',
              help = 'For players who never set their own (pause menu > Settings > MDT, or the Aa button).' },
            { key = D .. 'critical.enabled', type = 'bool', label = 'Critical calls (above P1: pulsing card, repeating alarm)' },
            { key = D .. 'critical.panic', type = 'bool', label = 'Panic is critical', shownWhen = on(D .. 'critical.enabled') },
            { key = D .. 'critical.repeatSeconds', type = 'int', min = 2, max = 60, unit = 's', label = 'Alarm repeats every', shownWhen = on(D .. 'critical.enabled') },
            { key = D .. 'critical.maxRepeats', type = 'int', min = 0, max = 50, label = 'Alarm repeats at most', shownWhen = on(D .. 'critical.enabled') },
            { key = D .. 'critical.stopOnUnit', type = 'bool', label = 'Alarm stops when any unit responds', shownWhen = on(D .. 'critical.enabled') },
            { key = D .. 'board.enabled', type = 'bool', label = 'Call board (key O by default, /callboard)' },
            { key = D .. 'board.limit', type = 'int', min = 5, max = 100, label = 'Calls on the board', shownWhen = on(D .. 'board.enabled') },
            { key = 'Announcements.urgentFreshHours', type = 'int', min = 0, max = 168, unit = 'h', label = 'Show urgent announcements on opening for',
              help = 'An urgent one posted this recently shows once when an on-duty member opens the MDT. 0 = off.' },
        } },
        { id = 'reports', label = 'Repeat reports and search areas', settings = {
            { key = D .. 'merge.enabled', type = 'bool', label = 'Repeat reports join the open call', help = '"x3 reports" and a note instead of a new call.' },
            { key = D .. 'merge.radius', type = 'int', min = 10, max = 1000, unit = 'm', label = 'Within', shownWhen = on(D .. 'merge.enabled') },
            { key = D .. 'merge.seconds', type = 'int', min = 10, max = 1800, unit = 's', label = 'While the call is younger than', shownWhen = on(D .. 'merge.enabled') },
            { key = D .. 'witness.enabled', type = 'bool', label = 'Witness calls show a search area', help = 'The exact spot never leaves the server.' },
            { key = D .. 'witness.radius', type = 'int', min = 20, max = 1000, unit = 'm', label = 'Search area radius', shownWhen = on(D .. 'witness.enabled') },
            { key = D .. 'witness.minRadius', type = 'int', min = 10, max = 500, unit = 'm', label = 'Smallest search area', shownWhen = on(D .. 'witness.enabled') },
            { key = D .. 'witness.shrink', type = 'number', min = 0.3, max = 1, step = 0.05, label = 'Each report shrinks it to', help = '0.75 = three quarters.',
              shownWhen = on(D .. 'witness.enabled') },
            { key = D .. 'places.radius', type = 'int', min = 5, max = 200, unit = 'm', label = 'Robbery alerts: name the store within',
              help = 'StoreRobbery / BankRobbery / JewelryRobbery are titled with the nearest store, bank or Vangelico this close.' },
            { key = D .. 'places.extra', type = 'records', widget = 'mapPoints', label = 'Robbery alerts: your own places',
              help = 'Shops your map adds, or a stock one renamed (use its id, e.g. 247_innocence; see mdt/server/places.lua).',
              marker = { sprite = 52, colour = 2, name = 'MDT place' },
              fields = {
                  { key = 'id', type = 'string', maxLen = 40, pattern = '^[%w_%-]+$', patternWhy = 'letters, digits, _ and -', label = 'ID' },
                  { key = 'kind', type = 'enum', label = 'Kind', options = { { value = 'store', label = 'Store' }, { value = 'bank', label = 'Bank' },
                      { value = 'jewelry', label = 'Jewelry store' } } },
                  { key = 'name', type = 'string', maxLen = 80, label = 'Name on the call', help = 'e.g. 24/7 Supermarket, Innocence Blvd' },
                  { key = 'coords', type = 'vec3', here = true, label = 'Where' },
                  { key = 'radius', type = 'int', min = 5, max = 200, unit = 'm', label = 'Reach' },
              } },
        } },
        { id = 'auto', label = 'Automatic alerts', settings = join(
            { { key = A .. 'exemptLaw', type = 'bool', label = 'Officers on duty never set them off' },
              { key = A .. 'searchCircle', type = 'bool', label = 'Show a search area, not the exact spot' },
              { key = A .. 'perMinute', type = 'int', min = 0, max = 60, label = 'New calls of one kind per minute, server-wide', help = '0 = no cap.' } },
            alertRows('shots', 'Shots fired'),
            alertRows('theft', 'Vehicle theft'),
            alertRows('fight', 'Fights'),
            alertRows('explosion', 'Explosions'),
            alertRows('down', 'Person down (to EMS)', {
                { key = A .. 'down.delay', type = 'int', min = 5, max = 300, unit = 's', label = 'Person down: after lying there for' } }),
            alertRows('speeding', 'Speeding', {
                { key = A .. 'speeding.units', type = 'enum', label = 'Speeding: units', options = {
                    { value = 'mph', label = 'mph' }, { value = 'kmh', label = 'km/h' } } },
                { key = A .. 'speeding.limit', type = 'int', min = 10, max = 400, label = 'Speeding: limit',
                  help = 'Faster than this is speeding (in the units above). The alert reads e.g. "112 mph in a 80 zone".' },
                { key = A .. 'speeding.highwayLimit', type = 'int', min = 0, max = 400, label = 'Speeding: limit on highways',
                  help = 'Streets named ...Fwy, Freeway, Hwy, Highway, Route or Interstate. 0 = the same limit everywhere.' },
                { key = A .. 'speeding.seconds', type = 'int', min = 1, max = 60, unit = 's', label = 'Speeding: over the limit for at least' },
            })
        ) },
        { id = 'records', label = 'Records, fines and jail', settings = {
            { key = 'OffDutyReadOnly', type = 'bool', label = 'Off duty: the MDT is read-only' },
            { key = 'FineMax', type = 'int', min = 0, max = 100000000, unit = '$', label = 'Largest fine' },
            { key = 'UnpaidFineWarrantDays', type = 'int', min = 0, max = 365, unit = 'days', label = 'Unpaid fine becomes a warrant after',
              help = '"Failure to pay". 0 = never. 2.1.0: counted from an invoice\'s due day; never while a ticket contest is open.' },
            { key = 'WarrantBolos.enabled', type = 'bool', label = 'Active warrants post BOLOs' },
            { key = 'WarrantBolos.person', type = 'bool', label = 'A person BOLO', shownWhen = on('WarrantBolos.enabled') },
            { key = 'WarrantBolos.vehicles', type = 'bool', label = 'A BOLO for each car they own', shownWhen = on('WarrantBolos.enabled') },
            { key = 'WarrantBolos.maxVehicles', type = 'int', min = 0, max = 50, label = 'At most this many cars', shownWhen = on('WarrantBolos.enabled') },
            { key = 'WarrantBolos.autoFineWarrants', type = 'bool', label = 'Also for unpaid-fine warrants', shownWhen = on('WarrantBolos.enabled') },
            { key = 'Jail.provider', type = 'enum', label = 'Jail script', options = {
                { value = 'auto', label = 'Automatic (a registered one, else es_jail, else custom)' }, { value = 'es_jail', label = 'es_jail' },
                { value = 'custom', label = 'Custom (Config.Jail.custom)' }, { value = 'none', label = 'None (the MDT counts the time)' } } },
            { key = 'Jail.recordMinutesPerMonth', type = 'number', min = 0.05, max = 60, step = 0.05, unit = 'min', label = 'With no jail script: real minutes per month' },
            { key = 'WhipEvidence.enabled', type = 'enum', label = 'whip_evidence bridge', options = {
                { value = 'auto', label = 'Automatic (on when whip_evidence is installed)' }, { value = true, label = 'On' }, { value = false, label = 'Off' } } },
        } },
        -- 2.0.9
        { id = 'follow', label = 'Backup and panic follow the officer', settings = {
            { key = D .. 'follow.backup', type = 'bool', label = 'A backup call follows the officer who asked',
              help = 'Its blip, GPS routes and the spot units arrive at move with them until the call closes or they go off duty.' },
            { key = D .. 'follow.panic', type = 'bool', label = 'A panic call follows the officer too' },
            { key = D .. 'follow.seconds', type = 'int', min = 2, max = 30, unit = 's', label = 'Read their position every',
              help = 'The server reads it itself.' },
            { key = D .. 'follow.minMove', type = 'int', min = 1, max = 200, unit = 'm', label = 'Move the call once they have moved' },
            { key = D .. 'follow.gpsSeconds', type = 'int', min = 3, max = 120, unit = 's', label = "Responders' GPS moves at most every",
              help = 'Only while their waypoint still points at the call. One they set somewhere else is never touched.' },
            { key = D .. 'follow.gpsMove', type = 'int', min = 10, max = 500, unit = 'm', label = "Move responders' GPS once the officer is this far from it" },
            { key = D .. 'follow.responders', type = 'bool', label = 'The officer sees a marker for each unit responding',
              help = 'On their own map only, live, until that unit arrives or the call ends.' },
            { key = D .. 'follow.arriveDistance', type = 'int', min = 5, max = 300, unit = 'm', label = 'A responding unit has arrived within',
              shownWhen = on(D .. 'follow.responders') },
        } },
        { id = 'radar', label = 'Radar', settings = {
            { key = 'Radar.enabled', type = 'bool', label = 'Police radar and plate reader',
              help = 'Off: no radar in any vehicle (the panel, the remote and plate checks).' },
            { key = 'Radar.lawTypeList', type = 'list', item = { type = 'enum', options = {
                { value = 'police', label = 'Police' }, { value = 'sheriff', label = 'Sheriff' }, { value = 'state', label = 'State Police / Rangers' },
                { value = 'ems', label = 'EMS / Fire' }, { value = 'doj', label = 'Department of Justice' } } },
              label = 'Department types that may use it', help = 'On duty in one of these. Commas between, e.g. police, sheriff, state.',
              shownWhen = on('Radar.enabled') },
            { key = 'Radar.classList', type = 'list', item = { type = 'int', min = 0, max = 22 }, label = 'In these vehicle classes',
              help = 'GTA vehicle classes, commas between. 18 = emergency, 19 = military, 15 = helicopters.', shownWhen = on('Radar.enabled') },
            { key = 'Radar.models', type = 'list', item = { type = 'string', maxLen = 32 }, label = 'And these vehicle models',
              help = 'Spawn names, commas between, e.g. police, police2, sheriff. Empty = classes only.', shownWhen = on('Radar.enabled') },
            { key = 'Radar.units', type = 'enum', label = 'Speed unit (default)', options = { { value = 'mph', label = 'mph' }, { value = 'kmh', label = 'km/h' } },
              help = 'Each player may pick their own in the pause menu.', shownWhen = on('Radar.enabled') },
            { key = 'Radar.fastLimit', type = 'int', min = 5, max = 250, label = 'Speed alert (default)',
              help = 'Beeps over this speed. Each player may set their own.', shownWhen = on('Radar.enabled') },
            { key = 'Radar.range', type = 'number', min = 20, max = 300, step = 5, unit = 'm', label = 'Each antenna sees', shownWhen = on('Radar.enabled') },
            { key = 'Radar.angle', type = 'number', min = 5, max = 45, step = 1, unit = '°', label = 'Beam half-width', shownWhen = on('Radar.enabled') },
            { key = 'Radar.plateRange', type = 'number', min = 5, max = 80, step = 1, unit = 'm', label = 'Plate cameras read up to', shownWhen = on('Radar.enabled') },
            { key = 'Radar.scanMs', type = 'int', min = 100, max = 2000, step = 50, unit = 'ms', label = 'Measure every (moving)',
              help = 'Lower is smoother, higher is lighter.', shownWhen = on('Radar.enabled') },
            { key = 'Radar.parkedScanMs', type = 'int', min = 100, max = 5000, step = 50, unit = 'ms', label = 'Measure every (parked)', shownWhen = on('Radar.enabled') },
            { key = 'Radar.recheckSec', type = 'int', min = 10, max = 3600, unit = 's', label = 'Check the same plate again after', shownWhen = on('Radar.enabled') },
            { key = 'Radar.hits.bolo', type = 'enum', label = 'Plate with an active BOLO', options = { { value = 'high', label = 'Alert (red, sound)' }, { value = 'low', label = 'Amber only' }, { value = 'off', label = 'Ignore' } }, shownWhen = on('Radar.enabled') },
            { key = 'Radar.hits.stolen', type = 'enum', label = 'Reported stolen', options = { { value = 'high', label = 'Alert (red, sound)' }, { value = 'low', label = 'Amber only' }, { value = 'off', label = 'Ignore' } }, shownWhen = on('Radar.enabled') },
            { key = 'Radar.hits.warrant', type = 'enum', label = 'Owner has an active warrant', options = { { value = 'high', label = 'Alert (red, sound)' }, { value = 'low', label = 'Amber only' }, { value = 'off', label = 'Ignore' } }, shownWhen = on('Radar.enabled') },
            { key = 'Radar.hits.dl_suspended', type = 'enum', label = 'Owner\'s driver license suspended or revoked', options = { { value = 'high', label = 'Alert (red, sound)' }, { value = 'low', label = 'Amber only' }, { value = 'off', label = 'Ignore' } }, shownWhen = on('Radar.enabled') },
            { key = 'Radar.hits.dl_none', type = 'enum', label = 'Owner has no driver license, or it expired', options = { { value = 'high', label = 'Alert (red, sound)' }, { value = 'low', label = 'Amber only' }, { value = 'off', label = 'Ignore' } }, shownWhen = on('Radar.enabled') },
            { key = 'Radar.hits.unregistered', type = 'enum', label = 'Not registered (every NPC car)', options = { { value = 'high', label = 'Alert (red, sound)' }, { value = 'low', label = 'Amber only' }, { value = 'off', label = 'Ignore' } }, shownWhen = on('Radar.enabled') },
            { key = 'Radar.hitSound', type = 'bool', label = 'Sound the alarm on a plate hit', help = 'Players can still mute the radar for themselves.', shownWhen = on('Radar.enabled') },
            { key = 'Radar.autoLockAllowed', type = 'bool', label = 'Players may use auto-lock over their speed alert', shownWhen = on('Radar.enabled') },
            { key = 'Radar.keepHitsDays', type = 'int', min = 0, max = 3650, unit = 'days', label = 'Keep plate hits for', help = '0 = forever. Cleaned once an hour.', shownWhen = on('Radar.enabled') },
        } },
        { id = 'livemap', label = 'Live map', settings = {
            { key = 'LiveMap.enabled', type = 'bool', label = 'Live map tab in the MDT', help = 'Admins always have it.' },
            { key = 'LiveMap.units', type = 'enum', label = 'Officers see the units of', options = {
                { value = 'group', label = 'Their dispatch group (police, sheriff and state police together; EMS)' },
                { value = 'own', label = 'Their own department only' }, { value = 'all', label = 'Every department on duty' } },
              shownWhen = on('LiveMap.enabled') },
            { key = 'LiveMap.calls', type = 'bool', label = 'Show active calls', help = 'The ones their Dispatch tab lists.', shownWhen = on('LiveMap.enabled') },
            { key = 'LiveMap.bolos', type = 'bool', label = 'Show where BOLO plates were last read', shownWhen = on('LiveMap.enabled') },
            { key = 'LiveMap.showSpeed', type = 'bool', label = "Show units' speed in a vehicle", shownWhen = on('LiveMap.enabled') },
            { key = 'MapRefreshMs', type = 'int', min = 1000, max = 30000, step = 500, unit = 'ms', label = 'Refresh every',
              help = 'Only while an officer has the tab open.', shownWhen = on('LiveMap.enabled') },
            { key = 'LiveMap.image', type = 'string', maxLen = 200, label = 'Map picture',
              help = 'img/map.webp (GTA V\'s map), a file in es_mdt/html/mdt/img, or an https:// link. 4096 x 4096, the same layout.',
              shownWhen = on('LiveMap.enabled') },
        } },
        -- 2.0.10: Departments (moved from departments/config.lua; it stays the defaults)
        { id = 'dept_activity', label = 'Departments: activity', settings = {
            { key = 'Dept.Health.note', type = 'int', min = 1, max = 365, unit = 'days', label = 'Inactive: yellow note after',
              help = 'Off duty MORE than this many days. Leaders see it in the MDT; leave (LOA) pauses the clock.' },
            { key = 'Dept.Health.warn', type = 'int', min = 1, max = 365, unit = 'days', label = 'Inactive: orange warning after' },
            { key = 'Dept.Health.act', type = 'int', min = 1, max = 365, unit = 'days', label = 'Inactive: red, an admin should step in, from',
              help = 'Keep them in order: note < warning < red.' },
            { key = 'Dept.Health.headLevel', type = 'int', min = 0, max = 100, label = 'Who counts as a department head: rank level from',
              help = '0 = the top rank of each department (and the job owner). Heads past a line are flagged to admins.' },
            { key = 'Dept.Health.adminNotes', type = 'bool', label = 'Note it on a head\'s account each time they reach a new level',
              help = 'In the Player Manager.' },
            { key = 'Dept.Health.checkMinutes', type = 'int', min = 5, max = 1440, unit = 'min', label = 'Check the heads every',
              help = 'Online staff hear of anyone who just crossed a line.' },
            { key = 'Dept.Health.heartbeatMinutes', type = 'int', min = 1, max = 60, unit = 'min', label = 'Save duty time every',
              help = 'The most duty time a server crash can lose.' },
        } },
        { id = 'dept_leave', label = 'Departments: leave (LOA)', settings = {
            { key = 'Dept.LOA.maxDays', type = 'int', min = 1, max = 365, unit = 'days', label = 'Longest leave one request may cover' },
            { key = 'Dept.LOA.maxAheadDays', type = 'int', min = 0, max = 365, unit = 'days', label = 'A leave may start up to',
              help = 'Days ahead of today.' },
            { key = 'Dept.LOA.reasonMax', type = 'int', min = 20, max = 2000, unit = 'characters', label = 'Longest reason' },
        } },
        { id = 'dept_training', label = 'Departments: training and certifications', settings = {
            { key = 'Dept.FTO.rideAlongsRequired', type = 'int', min = 0, max = 50, label = 'Ride-alongs a trainee needs',
              help = 'Phases, items, ratings and DOR days are each department\'s own program (MDT > Training > Program).' },
            { key = 'Dept.FTO.checklist', type = 'list', item = { type = 'string', maxLen = 60 }, label = 'Ride-along checklist',
              help = 'Ticked on each ride-along report. Commas between items.' },
            { key = 'Dept.Certs.alertDays', type = 'int', min = 1, max = 180, unit = 'days', label = 'Warn before a certification expires',
              help = 'The officer and their supervisors hear of it.' },
            { key = 'Dept.Certs.gateFto', type = 'bool', label = 'FTOs also need a valid FTO certification', help = 'On top of the FTO permission.' },
            { key = 'Dept.Certs.ftoCert', type = 'string', maxLen = 60, label = 'The FTO certification\'s name', shownWhen = on('Dept.Certs.gateFto') },
        } },
        { id = 'dept_logos', label = 'Departments: logos', settings = {
            { key = 'Dept.LogoMaxSide', type = 'int', min = 64, max = 1024, unit = 'px', label = 'Largest logo (each side)' },
            { key = 'Dept.LogoMaxBytes', type = 'int', min = 16384, max = 2097152, step = 1024, unit = 'bytes', label = 'Largest logo file',
              help = '196608 = 192 KB. Logos are sent to every MDT, so keep them small.' },
        } },
        -- 2.0.10: the DOJ (moved from doj/config.lua; it stays the defaults)
        { id = 'doj_access', label = 'DOJ: access and warrants', settings = {
            { key = 'Doj.LawCanView', type = 'bool', label = 'Police may open the DOJ tablet (read only)',
              help = 'Records, the calendar and the warrants they asked for.' },
            { key = 'Doj.OffDutyReadOnly', type = 'bool', label = 'DOJ members off duty can only read' },
            { key = 'Doj.Warrants.judgeOnly', type = 'bool', label = 'Warrants need a judge\'s signature',
              help = 'Officers request, a judge signs or denies.' },
            { key = 'Doj.Warrants.defaultDays', type = 'int', min = 1, max = 365, unit = 'days', label = 'A signed warrant expires after',
              help = 'When the request named no date.' },
            { key = 'Doj.Warrants.notifyJudges', type = 'bool', label = 'Judges on duty hear of each new request' },
            { key = 'Doj.HearingReminderMinutes', type = 'int', min = 0, max = 240, unit = 'min', label = 'Remind people of a hearing',
              help = 'Minutes before it starts. 0 = no reminder.' },
            { key = 'Doj.NameChange.cooldownDays', type = 'int', min = 0, max = 365, unit = 'days', label = 'One name change per person every' },
            { key = 'Doj.Bar.prefix', type = 'string', maxLen = 6, pattern = '^[%w]+$', patternWhy = 'letters and digits', label = 'Bar number prefix',
              help = 'New bar numbers read e.g. SA-0001.' },
        } },
        { id = 'doj_money', label = 'DOJ: fees and sentences', settings = {
            { key = 'Doj.Fees.filing', type = 'int', min = 0, max = 1000000, unit = '$', label = 'Filing a civil case (portal)', help = '0 = free.' },
            { key = 'Doj.Fees.nameChange', type = 'int', min = 0, max = 1000000, unit = '$', label = 'Name change' },
            { key = 'Doj.Fees.businessLicense', type = 'int', min = 0, max = 1000000, unit = '$', label = 'Business license' },
            { key = 'Doj.Fees.businessYears', type = 'int', min = 0, max = 50, unit = 'year(s)', label = 'A business license lasts', help = '0 = no expiry.' },
            { key = 'Doj.Fees.expungement', type = 'int', min = 0, max = 1000000, unit = '$', label = 'Expungement' },
            { key = 'Doj.Fees.appeal', type = 'int', min = 0, max = 1000000, unit = '$', label = 'Appeal' },
            { key = 'Doj.Fees.record', type = 'int', min = 0, max = 1000000, unit = '$', label = 'A copy of a court record' },
            { key = 'Doj.Fees.dueDays', type = 'int', min = 0, max = 365, unit = 'days', label = 'Court fines are due in',
              help = 'Unpaid after that: an MDT warrant. 0 = never.' },
            { key = 'Doj.Fees.toDepartment', type = 'bool', label = 'Court money goes to the DOJ\'s job account', help = 'Off: to the state.' },
            { key = 'Doj.Sentence.maxFine', type = 'int', min = 0, max = 100000000, unit = '$', label = 'Largest court fine' },
            { key = 'Doj.Sentence.maxMonths', type = 'int', min = 0, max = 10000, unit = 'months', label = 'Longest sentence' },
            { key = 'Doj.Sentence.maxService', type = 'int', min = 0, max = 1000, unit = 'tasks', label = 'Most community service' },
            { key = 'Doj.Sentence.maxProbationDays', type = 'int', min = 0, max = 3650, unit = 'days', label = 'Longest probation' },
        } },
        { id = 'controller', label = 'Controller', settings = {
            { key = 'Controller.enabled', type = 'bool', label = 'Controller support',
              help = 'Off: no es_mdt buttons on the controller and its screens are mouse only. Players can also turn it off for themselves (pause menu > Settings > Server Settings > Controller).' },
            { key = 'Controller.buttons', type = 'bool', label = 'MDT actions on the controller', shownWhen = on('Controller.enabled'),
              help = 'LB + Y the MDT, LB + D-Up (hold) panic, LB + D-Left respond (hold: hide the card), LB + D-Right backup, LB + D-Down the call board (hold in a radar car: the radar remote). Players move them on the pause menu\'s Controller screen.' },
            { key = 'Controller.navigation', type = 'bool', label = 'Move through screens with the D-pad and sticks', shownWhen = on('Controller.enabled'),
              help = 'A highlight on the selected button. A picks, B goes back, LB / RB switch tabs, LT / RT scroll. Live map: left stick moves, right stick or triggers zoom.' },
            { key = 'Controller.keyboard', type = 'bool', label = 'On-screen keyboard for text boxes', shownWhen = on('Controller.enabled'),
              help = 'A on a text box opens WHIP\'s on-screen keyboard (only for players on a controller).' },
            { key = 'Controller.hints', type = 'bool', label = 'Button hints at the bottom of each screen', shownWhen = on('Controller.enabled'),
              help = 'Controller pictures on a pad, keys on a keyboard. Players pick the style or hide them in the pause menu.' },
            { key = 'Controller.panicHoldMs', type = 'int', min = 500, max = 5000, step = 100, unit = 'ms', label = 'Hold panic for',
              shownWhen = on('Controller.enabled'), help = 'How long LB + D-Up must be held, so a panic is never sent by accident.' },
            { key = 'Controller.dismissHoldMs', type = 'int', min = 300, max = 3000, step = 100, unit = 'ms', label = 'Hold to hide a call card',
              shownWhen = on('Controller.enabled'), help = 'LB + D-Left: a tap responds, held this long it hides the card.' },
            { key = 'Controller.remoteHoldMs', type = 'int', min = 300, max = 3000, step = 100, unit = 'ms', label = 'Hold for the radar remote',
              shownWhen = on('Controller.enabled'), help = 'LB + D-Down: a tap opens the call board, held this long in a radar car it opens the radar remote.' },
        } },
        { id = 'display', label = 'Display size', settings = {
            { key = 'UI.defaultScale', type = 'number', min = 0.5, max = 2, step = 0.05, label = 'Default size (1 = 100%)',
              help = 'For players who never picked their own (pause menu > Settings > MDT, the Aa button, /mdtscale).' },
            { key = 'UI.minScale', type = 'number', min = 0.5, max = 1, step = 0.05, label = 'Smallest a player may pick' },
            { key = 'UI.maxScale', type = 'number', min = 1, max = 2, step = 0.05, label = 'Largest a player may pick' },
        } },
        -- 2.1.0
        { id = 'tickets', label = 'Tickets', settings = {
            { key = 'Tickets.enabled', type = 'bool', label = 'Roadside tickets (/ticket, a controller button)',
              help = 'Citations, parking tickets and warnings written at the roadside, without opening the MDT. Who may write them: /departments > Ranks > "Tickets".' },
            { key = 'Tickets.range', type = 'number', min = 3, max = 40, step = 1, unit = 'm', label = 'People and vehicles this close show in the form', shownWhen = on('Tickets.enabled') },
            { key = 'Tickets.categories', type = 'list', item = { type = 'enum', options = { { value = 'infraction', label = 'Infractions' },
                { value = 'misdemeanor', label = 'Misdemeanors' }, { value = 'felony', label = 'Felonies' } } }, label = 'Penal code categories a ticket can hold',
              shownWhen = on('Tickets.enabled') },
            { key = 'Tickets.maxCharges', type = 'int', min = 1, max = 15, label = 'Charges on one ticket (at most)', shownWhen = on('Tickets.enabled') },
            { key = 'Tickets.signSeconds', type = 'int', min = 10, max = 180, unit = 's', label = 'Time to sign',
              help = 'No answer in this time (or they log off) files the ticket unsigned.', shownWhen = on('Tickets.enabled') },
            { key = 'Tickets.paper', type = 'bool', label = 'Paper copies (an item for the officer and the recipient)', shownWhen = on('Tickets.enabled') },
            { key = 'Tickets.contests', type = 'bool', label = 'Unsigned tickets can be contested before the DOJ',
              help = 'Off (no DOJ on the server): every ticket must simply be paid.' },
            { key = 'Tickets.contestLapseDays', type = 'int', min = 1, max = 30, unit = 'days', label = 'A contest with no ruling is dismissed after',
              help = 'In the citizen\'s favour: the ticket is dismissed and nothing is owed.', shownWhen = on('Tickets.contests') },
            { key = 'Tickets.contestWarnDays', type = 'int', min = 0, max = 10, unit = 'days', label = 'Warn the DOJ this long before a contest lapses',
              shownWhen = on('Tickets.contests') },
            restart({ key = 'Tickets.command', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'Ticket command' }),
        } },
        { id = 'invoices', label = 'Fines and invoices', settings = {
            { key = 'Invoices.enabled', type = 'bool', label = 'Every fine is an invoice (pay by a due date)',
              help = 'Tickets AND fines from reports. Paid in the court portal (/court), or taken from the bank on the due day. Off: taken from the bank at once, as before.' },
            { key = 'Invoices.dueDays', type = 'int', min = 0, max = 30, unit = 'days', label = 'Due after', shownWhen = on('Invoices.enabled') },
            { key = 'Invoices.autoCollect', type = 'bool', label = 'On the due day, take it from their bank', shownWhen = on('Invoices.enabled'),
              help = 'When the account cannot cover it, it is overdue: the unpaid-fine warrant below follows.' },
            { key = 'Invoices.reminderHours', type = 'int', min = 0, max = 168, unit = 'h', label = 'Text a reminder this long before it is due (0 = none)',
              shownWhen = on('Invoices.enabled') },
            -- the unpaid-fine warrant (Fines group above) counts from the due day of an invoice
        } },
        { id = 'impound', label = 'Impound', settings = {
            { key = 'Impound.enabled', type = 'bool', label = 'Impound (MDT vehicle page, /mdtimpound)',
              help = 'Permissions: /departments > Ranks > "Impound", "hold", "Impound lot", "release early (override)".' },
            { key = 'Impound.lots', type = 'records', widget = 'mapPoints', label = 'Impound lots', shownWhen = on('Impound.enabled'),
              help = 'Each is a whip_core garage (made at start when missing; add parking bays to it in /whip > Garages). The first is the default.',
              marker = { sprite = 68, colour = 47, name = 'Impound lot' },
              fields = {
                  { key = 'key', type = 'string', maxLen = 40, pattern = '^[%w_%-]+$', patternWhy = 'letters, digits, _ and -', label = 'Garage key' },
                  { key = 'label', type = 'string', maxLen = 60, label = 'Name' },
                  { key = 'coords', type = 'vec3', here = true, label = 'Where' },
                  { key = 'heading', type = 'number', min = 0, max = 360, step = 1, label = 'Heading' },
              } },
            { key = 'Impound.fee', type = 'int', min = 0, max = 100000, unit = '$', label = 'Impound fee (default)', shownWhen = on('Impound.enabled') },
            { key = 'Impound.maxFee', type = 'int', min = 0, max = 100000, unit = '$', label = 'Highest fee an officer may set', shownWhen = on('Impound.enabled') },
            { key = 'Impound.dailyFee', type = 'int', min = 0, max = 10000, unit = '$', label = 'Storage per day', shownWhen = on('Impound.enabled') },
            { key = 'Impound.storageCap', type = 'int', min = 0, max = 100000, unit = '$', label = 'Storage never more than', shownWhen = on('Impound.enabled') },
            { key = 'Impound.maxHoldDays', type = 'int', min = 1, max = 365, unit = 'days', label = 'Longest hold in days', shownWhen = on('Impound.enabled'),
              help = 'An officer with the hold permission can also hold it "until an officer releases it".' },
            { key = 'Impound.releaseTo', type = 'enum', label = 'Released vehicles', shownWhen = on('Impound.enabled'), options = {
                { value = 'lot', label = 'Are picked up at the lot' }, { value = 'home', label = 'Go back to the garage they came from' } } },
            { key = 'Impound.reasons', type = 'list', item = { type = 'string', maxLen = 60 }, label = 'Reasons to pick from', shownWhen = on('Impound.enabled') },
            { key = 'Impound.resolveBolos', type = 'bool', label = 'Impounding closes the vehicle\'s active BOLOs', shownWhen = on('Impound.enabled') },
            { key = 'Impound.photoHosts', type = 'list', item = { type = 'string', maxLen = 60 }, label = 'Photo links only from these sites (empty = any https picture link)',
              shownWhen = on('Impound.enabled') },
            { key = 'Impound.unowned.enabled', type = 'bool', label = 'Tow abandoned cars nobody owns (paid to the officer)', shownWhen = on('Impound.enabled'),
              help = 'Only a car with nobody in it, not a player\'s, and whoever drove it last not close by.' },
            { key = 'Impound.unowned.payout', type = 'int', min = 0, max = 5000, unit = '$', label = 'Paid per tow', shownWhen = on('Impound.unowned.enabled') },
            { key = 'Impound.unowned.payFrom', type = 'enum', options = { { value = 'department', label = 'The officer\'s department account' }, { value = 'state', label = 'The state (no account)' } },
              label = 'Tow pay comes from', shownWhen = on('Impound.unowned.enabled') },
            { key = 'Impound.unowned.cooldownSec', type = 'int', min = 0, max = 3600, unit = 's', label = 'An officer may tow once every', shownWhen = on('Impound.unowned.enabled') },
            { key = 'Impound.unowned.perShift', type = 'int', min = 0, max = 100, label = 'Paid tows per shift (per officer)', shownWhen = on('Impound.unowned.enabled') },
            { key = 'Impound.unowned.ownerRange', type = 'number', min = 0, max = 300, step = 5, unit = 'm', label = 'Refused while its last driver is this close',
              shownWhen = on('Impound.unowned.enabled') },
            restart({ key = 'Impound.command', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'Street impound command' }),
        } },
        { id = 'licenses', label = 'Driver licenses', settings = {
            { key = 'Licenses.enabled', type = 'bool', label = 'Driver licenses (San Andreas County Clerk)',
              help = 'The card item, the County Clerk window (the courthouse "County clerk window" spot in whip_jobs: /w > Stations), points, and the license on the MDT. Officers: "Weapon & driver licenses" on the ranks. DOJ clerks issue, renew and replace from the DOJ tablet.' },
            { key = 'Licenses.classes', type = 'records', unique = 'key', maxItems = 8, label = 'Classes', shownWhen = on('Licenses.enabled'),
              help = 'One letter each. "Needs" = another class they must hold first. "Test" = the written test first.',
              fields = {
                  { key = 'key', type = 'string', maxLen = 1, pattern = '^%u$', patternWhy = 'one capital letter', label = 'Class' },
                  { key = 'label', type = 'string', maxLen = 30, label = 'Name' },
                  { key = 'desc', type = 'string', maxLen = 60, label = 'What it covers' },
                  { key = 'fee', type = 'int', min = 0, max = 100000, label = 'Fee ($)' },
                  { key = 'test', type = 'bool', label = 'Test' },
                  { key = 'requires', type = 'string', maxLen = 1, minLen = 0, nullable = true, pattern = '^%u?$', patternWhy = 'one capital letter or empty', label = 'Needs' },
              } },
            { key = 'Licenses.validDays', type = 'int', min = 1, max = 3650, unit = 'days', label = 'A card is good for', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.renewDays', type = 'int', min = 0, max = 365, unit = 'days', label = 'Renew this close to the expiry date', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.renewFee', type = 'int', min = 0, max = 100000, unit = '$', label = 'Renewal fee', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.replaceFee', type = 'int', min = 0, max = 100000, unit = '$', label = 'New card (lost, or a new address)', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.addressMode', type = 'enum', label = 'When someone moves', shownWhen = on('Licenses.enabled'),
              help = 'Their first home (a starter apartment, or their first house) is always their address. After that:',
              options = { { value = 'clerk', label = 'Keep the old address until they get a new card at the County Clerk' },
                          { value = 'auto', label = 'Use the newest home at once and reprint the card they carry' } } },
            { key = 'Licenses.payMethods', type = 'list', item = { type = 'enum', options = { { value = 'cash', label = 'Cash' }, { value = 'bank', label = 'Bank' } } },
              label = 'The clerk takes', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.test.enabled', type = 'bool', label = 'Written test for a class marked "Test"', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.test.questions', type = 'int', min = 1, max = 20, label = 'Questions in a test', shownWhen = on('Licenses.test.enabled') },
            { key = 'Licenses.test.pass', type = 'int', min = 1, max = 20, label = 'Right answers to pass', shownWhen = on('Licenses.test.enabled') },
            { key = 'Licenses.suspendAt', type = 'int', min = 0, max = 100, label = 'Points that suspend a license', help = '0 = points never suspend by themselves.', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.pointsWindowDays', type = 'int', min = 1, max = 365, unit = 'days', label = 'Points count for', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.suspendDays', type = 'int', min = 1, max = 365, unit = 'days', label = 'A points suspension lasts', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.points', type = 'records', unique = 'code', maxItems = 100, label = 'Points per penal code', shownWhen = on('Licenses.enabled'),
              help = 'Citations and report charges with these codes add points. Voided tickets, dismissed contests and expunged reports do not count.',
              fields = {
                  { key = 'code', type = 'string', maxLen = 16, label = 'Penal code' },
                  { key = 'points', type = 'int', min = 0, max = 50, label = 'Points' },
              } },
            { key = 'Licenses.showRange', type = 'number', min = 1, max = 10, step = 0.5, unit = 'm', label = 'Show the card to players this close', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.showSeconds', type = 'int', min = 5, max = 60, unit = 's', label = 'A shown card stays on their screen', shownWhen = on('Licenses.enabled') },
            { key = 'Licenses.office', type = 'string', maxLen = 40, label = 'Office printed on cards issued from the MDT', shownWhen = on('Licenses.enabled') },
        } },
        { id = 'texts', label = 'Owner texts', settings = {
            { key = 'Texts.enabled', type = 'bool', label = 'Text owners and recipients on their phone (whip_phone)',
              help = 'Impounds, fees paid, releases, tickets, reminders and contest rulings. Kept while they are offline; a copy always goes to their /court notices. No phone script: notices only.' },
            { key = 'Texts.sender', type = 'string', maxLen = 50, label = 'The contact name it shows with', shownWhen = on('Texts.enabled') },
        } },
        { id = 'start', label = 'Commands and keys (restart)', settings = {
            restart({ key = 'Command', type = 'string', maxLen = 32, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'MDT command' }),
            restart({ key = 'Key', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a key name, e.g. F6',
              label = 'MDT key (default)', help = 'Players rebind it in GTA Settings > Key Bindings > FiveM.' }),
            restart({ key = D .. 'emergency', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a command name', label = '911 command' }),
            restart({ key = D .. 'nonEmergency', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a command name', label = '311 command' }),
            restart({ key = D .. 'medical', type = 'string', maxLen = 20, minLen = 0, nullable = true, pattern = '^[%w_]*$', patternWhy = 'a command name',
              label = 'Medical line command', help = 'e.g. ems. Empty = off.' }),
            restart({ key = D .. 'chatSuggestions', type = 'bool', label = 'Show the commands in chat suggestions' }),
            restart({ key = 'Panic.command', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'Panic command' }),
            restart({ key = 'Panic.key', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a key name, e.g. END',
              label = 'Panic key (default)' }),
            restart({ key = D .. 'backup.command', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'Backup command' }),
            restart({ key = D .. 'board.command', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'Call board command' }),
            restart({ key = D .. 'board.key', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a key name, e.g. O',
              label = 'Call board key (default)', help = 'A key change reaches only players who never rebound it (FiveM keeps their own).' }),
            restart({ key = 'Radar.keys.toggle', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a key name, e.g. F5', label = 'Radar on / off key (default)' }),
            restart({ key = 'Radar.keys.remote', type = 'string', maxLen = 20, pattern = '^[%w_]+$', patternWhy = 'a key name, e.g. F7', label = 'Radar remote key (default)' }),
            restart({ key = 'Dept.Command', type = 'string', maxLen = 32, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'Departments command' }),
            restart({ key = 'Doj.Command', type = 'string', maxLen = 32, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'DOJ tablet command' }),
            restart({ key = 'Doj.Key', type = 'string', maxLen = 20, minLen = 0, nullable = true, pattern = '^[%w_]*$', patternWhy = 'a key name, e.g. F7',
              label = 'DOJ tablet key (default)', help = 'Empty = none (players can still bind one).' }),
            restart({ key = 'Doj.PortalCommand', type = 'string', maxLen = 32, pattern = '^[%w_]+$', patternWhy = 'a command name', label = 'Court portal command' }),
            restart({ key = 'Suite.DevTools', type = 'bool', label = 'Staff test tools (/dojtest, /ftotest, MDT test data)',
              help = 'Off on a live server.' }),
        } },
    },
})
