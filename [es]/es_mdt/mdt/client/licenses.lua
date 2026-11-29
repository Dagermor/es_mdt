local _ENV = ESAPP('mdt'); -- es_mdt 2.6.0: the driver license on this game.
--   the card (using the item): a viewer with focus (Show / Flip / Put away). Show: the server checks the card and who is close.
--   shown to you: the card over the game WITHOUT taking the focus (you keep walking). Backspace / B hands it back; an
--     on-duty officer presses G / D-pad left to run the license in the MDT. A small loop runs only while it is up.
--   the County Clerk's license counter: exports.es_mdt:OpenDmv(ref) (2.6.1: also OpenClerkLicenses), from the whip_jobs "County clerk window"
--   (or an older "DMV desk") spot, or the desks in Config.Licenses without whip_jobs.
--   street names: the page asks for the street and area at a home's position (dlStreets); nothing typed is ever sent.
local SCREEN = 'es_mdt_license'
local function wc() return exports.whip_core end
local function notify(text, kind) wc():Notify(text, kind or 'inform') end
local function LC() return type(Config.Licenses) == 'table' and Config.Licenses or {} end
local up = nil          -- 'view' | 'dmv' while we hold the focus
local dmvRef = nil

local function focusOn(kind)
    if up then return true end
    if wc():IsAnyScreenOpen() then notify('Close what is open first', 'error') return false end
    up = kind
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
    wc():SetScreenOpen(true, SCREEN)
    return true
end
local function focusOff()
    if not up then return end
    local was = up
    up = nil
    SetNuiFocus(false, false)
    wc():SetScreenOpen(false, SCREEN)
    SendNUIMessage({ action = was == 'dmv' and 'dmvClose' or 'dlViewClose' })
end

-- ---------------------------------------------------------------- the card
RegisterNetEvent('es_mdt:client:dlView', function(d)
    if type(d) ~= 'table' then return end
    if up == 'view' then SendNUIMessage({ action = 'dlView', data = d }) return end
    if not focusOn('view') then return end
    SendNUIMessage({ action = 'dlView', data = d })
end)
RegisterNUICallback('dlClose', function(_, cb) if up == 'view' then focusOff() end cb({ ok = true }) end)
RegisterNUICallback('dlShow', function(d, cb)
    if up ~= 'view' then return cb({ ok = false, why = 'The card is put away' }) end
    d = type(d) == 'table' and d or {}
    CreateThread(function()
        local r, why = wc():Callback('es_mdt:dlShow', { slot = tonumber(d.slot), sub = d.sub })
        if r then
            -- a small gesture: hold the card out
            local ped = PlayerPedId()
            if not IsPedInAnyVehicle(ped, false) then
                RequestAnimDict('mp_common')
                local t = GetGameTimer() + 1000
                while not HasAnimDictLoaded('mp_common') and GetGameTimer() < t do Wait(10) end
                if HasAnimDictLoaded('mp_common') then TaskPlayAnim(ped, 'mp_common', 'givetake1_a', 8.0, -8.0, 1500, 48, 0, false, false, false) end
            end
        end
        cb(r and { ok = true, data = r } or { ok = false, why = why or 'Nobody saw it' })
    end)
end)

-- ---------------------------------------------------------------- shown to you
local shown = nil   -- { untilAt, charId, law }
local function shownClose()
    if not shown then return end
    shown = nil
    SendNUIMessage({ action = 'dlShownClose' })
end
RegisterNetEvent('es_mdt:client:dlShown', function(d)
    if type(d) ~= 'table' or type(d.card) ~= 'table' then return end
    local secs = math.max(5, math.min(60, tonumber(d.seconds) or 15))
    local first = shown == nil
    shown = { untilAt = GetGameTimer() + secs * 1000, charId = tonumber(d.card.charId), law = d.law == true, number = d.card.number }
    SendNUIMessage({ action = 'dlShown', data = d })
    if not first then return end
    CreateThread(function()
        while shown do
            if GetGameTimer() > shown.untilAt then shownClose() break end
            if not up then
                if IsControlJustPressed(0, 194) or IsDisabledControlJustPressed(0, 194) then shownClose() break end   -- Backspace / B
                if shown.law and shown.charId and (IsControlJustPressed(0, 47) or IsDisabledControlJustPressed(0, 47)) then   -- G / D-pad left
                    local cid = shown.charId
                    shownClose()
                    if MDTC and MDTC.goTo then MDTC.goTo('people', cid) end
                    break
                end
            end
            Wait(0)
        end
    end)
end)

