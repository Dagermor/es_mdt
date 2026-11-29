// es_mdt 2.7.0: the Dispatch center. For ranks with the dispatch_manage permission (and staff), in any department: every
// open call and every unit on duty of every department, a live map, assigning units (they are ASKED first: Accept / Decline
// on their card), priority, routing to Police / EMS / DOJ, merging duplicates, taking a unit off, closing, and logging a
// call by hand (911 call, radio, walk-in). The server decides everything (server/dispatcher.lua); this only draws and asks.
(function () {
  'use strict';
  const M = window.MDT; if (!M) return;
  const { S, $, $$, esc, call, post, toast, said, busy, ago, go, VIEWS, HOOK } = M;
  const ST = { available: ['Available', '#50c878'], busy: ['Busy', '#e8a33c'], enroute: ['En route', '#4aa3f0'], scene: ['On scene', '#b06cf0'], break: ['Break', '#8a93a6'] };
  const stOf = (k) => ST[k] || [k ? k.charAt(0).toUpperCase() + k.slice(1) : 'Available', '#8a93a6'];
  const KIND = { '911': ['911', '☎'], '311': ['311', '☎'], robbery: ['Robbery', '🏦'], shots: ['Shots', '💥'], fight: ['Fight', '👊'], crash: ['Crash', '🚗'],
    suspicious: ['Suspicious', '👀'], backup: ['Backup', '🚨'], medical: ['Medical', '✚'], dispatch: ['Dispatch', '📡'], panic: ['PANIC', '⚠'], officer: ['Officer', '★'],
    alert: ['Alert', '!'], theft: ['Theft', '🚙'], drugs: ['Drugs', '💊'], explosion: ['Explosion', '💥'], down: ['Person down', '✚'], speeding: ['Speeding', '🏁'] };
  const kindOf = (k) => KIND[k] || [k || 'Call', '•'];
  const ASK = { pending: 'Waiting', accepted: 'Accepted', declined: 'Declined', timeout: 'No answer' };
  const D = { scr: 'board', sel: null, data: null, filter: 'all', pick: new Set(), note: '', poll: null, create: null, busy: false };

  const distTxt = (m) => m == null ? '' : m < 1000 ? `${Math.round(m / 10) * 10} m` : `${(m / 1000).toFixed(1)} km`;
  const dist = (a, b) => (a && b && a.x != null && b.x != null) ? Math.hypot(a.x - b.x, a.y - b.y) : null;
  const G = { a: ['A', 'xa'], b: ['B', 'xb'], x: ['X', 'xx'], y: ['Y', 'xy'], lb: ['LB', 'sh'], rb: ['RB', 'sh'], lt: ['LT', 'sh'], rt: ['RT', 'sh'], ls: ['LS', 'st'], rs: ['RS', 'st'], dpad: ['✚', 'dp'], view: ['⧉', 'sh'], menu: ['☰', 'sh'] };
  const gl = (k) => (window.ESPad && window.ESPad.glyph) ? window.ESPad.glyph(k) : `<span class="espg ${G[k][1]}">${G[k][0]}</span>`;
  const hints = (list) => `<div class="dc-hints">${list.map(([ks, t]) => `<span class="dc-h">${ks.map(gl).join('')}<em>${esc(t)}</em></span>`).join('')}</div>`;
  const pri = (p) => `<span class="dc-pri p${p}">P${p}</span>`;
  const kind = (k, icon) => { const x = kindOf(k); return `<span class="dc-kind">${esc(icon || x[1])} ${esc(x[0])}</span>`; };
  const dchip = (u) => `<span class="dc-dept" style="--dc:${esc(u.color1 || '#888')}">${esc(u.deptShort || '')}</span>`;
  const stDot = (s) => `<i class="dc-dot" style="background:${stOf(s)[1]}"></i>`;
  const ageS = (t) => { const s = Math.max(0, Math.floor(Date.now() / 1000 - (t || 0))); return s < 60 ? `${s}s` : s < 3600 ? `${Math.round(s / 60)}m` : `${Math.round(s / 3600)}h`; };
  const grpLabel = (k) => { const g = ((D.data && D.data.groups) || []).find((x) => x.key === k); return g ? g.label : k; };
  const callById = (id) => ((D.data && D.data.calls) || []).find((c) => c.id === id);
  const unitById = (id) => ((D.data && D.data.units) || []).find((u) => u.charId === id);
  const cs = (u) => u ? (u.callsign || (u.name || '').split(' ')[0]) : '';

  // GTA world -> px on the 4096 map (the Live map's numbers)
  const toMap = (wx, wy) => [((0.02072 * wx + 117.3) / 256) * 4096, ((-0.0205 * wy + 172.8) / 256) * 4096];
  const fromMap = (px, py) => [((px / 4096) * 256 - 117.3) / 0.02072, ((py / 4096) * 256 - 172.8) / -0.0205];
  const mapImg = () => { const l = (S.ctx && S.ctx.config && S.ctx.config.liveMap) || {}; return l.image || 'img/map.webp'; };

  // ---------------------------------------------------------------- data
  async function load() {
    const r = await call('dcBoard');
    if (!r.ok) { D.data = null; D.why = r.why; return false; }
    D.data = r.data; D.why = null;
    D.data.at = Date.now();
    if (D.sel && !callById(D.sel)) { D.sel = null; if (D.scr !== 'create') D.scr = 'board'; }
    if (!D.sel && D.data.calls.length) D.sel = D.data.calls[0].id;
    return true;
  }
  const freeUnits = (c) => (D.data.units || []).filter((u) => !(c.units || []).some((x) => x.charId === u.charId))
    .map((u) => Object.assign({}, u, { d: dist(u, c) })).sort((a, b) => {
      const fa = a.status === 'available' && !a.callId && !a.pending ? 0 : 1, fb = b.status === 'available' && !b.callId && !b.pending ? 0 : 1;
      return fa - fb || (a.d == null ? 1e9 : a.d) - (b.d == null ? 1e9 : b.d);
    });
  const closestFree = (c, n) => freeUnits(c).filter((u) => u.status === 'available' && !u.callId && !u.pending && !(c.assign || []).some((a) => a.charId === u.charId && a.state !== 'declined' && a.state !== 'timeout')).slice(0, n || 2);

  // ---------------------------------------------------------------- parts
  function head() {
    const d = D.data, calls = d.calls, units = d.units;
    const p1 = calls.filter((c) => c.priority === 1 || c.critical).length, none = calls.filter((c) => !(c.units || []).length).length;
    const free = units.filter((u) => u.status === 'available' && !u.callId).length;
    const waiting = calls.reduce((n, c) => n + (c.assign || []).filter((a) => a.state === 'pending').length, 0);
    const depts = Array.from(new Set(d.groups.filter((g) => g.has).flatMap((g) => g.depts)));
    const others = d.seats.filter((s) => s.charId !== d.me);
    const me = (S.ctx && S.ctx.me) || {};
    return `<div class="dc-head"><div class="dc-ttl"><div class="v-title">Dispatch center</div><div class="hint">Every open call and unit${depts.length ? ' of ' + esc(depts.join(', ')) : ''} · updates live</div></div>
      <div class="dc-kpis"><div class="k${p1 ? ' bad' : ''}"><b>${p1}</b><span>P1 open</span></div><div class="k${none ? ' warn' : ''}"><b>${none}</b><span>No units</span></div><div class="k"><b>${free}</b><span>Units free</span></div><div class="k"><b>${waiting}</b><span>Waiting on answer</span></div></div>
      <span class="dc-sp"></span>
      ${S.ctx.readOnly ? '' : `<button class="btn small" data-dc="new" data-probe-press>＋ New call</button>`}
      <button class="dc-duty${d.seat ? '' : ' off'}" data-dc="seat" data-probe-press title="Shows you as the dispatcher on duty. You can still patrol."><span class="dc-sw"><i></i></span><div><b>${d.seat ? 'Dispatcher on duty' : 'Take the dispatcher seat'}</b><small>${d.seat ? esc((me.callsign ? me.callsign + ' · ' : '') + (me.name || '')) : 'Off · you can still dispatch'}${others.length ? ` · ${others.length} more seat${others.length > 1 ? 's' : ''} on` : ''}</small></div></button></div>`;
  }

  function queue(sel) {
    const d = D.data;
    const groups = d.groups.filter((g) => g.has);
    const list = d.calls.filter((c) => D.filter === 'all' || (c.groups || []).includes(D.filter));
    return `<div class="dc-col dc-q"><div class="dc-colh"><b>Calls</b><span class="dc-n">${d.calls.length} open</span><span class="dc-sp"></span>
      <div class="dc-seg" id="dc-filter"><button data-flt="all" class="${D.filter === 'all' ? 'on' : ''}">All</button>${groups.map((g) => `<button data-flt="${esc(g.key)}" class="${D.filter === g.key ? 'on' : ''}">${esc(g.label)}</button>`).join('')}</div></div>
      <div class="dc-qlist">${list.length ? list.map((c) => {
        const none = !(c.units || []).length;
        const asked = (c.assign || []).filter((a) => a.state === 'pending');
        return `<div class="dc-call click p${c.priority}${c.id === sel ? ' on' : ''}${none && (c.priority === 1 || c.critical) ? ' hot' : ''}" data-call="${c.id}">
          <div class="dc-cr">${c.critical ? '<span class="dc-pri p1">CRIT</span>' : pri(c.priority)}${kind(c.kind, c.icon)}<b>#${c.id}</b>${(c.reports || 1) > 1 ? `<span class="dc-rep">×${c.reports}</span>` : ''}${c.dupOf ? `<span class="dc-dupb">Same as #${c.dupOf}?</span>` : ''}<span class="dc-sp"></span><span class="dc-age">${ageS(c.createdAt)}</span></div>
          <div class="dc-ct">${esc(c.title)}</div>
          <div class="dc-cl">📍 ${esc(c.street || (c.x != null ? 'On the map' : 'No location'))}</div>
          <div class="dc-cu">${(c.groups || []).map((x) => `<span class="dc-grp g-${esc(x)}">${esc(grpLabel(x))}</span>`).join('')}${none && !asked.length ? '<span class="dc-none">No units</span>' : ''}${(c.units || []).map((u) => `<span class="dc-u">${stDot(u.status)}${esc(u.callsign || u.name)}</span>`).join('')}${asked.map((a) => `<span class="dc-u pending" title="Asked, waiting for an answer">📻 ${esc(a.callsign || a.name)}</span>`).join('')}</div>
        </div>`;
      }).join('') : `<div class="dc-empty">${d.calls.length ? 'No open calls for this group' : 'No open calls. Quiet shift.'}</div>`}</div></div>`;
  }

  function roster(hl) {
    const d = D.data, by = {};
    d.units.forEach((u) => { (by[u.deptShort || '?'] = by[u.deptShort || '?'] || []).push(u); });
    const cnt = (s) => d.units.filter((u) => u.status === s).length;
    return `<div class="dc-col dc-r"><div class="dc-colh"><b>Units</b><span class="dc-n">${d.units.length} on duty</span></div>
      <div class="dc-stats">${['available', 'enroute', 'scene', 'busy'].map((s) => `<div><b style="color:${ST[s][1]}">${cnt(s)}</b><span>${ST[s][0]}</span></div>`).join('')}</div>
      <div class="dc-rlist">${d.units.length ? Object.keys(by).sort().map((k) => `<div class="dc-rg">${dchip(by[k][0])}<span>${by[k].length}</span></div>${by[k].map((u) => `<div class="dc-unit${hl && hl.includes(u.charId) ? ' hl' : ''}" data-unit="${u.charId}">
          ${stDot(u.status)}<div class="dc-um"><b>${esc(u.callsign || '—')}</b> <span>${esc(u.name)}</span>${u.seat ? ' <span class="dc-seat">📡 DISPATCH</span>' : ''}<small style="color:${stOf(u.status)[1]}">${stOf(u.status)[0]}${u.callId ? ' · #' + u.callId : ''}${u.pending ? ` · <span style="color:#7dd3fc">asked #${u.pending}</span>` : ''}${u.panic ? ' · <span style="color:#ff6b6b">PANIC</span>' : ''}</small></div>
          <span class="dc-veh">${u.car ? 'In a car' : 'On foot'}</span></div>`).join('')}`).join('') : '<div class="dc-empty">Nobody is on duty</div>'}</div></div>`;
  }

  // the map: o = { sel, hl: [charIds], ask: [charIds], lines: [[from, to, cls]], fit: [pins to fit] | null, only, mini, pick }
  function mapPanel(o) {
    o = o || {};
    const d = D.data, pins = [];
    d.calls.forEach((c) => { if (c.x == null || (o.only && !o.only.includes(c.id))) return; pins.push(`<div class="dc-pin dc-pc p${c.critical ? 1 : c.priority}${c.id === o.sel ? ' sel' : ''}" data-wx="${c.x}" data-wy="${c.y}"><span>${esc(c.icon || kindOf(c.kind)[1])}</span><em>#${c.id}</em></div>`); });
    if (!o.mini) d.units.forEach((u) => { if (u.x == null) return; pins.push(`<div class="dc-pin dc-pu${o.hl && o.hl.includes(u.charId) ? ' hl' : ''}${o.ask && o.ask.includes(u.charId) ? ' ask' : ''}" data-wx="${u.x}" data-wy="${u.y}" style="--sc:${stOf(u.status)[1]};--dc:${esc(u.color1 || '#3b4a6b')}"><span>${u.group === 'ems' ? '✚' : u.group === 'doj' ? '⚖' : '★'}</span><em>${esc(cs(u))}</em></div>`); });
    const lines = (o.lines || []).filter(([a, b]) => a && b && a.x != null && b.x != null).map(([a, b, cls]) => `<i class="dc-line${cls ? ' ' + cls : ''}" data-a="${a.x},${a.y}" data-b="${b.x},${b.y}"></i>`).join('');
    const pts = (o.fit || [...d.calls, ...d.units]).filter((p) => p && p.x != null);
    let x0 = -1700, x1 = 1600, y0 = -2150, y1 = 550;   // Los Santos
    if (pts.length) {
      x0 = Math.min(...pts.map((p) => p.x)); x1 = Math.max(...pts.map((p) => p.x)); y0 = Math.min(...pts.map((p) => p.y)); y1 = Math.max(...pts.map((p) => p.y));
      const span = o.mini ? 700 : 900, cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
      const w = Math.max(span, (x1 - x0) * 1.25), h = Math.max(span, (y1 - y0) * 1.25);
      x0 = cx - w / 2; x1 = cx + w / 2; y0 = cy - h / 2; y1 = cy + h / 2;
    }
    return `<div class="dc-map${o.mini ? ' mini' : ''}${o.pick ? ' pick' : ''}" data-fit="${x0},${y0},${x1},${y1}"><div class="dc-mapin"><img src="${esc(mapImg())}" alt="">${lines}${pins.join('')}${o.drop ? `<div class="dc-drop" data-wx="${o.drop.x}" data-wy="${o.drop.y}">📍</div>` : ''}</div>
      ${o.mini ? '' : `<div class="dc-legend">${Object.keys(ST).map((s) => `<span>${stDot(s)}${ST[s][0]}</span>`).join('')}<span><i class="dc-dot" style="background:#38bdf8"></i>Asked</span></div>`}</div>`;
  }
  function placePins(root) {
    $$('.dc-map', root).forEach((m) => {
      const f = m.dataset.fit.split(',').map(Number);
      const a = toMap(f[0], f[3]), b = toMap(f[2], f[1]);
      const W = m.clientWidth, H = m.clientHeight;
      if (!W || !H) return;
      const k = Math.min(W / (b[0] - a[0]), H / (b[1] - a[1]));
      const ox = W / 2 - ((a[0] + b[0]) / 2) * k, oy = H / 2 - ((a[1] + b[1]) / 2) * k;
      m._t = { k, ox, oy };
      const inn = m.querySelector('.dc-mapin');
      inn.querySelector('img').style.cssText = `position:absolute;left:${ox}px;top:${oy}px;width:${4096 * k}px;height:${4096 * k}px;max-width:none`;
      inn.querySelectorAll('[data-wx]').forEach((p) => { const q = toMap(+p.dataset.wx, +p.dataset.wy); p.style.left = (ox + q[0] * k) + 'px'; p.style.top = (oy + q[1] * k) + 'px'; });
      inn.querySelectorAll('.dc-line').forEach((l) => {
        const A = l.dataset.a.split(',').map(Number), B = l.dataset.b.split(',').map(Number);
        const p1 = toMap(A[0], A[1]), p2 = toMap(B[0], B[1]);
        const xa = ox + p1[0] * k, ya = oy + p1[1] * k, xb = ox + p2[0] * k, yb = oy + p2[1] * k;
        l.style.cssText = `left:${xa}px;top:${ya}px;width:${Math.hypot(xb - xa, yb - ya)}px;transform:rotate(${Math.atan2(yb - ya, xb - xa)}rad)`;
      });
    });
  }
  const worldAt = (m, ev) => { const t = m._t; if (!t) return null; const r = m.getBoundingClientRect(); const w = fromMap((ev.clientX - r.left - t.ox) / t.k, (ev.clientY - r.top - t.oy) / t.k); return { x: Math.round(w[0] * 10) / 10, y: Math.round(w[1] * 10) / 10 }; };

  function linesFor(c) {
    const out = [];
    (c.units || []).forEach((u) => out.push([unitById(u.charId), c]));
    (c.assign || []).filter((a) => a.state === 'pending').forEach((a) => out.push([unitById(a.charId), c, 'ask']));
    return out;
  }
  function detailStrip(c) {
    if (!c) return `<div class="dc-strip p3"><div class="dc-sl">No call picked</div><div class="dc-sug">Pick a call on the left, or log one with ＋ New call.</div></div>`;
    const sug = closestFree(c, 2);
    const asked = (c.assign || []);
    const ro = S.ctx.readOnly;
    return `<div class="dc-strip p${c.priority}"><div class="dc-sl">${pri(c.priority)}${kind(c.kind, c.icon)}<b>#${c.id} ${esc(c.title)}</b>${(c.reports || 1) > 1 ? `<span class="dc-rep">×${c.reports} callers</span>` : ''}<span class="dc-age">${ago(c.createdAt)} · ${esc(c.street || 'no street')}</span></div>
      <div class="dc-sug">${asked.length ? asked.map((a) => `<span class="dc-st ${a.state}">${esc(a.callsign || a.name)} · ${ASK[a.state] || a.state}${a.state === 'pending' && a.left != null ? ` <span class="dc-left" data-left="${a.left}">${a.left}s</span>` : ''}</span>`).join(' ') + ' · ' : ''}${sug.length ? 'Closest free: ' + sug.map((u) => `<b>${esc(cs(u))} ${esc(u.name)}</b> · ${distTxt(u.d)}`).join(' · ') : 'No free unit right now'}</div>
      <div class="dc-acts">${ro ? '' : `<button class="btn small accent" data-dc="assign" data-probe-press>${gl('a')} Assign units</button><button class="btn small" data-dc="pri" data-probe-press>${gl('x')} Priority P${c.priority === 3 ? 1 : c.priority + 1}</button>`}<button class="btn small" data-dc="detail" data-probe-press>${gl('y')} Open call · route · merge</button>${c.x != null ? '<button class="btn small" data-dc="gps" data-probe-press>⌖ Waypoint</button>' : ''}</div></div>`;
  }

  // ---------------------------------------------------------------- screens
  const SCR = {};
  SCR.board = () => {
    const c = callById(D.sel);
    return `<div class="dc">${head()}
      <div class="dc-grid">${queue(D.sel)}<div class="dc-mid">${mapPanel({ sel: D.sel, hl: c ? (c.units || []).map((u) => u.charId) : [], ask: c ? (c.assign || []).filter((a) => a.state === 'pending').map((a) => a.charId) : [], lines: c ? linesFor(c) : [] })}${detailStrip(c)}</div>${roster(c ? (c.units || []).map((u) => u.charId) : [])}</div>
      ${hints([[['dpad'], 'Move'], [['a'], 'Pick / assign'], [['x'], 'Priority'], [['y'], 'Open call'], [['lb', 'rb'], 'Tabs'], [['b'], 'Back']])}</div>`;
  };

  SCR.assign = () => {
    const c = callById(D.sel);
    if (!c) { D.scr = 'board'; return SCR.board(); }
    const list = freeUnits(c);
    const pick = Array.from(D.pick).map(unitById).filter(Boolean);
    const asked = c.assign || [];
    return `<div class="dc">${head()}
      <div class="dc-grid as">${queue(D.sel)}<div class="dc-mid">${mapPanel({ sel: c.id, hl: pick.map((u) => u.charId), ask: asked.filter((a) => a.state === 'pending').map((a) => a.charId), fit: [c, ...pick, ...list.slice(0, 4)], lines: [...pick.map((u) => [u, c]), ...linesFor(c)] })}</div>
      <div class="dc-col dc-asg"><div class="dc-colh"><b>Assign to #${c.id}</b><span class="dc-n">${pri(c.priority)} ${esc(c.title)}</span><span class="dc-sp"></span><button class="btn small ghost" data-dc="back">✕</button></div>
        <div class="dc-asl">${list.length ? list.map((u) => {
          const on = D.pick.has(u.charId), a = asked.find((x) => x.charId === u.charId);
          const warn = u.status !== 'available' || u.callId;
          const other = u.group && !(c.groups || []).includes(u.group);
          return `<div class="dc-au click${on ? ' on' : ''}${warn ? ' warn' : ''}" data-pick="${u.charId}" role="button"><span class="dc-ck">${on ? '✓' : ''}</span>
            <div class="dc-um"><b>${esc(u.callsign || '—')}</b> <span>${esc(u.name)}</span>${dchip(u)}<small style="color:${stOf(u.status)[1]}">${stDot(u.status)}${stOf(u.status)[0]}${u.callId ? ' · on #' + u.callId : ''}${u.pending && u.pending !== c.id ? ' · asked on #' + u.pending : ''}${other ? ` · adds ${esc(grpLabel(u.group))} to the call` : ''}${a ? ` · <span class="dc-st ${a.state}">${ASK[a.state] || a.state}</span>` : ''}</small></div>
            <span class="dc-dist">${distTxt(u.d)}</span></div>`;
        }).join('') : '<div class="dc-empty">Every unit on duty is on this call already</div>'}</div>
        ${asked.length ? `<div class="dc-asked"><div class="hint">Asked on this call</div>${asked.map((a) => `<div><span class="dc-st ${a.state}">${ASK[a.state] || a.state}</span><b>${esc(a.callsign || '')}</b> ${esc(a.name || '')}${a.state === 'pending' ? ` <span class="dc-left hint" data-left="${a.left || 0}">${a.left || 0}s</span><span class="dc-sp"></span><button class="btn small ghost" data-withdraw="${a.charId}">Withdraw</button>` : a.reason ? ` <span class="hint">· ${esc(a.reason)}</span>` : ''}</div>`).join('')}</div>` : ''}
        <div class="dc-asn"><div class="hint">Note for the units (optional)</div><input class="dc-in" id="dc-note" maxlength="160" placeholder="e.g. dark SUV last seen north on Grove St" value="${esc(D.note)}"></div>
        <div class="dc-asf"><div class="hint">Each unit gets the call card and has ${D.data.acceptSeconds}s to accept. Accept attaches them and sets their GPS.</div><button class="btn accent" data-dc="send" ${D.pick.size ? '' : 'disabled'} data-probe-press>${gl('menu')} Ask ${D.pick.size || ''} unit${D.pick.size === 1 ? '' : 's'}</button></div>
      </div></div>
      ${hints([[['dpad'], 'Move'], [['a'], 'Tick / untick'], [['menu'], 'Ask'], [['b'], 'Back']])}</div>`;
  };

  SCR.detail = () => {
    const c = callById(D.sel);
    if (!c) { D.scr = 'board'; return SCR.board(); }
    const ro = S.ctx.readOnly;
    const dup = c.dupOf ? callById(c.dupOf) : (c.dup ? callById(c.dup) : null);
    const sug = closestFree(c, 1)[0];
    const groups = D.data.groups;
    return `<div class="dc">${head()}
      <div class="dc-grid dt">${queue(c.id)}<div class="dc-mid dc-det">
        <div class="dc-dh"><div class="dc-cr">${pri(c.priority)}${kind(c.kind, c.icon)}<b>#${c.id}</b><span class="dc-age">opened ${ago(c.createdAt)}</span><span class="dc-sp"></span><button class="btn small ghost" data-dc="back">← Board</button>${ro ? '' : '<button class="btn small danger" data-dc="close" data-probe-press>Close call…</button>'}</div>
          <div class="dc-dt">${esc(c.title)}</div>${c.message ? `<div class="dc-dq">“${esc(c.message)}”</div>` : ''}
          <div class="dc-kv"><div><span>Location</span><b>${esc(c.street || '—')}</b></div><div><span>Caller</span><b>${esc(c.callerName || '—')}</b></div><div><span>Phone</span><b>${esc(c.callerPhone || '—')}</b></div>${c.details && c.details.via ? `<div><span>Came in by</span><b>${esc(c.details.via)}</b></div>` : ''}</div></div>
        ${dup && !ro ? `<div class="dc-dup"><b>Looks like the same incident</b><span>#${dup.id} “${esc(dup.title)}”${dist(dup, c) != null ? ' · ' + distTxt(dist(dup, c)) + ' away' : ''}</span><span class="dc-sp"></span><button class="btn small accent" data-merge="${c.dupOf ? c.id : dup.id}" data-into="${c.dupOf ? dup.id : c.id}" data-probe-press>Merge #${c.dupOf ? c.id : dup.id} into #${c.dupOf ? dup.id : c.id}</button></div>` : ''}
        <div class="dc-dgrid">
          <div class="dc-box"><div class="dc-bh">Priority</div><div class="dc-pseg">${[[1, 'Life in danger'], [2, 'Urgent'], [3, 'Routine']].map(([p, t]) => `<button class="p${p}${c.priority === p ? ' on' : ''}" data-pri="${p}" ${ro ? 'disabled' : ''}>P${p}<small>${t}</small></button>`).join('')}</div>
            <div class="dc-bh" style="margin-top:14px">Who gets it</div><div class="dc-route">${groups.map((g) => `<button class="${(c.groups || []).includes(g.key) ? 'on' : ''}" data-grp="${esc(g.key)}" ${!g.has || ro ? 'disabled' : ''}><b>${esc(g.icon)} ${esc(g.label)}</b><small>${g.has ? esc(g.depts.join(' · ')) : 'No department yet'}</small></button>`).join('')}</div>
            <div class="hint" style="margin-top:8px">The units of a group you add get the call card now. Units of a group you take off keep the call until they leave it.</div>
            <div class="dc-bh" style="margin-top:14px">Merge into another call</div>
            <div class="row" style="gap:8px"><select class="dc-sel" id="dc-mergeto" ${ro ? 'disabled' : ''}><option value="">Pick the call it repeats…</option>${D.data.calls.filter((x) => x.id !== c.id && x.kind !== 'panic').map((x) => `<option value="${x.id}">#${x.id} · P${x.priority} · ${esc(x.title).slice(0, 48)}</option>`).join('')}</select><button class="btn small" data-dc="merge" ${ro ? 'disabled' : ''}>Merge</button></div></div>
          <div class="dc-box"><div class="dc-bh">Units on this call <span class="dc-sp"></span>${ro ? '' : `<button class="btn small" data-dc="assign">${gl('a')} Assign</button>`}</div>
            <div class="dc-onu">${(c.units || []).map((u) => { const x = unitById(u.charId); return `<div>${stDot(u.status)}<b>${esc(u.callsign || '')}</b> ${esc(u.name)} ${x ? dchip(x) : ''}<span class="dc-sp"></span><small>${stOf(u.status)[0]}${x && dist(x, c) != null ? ' · ' + distTxt(dist(x, c)) : ''}</small>${ro ? '' : `<button class="dc-x" data-off="${u.charId}" title="Take off the call">✕</button>`}</div>`; }).join('') || '<div class="hint">Nobody on it yet</div>'}
            ${(c.assign || []).map((a) => `<div><span class="dc-st ${a.state}">📻 ${ASK[a.state] || a.state}</span><b>${esc(a.callsign || '')}</b> ${esc(a.name || '')}<span class="dc-sp"></span>${a.state === 'pending' ? `<small class="dc-left" data-left="${a.left || 0}">${a.left || 0}s</small>${ro ? '' : `<button class="dc-x" data-withdraw="${a.charId}" title="Withdraw">✕</button>`}` : a.reason ? `<small>${esc(a.reason)}</small>` : ''}</div>`).join('')}</div>
            ${sug && !ro ? `<div class="dc-sugrow">Closest free: <b>${esc(cs(sug))} ${esc(sug.name)}</b> · ${distTxt(sug.d)} <button class="btn small" data-quick="${sug.charId}">＋ Ask</button></div>` : ''}
            <div class="dc-bh" style="margin-top:12px">Notes &amp; timeline</div><div class="dc-tl" id="dc-tl"><div class="hint">Loading…</div></div>
            ${ro ? '' : '<input class="dc-in" id="dc-addnote" maxlength="500" placeholder="Add a note… (Enter)" style="margin-top:8px">'}</div>
        </div></div>
        ${roster((c.units || []).map((u) => u.charId))}</div>
      ${hints([[['x'], 'Priority'], [['a'], 'Pick'], [['y'], 'Board'], [['b'], 'Back']])}</div>`;
  };

  // the new-call form floats over the board; C = the form's state
  const freshCreate = () => ({ via: '911', kind: 'robbery', title: '', message: '', priority: 2, groups: null, callerName: '', callerPhone: '', at: 'map', x: null, y: null, z: null, street: '', zone: '', unit: '', ask: true });
  function createHtml() {
    const C = D.create, d = D.data;
    const groups = d.groups.filter((g) => g.has);
    if (!C.groups) C.groups = groups.some((g) => g.key === 'law') ? ['law'] : groups.slice(0, 1).map((g) => g.key);
    const spot = C.x != null ? { x: C.x, y: C.y } : null;
    const near = spot ? d.units.filter((u) => u.status === 'available' && !u.callId && !u.pending && (!u.group || C.groups.includes(u.group))).map((u) => Object.assign({}, u, { d: dist(u, spot) })).sort((a, b) => a.d - b.d)[0] : null;
    return `<div class="dc-modal" id="dc-create"><div class="dc-mcard">
      <div class="dc-mh"><b>New call</b><span class="hint">From a 911 call, the radio or someone walking in</span><span class="dc-sp"></span><button class="dc-x" data-dc="cancel">✕</button></div>
      <div class="dc-mg"><div class="dc-mf">
        <div class="dc-lab">Came in by</div><div class="dc-seg big">${[['911', '☎ 911 call'], ['radio', '📻 Radio'], ['walkin', '🚶 Walk-in']].map(([k, t]) => `<button data-via="${k}" class="${C.via === k ? 'on' : ''}">${t}</button>`).join('')}</div>
        <div class="dc-lab">What</div><div class="dc-types">${d.kinds.map((k) => `<button data-kind="${esc(k.key)}" class="${C.kind === k.key ? 'on' : ''}">${esc(kindOf(k.key)[1])}<span>${esc(k.key === 'dispatch' ? 'Other' : kindOf(k.key)[0])}</span></button>`).join('')}</div>
        <div class="dc-lab">Title</div><input class="dc-in" id="dcc-title" maxlength="120" placeholder="e.g. Store robbery, clerk held at gunpoint" value="${esc(C.title)}">
        <div class="dc-lab">Details</div><textarea class="dc-in" id="dcc-msg" maxlength="500" placeholder="What the caller said">${esc(C.message)}</textarea>
        <div class="dc-row2"><div><div class="dc-lab">Priority</div><div class="dc-pseg sm">${[1, 2, 3].map((p) => `<button class="p${p}${C.priority === p ? ' on' : ''}" data-cpri="${p}">P${p}</button>`).join('')}</div></div>
          <div><div class="dc-lab">Goes to</div><div class="dc-seg">${groups.map((g) => `<button data-cgrp="${esc(g.key)}" class="${C.groups.includes(g.key) ? 'on' : ''}">${esc(g.icon)} ${esc(g.label)}</button>`).join('')}</div></div></div>
        <div class="dc-lab">Caller (optional)</div><div class="dc-row2"><input class="dc-in" id="dcc-cn" maxlength="80" placeholder="Name" value="${esc(C.callerName)}"><input class="dc-in" id="dcc-cp" maxlength="20" placeholder="Phone" value="${esc(C.callerPhone)}"></div>
      </div>
      <div class="dc-mr">
        <div class="dc-lab">Where</div><div class="dc-seg">${[['map', '⌖ Pick on map'], ['unit', 'At a unit'], ['me', 'Where I am']].map(([k, t]) => `<button data-at="${k}" class="${C.at === k ? 'on' : ''}">${t}</button>`).join('')}</div>
        ${C.at === 'unit' ? `<select class="dc-sel" id="dcc-unit" style="margin-top:8px"><option value="">Pick a unit…</option>${d.units.map((u) => `<option value="${u.charId}"${String(u.charId) === String(C.unit) ? ' selected' : ''}>${esc(cs(u))} · ${esc(u.name)} · ${esc(u.deptShort || '')}</option>`).join('')}</select>` : ''}
        <div class="dc-mini" style="margin-top:8px">${mapPanel({ mini: true, pick: C.at === 'map', fit: spot ? [spot] : null, drop: spot, only: [] })}</div>
        <div class="dc-loc">📍 <b>${esc(C.at === 'me' ? 'Where you are standing' : (C.street || (spot ? 'Spot picked' : (C.at === 'map' ? 'Click the map to drop the pin' : 'Pick a unit'))))}</b>${C.zone ? ` <span>· ${esc(C.zone)}</span>` : ''}</div>
        <div class="dc-lab">How the units see it</div>
        <div class="dc-prev cp-p${C.priority}"><div class="dc-cr">${pri(C.priority)}${kind(C.kind)}<b>#new</b><span class="dc-sp"></span><span class="dc-age">just now</span></div>
          <div class="dc-ct">${esc(C.title || 'Title')}</div>${C.message ? `<div class="dc-pm">${esc(C.message)}</div>` : ''}
          <div class="dc-cl">📍 ${esc(C.street || 'Location on their map')}</div><div class="dc-cu"><span class="dc-none">No units yet</span><span class="dc-sp"></span>${C.callerName ? `<span class="dc-callr">Caller: ${esc(C.callerName)}</span>` : ''}</div></div>
        <button class="dc-chk${C.ask ? ' on' : ''}" data-dc="ask"><span class="dc-ck">${C.ask ? '✓' : ''}</span>${near ? `Ask the closest free unit now (${esc(cs(near))} ${esc(near.name)} · ${distTxt(near.d)})` : 'Ask the closest free unit now (none free near there yet)'}</button>
      </div></div>
      <div class="dc-mfoot"><span class="hint">Units only see how it came in (911 call, Radio, Walk-in), never who or which script made a call.</span><span class="dc-sp"></span><button class="btn ghost" data-dc="cancel">Cancel</button><button class="btn accent" data-dc="create" data-probe-press>${gl('menu')} Send call</button></div>
    </div></div>`;
  }
  SCR.create = () => SCR.board().replace(/<\/div>$/, createHtml() + '</div>');

  // ---------------------------------------------------------------- drawing + wiring
  let view = null;
  function draw() {
    if (!view || !view.isConnected) return;
    if (!D.data) { view.innerHTML = `<div class="dc-off">${M.empty ? M.empty(D.why || 'The Dispatch center is not available', '📡') : esc(D.why || 'Not available')}</div>`; return; }
    const keepScroll = {};
    $$('.dc-qlist, .dc-rlist, .dc-asl, .dc-det', view).forEach((el) => { keepScroll[el.className.split(' ')[0] + (el.classList.contains('dc-det') ? 'd' : '')] = el.scrollTop; });
    const focusId = document.activeElement && document.activeElement.id;
    view.innerHTML = (SCR[D.scr] || SCR.board)();
    $$('.dc-qlist, .dc-rlist, .dc-asl, .dc-det', view).forEach((el) => { const k = el.className.split(' ')[0] + (el.classList.contains('dc-det') ? 'd' : ''); if (keepScroll[k]) el.scrollTop = keepScroll[k]; });
    requestAnimationFrame(() => placePins(view));
    wire();
    if (focusId && $('#' + focusId)) { const f = $('#' + focusId); f.focus(); if (f.setSelectionRange && f.value) f.setSelectionRange(f.value.length, f.value.length); }
    if (D.scr === 'detail') timeline();
  }
  async function refresh() { if (D.busy) return; if (await load()) draw(); else draw(); }
  const typing = () => { const a = document.activeElement; return !!(a && (a.tagName === 'INPUT' || a.tagName === 'TEXTAREA') && a.closest('.dc')); };

  async function timeline() {
    const id = D.sel;
    const r = await call('call', { id });
    const box = $('#dc-tl'); if (!box || D.sel !== id) return;
    if (!r.ok) { box.innerHTML = `<div class="hint">${esc(r.why)}</div>`; return; }
    const list = (r.data.notesList || []).slice().reverse().slice(0, 12);
    box.innerHTML = list.length ? list.map((n) => `<div><i></i><b>${esc(n.by)}:</b> ${esc(n.note)} <small>${ago(n.createdAt)}</small></div>`).join('') : '<div class="hint">No notes yet</div>';
  }

  async function act(name, data, okText, after) {
    D.busy = true;
    const r = await call(name, data);
    D.busy = false;
    if (said(r, okText)) { if (after) after(r.data); await refresh(); return r; }
    return r;
  }
  function cyclePriority() {
    const c = callById(D.sel); if (!c || S.ctx.readOnly) return false;
    const next = c.priority === 3 ? 1 : c.priority + 1;
    act('dcPriority', { id: c.id, priority: next }, `#${c.id} is P${next} now`);
    return true;
  }

  function wire() {
    const v = view;
    $$('[data-call]', v).forEach((el) => el.onclick = () => { D.sel = +el.dataset.call; if (D.scr === 'assign') D.pick.clear(); if (D.scr === 'create') return; draw(); });
    $$('[data-flt]', v).forEach((b) => b.onclick = () => { D.filter = b.dataset.flt; draw(); });
    $$('[data-unit]', v).forEach((el) => el.onclick = () => {
      const u = unitById(+el.dataset.unit); if (!u) return;
      if (D.scr === 'assign') { if (D.pick.has(u.charId)) D.pick.delete(u.charId); else D.pick.add(u.charId); draw(); return; }
      if (u.callId) { D.sel = u.callId; draw(); }
    });
    $$('[data-pick]', v).forEach((el) => el.onclick = () => { const id = +el.dataset.pick; if (D.pick.has(id)) D.pick.delete(id); else D.pick.add(id); D.note = ($('#dc-note') || {}).value || D.note; draw(); });
    const note = $('#dc-note', v); if (note) note.oninput = () => { D.note = note.value; };
    $$('[data-dc]', v).forEach((b) => b.onclick = (e) => {
      const k = b.dataset.dc, c = callById(D.sel);
      if (k === 'new') { D.create = freshCreate(); D.scr = 'create'; draw(); }
      else if (k === 'seat') busy(b, () => act('dcSeat', { on: !D.data.seat }, D.data.seat ? 'Dispatcher seat off' : 'You are the dispatcher on duty'));
      else if (k === 'assign' && c) { D.scr = 'assign'; D.pick.clear(); D.note = ''; closestFree(c, 1).forEach((u) => D.pick.add(u.charId)); draw(); }
      else if (k === 'detail' && c) { D.scr = 'detail'; draw(); }
      else if (k === 'back') { D.scr = 'board'; draw(); }
      else if (k === 'pri') cyclePriority();
      else if (k === 'gps' && c) post('waypoint', { x: c.x, y: c.y }).then(() => toast('Waypoint set', 'ok'));
      else if (k === 'send' && c) busy(b, () => act('dcAssign', { id: c.id, units: Array.from(D.pick), note: D.note }, null, (x) => {
        toast(`Asked ${x.asked} unit${x.asked === 1 ? '' : 's'} · waiting for their answer${(x.skipped || []).length ? ' · ' + x.skipped[0] : ''}`, 'ok'); D.pick.clear(); D.note = ''; D.scr = 'board';
      }));
      else if (k === 'close' && c) M.closeCallForm(c, () => { D.scr = 'board'; refresh(); });
      else if (k === 'merge' && c) { const to = +(($('#dc-mergeto') || {}).value || 0); if (!to) return toast('Pick the call it repeats', 'err'); merge(c.id, to); }
      else if (k === 'cancel') { D.create = null; D.scr = 'board'; draw(); }
      else if (k === 'ask') { D.create.ask = !D.create.ask; draw(); }
      else if (k === 'create') busy(b, sendCreate);
      void e;
    });
    $$('[data-pri]', v).forEach((b) => b.onclick = () => { const c = callById(D.sel); if (c) act('dcPriority', { id: c.id, priority: +b.dataset.pri }, `#${c.id} is P${b.dataset.pri} now`); });
    $$('[data-grp]', v).forEach((b) => b.onclick = () => {
      const c = callById(D.sel); if (!c) return;
      const set = new Set(c.groups || []); if (set.has(b.dataset.grp)) set.delete(b.dataset.grp); else set.add(b.dataset.grp);
      if (!set.size) return toast('A call goes to at least one group', 'err');
      act('dcRoute', { id: c.id, groups: Array.from(set) }, `#${c.id} goes to ${Array.from(set).map(grpLabel).join(', ')}`);
    });
    $$('[data-off]', v).forEach((b) => b.onclick = () => { const c = callById(D.sel); if (c) act('dcUnassign', { id: c.id, charId: +b.dataset.off }, 'Taken off the call'); });
    $$('[data-withdraw]', v).forEach((b) => b.onclick = () => { const c = callById(D.sel); if (c) act('dcUnassign', { id: c.id, charId: +b.dataset.withdraw }, 'Assignment withdrawn'); });
    $$('[data-quick]', v).forEach((b) => b.onclick = () => { const c = callById(D.sel); if (c) busy(b, () => act('dcAssign', { id: c.id, units: [+b.dataset.quick] }, 'Asked · waiting for their answer')); });
    $$('[data-merge]', v).forEach((b) => b.onclick = () => merge(+b.dataset.merge, +b.dataset.into));
    const an = $('#dc-addnote', v);
    if (an) an.onkeydown = (e) => { if (e.key === 'Enter' && an.value.trim()) { e.preventDefault(); const t = an.value.trim(); call('callNote', { id: D.sel, note: t }).then((r) => { if (said(r, 'Note added')) { an.value = ''; timeline(); } }); } };
    if (D.scr === 'create') wireCreate();
  }
  async function merge(from, into) {
    const ok = M.confirmBox ? await M.confirmBox('Merge calls', `Merge call #${from} into #${into}? Its units and reports move over and #${from} closes quietly.`, 'Merge') : true;
    if (!ok) return;
    act('dcMerge', { from, into }, `#${from} merged into #${into}`, () => { D.sel = into; D.scr = 'detail'; });
  }

  function wireCreate() {
    const C = D.create, v = view;
    const keep = () => { C.title = $('#dcc-title').value; C.message = $('#dcc-msg').value; C.callerName = $('#dcc-cn').value; C.callerPhone = $('#dcc-cp').value; };
    $$('[data-via]', v).forEach((b) => b.onclick = () => { keep(); C.via = b.dataset.via; draw(); });
    $$('[data-kind]', v).forEach((b) => b.onclick = () => {
      keep(); C.kind = b.dataset.kind;
      if (['crash', 'medical', 'down'].includes(C.kind) && D.data.groups.some((g) => g.key === 'ems' && g.has) && !C.groups.includes('ems')) C.groups.push('ems');
      if (['shots', 'robbery'].includes(C.kind)) C.priority = 1;
      draw();
    });
    $$('[data-cpri]', v).forEach((b) => b.onclick = () => { keep(); C.priority = +b.dataset.cpri; draw(); });
    $$('[data-cgrp]', v).forEach((b) => b.onclick = () => { keep(); const g = b.dataset.cgrp; if (C.groups.includes(g)) { if (C.groups.length > 1) C.groups = C.groups.filter((x) => x !== g); } else C.groups.push(g); draw(); });
    $$('[data-at]', v).forEach((b) => b.onclick = () => { keep(); C.at = b.dataset.at; if (C.at === 'me') { C.x = C.y = null; C.street = ''; C.zone = ''; } draw(); });
    ['#dcc-title', '#dcc-msg', '#dcc-cn'].forEach((q) => { const el = $(q, v); if (el) el.addEventListener('input', () => { keep(); const p = $('.dc-prev', v); if (p) { p.querySelector('.dc-ct').textContent = C.title || 'Title'; } }); });
    const us = $('#dcc-unit', v);
    if (us) us.onchange = () => { keep(); C.unit = us.value; const u = unitById(+us.value); if (u && u.x != null) setSpot(u.x, u.y); else draw(); };
    const m = $('.dc-map.pick', v);
    if (m) m.onclick = (ev) => { const w = worldAt(m, ev); if (w) { keep(); setSpot(w.x, w.y); } };
  }
  async function setSpot(x, y) {
    const C = D.create; C.x = x; C.y = y; C.street = ''; C.zone = '';
    draw();
    const r = await post('streetAt', { x, y });
    if (D.create === C && r && r.ok) { C.street = r.street || ''; C.zone = r.zone || ''; C.z = r.z || null; draw(); }
  }
  async function sendCreate() {
    const C = D.create;
    C.title = $('#dcc-title').value; C.message = $('#dcc-msg').value; C.callerName = $('#dcc-cn').value; C.callerPhone = $('#dcc-cp').value;
    if (C.title.trim().length < 3) return toast('Give the call a title', 'err');
    if (C.at !== 'me' && C.x == null) return toast(C.at === 'unit' ? 'Pick a unit' : 'Click the map to drop the pin', 'err');
    const spot = C.x != null ? { x: C.x, y: C.y } : null;
    let units = [];
    if (C.ask && spot) {
      const near = D.data.units.filter((u) => u.status === 'available' && !u.callId && !u.pending && (!u.group || C.groups.includes(u.group))).map((u) => Object.assign({}, u, { d: dist(u, spot) })).sort((a, b) => a.d - b.d)[0];
      if (near) units = [near.charId];
    }
    const street = C.street || (C.zone ? C.zone : '');
    const r = await call('dcCreate', { via: C.via, kind: C.kind, title: C.title, message: C.message, priority: C.priority, groups: C.groups, x: C.x, y: C.y, z: C.z,
      at: C.at === 'me' ? 'me' : null, street: C.zone && C.street ? `${C.street}, ${C.zone}` : street, callerName: C.callerName, callerPhone: C.callerPhone, units });
    if (!said(r)) return;
    toast(`Call #${r.data.id} sent${r.data.asked ? ' · the closest unit was asked' : ''}`, 'ok');
    D.create = null; D.scr = 'board'; D.sel = r.data.id;
    await refresh();
  }

  // the countdowns tick on the page (the server's sweep decides)
  setInterval(() => { if (!view || !view.isConnected) return; $$('.dc-left', view).forEach((t) => { const n = Math.max(0, (+t.dataset.left || 0) - 1); t.dataset.left = n; t.textContent = n + 's'; }); }, 1000);

  VIEWS.dispcenter = async (v, arg) => {
    view = v;
    const shell = $('.shell'); if (shell) shell.classList.add('dc-wide');
    if (arg && arg.scr) D.scr = arg.scr;
    if (arg && arg.sel) D.sel = arg.sel;
    if (D.scr === 'create' && !D.create) D.create = freshCreate();
    await load();
    if (S.view !== 'dispcenter') return;
    draw();
    clearInterval(D.poll);
    D.poll = setInterval(() => {
      if (!S.open || S.view !== 'dispcenter' || !view.isConnected) { clearInterval(D.poll); return; }
      if (D.scr === 'create' || typing() || D.busy || document.querySelector('#modal:not(.hidden)')) return;
      refresh();
    }, Math.max(3000, ((S.ctx && S.ctx.config && S.ctx.config.mapRefreshMs) || 3000) + 1000));
  };
  // live: a call, a unit or an answer changed somewhere
  HOOK.dcRefresh = () => { if (S.view === 'dispcenter' && D.scr !== 'create' && !typing() && !D.busy) refresh(); };
  // controller: X = next priority, Y = open the call / back to the board
  M.padX = () => S.view === 'dispcenter' && (D.scr === 'board' || D.scr === 'detail') ? cyclePriority() : false;
  M.padY = () => { if (S.view !== 'dispcenter' || !callById(D.sel)) return false; D.scr = D.scr === 'detail' ? 'board' : 'detail'; draw(); return true; };
  window.DCPage = { state: D, refresh, draw, setScreen: (scr, o) => { D.scr = scr; if (o && o.sel) D.sel = o.sel; if (o && o.pick) D.pick = new Set(o.pick); if (o && o.create) D.create = Object.assign(freshCreate(), o.create); if (o && o.note != null) D.note = o.note; draw(); } };
})();
