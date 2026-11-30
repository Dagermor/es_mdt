local _ENV = ESAPP('mdt'); -- es_mdt 2.6.0: driver licenses (2.6.1: issued by the San Andreas County Clerk).
-- One license per character (es_mdt_dl) with one or more classes (C car, M motorcycle, B and A commercial). The card is
-- an item (es_mdt_license, it fits in the wallet): use it to see it, show it to the people next to you. The card in the
-- pocket carries a snapshot (number, classes, dates, the address it was printed with); its status is always read live,
-- so a suspended license reads SUSPENDED on every card, and a card from before a replacement reads REPLACED.
-- Points: every citation and report charge whose penal code is in Config.Licenses.points counts for pointsWindowDays
-- (voided tickets, dismissed contests and expunged reports do not), plus points an officer or a judge added by hand.
-- Too many: suspended for suspendDays by itself. The address is the holder's primary home, a whip_core property they own.
-- License counters: whip_jobs "County clerk window" spots and the older "DMV desk" spots (es_mdt checks the player is at one). Loaded before server/main.lua.
local WC = exports.whip_core
MDT = MDT or {}

local ITEM = 'es_mdt_license'
local LAWT = { police = true, sheriff = true, state = true, ranger = true }
local function L() return Config.Licenses or {} end
local function now() return os.time() end
local function nameOf(cid)
    local r = cid and MySQL.single.await('SELECT `firstName`,`lastName`,`dateOfBirth`,`gender` FROM `characters` WHERE `charId` = ?', { cid })
    return r
end
local function fullName(r) return r and ((r.firstName or '') .. ' ' .. (r.lastName or '')):gsub('^%s+', ''):gsub('%s+$', '') or '' end