-- ---------------------------------------------------------------- street names for the homes on a card
RegisterNUICallback('dlStreets', function(d, cb)
    local out = {}
    for i, p in ipairs(type(d) == 'table' and type(d.pts) == 'table' and d.pts or {}) do
        if i > 20 then break end
        local x, y, z = tonumber(p.x), tonumber(p.y), tonumber(p.z) or 0.0
        if x and y then
            local s1 = GetStreetNameAtCoord(x + 0.0, y + 0.0, z + 0.0)
            local street = s1 and s1 ~= 0 and GetStreetNameFromHashKey(s1) or ''
            local zone = GetLabelText(GetNameOfZone(x + 0.0, y + 0.0, z + 0.0))
            if zone == 'NULL' then zone = '' end
            out[#out + 1] = { id = tonumber(p.id), street = street, zone = zone }
        end
    end
    cb({ ok = true, data = out })
end)

-- ---------------------------------------------------------------- the County Clerk's license counter
local function openDmv(ref)
    if up then return end
    if LC().enabled == false then return notify('The County Clerk is closed', 'error') end
    CreateThread(function()
        local s, why = wc():Callback('es_mdt:dmvOpen', { ref = ref })
        if not s then return notify(why or 'The County Clerk is closed', 'error') end
        if not focusOn('dmv') then return end
        dmvRef = ref
        SendNUIMessage({ action = 'dmvOpen', data = { state = s } })
    end)
end
local function refOf(ref) return type(ref) == 'table' and { station = tonumber(ref.station), spot = ref.spot and tostring(ref.spot) or nil } or nil end
exports('OpenDmv', function(ref) openDmv(refOf(ref)) end)              -- 2.6.0 name, kept
exports('OpenClerkLicenses', function(ref) openDmv(refOf(ref)) end)    -- 2.6.1: the County Clerk's license counter

local DMV_CALLS = { dmvTest = true, dmvTestAnswer = true, dmvBuy = true }
RegisterNUICallback('dmv', function(d, cb)
    local name = type(d) == 'table' and d.name
    if up ~= 'dmv' or not DMV_CALLS[name] then return cb({ ok = false, why = 'The clerk screen is closed' }) end
    CreateThread(function()
        local data = type(d.data) == 'table' and d.data or {}
        data.ref = dmvRef
        local r, why = wc():Callback('es_mdt:' .. name, data)
        cb(r and { ok = true, data = r } or { ok = false, why = why or 'That did not work' })
    end)
end)
RegisterNUICallback('dmvClose', function(_, cb) if up == 'dmv' then focusOff() end cb({ ok = true }) end)

-- without whip_jobs: a prompt at each Config.Licenses.desks spot
local added = {}
local function addDesks()
    for _, k in ipairs(added) do pcall(function() wc():RemoveAction(k) end) end
    added = {}
    if LC().enabled == false or (EsSuite and EsSuite.jobsRes and EsSuite.jobsRes(true)) then return end
    for i, D in ipairs(LC().desks or {}) do
        if D.coords then
            local key = 'es_mdt:dmvdesk:' .. i
            local ok = wc():AddAction({ id = key, at = { coords = vector3(D.coords.x, D.coords.y, D.coords.z + 0.2) }, label = D.label or 'County Clerk',
                icon = 'info', description = 'Driver licenses', reach = 2.0, seeFrom = 6.0, require = { vehicle = 'out' },
                onSelect = function() openDmv(nil) end })
            if ok then added[#added + 1] = key end
        end
    end
end
Whip.register(function() CreateThread(function() Wait(4000) addDesks() end) end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    focusOff()
    shownClose()
    for _, k in ipairs(added) do pcall(function() wc():RemoveAction(k) end) end
end)
