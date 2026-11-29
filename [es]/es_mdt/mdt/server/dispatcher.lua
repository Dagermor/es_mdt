local _ENV = ESAPP('mdt'); -- es_mdt 2.7.0: the Dispatch center. A dispatcher is a RANK PERMISSION (dispatch_manage) in any department,
-- not a department of its own; staff always have it. A dispatcher sees every open call and every unit on duty in every
-- department, can be a field unit at the same time, and can:
--   * assign units to a call: the unit is ASKED first (a card with Accept / Decline). Accept = attached + GPS; Decline or no
--     answer in time (Config.Dispatch.center.acceptSeconds) = dispatch sees "Declined" / "No answer". Nobody is put on a
--     call without saying yes.
--   * change a call's priority, send it to Police / EMS / DOJ (routing groups), merge a duplicate into another call,
--     take a unit off a call, close a call (so can the units on it), and log a call by hand (911 call, radio, walk-in).
-- Officers never see which script filed a call: a dispatcher's call is filed with the admin-only label 'dispatch center'.
-- With no dispatcher on, everything works as before (units attach themselves). Assignments live in memory (a restart
-- drops the ones still waiting); the timeline notes on the call keep the history.

local WC = exports.whip_core
local function now() return os.time() end
local function CFG() local d = (Config.Dispatch or {}).center return type(d) == 'table' and d or {} end
local function enabled() return CFG().enabled ~= false end
local function acceptSecs() return math.max(10, math.min(600, math.floor(tonumber(CFG().acceptSeconds) or 45))) end
local function isDispatcher(c) return c and (c.staff or (c.perms and c.perms.dispatch_manage == true)) end
MDT.isDispatcher = isDispatcher

local Seats = {}   -- [charId] = { source, at }  the dispatcher seat (on / off; not exclusive: they can still patrol)
local Asg = {}     -- [callId] = { [charId] = { state = 'pending'|'accepted'|'declined'|'timeout'|'cancelled', by, byName, bySource, note, at, exp, reason } }

local GROUP_LABEL = { law = 'Police', ems = 'EMS', doj = 'DOJ', fire = 'Fire' }
local GROUP_ICON = { law = '🚓', ems = '✚', doj = '⚖', fire = '🚒' }
local function cap(s) s = tostring(s or '') return s:sub(1, 1):upper() .. s:sub(2) end
local function groupLabel(g) return GROUP_LABEL[g] or cap(g) end