-- ---------------------------------------------------------------- classes
local function classDefs()
    local out, by = {}, {}
    for _, c in ipairs(L().classes or {}) do
        local k = type(c.key) == 'string' and c.key:upper():sub(1, 1) or nil
        if k and k:match('%u') and not by[k] then
            local d = { key = k, label = c.label or ('Class ' .. k), desc = c.desc or '', fee = math.max(0, math.floor(tonumber(c.fee) or 0)),
                test = c.test == true, requires = (type(c.requires) == 'string' and c.requires:match('%a')) and c.requires:match('%a'):upper() or nil }
            out[#out + 1] = d by[k] = d
        end
    end
    return out, by
end
--- 'CMB' -> { C = true, ... } (only known classes, in config order)
local function classSet(s)
    local _, by = classDefs()
    local set = {}
    for ch in tostring(s or ''):upper():gmatch('%u') do if by[ch] then set[ch] = true end end
    return set
end
local function classStr(set)
    local defs = classDefs()
    local out = {}
    for _, d in ipairs(defs) do if set[d.key] then out[#out + 1] = d.key end end
    return table.concat(out)
end

-- ---------------------------------------------------------------- the row
local SEL = [[SELECT `id`,`charId`,`number`,`classes`,`status`,UNIX_TIMESTAMP(`suspendedUntil`) AS `suspendedUntil`,`statusReason`,`statusBy`,
    UNIX_TIMESTAMP(`issuedAt`) AS `issuedAt`,UNIX_TIMESTAMP(`expiresAt`) AS `expiresAt`,`cardVersion`,`office`,`endorsements`,`restrictions`,
    UNIX_TIMESTAMP(`pointsFrom`) AS `pointsFrom` FROM `es_mdt_dl`]]
local function rowOf(cid) return cid and MySQL.single.await(SEL .. ' WHERE `charId` = ?', { cid }) or nil end
local function rowById(lid) return lid and MySQL.single.await(SEL .. ' WHERE `id` = ?', { lid }) or nil end

local function logDl(lid, by, action, note)
    by = by or {}
    MySQL.insert.await('INSERT INTO `es_mdt_dl_log` (`licenseId`,`byCharId`,`byName`,`action`,`note`) VALUES (?,?,?,?,NULLIF(?,\'\'))',
        { lid, by.charId, by.name and tostring(by.name):sub(1, 80) or nil, action, tostring(note or ''):sub(1, 300) })
end

local function newNumber()
    for _ = 1, 30 do
        local n = ('S%07d'):format(math.random(0, 9999999))
        if not MySQL.scalar.await('SELECT 1 FROM `es_mdt_dl` WHERE `number` = ?', { n }) then return n end
    end
    return ('S%07d'):format(os.time() % 10000000)
end

--- the status as it is now: 'valid' | 'suspended' | 'revoked' | 'expired' | 'none'. A suspension whose time is up ends here.
local syncCard
local function statusOf(row)
    if not row then return 'none' end
    if row.status == 'suspended' and row.suspendedUntil and row.suspendedUntil <= now() then
        MySQL.update.await("UPDATE `es_mdt_dl` SET `status` = 'valid', `suspendedUntil` = NULL, `statusReason` = NULL WHERE `id` = ? AND `status` = 'suspended'", { row.id })
        logDl(row.id, { name = 'San Andreas County Clerk' }, 'reinstate', 'The suspension ended')
        row.status, row.suspendedUntil, row.statusReason = 'valid', nil, nil
        CreateThread(function() if syncCard then syncCard(row.charId) end end)
    end
    if row.status == 'suspended' or row.status == 'revoked' then return row.status end
    if (row.expiresAt or 0) <= now() then return 'expired' end
    return 'valid'
end

-- ---------------------------------------------------------------- points
--- es_doj court orders on reports for this person: { [reportId] = 'sealed' | 'expunged' }
local function courtMarks(cid)
    if GetResourceState('es_doj') ~= 'started' then return {} end
    local ok, m = pcall(function() return exports.es_doj:GetCourtMarks('report', nil, cid) end)
    return ok and type(m) == 'table' and m or {}
end
local function ptsOf(code)
    code = tostring(code or ''):upper()
    local P = L().points or {}
    local p = P[code]
    if p == nil then for _, r in ipairs(P) do if type(r) == 'table' and tostring(r.code or ''):upper() == code then p = r.points end end end
    return math.max(0, math.floor(tonumber(p) or 0))
end

--- { total, items = { { at, pts, what, ref, kind } }, from } inside the window (after pointsFrom)
local function pointsOf(cid, row)
    local win = math.max(1, math.floor(tonumber(L().pointsWindowDays) or 30)) * 86400
    local from = now() - win
    if row and row.pointsFrom and row.pointsFrom > from then from = row.pointsFrom end
    local items, total = {}, 0
    local function add(at, pts, what, ref, kind)
        if pts == 0 then return end
        items[#items + 1] = { at = at, pts = pts, what = what, ref = ref, kind = kind }
        total = total + pts
    end
    -- citations (not void; a contest ruled "dismiss" takes it away)
    local tks = MySQL.query.await([[SELECT t.`number`,t.`charges`,UNIX_TIMESTAMP(t.`createdAt`) AS `at` FROM `es_mdt_tickets` t
        LEFT JOIN `es_mdt_ticket_contests` k ON k.`ticketId` = t.`id`
        WHERE t.`charId` = ? AND t.`kind` = 'citation' AND t.`status` NOT IN ('void','dismissed') AND (k.`ruling` IS NULL OR k.`ruling` NOT IN ('dismiss','lapsed'))
        AND t.`createdAt` >= FROM_UNIXTIME(?)]], { cid, from }) or {}
    for _, t in ipairs(tks) do
        local ok, ch = pcall(json.decode, t.charges or '[]')
        for _, c in ipairs(ok and type(ch) == 'table' and ch or {}) do
            local p = ptsOf(c.code) * math.max(1, math.floor(tonumber(c.count) or 1))
            add(t.at, p, ('%s %s'):format(c.code or '', c.title or ''), t.number, 'ticket')
        end
    end
    -- report charges (an expunged report does not count)
    local marks = courtMarks(cid)
    local rcs = MySQL.query.await([[SELECT c.`reportId`,c.`code`,c.`title`,c.`count`,UNIX_TIMESTAMP(r.`createdAt`) AS `at` FROM `es_mdt_report_charges` c
        JOIN `es_mdt_reports` r ON r.`id` = c.`reportId` WHERE c.`charId` = ? AND r.`createdAt` >= FROM_UNIXTIME(?)]], { cid, from }) or {}
    for _, c in ipairs(rcs) do
        if marks[c.reportId] ~= 'expunged' and marks[tostring(c.reportId)] ~= 'expunged' then
            add(c.at, ptsOf(c.code) * math.max(1, math.floor(tonumber(c.count) or 1)), ('%s %s'):format(c.code or '', c.title or ''), 'Report #' .. c.reportId, 'report')
        end
    end
    -- by hand
    local man = MySQL.query.await([[SELECT `points`,`note`,`byName`,UNIX_TIMESTAMP(`createdAt`) AS `at` FROM `es_mdt_dl_points`
        WHERE `charId` = ? AND `createdAt` >= FROM_UNIXTIME(?)]], { cid, from }) or {}
    for _, m in ipairs(man) do add(m.at, math.floor(tonumber(m.points) or 0), m.note or 'Points', m.byName, 'manual') end
    table.sort(items, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return { total = math.max(0, total), items = items, from = from, window = math.floor(win / 86400), suspendAt = math.floor(tonumber(L().suspendAt) or 0) }
end

-- ---------------------------------------------------------------- the address: a property they own (whip_core)
local function propsUp()
    return GetResourceState('whip_core') == 'started'
end
local function propView(id)
    local ok, p = pcall(function() return WC:GetProperty(id) end)
    if not ok or type(p) ~= 'table' then return nil end
    local at = (type(p.anchor) == 'table' and p.anchor.x and p.anchor) or (type(p.place) == 'table' and p.place.x and p.place) or nil
    return { id = p.id, name = p.name or p.label, label = p.label, building = p.building, active = p.active ~= false,
        x = at and at.x or nil, y = at and at.y or nil, z = at and at.z or nil }
end
--- { available = bool, owned = { views }, keys = { views }, primaryId }
local function propertiesOf(cid)
    local out = { available = false, owned = {}, keys = {} }
    if not propsUp() then return out end
    local ok, r = pcall(function() return WC:GetCharacterProperties(cid) end)
    if not ok or type(r) ~= 'table' then return out end
    out.available = true
    for _, id in ipairs(r.owned or {}) do local v = propView(id) if v then out.owned[#out.owned + 1] = v end end
    for _, id in ipairs(r.keys or {}) do local v = propView(id) if v then out.keys[#out.keys + 1] = v end end
    local pick = MySQL.scalar.await('SELECT `propertyId` FROM `es_mdt_residence` WHERE `charId` = ?', { cid })
    for _, v in ipairs(out.owned) do if v.id == pick then out.primaryId = v.id end end
    if not out.primaryId and out.owned[1] then out.primaryId = out.owned[1].id end
    return out
end
local function primaryOf(cid, props)
    props = props or propertiesOf(cid)
    for _, v in ipairs(props.owned) do if v.id == props.primaryId then return v end end
    return nil
end
local function addrSnap(v)
    if not v then return nil end
    return { pid = v.id, name = v.name, label = v.label, building = v.building,
        x = v.x and math.floor(v.x * 10) / 10, y = v.y and math.floor(v.y * 10) / 10, z = v.z and math.floor(v.z * 10) / 10 }
end

-- ---------------------------------------------------------------- the photo (MDT photo, else the newest mugshot, else the portrait)
local function isImg(v) return type(v) == 'string' and #v < 400000 and v:sub(1, 11) == 'data:image/' end
local function photoOf(cid)
    local m = MySQL.single.await([[SELECT m.`image` FROM `es_mdt_profiles` pr JOIN `es_mdt_mugshots` m ON m.`id` = pr.`mugshotId` WHERE pr.`charId` = ?]], { cid })
    if m and isImg(m.image) then return m.image end
    m = MySQL.single.await('SELECT `image` FROM `es_mdt_mugshots` WHERE `charId` = ? ORDER BY `id` DESC LIMIT 1', { cid })
    if m and isImg(m.image) then return m.image end
    m = MySQL.single.await('SELECT `image` FROM `character_portraits` WHERE `charId` = ?', { cid })
    if m and isImg(m.image) then return m.image end
    return nil
end

-- ---------------------------------------------------------------- the card
local function d8(ts) return ts and os.date('%m/%d/%Y', ts) or '' end
local function dobOf(v)
    if type(v) == 'number' then return os.date('%m/%d/%Y', math.floor(v > 1e11 and v / 1000 or v)) end
    local y, m, d = tostring(v or ''):match('^(%d%d%d%d)%-(%d%d)%-(%d%d)')
    return y and ('%s/%s/%s'):format(m, d, y) or tostring(v or '')
end
local function sexOf(g) g = tostring(g or ''):lower() return (g:sub(1, 1) == 'f' and 'F') or (g:sub(1, 1) == 'm' and 'M') or 'X' end
local function ddOf(row) return ('%s%02d%04d'):format(os.date('%y%m%d', row.issuedAt or now()), row.cardVersion or 1, (row.id or 0) % 10000) end

--- metadata for a new card (a snapshot; the status is read live when it is looked at)
local function cardMeta(row, ch, addr)
    return { licenseId = row.id, charId = row.charId, v = row.cardVersion, number = row.number, classes = row.classes,
        name = fullName(ch):upper(), first = (ch.firstName or ''):upper(), last = (ch.lastName or ''):upper(), dob = dobOf(ch.dateOfBirth),
        sex = sexOf(ch.gender), iss = d8(row.issuedAt), exp = d8(row.expiresAt), status = statusOf(row), office = row.office,
        ['end'] = row.endorsements, rstr = row.restrictions, addr = addr, dd = ddOf(row) }
end

--- what the card screen draws. meta = the item's metadata (nil = the license as it is now, for the MDT and the DMV).
local function cardView(row, meta, opts)
    opts = opts or {}
    local st = statusOf(row)
    meta = meta or {}
    local current = not meta.v or not row or tonumber(meta.v) == tonumber(row.cardVersion)
    local ch = (not meta.first) and nameOf(row and row.charId or meta.charId) or nil
    local v = {
        number = meta.number or (row and row.number), dd = meta.dd or (row and ddOf(row)),
        exp = meta.exp or (row and d8(row.expiresAt)), iss = meta.iss or (row and d8(row.issuedAt)),
        last = meta.last or (ch and (ch.lastName or ''):upper()) or '', first = meta.first or (ch and (ch.firstName or ''):upper()) or '',
        dob = meta.dob or (ch and dobOf(ch.dateOfBirth)) or '', sex = meta.sex or (ch and sexOf(ch.gender)) or '',
        classes = meta.classes or (row and row.classes) or '', ['end'] = meta['end'] or (row and row.endorsements) or 'NONE',
        rstr = meta.rstr or (row and row.restrictions) or 'NONE', office = meta.office or (row and row.office) or L().office,
        addr = meta.addr, charId = row and row.charId or meta.charId, status = st,
    }
    if meta.v == nil and opts.addr ~= nil then v.addr = opts.addr end
    if v['end'] == '' then v['end'] = 'NONE' end
    if v.rstr == '' then v.rstr = 'NONE' end
    if not row then v.status = 'void'
    elseif not current then v.status = 'replaced' end
    if row and v.status == 'suspended' then
        v.stampSub = row.suspendedUntil and ('UNTIL ' .. d8(row.suspendedUntil)) or 'UNTIL FURTHER NOTICE'
        v.banner = row.statusReason and ('SUSPENDED · ' .. tostring(row.statusReason):upper():sub(1, 60)) or 'DRIVING PRIVILEGE SUSPENDED · SA COUNTY CLERK'
    elseif v.status == 'revoked' then v.banner = 'DRIVING PRIVILEGE REVOKED · SA COUNTY CLERK'
    elseif v.status == 'expired' then v.banner = 'EXPIRED · RENEW AT THE COUNTY CLERK'
    elseif v.status == 'replaced' then v.banner = 'VOID · THIS CARD WAS REPLACED'
    elseif v.status == 'void' then v.banner = 'VOID · NO SUCH LICENSE ON RECORD' end
    if opts.photo ~= false and v.charId then v.photo = photoOf(v.charId) end
    return v
end

--- give a fresh card (the license as it is now)
local function giveCard(src, row, reason)
    local ch = nameOf(row.charId)
    if not ch then return false, 'No such character' end
    local addr = addrSnap(primaryOf(row.charId))
    local meta = cardMeta(row, ch, addr)
    return WC:AddItem(src, ITEM, 1, meta, { reason = reason or 'Driver license card' })
end

--- write the live status on every card the holder carries (a tooltip; the screen always reads it live)
syncCard = function(cid)
    local src = MDT.onlineByChar and (MDT.onlineByChar()[cid]) or nil
    if type(src) == 'table' then src = src.source end
    if not src then return end
    local row = rowOf(cid)
    local items = WC:FindAllItems(src, ITEM) or {}
    for _, it in ipairs(items) do
        local m = it.metadata or {}
        if row and tonumber(m.licenseId) == row.id and it.addr then
            local st = tonumber(m.v) == tonumber(row.cardVersion) and statusOf(row) or 'replaced'
            if m.status ~= st then pcall(function() WC:SetItemMetadata(it.addr, { status = st }) end) end
        end
    end
end

-- ---------------------------------------------------------------- status changes
local function tell(cid, text, kind)
    if MDT.notifyChar then pcall(MDT.notifyChar, cid, text, kind or 'info') end
end
local function textHolder(cid, body)
    if MDT.text then pcall(MDT.text, cid, body, { kind = 'notice', title = 'SA County Clerk' }) end
end

--- to: 'suspended' | 'revoked' | 'valid'. days (suspended only; 0/nil = until reinstated). by = { charId, name }
local function setStatus(cid, to, days, reason, by, fromPoints)
    local row = rowOf(cid)
    if not row then return false, 'They have no driver license' end
    reason = tostring(reason or ''):gsub('[%c]', ' '):sub(1, 200)
    by = by or { name = 'San Andreas County Clerk' }
    if to == 'suspended' then
        if row.status == 'revoked' then return false, 'The license is revoked (reinstate it first)' end
        days = math.max(0, math.floor(tonumber(days) or 0))
        local untilTs = days > 0 and (now() + days * 86400) or nil
        MySQL.update.await([[UPDATE `es_mdt_dl` SET `status` = 'suspended', `suspendedUntil` = IF(? IS NULL, NULL, FROM_UNIXTIME(?)), `statusReason` = NULLIF(?,''),
            `statusBy` = ?, `pointsFrom` = IF(?, NOW(), `pointsFrom`) WHERE `id` = ?]], { untilTs, untilTs, reason, by.name, fromPoints and 1 or 0, row.id })
        logDl(row.id, by, 'suspend', (days > 0 and ('%d day(s). '):format(days) or 'Until reinstated. ') .. reason)
        tell(cid, ('Your driver license was suspended%s.'):format(days > 0 and (' for %d day(s)'):format(days) or ''), 'error')
        textHolder(cid, ('SA COUNTY CLERK: your driver license %s is SUSPENDED%s. %s Driving while suspended is a crime.'):format(row.number,
            days > 0 and (' until ' .. d8(untilTs)) or ' until further notice', reason ~= '' and ('Reason: ' .. reason .. '.') or ''))
    elseif to == 'revoked' then
        MySQL.update.await([[UPDATE `es_mdt_dl` SET `status` = 'revoked', `suspendedUntil` = NULL, `statusReason` = NULLIF(?,''), `statusBy` = ? WHERE `id` = ?]],
            { reason, by.name, row.id })
        logDl(row.id, by, 'revoke', reason)
        tell(cid, 'Your driver license was revoked.', 'error')
        textHolder(cid, ('SA COUNTY CLERK: your driver license %s is REVOKED. %s'):format(row.number, reason ~= '' and ('Reason: ' .. reason .. '.') or ''))
    elseif to == 'valid' then
        if row.status == 'valid' then return false, 'The license is not suspended or revoked' end
        MySQL.update.await([[UPDATE `es_mdt_dl` SET `status` = 'valid', `suspendedUntil` = NULL, `statusReason` = NULL, `statusBy` = ?, `pointsFrom` = NOW() WHERE `id` = ?]],
            { by.name, row.id })
        logDl(row.id, by, 'reinstate', reason)
        tell(cid, 'Your driver license is valid again.', 'success')
        textHolder(cid, ('SA COUNTY CLERK: your driver license %s is valid again.'):format(row.number))
    else return false, 'Unknown status' end
    CreateThread(function() syncCard(cid) end)
    if MDT.refresh then pcall(MDT.refresh, 'people') end
    return true
end

--- too many points: suspended by itself
local function checkPoints(cid)
    local at = math.floor(tonumber(L().suspendAt) or 0)
    if at <= 0 or L().enabled == false then return end
    local row = rowOf(cid)
    if not row or statusOf(row) ~= 'valid' then return end
    local p = pointsOf(cid, row)
    if p.total >= at then
        setStatus(cid, 'suspended', math.floor(tonumber(L().suspendDays) or 7),
            ('%d points in %d days'):format(p.total, p.window), { name = 'San Andreas County Clerk (points)' }, true)
    end
end
MDT.dlCheckPoints = checkPoints

--- a report was saved: its people's points
function MDT.dlAfterReport(rid)
    local ids = MySQL.query.await('SELECT DISTINCT `charId` FROM `es_mdt_report_charges` WHERE `reportId` = ?', { rid }) or {}
    for _, r in ipairs(ids) do pcall(checkPoints, r.charId) end
end

-- ---------------------------------------------------------------- issuing
local function validDays() return math.max(1, math.floor(tonumber(L().validDays) or 90)) end

--- a new license (or classes added to one). by = { charId, name }. Returns the row.
local function issue(cid, classes, by, office, note)
    local row = rowOf(cid)
    if row then
        local set = classSet(row.classes)
        for k in pairs(classSet(classes)) do set[k] = true end
        local cs = classStr(set)
        MySQL.update.await('UPDATE `es_mdt_dl` SET `classes` = ?, `cardVersion` = `cardVersion` + 1, `issuedAt` = NOW(), `expiresAt` = FROM_UNIXTIME(?), `office` = COALESCE(?, `office`) WHERE `id` = ?',
            { cs, now() + validDays() * 86400, office, row.id })
        logDl(row.id, by, 'class', ('Classes %s%s'):format(cs, note and (' · ' .. note) or ''))
    else
        local cs = classStr(classSet(classes))
        if cs == '' then return false, 'Pick a class' end
        local lid = MySQL.insert.await([[INSERT INTO `es_mdt_dl` (`charId`,`number`,`classes`,`status`,`issuedAt`,`expiresAt`,`office`,`endorsements`,`restrictions`)
            VALUES (?,?,?,'valid',NOW(),FROM_UNIXTIME(?),?,'NONE','NONE')]], { cid, newNumber(), cs, now() + validDays() * 86400, office or L().office })
        if not lid then return false, 'Could not save the license' end
        logDl(lid, by, 'issue', ('Classes %s%s'):format(cs, note and (' · ' .. note) or ''))
    end
    CreateThread(function() syncCard(cid) end)
    return rowOf(cid)
end

local function renew(row, by, office)
    MySQL.update.await('UPDATE `es_mdt_dl` SET `cardVersion` = `cardVersion` + 1, `issuedAt` = NOW(), `expiresAt` = FROM_UNIXTIME(?), `office` = COALESCE(?, `office`) WHERE `id` = ?',
        { now() + validDays() * 86400, office, row.id })
    logDl(row.id, by, 'renew', 'Renewed')
    return rowById(row.id)
end
local function replace(row, by, office, note)
    MySQL.update.await('UPDATE `es_mdt_dl` SET `cardVersion` = `cardVersion` + 1, `office` = COALESCE(?, `office`) WHERE `id` = ?', { office, row.id })
    logDl(row.id, by, 'replace', note or 'New card')
    CreateThread(function() syncCard(row.charId) end)
    return rowById(row.id)
end

-- ---------------------------------------------------------------- summaries (MDT, plate reader, exports)
local LABEL = { valid = 'Valid', suspended = 'Suspended', revoked = 'Revoked', expired = 'Expired', none = 'No license' }
local function brief(cid)
    local row = rowOf(cid)
    local st = statusOf(row)
    return { status = st, label = LABEL[st] or st, number = row and row.number, classes = row and row.classes,
        expiresAt = row and row.expiresAt, suspendedUntil = row and row.suspendedUntil }
end
MDT.dlBrief = brief
--- { [charId] = brief } for many (one query)
function MDT.dlBriefMany(ids)
    local out = {}
    if type(ids) ~= 'table' or #ids == 0 then return out end
    local q = {}
    for _, v in ipairs(ids) do if tonumber(v) then q[#q + 1] = math.floor(tonumber(v)) end end
    if #q == 0 then return out end
    local rows = MySQL.query.await(SEL .. (' WHERE `charId` IN (%s)'):format(table.concat(q, ','))) or {}
    for _, r in ipairs(rows) do local st = statusOf(r) out[r.charId] = { status = st, label = LABEL[st], number = r.number, classes = r.classes } end
    for _, v in ipairs(q) do if not out[v] then out[v] = { status = 'none', label = LABEL.none } end end
    return out
end

--- the person page's Driver license and Address cards
function MDT.dlForPerson(cid, c)
    local row = rowOf(cid)
    local st = statusOf(row)
    local out = { enabled = L().enabled ~= false, status = st, label = LABEL[st] }
    if row then
        out.license = { id = row.id, number = row.number, classes = row.classes, issuedAt = row.issuedAt, expiresAt = row.expiresAt,
            suspendedUntil = row.suspendedUntil, reason = row.statusReason, by = row.statusBy, office = row.office, cardVersion = row.cardVersion }
        out.log = MySQL.query.await([[SELECT `action`,`note`,`byName`,UNIX_TIMESTAMP(`createdAt`) AS `at` FROM `es_mdt_dl_log` WHERE `licenseId` = ? ORDER BY `id` DESC LIMIT 25]],
            { row.id }) or {}
    end
    out.points = pointsOf(cid, row)
    local props = propertiesOf(cid)
    out.properties = props
    out.addr = addrSnap(primaryOf(cid, props))
    out.classDefs = (classDefs())
    out.canManage = c and (c.staff or (c.perms and c.perms.licenses_manage)) and true or false
    if row then out.card = cardView(row, nil, { photo = false, addr = out.addr }) end
    return out
end

-- ---------------------------------------------------------------- desks
local function jobsRes() return EsSuite and EsSuite.jobsRes and EsSuite.jobsRes(true) or nil end
local function posOf(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    return GetEntityCoords(ped)
end
--- the license counter the player stands at: { label, office } or false, why.
--- 2.6.1: the County Clerk runs licenses: a whip_jobs "County clerk window" (court_clerk) spot, or an older "DMV desk" spot (dmv).
local SPOT_TYPES = { 'court_clerk', 'dmv', 'court' }
local NOT_HERE = 'Driver licenses are done at the County Clerk window'
local function deskOf(src, ref)
    local p = posOf(src)
    if not p then return false, NOT_HERE end
    ref = type(ref) == 'table' and ref or {}
    local jr = jobsRes()
    if jr then
        for _, t in ipairs(SPOT_TYPES) do
            local ok, spots = pcall(function() return exports[jr]:GetSpots(t) end)
            if ok and type(spots) == 'table' then
                for _, s in ipairs(spots) do
                    local d = #(p - vector3(s.x + 0.0, s.y + 0.0, s.z + 0.0))
                    if d <= 6.0 and (not ref.station or (tonumber(ref.station) == tonumber(s.station) and tostring(ref.spot) == tostring(s.id))) then
                        local lab = (s.label and s.label ~= '' and s.label) or s.stationName or 'County Clerk'
                        return { label = lab, office = (s.stationName or lab):upper():sub(1, 40) }
                    end
                end
            end
        end
    end
    local desks = L().desks
    if type(desks) ~= 'table' or #desks == 0 then desks = (Config.Courthouse or {}).desks or {} end
    for _, D in ipairs(desks) do
        if D.coords and #(p - vector3(D.coords.x, D.coords.y, D.coords.z)) <= 5.0 then
            return { label = D.label or 'County Clerk', office = (D.office or L().office or 'SAN ANDREAS'):upper():sub(1, 40) }
        end
    end
    return false, NOT_HERE
end

-- ---------------------------------------------------------------- the written test (per source, in memory)
local Tests, Passed = {}, {}   -- Tests[src] = { ids, at }; Passed[charId] = time
local function testOn() return L().test and L().test.enabled ~= false and #(L().questions or {}) > 0 end
local function newTest(src)
    local Q = L().questions or {}
    local n = math.max(1, math.min(#Q, math.floor(tonumber((L().test or {}).questions) or 5)))
    local pool = {}
    for i = 1, #Q do pool[i] = i end
    for i = #pool, 2, -1 do local j = math.random(1, i) pool[i], pool[j] = pool[j], pool[i] end
    local ids, out = {}, {}
    for i = 1, n do
        local q = Q[pool[i]]
        ids[i] = pool[i]
        out[i] = { q = q.q, a = q.a }
    end
    Tests[src] = { ids = ids, at = now() }
    return { questions = out, pass = math.min(n, math.floor(tonumber((L().test or {}).pass) or n)) }
end
local function grade(src, cid, answers)
    local t = Tests[src]
    Tests[src] = nil
    if not t or now() - t.at > 1800 then return false, 'Start the test again' end
    local Q, right = L().questions or {}, 0
    for i, qi in ipairs(t.ids) do
        if type(answers) == 'table' and tonumber(answers[i]) == tonumber(Q[qi].ok) then right = right + 1 end
    end
    local pass = math.min(#t.ids, math.floor(tonumber((L().test or {}).pass) or #t.ids))
    local ok = right >= pass
    if ok then Passed[cid] = now() end
    return { right = right, of = #t.ids, pass = pass, passed = ok }
end
local function testPassed(cid) return Passed[cid] and now() - Passed[cid] < 3600 end
AddEventHandler('playerDropped', function() Tests[source] = nil end)

-- ---------------------------------------------------------------- the DMV screen's state
local function dmvState(src, cid, desk)
    local row = rowOf(cid)
    local st = statusOf(row)
    local props = propertiesOf(cid)
    local addr = addrSnap(primaryOf(cid, props))
    local defs = classDefs()
    local permit
    pcall(function()
        local l = MySQL.single.await('SELECT `status` FROM `es_mdt_weapon_licenses` WHERE `charId` = ? AND `type` = ?', { cid, (Config.Permits or {}).type or 'Firearm' })
        permit = l and l.status or 'none'
    end)
    local card = row and cardView(row, nil, { addr = addr }) or nil
    local ch = nameOf(cid)
    if not card then
        -- the preview of the card they would get
        card = { number = 'S0000000', dd = '—', exp = d8(now() + validDays() * 86400), iss = d8(now()), last = (ch and ch.lastName or ''):upper(),
            first = (ch and ch.firstName or ''):upper(), dob = ch and dobOf(ch.dateOfBirth) or '', sex = ch and sexOf(ch.gender) or '',
            classes = '', ['end'] = 'NONE', rstr = 'NONE', office = desk.office, addr = addr, photo = photoOf(cid), status = 'valid', preview = true }
    end
    local renewDays = math.max(0, math.floor(tonumber(L().renewDays) or 14))
    return {
        desk = desk.label, office = desk.office, status = st, label = LABEL[st], card = card,
        license = row and { number = row.number, classes = row.classes, expiresAt = row.expiresAt, issuedAt = row.issuedAt, reason = row.statusReason,
            suspendedUntil = row.suspendedUntil } or nil,
        canRenew = row and (st == 'valid' or st == 'expired') and (row.expiresAt - now()) <= renewDays * 86400 or false,
        renewDays = renewDays, classes = defs, renewFee = math.floor(tonumber(L().renewFee) or 0), replaceFee = math.floor(tonumber(L().replaceFee) or 0),
        methods = L().payMethods or { 'cash', 'bank' }, test = testOn() and true or false, testPassed = testPassed(cid) and true or false,
        testQ = math.max(1, math.min(#(L().questions or {}), math.floor(tonumber((L().test or {}).questions) or 5))),
        properties = props, addr = addr, points = pointsOf(cid, row), permit = permit, permitLabel = (Config.Permits or {}).label or 'Firearm permit',
        validDays = validDays(), name = fullName(ch),
    }
end

-- ---------------------------------------------------------------- register
function MDT.registerLicenses()
    if L().enabled == false then print('^3[es_mdt] driver licenses are off (Config.Licenses.enabled)^7') end
    local cb, str, int, id = MDT.cb, MDT.str, MDT.int, MDT.id

    WC:RegisterItem(ITEM, { name = 'Driver license', desc = 'San Andreas driver license. Use it to look at it or show it.', weight = 0.01, type = 'misc',
        stack = false, usable = true, wallet = true, image = 'html/img/items/es_mdt_license.webp',
        metaFields = { { key = 'name', label = 'Name' }, { key = 'number', label = 'DL', format = 'uppercase' }, { key = 'classes', label = 'Class' },
            { key = 'exp', label = 'Expires' }, { key = 'status', label = 'Status', format = 'uppercase' } } })

    WC:RegisterUseHandler(ITEM, function(source, player, slotData, addr)
        local m = slotData and slotData.metadata or {}
        local row = tonumber(m.licenseId) and rowById(tonumber(m.licenseId)) or nil
        local mine = player and tonumber(m.charId) == player.charId
        local v = cardView(row, m)
        local extra = {}
        if mine and row then
            local p = pointsOf(row.charId, row)
            extra = { points = p.total, suspendAt = p.suspendAt, window = p.window, suspendedUntil = row.suspendedUntil, reason = row.statusReason,
                expiresAt = row.expiresAt, renewDays = math.floor(tonumber(L().renewDays) or 14) }
        end
        if row and addr and m.status ~= v.status then pcall(function() WC:SetItemMetadata(addr, { status = v.status }) end) end
        TriggerClientEvent('es_mdt:client:dlView', source, { card = v, mine = mine, slot = addr and addr.slot, sub = addr and addr.sub, info = extra,
            showRange = tonumber(L().showRange) or 3.0 })
        return false   -- keep it
    end)

    -- show the card to the people next to you (the card in that slot; checked here)
    Whip.core:SecureCallback('es_mdt:dlShow', { rateLimit = 2500, burst = 2, sheet = 'light', params = { { 'd', 'any' } } }, function(source, player, d)
        d = type(d) == 'table' and d or {}
        local slot, sub = tonumber(d.slot), d.sub == 'accessory' and 'accessory' or 'player'
        local found
        for _, it in ipairs(WC:FindAllItems(source, ITEM) or {}) do
            if it.addr and it.addr.slot == slot and (it.addr.sub or 'player') == sub then found = it end
        end
        if not found then return false, 'You are not holding that card any more' end
        local me = posOf(source)
        if not me then return false, 'Nobody is close enough' end
        local range = tonumber(L().showRange) or 3.0
        local bucket = GetPlayerRoutingBucket(source)
        local near = {}
        for _, s in ipairs(GetPlayers()) do
            local t = tonumber(s)
            if t ~= source and GetPlayerRoutingBucket(t) == bucket then
                local p = posOf(t)
                if p then
                    local dist = #(me - p)
                    if dist <= range then near[#near + 1] = { src = t, dist = dist } end
                end
            end
        end
        if #near == 0 then return false, 'Nobody is close enough to see it' end
        table.sort(near, function(a, b) return a.dist < b.dist end)
        local m = found.metadata or {}
        local row = tonumber(m.licenseId) and rowById(tonumber(m.licenseId)) or nil
        local v = cardView(row, m)
        local secs = math.max(5, math.min(60, math.floor(tonumber(L().showSeconds) or 15)))
        local n = 0
        for i = 1, math.min(3, #near) do
            local t = near[i]
            local c = MDT.ctxOf and MDT.ctxOf(t.src) or nil
            local law = c and c.dept and LAWT[c.dept.type] and (c.onDuty or c.staff) and (c.perms.mdt_view or c.staff) and true or false
            TriggerClientEvent('es_mdt:client:dlShown', t.src, { card = v, dist = math.floor(t.dist * 10) / 10, law = law, seconds = secs })
            n = n + 1
        end
        return { shown = n }
    end)

    -- ---------------------------------------------------------------- the DMV desk
    Whip.core:SecureCallback('es_mdt:dmvOpen', { rateLimit = 1500, burst = 3, sheet = 'light', params = { { 'd', 'any' } } }, function(source, player, d)
        if L().enabled == false then return false, 'The County Clerk is closed' end
        local desk, why = deskOf(source, type(d) == 'table' and d.ref or nil)
        if not desk then return false, why end
        return dmvState(source, player.charId, desk)
    end)

    Whip.core:SecureCallback('es_mdt:dmvTest', { rateLimit = 3000, burst = 2, sheet = 'light', params = { { 'd', 'any' } } }, function(source, player, d)
        if not testOn() then return false, 'There is no written test' end
        local desk, why = deskOf(source, type(d) == 'table' and d.ref or nil)
        if not desk then return false, why end
        return newTest(source)
    end)

    Whip.core:SecureCallback('es_mdt:dmvTestAnswer', { rateLimit = 2000, burst = 2, sheet = 'light', params = { { 'd', 'any' } } }, function(source, player, d)
        d = type(d) == 'table' and d or {}
        local r, why = grade(source, player.charId, d.answers)
        if not r then return false, why end
        return r
    end)

    -- action: 'new' (classes) | 'class' (classes) | 'renew' | 'replace' | 'address' (a new card with the current home)
    Whip.core:SecureCallback('es_mdt:dmvBuy', { rateLimit = 3000, burst = 2, sheet = 'light', params = { { 'd', 'any' } } }, function(source, player, d)
        d = type(d) == 'table' and d or {}
        if L().enabled == false then return false, 'The County Clerk is closed' end
        local desk, why = deskOf(source, d.ref)
        if not desk then return false, why end
        local cid = player.charId
        local method = d.method == 'bank' and 'bank' or 'cash'
        local okMethod = false
        for _, mth in ipairs(L().payMethods or { 'cash', 'bank' }) do if mth == method then okMethod = true end end
        if not okMethod then return false, 'The clerk does not take that' end
        -- the home on the card: one they own (picked here, never typed)
        if d.propertyId ~= nil then
            local pid = tonumber(d.propertyId)
            local props = propertiesOf(cid)
            local owns = false
            for _, v in ipairs(props.owned) do if v.id == pid then owns = true end end
            if pid and owns then
                MySQL.update.await('INSERT INTO `es_mdt_residence` (`charId`,`propertyId`,`setBy`) VALUES (?,?,?) ON DUPLICATE KEY UPDATE `propertyId` = VALUES(`propertyId`), `setBy` = VALUES(`setBy`)',
                    { cid, pid, 'County Clerk' })
            elseif pid then return false, 'You do not own that property' end
        end
        local row = rowOf(cid)
        local st = statusOf(row)
        local by = { charId = cid, name = 'County Clerk · ' .. desk.label }
        local action = tostring(d.action or '')
        local fee, label, want = 0, '', nil
        if action == 'new' or action == 'class' then
            if row and st == 'revoked' then return false, 'Your license is revoked: only a court or the police can give it back' end
            if row and st == 'suspended' then return false, 'Your license is suspended: wait until it is valid again' end
            local _, by2 = classDefs()
            local have = row and classSet(row.classes) or {}
            want = classSet(type(d.classes) == 'table' and table.concat(d.classes) or d.classes)
            local needTest = false
            for k in pairs(want) do
                if have[k] then want[k] = nil
                else
                    local def = by2[k]
                    if def.requires and not have[def.requires] and not want[def.requires] then
                        return false, ('%s needs %s first'):format(def.label, (by2[def.requires] or {}).label or def.requires)
                    end
                    fee = fee + def.fee
                    if def.test then needTest = true end
                end
            end
            if not next(want) then return false, 'Pick a class you do not have yet' end
            if needTest and testOn() and not testPassed(cid) then return false, 'Pass the written test first' end
            label = 'Driver license ' .. classStr(want)
        elseif action == 'renew' then
            if not row then return false, 'You have no license to renew' end
            if st == 'revoked' or st == 'suspended' then return false, ('Your license is %s'):format(st) end
            local renewDays = math.max(0, math.floor(tonumber(L().renewDays) or 14))
            if row.expiresAt - now() > renewDays * 86400 then return false, ('You can renew in the last %d days before it expires'):format(renewDays) end
            fee, label = math.floor(tonumber(L().renewFee) or 0), 'Driver license renewal'
        elseif action == 'replace' or action == 'address' then
            if not row then return false, 'You have no license yet' end
            if st == 'revoked' then return false, 'Your license is revoked' end
            fee, label = math.floor(tonumber(L().replaceFee) or 0), action == 'address' and 'Driver license: new address' or 'Driver license: new card'
        else return false, 'Unknown request' end

        local receipt, err = WC:ChargePlayer(source, fee, { method = method, reason = label })
        if not receipt then return false, err or 'Payment failed' end
        if not WC:IsSessionCurrent(source, player.session) then WC:RefundPlayer(receipt) return false, 'No player session' end
        local newRow, e2
        if action == 'new' or action == 'class' then
            newRow, e2 = issue(cid, classStr(want), by, desk.office)
            if newRow then Passed[cid] = nil end
        elseif action == 'renew' then newRow = renew(row, by, desk.office)
        else newRow = replace(row, by, desk.office, action == 'address' and 'New address' or 'Lost or damaged card') end
        if not newRow then WC:RefundPlayer(receipt) return false, e2 or 'Could not save the license' end
        local where, gerr = giveCard(source, newRow, label)
        if not where then return false, gerr or 'The card could not be given (the license is saved: ask for a new card)' end
        if MDT.refresh then pcall(MDT.refresh, 'people') end
        local s2 = dmvState(source, cid, desk)
        s2.done = { action = action, fee = fee, method = method, ground = where == 'ground' }
        return s2
    end)

    -- ---------------------------------------------------------------- the MDT
    -- d: { charId, act = issue | suspend | revoke | reinstate | points | card | residence, classes, days, reason, points, propertyId }
    cb('dlAct', { perm = 'licenses_manage', write = true, rate = 1200, burst = 3 }, function(c, d)
        local cid = id(d.charId)
        if not cid or not nameOf(cid) then return false, 'No such person' end
        local reason = str(d.reason, 200)
        local by = { charId = c.charId, name = ('%s (%s)'):format(c.name, c.dept and c.dept.short or 'MDT') }
        local act = d.act
        if act == 'issue' then
            local want = classSet(type(d.classes) == 'table' and table.concat(d.classes) or d.classes)
            if not next(want) then return false, 'Pick at least one class' end
            local row, why = issue(cid, classStr(want), by, nil, reason ~= '' and reason or 'Issued from the MDT')
            if not row then return false, why end
            -- the card, when they are on the server (into their pockets)
            local on = MDT.onlineByChar and MDT.onlineByChar()[cid]
            local src = type(on) == 'table' and on.source or on
            if src then giveCard(src, row, 'Driver license (issued by ' .. c.name .. ')') end
            MDT.log(c, 'license', ('Driver license %s classes %s issued to #%d'):format(row.number, row.classes, cid))
        elseif act == 'suspend' or act == 'revoke' or act == 'reinstate' then
            if #reason < 3 then return false, 'Give a reason' end
            local ok, why = setStatus(cid, act == 'suspend' and 'suspended' or act == 'revoke' and 'revoked' or 'valid',
                act == 'suspend' and int(d.days, 0, 365) or nil, reason, by)
            if not ok then return false, why end
            MDT.log(c, 'license', ('Driver license of #%d: %s. %s'):format(cid, act, reason))
        elseif act == 'points' then
            local n = int(d.points, -50, 50)
            if n == 0 then return false, 'How many points?' end
            if #reason < 3 then return false, 'Give a reason' end
            MySQL.insert.await('INSERT INTO `es_mdt_dl_points` (`charId`,`points`,`note`,`byCharId`,`byName`) VALUES (?,?,?,?,?)', { cid, n, reason, c.charId, by.name })
            local row = rowOf(cid)
            if row then logDl(row.id, by, 'points', ('%+d: %s'):format(n, reason)) end
            MDT.log(c, 'license', ('Driver license points %+d for #%d: %s'):format(n, cid, reason))
            checkPoints(cid)
        elseif act == 'residence' then
            local pid = id(d.propertyId)
            local props = propertiesOf(cid)
            local owns = false
            for _, v in ipairs(props.owned) do if v.id == pid then owns = true end end
            if not owns then return false, 'They do not own that property' end
            MySQL.update.await('INSERT INTO `es_mdt_residence` (`charId`,`propertyId`,`setBy`) VALUES (?,?,?) ON DUPLICATE KEY UPDATE `propertyId` = VALUES(`propertyId`), `setBy` = VALUES(`setBy`)',
                { cid, pid, c.name })
            MDT.log(c, 'license', ('Primary residence of #%d set to property #%d'):format(cid, pid))
        else return false, 'Unknown action' end
        if MDT.refresh then pcall(MDT.refresh, 'people') end
        return MDT.dlForPerson(cid, c)
    end)

    -- the card as it is now, with the photo (the MDT's card preview)
    cb('dlCard', { rate = 600, burst = 4 }, function(c, d)
        local cid = id(d.charId)
        local row = cid and rowOf(cid)
        if not row then return false, 'No driver license on record' end
        return cardView(row, nil, { addr = addrSnap(primaryOf(cid)) })
    end)

    -- points: citations (es_mdt:ticket:issued) here; report charges from reportSave (MDT.dlAfterReport)
    AddEventHandler('es_mdt:ticket:issued', function(e)
        if type(e) == 'table' and tonumber(e.charId) then
            local cid = math.floor(tonumber(e.charId))
            CreateThread(function() Wait(500) pcall(checkPoints, cid) end)
        end
    end)

    -- suspensions that ran out end by themselves (and the holder is told)
    CreateThread(function()
        Wait(30000)
        while true do
            local due = MySQL.query.await(SEL .. " WHERE `status` = 'suspended' AND `suspendedUntil` IS NOT NULL AND `suspendedUntil` <= NOW() LIMIT 50") or {}
            for _, r in ipairs(due) do
                pcall(function()
                    statusOf(r)
                    tell(r.charId, 'Your driver license suspension is over: it is valid again.', 'success')
                end)
            end
            Wait(5 * 60000)
        end
    end)
end

-- ---------------------------------------------------------------- exports (es_mdt's DOJ, other scripts)
local function byOf(by) if type(by) == 'table' then return by end return { name = by and tostring(by) or 'San Andreas County Clerk' } end
exports('GetDriverLicense', function(charId)
    local cid = tonumber(charId)
    if not cid then return nil end
    local b = brief(math.floor(cid))
    b.points = pointsOf(math.floor(cid), rowOf(math.floor(cid))).total
    return b
end)
exports('HasValidDriverLicense', function(charId, class)
    local row = rowOf(tonumber(charId) or 0)
    if statusOf(row) ~= 'valid' then return false end
    return class == nil or classSet(row.classes)[tostring(class):upper():sub(1, 1)] == true
end)
exports('SuspendDriverLicense', function(charId, days, reason, by) return setStatus(tonumber(charId) or 0, 'suspended', days, reason, byOf(by)) end)
exports('RevokeDriverLicense', function(charId, reason, by) return setStatus(tonumber(charId) or 0, 'revoked', nil, reason, byOf(by)) end)
exports('ReinstateDriverLicense', function(charId, reason, by) return setStatus(tonumber(charId) or 0, 'valid', nil, reason, byOf(by)) end)
exports('AddLicensePoints', function(charId, points, note, by)
    local cid, n = tonumber(charId), math.floor(tonumber(points) or 0)
    if not cid or n == 0 then return false, 'Bad values' end
    by = byOf(by)
    MySQL.insert.await('INSERT INTO `es_mdt_dl_points` (`charId`,`points`,`note`,`byCharId`,`byName`) VALUES (?,?,?,?,?)', { cid, n, tostring(note or 'Points'):sub(1, 200), by.charId, by.name })
    checkPoints(cid)
    return true
end)
--- 2.6.1: the County Clerk at the DOJ tablet. act = 'issue' (classes: 'CM' or { 'C', 'M' }) | 'renew' | 'replace'.
--- The clerk decides on the written test; a class still needs the class it builds on. The new card goes to the holder when online.
exports('ClerkDriverLicense', function(charId, act, classes, by, note)
    local cid = tonumber(charId) and math.floor(tonumber(charId))
    if not cid or not nameOf(cid) then return false, 'No such person' end
    if L().enabled == false then return false, 'Driver licenses are off' end
    by = byOf(by)
    note = note and tostring(note):sub(1, 200) or nil
    if note == '' then note = nil end
    local row = rowOf(cid)
    local st = statusOf(row)
    local res, why
    if act == 'issue' then
        local want = classSet(type(classes) == 'table' and table.concat(classes) or tostring(classes or ''))
        if not next(want) then return false, 'Pick at least one class' end
        local have = row and classSet(row.classes) or {}
        local _, defs = classDefs()
        local add = {}
        for k in pairs(want) do if not have[k] then add[k] = true end end
        if not next(add) then return false, 'They already hold those classes' end
        for k in pairs(add) do
            local def = defs[k]
            if def and def.requires and not have[def.requires] and not want[def.requires] then
                return false, ('%s needs %s first'):format(def.label, (defs[def.requires] or {}).label or def.requires)
            end
        end
        if st == 'suspended' or st == 'revoked' then return false, 'The license is ' .. st .. ': a judge reinstates it first' end
        res, why = issue(cid, classStr(add), by, nil, note or 'County Clerk')
    elseif act == 'renew' or act == 'replace' then
        if not row then return false, 'No license on record: issue one' end
        if st == 'revoked' then return false, 'The license is revoked' end
        if act == 'renew' then res, why = renew(row, by, nil) else res, why = replace(row, by, nil, note or 'New card (County Clerk)') end
    else return false, 'issue, renew or replace' end
    if not res then return false, why end
    local on = MDT.onlineByChar and MDT.onlineByChar()[cid]
    local src = type(on) == 'table' and on.source or on
    local gave = false
    if src then gave = giveCard(src, res, 'Driver license (County Clerk)') and true or false end
    tell(cid, act == 'issue' and 'The County Clerk issued your driver license.' or act == 'renew' and 'The County Clerk renewed your driver license.'
        or 'The County Clerk printed you a new driver license card.', 'success')
    return { number = res.number, classes = res.classes, card = gave }
end)
--- 2.6.1: the class list (key, label, needs) for other screens
exports('GetLicenseClasses', function() local out = classDefs() return out end)
--- the primary residence (a property the character owns) or nil
exports('GetResidence', function(charId) return addrSnap(primaryOf(tonumber(charId) or 0)) end)

-- ---------------------------------------------------------------- 2.7.1: the address of record follows moving in
-- A character's first home (es_apartments' starter apartment, or the first house) becomes their address of record the
-- moment it is theirs. After that, Settings > MDT > Driver licenses > "When someone moves":
--   'clerk' (default): the record and the card keep the old address until they ask the County Clerk for a new card
--                       with the new home (or a clerk sets it from the DOJ tablet); the RP way.
--   'auto':            the newest home becomes the address at once, and the card they carry is reprinted with it.
-- A home they no longer own is never the address: the next home they own is used.
local function setResidence(cid, pid, setBy)
    MySQL.update.await('INSERT INTO `es_mdt_residence` (`charId`,`propertyId`,`setBy`) VALUES (?,?,?) ON DUPLICATE KEY UPDATE `propertyId` = VALUES(`propertyId`), `setBy` = VALUES(`setBy`)',
        { cid, pid, tostring(setBy or 'Moved in'):sub(1, 80) })
end
local function reprintCards(cid)
    local on = MDT.onlineByChar and MDT.onlineByChar()[cid]
    local src = type(on) == 'table' and on.source or on
    if not src then return end
    local row = rowOf(cid)
    if not row then return end
    local addr = addrSnap(primaryOf(cid))
    for _, it in ipairs(WC:FindAllItems(src, ITEM) or {}) do
        local m = it.metadata or {}
        if tonumber(m.licenseId) == row.id and tonumber(m.v) == tonumber(row.cardVersion) and it.addr then
            pcall(function() WC:SetItemMetadata(it.addr, { addr = addr }) end)
        end
    end
end
AddEventHandler('whip_core:property:ownerChanged', function(e)
    if GetInvokingResource() ~= 'whip_core' or type(e) ~= 'table' then return end
    local pid = tonumber(e.propertyId)
    if not pid then return end
    CreateThread(function()
        local new, old = tonumber(e.ownerCharId), tonumber(e.previousOwnerCharId)
        if old then
            local cur = MySQL.scalar.await('SELECT `propertyId` FROM `es_mdt_residence` WHERE `charId` = ?', { old })
            if tonumber(cur) == pid then MySQL.update.await('DELETE FROM `es_mdt_residence` WHERE `charId` = ?', { old }) end
        end
        if not new or not nameOf(new) then return end
        local cur = tonumber(MySQL.scalar.await('SELECT `propertyId` FROM `es_mdt_residence` WHERE `charId` = ?', { new }))
        local stillOwned = false
        if cur then
            for _, v in ipairs(propertiesOf(new).owned) do if v.id == cur then stillOwned = true end end
        end
        if L().addressMode == 'auto' then
            setResidence(new, pid, 'Moved in')
            reprintCards(new)
        elseif not cur or not stillOwned then
            setResidence(new, pid, 'Moved in')
        end
        if MDT.refresh then pcall(MDT.refresh, 'people') end
    end)
end)
--- 2.7.1: set a character's address of record to a property they own (other resources, staff tools)
exports('SetResidence', function(charId, propertyId, setBy)
    local cid, pid = tonumber(charId), tonumber(propertyId)
    if not cid or not pid then return false, 'Bad values' end
    local owns = false
    for _, v in ipairs(propertiesOf(cid).owned) do if v.id == pid then owns = true end end
    if not owns then return false, 'They do not own that property' end
    setResidence(cid, pid, setBy or GetInvokingResource())
    if L().addressMode == 'auto' then reprintCards(cid) end
    return true
end)