--- every routing group, with the departments in it on this server (a group with none can not be picked)
local function groupsInfo()
    local O = MDT.ops
    local byType = {}
    for _, d in ipairs(exports.es_departments:GetDepartments() or {}) do
        if d.type then byType[d.type] = byType[d.type] or {} table.insert(byType[d.type], d.short) end
    end
    local out = {}
    for g, types in pairs(O.groupsCfg()) do
        if type(types) == 'table' then
            local shorts = {}
            for _, t in ipairs(types) do for _, s in ipairs(byType[t] or {}) do shorts[#shorts + 1] = s end end
            out[#out + 1] = { key = g, label = groupLabel(g), icon = GROUP_ICON[g] or '◉', depts = shorts, has = #shorts > 0 }
        end
    end
    local order = { law = 1, ems = 2, doj = 3, fire = 4 }
    table.sort(out, function(a, b) return (order[a.key] or 9) < (order[b.key] or 9) or ((order[a.key] or 9) == (order[b.key] or 9) and a.key < b.key) end)
    return out
end
local function audList(aud, groups)
    local out = {}
    if aud == nil or aud == '' then for _, g in ipairs(groups or groupsInfo()) do if g.has then out[#out + 1] = g.key end end return out end
    for x in tostring(aud):gmatch('[^,]+') do out[#out + 1] = x end
    return out
end
--- a clean audience from the page: only groups that exist and have a department
local function cleanGroups(list)
    if type(list) ~= 'table' then return nil end
    local ok, seen, out = {}, {}, {}
    for _, g in ipairs(groupsInfo()) do if g.has then ok[g.key] = true end end
    for _, g in ipairs(list) do if type(g) == 'string' and ok[g] and not seen[g] then seen[g] = true out[#out + 1] = g end end
    if #out == 0 then return nil end
    return table.concat(out, ','):sub(1, 40)
end

local function partnerOf(charId)
    local t = MDT.Teams[MDT.TeamOf[charId] or 0]
    if not t then return nil end
    return t.lead == charId and t.partner or t.lead
end
local function unitLabel(e, charId)
    if e then return (e.u.callsign and e.u.callsign ~= '') and ('%s %s'):format(e.u.callsign, e.u.name or '') or (e.u.name or ('#' .. charId)) end
    return '#' .. tostring(charId)
end
local function note(cid, byCharId, text)
    MySQL.insert.await('INSERT INTO `es_mdt_call_notes` (`callId`,`byCharId`,`note`) VALUES (?,?,?)', { cid, byCharId, MDT.str(text, 500) })
end
local function dispatchLabel(c)
    local _, idx = MDT.dutyNow()
    local e = idx[c.charId]
    return (e and e.u.callsign and e.u.callsign ~= '') and ('Dispatch (%s)'):format(e.u.callsign) or ('Dispatch (%s)'):format(c.name or 'dispatcher')
end
--- tell every dispatcher with the seat on (and whoever made the assignment) something short
local function tellDispatch(text, kind, alsoSource)
    local sent = {}
    if alsoSource and GetPlayerName(alsoSource) then sent[alsoSource] = true WC:NotifyPlayer(alsoSource, text, kind or 'inform', 7000) end
    for _, s in pairs(Seats) do
        if s.source and not sent[s.source] and GetPlayerName(s.source) then sent[s.source] = true WC:NotifyPlayer(s.source, text, kind or 'inform', 7000) end
    end
end

-- ---------------------------------------------------------------- assignment states

local function pendingOf(charId)
    for cid, list in pairs(Asg) do
        local a = list[charId]
        if a and a.state == 'pending' then return cid, a end
    end
    return nil
end
local function sourceOfChar(charId)
    local _, idx = MDT.dutyNow()
    local e = idx[charId]
    return e and e.u.source or nil, e
end
--- an assignment is over: the officer's prompt goes (and their partner's), dispatch is told when it was a no
local function resolve(cid, charId, state, reason, silent)
    local list = Asg[cid]
    local a = list and list[charId]
    if not a or a.state ~= 'pending' then return false end
    a.state, a.reason, a.doneAt = state, reason, now()
    local src, e = sourceOfChar(charId)
    for _, ch in ipairs({ charId, partnerOf(charId) }) do
        local s2 = sourceOfChar(ch)
        if s2 then TriggerClientEvent('es_mdt:client:assignGone', s2, { id = cid, state = state }) end
    end
    if not silent then
        local who = unitLabel(e, charId)
        if state == 'declined' then
            note(cid, charId, ('%s declined dispatch\'s assignment%s'):format(who, reason and reason ~= '' and (': ' .. reason) or ''))
            tellDispatch(('📻 %s declined call #%d%s'):format(who, cid, reason and reason ~= '' and (' · ' .. reason) or ''), 'error', a.bySource)
        elseif state == 'timeout' then
            note(cid, nil, ('%s did not answer dispatch\'s assignment in time'):format(who))
            tellDispatch(('📻 %s did not answer call #%d'):format(who, cid), 'error', a.bySource)
        elseif state == 'accepted' then
            tellDispatch(('📻 %s accepted call #%d'):format(who, cid), 'success', a.bySource)
        end
        if src and state == 'cancelled' then WC:NotifyPlayer(src, ('Dispatch took back the assignment to call #%d'):format(cid), 'inform', 6000) end
    end
    MDT.refresh('calls')
    MDT.refresh('dispatch')
    return true
end

--- the call as a unit's card shows it (the same fields a new call's card gets)
local function cardCall(cid)
    local O = MDT.ops
    local r = MySQL.single.await(('SELECT %s FROM `es_mdt_calls` WHERE `id` = ?'):format(O.CALL_COLS), { cid })
    if not r then return nil end
    O.shapeCall(r)
    local units = O.cardUnits(O.unitsOfCalls({ cid })[cid])
    return { id = r.id, kind = r.kind, priority = r.priority, title = r.title, message = MDT.str(r.message, 200), street = r.street, x = r.x, y = r.y, z = r.z,
        callerName = r.callerName, callerPhone = r.callerPhone, units = units, critical = r.critical, icon = r.icon, reports = r.reports,
        radius = r.radius, details = r.details, status = r.status }
end

--- ask units to take a call. -> { asked = n, skipped = { why... } } | false, why
local function assign(c, cid, charIds, text)
    local r = MySQL.single.await('SELECT `id`,`status`,`audience` FROM `es_mdt_calls` WHERE `id` = ?', { cid })
    if not r then return false, 'No such call' end
    if r.status ~= 'active' then return false, 'That call is closed' end
    if type(charIds) ~= 'table' or #charIds == 0 then return false, 'Pick at least one unit' end
    if #charIds > 12 then return false, 'Twelve units at most at once' end
    local O = MDT.ops
    local _, idx = MDT.dutyNow()
    local on = {}
    for _, u in ipairs(MySQL.query.await('SELECT `charId` FROM `es_mdt_call_units` WHERE `callId` = ?', { cid }) or {}) do on[u.charId] = true end
    Asg[cid] = Asg[cid] or {}
    local asked, skipped, labels = {}, {}, {}
    local aud = r.audience
    local secs = acceptSecs()
    text = MDT.str(text, 160)
    for _, x in ipairs(charIds) do
        local ch = tonumber(x)
        local e = ch and idx[ch]
        if not e or not e.u.source then skipped[#skipped + 1] = ('#%s is not on duty'):format(tostring(x))
        elseif on[ch] or (partnerOf(ch) and on[partnerOf(ch)]) then skipped[#skipped + 1] = unitLabel(e, ch) .. ' is already on this call'
        elseif Asg[cid][ch] and Asg[cid][ch].state == 'pending' then skipped[#skipped + 1] = unitLabel(e, ch) .. ' was already asked'
        elseif partnerOf(ch) and Asg[cid][partnerOf(ch)] and Asg[cid][partnerOf(ch)].state == 'pending' then skipped[#skipped + 1] = unitLabel(e, ch) .. '\'s partner was already asked'
        else
            local pc = pendingOf(ch)
            if pc then resolve(pc, ch, 'cancelled', 'reassigned', true) end   -- one question at a time: the newest wins
            Asg[cid][ch] = { state = 'pending', by = c.charId, byName = dispatchLabel(c), bySource = c.source, note = text ~= '' and text or nil, at = now(), exp = now() + secs }
            asked[#asked + 1] = { ch = ch, e = e }
            labels[#labels + 1] = (e.u.callsign and e.u.callsign ~= '') and e.u.callsign or e.u.name
            -- a unit outside the call's groups (EMS on a police call): the call goes to their group too
            if aud and aud ~= '' and not O.inAudience(aud, e.g.type) then
                local g = O.groupOfType(e.g.type)
                if g then aud = (aud .. ',' .. g):sub(1, 40) end
            end
        end
    end
    if #asked == 0 then return false, skipped[1] or 'Nobody to ask' end
    if aud ~= r.audience then
        MySQL.update.await('UPDATE `es_mdt_calls` SET `audience` = ? WHERE `id` = ?', { aud, cid })
        O.setAud(cid, aud)
        local b = O.DutyBlips['call:' .. cid] if b then b.aud = aud end
        b = O.DutyBlips['area:' .. cid] if b then b.aud = aud end
        O.repushDutyBlips()
        O.clearMapCache()
    end
    note(cid, c.charId, ('%s asked %s to respond%s'):format(dispatchLabel(c), table.concat(labels, ', '), text ~= '' and (' · ' .. text) or ''))
    local card = cardCall(cid)
    for _, a in ipairs(asked) do
        local with = {}
        for i, l in ipairs(labels) do if asked[i].ch ~= a.ch then with[#with + 1] = l end end
        TriggerClientEvent('es_mdt:client:assigned', a.e.u.source, { call = card, assign = { by = dispatchLabel(c), note = text ~= '' and text or nil,
            with = #with > 0 and table.concat(with, ', ') or nil, secs = secs } })
    end
    MDT.log(c, 'dispatch_assign', { callId = cid, units = #asked })
    MDT.refresh('calls')
    MDT.refresh('dispatch')
    return { asked = #asked, skipped = skipped }
end
MDT.dcAssign = assign

--- 2.7.0 (ops.lua's calls / call / board): an assignment waiting for this viewer; for a dispatcher, who was asked and how it went
function MDT.dcCallInfo(r, c, list)
    local a = Asg[r.id]
    if not a then return end
    local mine = a[c.charId]
    if not (mine and mine.state == 'pending') then local p = partnerOf(c.charId) mine = p and a[p] or mine end
    if mine and mine.state == 'pending' then
        r.assignedMe = { by = mine.byName, note = mine.note, left = math.max(0, mine.exp - now()), secs = acceptSecs() }
    end
    if not list and isDispatcher(c) then
        local _, idx = MDT.dutyNow()
        local out = {}
        for ch, x in pairs(a) do
            if x.state ~= 'cancelled' then
                local e = idx[ch]
                out[#out + 1] = { charId = ch, callsign = e and e.u.callsign or nil, name = e and e.u.name or ('#' .. ch), state = x.state, at = x.at,
                    left = x.state == 'pending' and math.max(0, x.exp - now()) or nil, reason = x.reason }
            end
        end
        table.sort(out, function(p, q) return p.at < q.at end)
        r.assign = out
    end
end

-- ---------------------------------------------------------------- the board

local MERGE_KIND = { ['911'] = 'em', medical = 'em', crash = 'em', down = 'em' }
local function sameIncident(a, b)
    if not (a.x and b.x) then return false end
    local ka, kb = MERGE_KIND[a.kind] or a.kind, MERGE_KIND[b.kind] or b.kind
    if ka ~= kb then return false end
    local R = tonumber(CFG().mergeRadius) or 250
    local dx, dy = a.x - b.x, a.y - b.y
    if math.sqrt(dx * dx + dy * dy) > R then return false end
    return math.abs((a.createdAt or 0) - (b.createdAt or 0)) <= (tonumber(CFG().mergeMinutes) or 10) * 60
end

local CREATE_KINDS = { 'robbery', 'shots', 'crash', 'fight', 'medical', 'suspicious', 'theft', 'down', 'dispatch' }

local function board(c)
    local O = MDT.ops
    local groups = groupsInfo()
    local rows = MySQL.query.await(('SELECT %s, (SELECT COUNT(*) FROM `es_mdt_call_notes` n WHERE n.`callId` = c.`id`) AS `notes` FROM `es_mdt_calls` c WHERE `status` = \'active\' ORDER BY `critical` DESC, `priority`, `id` DESC LIMIT 100')
        :format(O.CALL_COLS)) or {}
    local ids = {}
    for _, r in ipairs(rows) do
        ids[#ids + 1] = r.id
        r.notes = tonumber(r.notes) or 0
        r.groups = audList(r.audience, groups)
        O.shapeCall(r)
        r.callerPhone = r.callerPhone
    end
    local u = O.unitsOfCalls(ids)
    for _, r in ipairs(rows) do r.units = u[r.id] or {} MDT.dcCallInfo(r, c) end
    -- "looks like the same incident": a younger call next to an older one of the same kind
    for i, a in ipairs(rows) do
        for j, b in ipairs(rows) do
            if i ~= j and not a.dupOf and (a.createdAt or 0) > (b.createdAt or 0) and sameIncident(a, b) and a.kind ~= 'panic' and b.kind ~= 'panic' then
                a.dupOf = b.id
                b.dup = b.dup or a.id
            end
        end
    end
    local base = O.mapBase()
    local pend = {}
    for cid, list in pairs(Asg) do for ch, a in pairs(list) do if a.state == 'pending' then pend[ch] = cid end end end
    local units = {}
    for _, x in ipairs(base.units) do
        local o = { charId = x.charId, callsign = x.callsign, name = x.name, status = x.status, deptShort = x.deptShort, deptType = x.deptType,
            color1 = x.color1, x = x.x, y = x.y, car = x.car, callId = x.callId, panic = x.panic, group = O.groupOfType(x.deptType),
            pending = pend[x.charId], seat = Seats[x.charId] and true or nil }
        local p = partnerOf(x.charId)
        if p then o.partner = p end
        units[#units + 1] = o
    end
    local seats = {}
    local _, idx = MDT.dutyNow()
    for ch, s in pairs(Seats) do
        if s.source and GetPlayerName(s.source) then
            local e = idx[ch]
            seats[#seats + 1] = { charId = ch, name = e and e.u.name or nil, callsign = e and e.u.callsign or nil, at = s.at }
        else Seats[ch] = nil end
    end
    local kinds = {}
    for _, k in ipairs(CREATE_KINDS) do kinds[#kinds + 1] = { key = k, label = O.KIND_TITLE[k] or cap(k) } end
    return { calls = rows, units = units, seats = seats, seat = Seats[c.charId] ~= nil, groups = groups, kinds = kinds, outcomes = O.outcomeList(),
        acceptSeconds = acceptSecs(), me = c.charId, now = now(), enabled = enabled() }
end

-- ---------------------------------------------------------------- the sweep: answers that never came, calls that closed

local function sweep()
    if next(Asg) == nil then return end
    local t = now()
    local _, idx = MDT.dutyNow()
    local live = {}
    local ids = {}
    for cid in pairs(Asg) do ids[#ids + 1] = cid end
    for _, r in ipairs(MySQL.query.await(('SELECT `id` FROM `es_mdt_calls` WHERE `status` = \'active\' AND `id` IN (%s)'):format(MDT.marks(#ids)), ids) or {}) do live[r.id] = true end
    for cid, list in pairs(Asg) do
        local any = false
        for ch, a in pairs(list) do
            if a.state == 'pending' then
                if not live[cid] then resolve(cid, ch, 'cancelled', 'closed', true)
                elseif not idx[ch] then resolve(cid, ch, 'cancelled', 'off duty', true)
                elseif t >= a.exp then resolve(cid, ch, 'timeout') end
            end
            if list[ch] and list[ch].state == 'pending' then any = true end
        end
        if not live[cid] then Asg[cid] = nil
        elseif not any then
            -- keep the answers while the call is open (dispatch sees them), but not forever
            local keep = false
            for _, a in pairs(list) do if (a.doneAt or a.at) > t - 1800 then keep = true end end
            if not keep then Asg[cid] = nil end
        end
    end
end
if type(CreateThread) == 'function' then
    CreateThread(function()
        while true do
            Wait(2000)
            local ok, err = pcall(sweep)
            if not ok then print(('^3[es_mdt] dispatch assignment sweep failed: %s^7'):format(tostring(err))) end
        end
    end)
end

AddEventHandler('playerDropped', function()
    local src = source
    for ch, s in pairs(Seats) do if s.source == src then Seats[ch] = nil end end
end)
AddEventHandler('whip_core:job:clockedOff', function(e)
    if type(e) == 'table' and e.charId and Seats[e.charId] then
        SetTimeout(300, function()
            local _, idx = MDT.dutyNow()
            if not idx[e.charId] then Seats[e.charId] = nil MDT.refresh('dispatch') end
        end)
    end
end)

--- the page's settings bit (ctx.config)
function MDT.dcPublic() return { enabled = enabled(), acceptSeconds = acceptSecs() } end

-- ---------------------------------------------------------------- callbacks

function MDT.registerDispatcher()
    local cb, str, int, id = MDT.cb, MDT.str, MDT.int, MDT.id
    local O = MDT.ops
    if not O then print('^1[es_mdt] the Dispatch center needs server/ops.lua^7') return end
    local function gate(c, write)
        if not enabled() then return 'The Dispatch center is turned off (/whip > Settings > MDT)' end
        if not isDispatcher(c) then return 'Your rank is not a dispatcher (dispatch_manage)' end
        if write and c.readOnly then return 'Go on duty to dispatch' end
        return nil
    end

    cb('dcBoard', { rate = 600, burst = 6, calls = true }, function(c)
        local no = gate(c) if no then return false, no end
        return board(c)
    end)

    cb('dcSeat', { write = true, rate = 1000, burst = 3, calls = true }, function(c, d)
        local no = gate(c, true) if no then return false, no end
        if d.on == false then Seats[c.charId] = nil else Seats[c.charId] = { source = c.source, at = now() } end
        MDT.log(c, d.on == false and 'dispatch_seat_off' or 'dispatch_seat_on', {})
        MDT.refresh('dispatch')
        return { seat = Seats[c.charId] ~= nil }
    end)

    cb('dcAssign', { write = true, rate = 800, burst = 4, calls = true }, function(c, d)
        local no = gate(c, true) if no then return false, no end
        local cid = id(d.id)
        if not cid then return false, 'No such call' end
        local list = {}
        if type(d.units) == 'table' then for _, x in ipairs(d.units) do if id(x) then list[#list + 1] = id(x) end end end
        return assign(c, cid, list, d.note)
    end)

    -- take a unit off a call: a question still waiting is withdrawn, a unit on the call is detached (with its partner)
    cb('dcUnassign', { write = true, rate = 800, burst = 4, calls = true }, function(c, d)
        local no = gate(c, true) if no then return false, no end
        local cid, ch = id(d.id), id(d.charId)
        if not cid or not ch then return false, 'No such unit' end
        if Asg[cid] and Asg[cid][ch] and Asg[cid][ch].state == 'pending' then
            resolve(cid, ch, 'cancelled', 'withdrawn')
            local _, e = sourceOfChar(ch)
            note(cid, c.charId, ('%s withdrew the assignment to %s'):format(dispatchLabel(c), unitLabel(e, ch)))
            return true
        end
        local who = { ch }
        local p = partnerOf(ch) if p then who[2] = p end
        local n = MySQL.update.await(('DELETE FROM `es_mdt_call_units` WHERE `callId` = ? AND `charId` IN (%s)'):format(MDT.marks(#who)), { cid, table.unpack(who) })
        if (tonumber(n) or 0) < 1 then return false, 'That unit is not on this call' end
        O.followDirty(cid)
        local src, e = sourceOfChar(ch)
        note(cid, c.charId, ('%s took %s off the call'):format(dispatchLabel(c), unitLabel(e, ch)))
        O.freeUnits(who)
        for _, x in ipairs(who) do
            local s2 = sourceOfChar(x)
            if s2 then TriggerClientEvent('es_mdt:client:detached', s2, { id = cid, by = 'Dispatch' }) end
        end
        MDT.log(c, 'dispatch_unassign', { callId = cid, charId = ch })
        MDT.refresh('calls') MDT.refresh('dispatch')
        O.tellUnits(cid)
        return true
    end)

    cb('dcPriority', { write = true, rate = 600, burst = 4, calls = true }, function(c, d)
        local no = gate(c, true) if no then return false, no end
        local cid = id(d.id)
        local pri = int(d.priority, 1, 3)
        local r = cid and MySQL.single.await('SELECT `id`,`status`,`priority`,`reports`,`audience` FROM `es_mdt_calls` WHERE `id` = ?', { cid })
        if not r then return false, 'No such call' end
        if r.status ~= 'active' then return false, 'That call is closed' end
        if tonumber(r.priority) == pri then return { priority = pri } end
        MySQL.update.await('UPDATE `es_mdt_calls` SET `priority` = ? WHERE `id` = ?', { pri, cid })
        note(cid, c.charId, ('%s changed the priority: P%d → P%d'):format(dispatchLabel(c), tonumber(r.priority) or 2, pri))
        local b = O.DutyBlips['call:' .. cid]
        if b then b.spec.flash = pri == 1 O.repushDutyBlips() end
        local payload = { id = cid, priority = pri, reports = tonumber(r.reports) or 1, upgraded = pri < (tonumber(r.priority) or 2) and pri == 1 or nil }
        for _, u in ipairs(O.routedDuty(O.audOf(cid))) do TriggerClientEvent('es_mdt:client:callMerged', u.source, payload) end
        O.clearMapCache()
        MDT.log(c, 'dispatch_priority', { callId = cid, priority = pri })
        MDT.refresh('calls') MDT.refresh('dispatch')
        return { priority = pri }
    end)

    -- who gets the call: Police / EMS / DOJ (the routing groups). Units of a group taken off keep it until they leave it.
    cb('dcRoute', { write = true, rate = 800, burst = 4, calls = true }, function(c, d)
        local no = gate(c, true) if no then return false, no end
        local cid = id(d.id)
        local aud = cleanGroups(d.groups)
        if not aud then return false, 'Pick at least one group' end
        local r = cid and MySQL.single.await('SELECT `id`,`status`,`audience` FROM `es_mdt_calls` WHERE `id` = ?', { cid })
        if not r then return false, 'No such call' end
        if r.status ~= 'active' then return false, 'That call is closed' end
        local old = r.audience
        if old == aud then return { groups = audList(aud) } end
        MySQL.update.await('UPDATE `es_mdt_calls` SET `audience` = ? WHERE `id` = ?', { aud, cid })
        O.setAud(cid, aud)
        for _, k in ipairs({ 'call:' .. cid, 'area:' .. cid }) do local b = O.DutyBlips[k] if b then b.aud = aud end end
        O.repushDutyBlips()
        O.clearMapCache()
        -- the units of a group that is new to the call get its card now
        local card = cardCall(cid)
        if card then
            for _, u in ipairs(O.routedDuty(aud)) do
                if old and old ~= '' and not O.inAudience(old, u.deptType) then TriggerClientEvent('es_mdt:client:call', u.source, card) end
            end
        end
        local labels = {}
        for _, g in ipairs(audList(aud)) do labels[#labels + 1] = groupLabel(g) end
        note(cid, c.charId, ('%s sent the call to %s'):format(dispatchLabel(c), table.concat(labels, ', ')))
        MDT.log(c, 'dispatch_route', { callId = cid, groups = aud })
        MDT.refresh('calls') MDT.refresh('dispatch')
        return { groups = audList(aud) }
    end)

    -- a duplicate goes into the call it repeats: its units, report count and text move over, it closes quietly
    cb('dcMerge', { write = true, rate = 1500, burst = 2, calls = true }, function(c, d)
        local no = gate(c, true) if no then return false, no end
        local from, into = id(d.from), id(d.into)
        if not from or not into or from == into then return false, 'Pick two different calls' end
        local a = MySQL.single.await('SELECT `id`,`status`,`title`,`message`,`priority`,`reports`,`kind` FROM `es_mdt_calls` WHERE `id` = ?', { from })
        local b = MySQL.single.await('SELECT `id`,`status`,`priority`,`reports`,' .. O.PUB_XYZ .. ' FROM `es_mdt_calls` WHERE `id` = ?', { into })
        if not a or not b then return false, 'No such call' end
        if a.status ~= 'active' or b.status ~= 'active' then return false, 'Both calls have to be open' end
        if a.kind == 'panic' then return false, 'A panic call is never merged' end
        local moved = {}
        for _, u in ipairs(MySQL.query.await('SELECT `charId` FROM `es_mdt_call_units` WHERE `callId` = ?', { from }) or {}) do
            moved[#moved + 1] = u.charId
            MySQL.insert.await('INSERT IGNORE INTO `es_mdt_call_units` (`callId`,`charId`) VALUES (?,?)', { into, u.charId })
        end
        local pri = math.min(tonumber(a.priority) or 3, tonumber(b.priority) or 3)
        MySQL.update.await('UPDATE `es_mdt_calls` SET `reports` = `reports` + ?, `priority` = ?, `lastReportAt` = NOW(), `everAttached` = IF(? > 0, 1, `everAttached`) WHERE `id` = ?',
            { tonumber(a.reports) or 1, pri, #moved, into })
        note(into, c.charId, ('%s merged call #%d into this one: %s%s'):format(dispatchLabel(c), from, a.title or '', a.message and a.message ~= '' and (' · ' .. a.message) or ''))
        -- questions still waiting on the old call are withdrawn
        if Asg[from] then for ch, x in pairs(Asg[from]) do if x.state == 'pending' then resolve(from, ch, 'cancelled', 'merged', true) end end end
        O.closeCall(from, ('Merged into #%d'):format(into), ('Same incident as call #%d (merged by dispatch)'):format(into), c.charId, nil, true)
        -- the units that were on the old call are on the new one now: their GPS follows
        local arrive = (tonumber(b.radius) and math.max(40, tonumber(b.radius))) or 40
        for _, ch in ipairs(moved) do
            local s2 = sourceOfChar(ch)
            if s2 then TriggerClientEvent('es_mdt:client:attached', s2, { id = into, x = b.x, y = b.y, z = b.z, by = 'Dispatch', arrive = arrive }) end
        end
        O.followDirty(into)
        O.tellUnits(into)
        local payload = { id = into, priority = pri, reports = (tonumber(b.reports) or 1) + (tonumber(a.reports) or 1) }
        for _, u in ipairs(O.routedDuty(O.audOf(into))) do TriggerClientEvent('es_mdt:client:callMerged', u.source, payload) end
        O.clearMapCache()
        MDT.log(c, 'dispatch_merge', { from = from, into = into })
        MDT.refresh('calls') MDT.refresh('dispatch')
        return { into = into, moved = #moved }
    end)

    -- a call dispatch logs by hand: a 911 call taken on the phone, something heard on the radio, someone at the front desk
    local VIA = { ['911'] = '911 call', radio = 'Radio', walkin = 'Walk-in' }
    local KOK = {}
    for _, k in ipairs(CREATE_KINDS) do KOK[k] = true end
    cb('dcCreate', { write = true, rate = 2500, burst = 2, calls = true }, function(c, d)
        local no = gate(c, true) if no then return false, no end
        local kind = KOK[d.kind] and d.kind or 'dispatch'
        local title = str(d.title, 120)
        if #title < 3 then return false, 'Give the call a title' end
        local via = VIA[d.via] and d.via or '911'
        local x, y, z = tonumber(d.x), tonumber(d.y), tonumber(d.z)
        if d.at == 'me' or not (x and y) then
            local pos = O.coordsOf(c.source)
            if not pos then return false, 'Pick where it is on the map' end
            x, y, z = pos.x, pos.y, pos.z
        end
        if math.abs(x) > 8000 or math.abs(y) > 9000 then return false, 'That spot is off the map' end
        local aud = cleanGroups(d.groups)   -- nil: the kind's own route
        local details = { via = VIA[via] }
        local cid, merged = MDT.addCall({ kind = kind, priority = int(d.priority, 1, 3), title = title, message = str(d.message, 500),
            street = str(d.street, 120), coords = { x = x, y = y, z = z }, callerName = str(d.callerName, 80), callerPhone = str(d.callerPhone, 20),
            audience = aud, details = details, merge = false, sourceLabel = 'dispatch center' })
        if not cid then return false, merged or 'The call could not be saved' end
        note(cid, c.charId, ('Logged by %s · %s'):format(dispatchLabel(c), VIA[via]))
        MDT.log(c, 'dispatch_create', { callId = cid })
        local asked
        local list = {}
        if type(d.units) == 'table' then for _, u in ipairs(d.units) do if id(u) then list[#list + 1] = id(u) end end end
        if #list > 0 then asked = assign(c, cid, list, '') end
        MDT.refresh('calls') MDT.refresh('dispatch')
        return { id = cid, asked = type(asked) == 'table' and asked.asked or 0 }
    end)

    -- the unit's answer (the card's Accept / Decline, the MDT's banner, the DOJ tablet)
    cb('assignReply', { write = true, rate = 700, burst = 4, calls = true }, function(c, d)
        local cid = id(d.id)
        local list = cid and Asg[cid]
        if not list then return false, 'That assignment is over' end
        local ch = c.charId
        if not (list[ch] and list[ch].state == 'pending') then
            local p = partnerOf(c.charId)
            if p and list[p] and list[p].state == 'pending' then ch = p else return false, 'That assignment is over' end
        end
        if d.accept then
            local r, why = O.attach(c, cid, { route = d.route ~= false, from = 'dispatch', note = 'Accepted dispatch\'s assignment' })
            if not r then
                resolve(cid, ch, 'cancelled', why, true)
                return false, why
            end
            resolve(cid, ch, 'accepted')
            return r
        end
        resolve(cid, ch, 'declined', str(d.reason, 80))
        return { declined = true }
    end)
end
