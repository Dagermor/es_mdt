// es_mdt 2.6.0: the San Andreas driver license.
//   EsLicense.card(d) / back(d)   the card (front / back) from the server's card view (number, classes, dates, status, addr, photo)
//   the card viewer               using the item (your own card: points, Show to the people next to you, Flip)
//   the "shown to you" card       someone showed you theirs (no focus taken: the game reads G / Backspace, see client/licenses.lua)
//   the MDT                       a person's Driver license and Homes cards (HOOK.person), the owner's license on a vehicle (HOOK.vehicle)
// The address on a card is the holder's primary home (a property they own). Street and area names come from the game
// (dlStreets: GetStreetNameAtCoord / GetNameOfZone at the property), never typed in.
(function () {
  'use strict';
  const cap = (s) => String(s || '').toLowerCase().replace(/(^|[\s'-])(\w)/g, (m, a, b) => a + b.toUpperCase());

  // ---------------------------------------------------------------- the address
  const streetCache = {};
  /** two lines: the home's name, then street · area (filled in once the game has named them) */
  function addrLines(d) {
    const a = d && d.addr;
    if (!a) return ['NO FIXED ADDRESS', 'SAN ANDREAS'];
    const name = String(a.label || a.name || ('PROPERTY ' + (a.pid || ''))).toUpperCase();
    const st = a.street || (a.pid && streetCache[a.pid] && streetCache[a.pid].street) || '';
    const zone = a.zone || (a.pid && streetCache[a.pid] && streetCache[a.pid].zone) || '';
    const l2 = [st, zone].filter(Boolean).join(', ').toUpperCase();
    return [name, (l2 ? l2 + ', SA' : 'LOS SANTOS, SA')];
  }
  function addrHtml(d) {
    const [l1, l2] = addrLines(d);
    return `<div class="sal-addr${d && d.addr ? '' : ' nfa'}"><span class="sal-k">ADDR</span><div><b>${esc(l1)}</b><span>${esc(l2)}</span></div></div>`;
  }
  /** ask the game for the street and area of each home (cached); then calls done() */
  async function nameStreets(list, done) {
    const want = (list || []).filter((a) => a && a.pid && a.x != null && !streetCache[a.pid]);
    if (want.length) {
      try {
        const r = await fetch(`https://${res}/dlStreets`, { method: 'POST', headers: { 'Content-Type': 'application/json; charset=UTF-8' },
          body: JSON.stringify({ pts: want.map((a) => ({ id: a.pid, x: a.x, y: a.y, z: a.z })) }) }).then((x) => x.json());
        ((r && r.data) || []).forEach((s) => { if (s && s.id) streetCache[s.id] = { street: s.street || '', zone: s.zone || '' }; });
      } catch (e) { /* not in game (preview): names stay empty */ }
    }
    (list || []).forEach((a) => { if (a && a.pid && streetCache[a.pid]) { a.street = streetCache[a.pid].street; a.zone = streetCache[a.pid].zone; } });
    if (done) done();
  }
  const res = (() => { try { return GetParentResourceName(); } catch (e) { return 'es_mdt'; } })();
  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  // our own emblem (not a real state seal): a sun over the hills, a palm, SA
  const SEAL = `<svg class="sal-seal" viewBox="0 0 100 100"><defs><linearGradient id="sg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffcf6b"/><stop offset="1" stop-color="#f08a4b"/></linearGradient></defs>
    <circle cx="50" cy="50" r="47" fill="#14305a" stroke="#ffd27a" stroke-width="3"/><circle cx="50" cy="50" r="40" fill="none" stroke="#ffd27a" stroke-width="1" stroke-dasharray="2 3"/>
    <clipPath id="sc"><circle cx="50" cy="50" r="36"/></clipPath><g clip-path="url(#sc)"><rect x="0" y="0" width="100" height="100" fill="#2a5596"/>
    <circle cx="50" cy="58" r="20" fill="url(#sg)"/>${Array.from({ length: 11 }, (_, i) => { const a = Math.PI * (i / 10); return `<line x1="${50 - Math.cos(a) * 24}" y1="${58 - Math.sin(a) * 24}" x2="${50 - Math.cos(a) * 34}" y2="${58 - Math.sin(a) * 34}" stroke="#ffcf6b" stroke-width="2" stroke-linecap="round"/>`; }).join('')}
    <path d="M0 70 Q22 56 40 66 T80 60 T100 64 V100 H0Z" fill="#0f2546"/><path d="M0 80 Q30 70 55 78 T100 74 V100 H0Z" fill="#0a1b36"/>
    <path d="M70 80 C71 68 72 58 70 46" stroke="#0a1b36" stroke-width="2.6" fill="none"/><path d="M70 46 C62 42 56 45 52 50 M70 46 C64 38 58 38 54 40 M70 46 C74 38 80 37 86 40 M70 46 C78 43 84 46 87 52 M70 46 C70 40 72 36 75 34" stroke="#0a1b36" stroke-width="2.4" fill="none" stroke-linecap="round"/></g>
    <text x="50" y="92" text-anchor="middle" font-family="BarlowC" font-weight="800" font-size="10" fill="#ffd27a" letter-spacing="1.5">S · A</text></svg>`;
  // background: guilloche waves, Vinewood-style hills and palms
  function art() {
    let waves = '';
    for (let i = 0; i < 26; i++) {
      const y = 120 + i * 16, a = 8 + (i % 5) * 2;
      let d = `M0 ${y}`;
      for (let x = 0; x <= 856; x += 20) d += ` L${x} ${(y + Math.sin((x / 856) * Math.PI * 6 + i * 0.45) * a).toFixed(1)}`;
      waves += `<path d="${d}" stroke="rgba(27,58,107,${i % 2 ? 0.07 : 0.045})" stroke-width="1" fill="none"/>`;
    }
    let rose = '';
    for (let i = 0; i < 36; i++) rose += `<ellipse cx="720" cy="300" rx="120" ry="38" transform="rotate(${i * 5} 720 300)" fill="none" stroke="rgba(179,32,42,.06)" stroke-width="1"/>`;
    const palm = (x, h, s) => `<g transform="translate(${x} ${510 - h}) scale(${s})" fill="none" stroke="rgba(27,58,107,.16)" stroke-linecap="round"><path d="M0 0 C3 ${h * 0.4 / s} 4 ${h * 0.7 / s} 2 ${h / s}" stroke-width="5"/>
      <path d="M0 0 C-18 -8 -34 -2 -44 10 M0 0 C-12 -18 -28 -22 -40 -18 M0 0 C14 -18 30 -20 42 -14 M0 0 C18 -6 34 0 44 12 M0 0 C4 -14 10 -24 18 -28" stroke-width="4"/></g>`;
    return `<div class="sal-art"><svg viewBox="0 0 856 540" preserveAspectRatio="none">${waves}${rose}
      <path d="M0 470 Q90 420 180 450 T380 430 T600 445 T856 420 V540 H0Z" fill="rgba(27,58,107,.10)"/>
      <path d="M0 500 Q140 470 300 492 T620 480 T856 470 V540 H0Z" fill="rgba(27,58,107,.12)"/>
      ${palm(640, 190, 1.1)}${palm(700, 150, .85)}${palm(808, 210, 1.2)}</svg></div>`;
  }
  const micro = 'SAN ANDREAS · OFFICE OF THE COUNTY CLERK · LOS SANTOS · BLAINE COUNTY · SAN FIERRO · LAS VENTURAS · '.repeat(4);
  const CLASS_TITLE = { C: 'DRIVER LICENSE', M: 'MOTORCYCLE LICENSE', A: 'COMMERCIAL LICENSE', B: 'COMMERCIAL LICENSE' };

  function card(d) {
    const st = d.status || 'valid';
    const photo = d.photo ? `<img src="${esc(d.photo)}">` : '<div class="none">NO PHOTO</div>';
    const title = d.title || CLASS_TITLE[(d.classes || 'C')[0]] || 'DRIVER LICENSE';
    let over = '';
    if (st !== 'valid') {
      const W = { suspended: 'SUSPENDED', revoked: 'REVOKED', expired: 'EXPIRED', replaced: 'VOID', void: 'VOID' }[st] || st.toUpperCase();
      over = `<div class="sal-stamp">${W}<small>${esc(d.stampSub || 'NOT VALID FOR DRIVING')}</small></div>
        <div class="sal-ban">⚠ ${esc(d.banner || W + ' — CHECK WITH THE COUNTY CLERK')}</div>`;
    }
    const [t1, t2] = title.split(' ');
    return `<div class="sal st-${esc(st)}">${art()}
      <div class="sal-head">${SEAL}<div class="sal-word"><span class="s">San Andreas</span><span class="t">${esc(t1)} <b>${esc(t2 || '')}</b></span></div>
        <div class="sal-issuer">OFFICE OF THE<br>COUNTY CLERK<small>STATE OF SAN ANDREAS</small></div></div>
      <div class="sal-photo">${photo}</div><div class="sal-ghost">${d.photo ? `<img src="${esc(d.photo)}">` : ''}</div>
      <div class="sal-dd"><b>DD ${esc(d.dd)}</b>${esc(d.office || 'SA COUNTY CLERK')}</div>
      <div class="sal-f">
        <div class="sal-row sal-dl"><span><span class="sal-k">DL</span><span class="sal-v">${esc(d.number)}</span></span></div>
        <div class="sal-row"><span><span class="sal-k">EXP</span><span class="sal-v r">${esc(d.exp)}</span></span></div>
        <div class="sal-name"><div><span class="sal-k">LN</span><span class="sal-v">${esc(d.last)}</span></div><div><span class="sal-k">FN</span><span class="sal-v">${esc(d.first)}</span></div></div>
        ${addrHtml(d)}
        <div class="sal-grid">
          <span><span class="sal-k">DOB</span><span class="sal-v r">${esc(d.dob)}</span></span>
          <span><span class="sal-k">SEX</span><span class="sal-v">${esc(d.sex)}</span></span>
          <span><span class="sal-k">ISS</span><span class="sal-v">${esc(d.iss)}</span></span>
          <span><span class="sal-k">CLASS</span><span class="sal-class">${esc(d.classes || 'C')}</span></span>
          <span><span class="sal-k">END</span><span class="sal-v">${esc(d.end || 'NONE')}</span></span>
          <span><span class="sal-k">RSTR</span><span class="sal-v">${esc(d.rstr || 'NONE')}</span></span>
        </div>
      </div>
      <div class="sal-sign"><span>${esc(d.sign || cap(d.first) + ' ' + cap(d.last))}</span></div>
      <div class="sal-holo"></div><div class="sal-holo2"></div>${over}
      <div class="sal-micro">${micro}</div></div>`;
  }

  function back(d) {
    const has = (c) => (d.classes || '').indexOf(c) >= 0 ? ' class="on"' : '';
    return `<div class="sal back">
      <div class="salb-band"><em>San Andreas</em> County Clerk <span>DL ${esc(d.number)} · DD ${esc(d.dd)}</span></div>
      <div class="salb-bar"><canvas width="800" height="126" data-seed="${esc(d.number)}"></canvas></div>
      <div class="salb-cls"><h4>CLASSES</h4>
        <div${has('C')}><b>C</b>Cars, pickups, vans and SUVs</div>
        <div${has('M')}><b>M</b>Motorcycles and scooters</div>
        <div${has('B')}><b>B</b>Buses and box trucks</div>
        <div${has('A')}><b>A</b>Semi trucks and trailers</div>
        <h4 style="margin-top:10px">ENDORSEMENTS · RESTRICTIONS</h4><div><b>${esc(d.end || '—')}</b>${esc(d.rstr && d.rstr !== 'NONE' ? d.rstr : 'None on file')}</div>
        <h4 style="margin-top:10px">ADDRESS ON FILE</h4><div>${esc(addrLines(d).join(' · '))}</div></div>
      <div class="salb-note"><h4>NOTICE</h4>Issued under the San Andreas Vehicle Code. Points from citations are kept on file with the County Clerk; too many and this license is suspended.<br><br>If found, hand it to any San Andreas police station or the County Clerk.</div>
      <div class="salb-mini">${d.photo ? `<img src="${esc(d.photo)}">` : ''}</div>
      <div class="sal-micro">${micro}</div></div>`;
  }

  // a PDF417-looking barcode from the license number (decoration: it encodes nothing)
  function drawBars(root) {
    root.querySelectorAll('canvas[data-seed]').forEach((cv) => {
      let h = 2166136261; for (const ch of cv.dataset.seed) { h ^= ch.charCodeAt(0); h = Math.imul(h, 16777619); }
      const rnd = () => ((h = Math.imul(h ^ (h >>> 15), 2246822507) ^ Math.imul(h ^ (h >>> 13), 3266489909)) >>> 0) / 4294967296;
      const g = cv.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, cv.width, cv.height); g.fillStyle = '#111';
      const rows = 14, rh = cv.height / rows;
      for (let r = 0; r < rows; r++) {
        let x = 0; g.fillRect(0, r * rh, 14, rh); g.fillRect(cv.width - 14, r * rh, 14, rh); x = 22;
        while (x < cv.width - 24) { const w = 2 + Math.floor(rnd() * 6); if (rnd() > 0.45) g.fillRect(x, r * rh, w, rh); x += w; }
      }
    });
  }

  const post = (name, body) => fetch(`https://${res}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json; charset=UTF-8' }, body: JSON.stringify(body || {}) })
    .then((r) => r.json()).catch(() => ({ ok: false, why: 'The game did not answer' }));
  const ST = { valid: ['VALID', 'ok'], suspended: ['SUSPENDED', 'bad'], revoked: ['REVOKED', 'bad'], expired: ['EXPIRED', 'warn'], replaced: ['VOID · REPLACED', 'bad'], void: ['VOID', 'bad'], none: ['NO LICENSE', 'warn'] };
  const CLASS_NAMES = { C: 'Car', M: 'Motorcycle', B: 'Commercial B', A: 'Commercial A' };
  const classText = (c) => String(c || '').split('').map((k) => `${k} · ${CLASS_NAMES[k] || k}`).join(', ');
  const d8 = (t) => { if (!t) return '—'; const x = new Date(t * 1000); return String(x.getMonth() + 1).padStart(2, '0') + '/' + String(x.getDate()).padStart(2, '0') + '/' + x.getFullYear(); };
  const tick = () => document.querySelectorAll('.sal-holo').forEach((h) => { h.style.animationPlayState = 'running'; });

  // ---------------------------------------------------------------- the viewer (your own card, or one you carry)
  let V = null;   // { root, data, flipped }
  function viewerHtml() {
    const d = V.data, c = d.card || {}, info = d.info || {}, st = ST[c.status] || [String(c.status || '').toUpperCase(), 'warn'];
    const pts = info.points || 0, max = Math.max(1, info.suspendAt || 12);
    let why = '';
    if (c.status === 'suspended') why = `<div class="slv-why"><b>Suspended</b>${info.reason ? ': ' + esc(info.reason) : ''}. Driving now is a crime.${info.suspendedUntil ? ` It is valid again on <b>${d8(info.suspendedUntil)}</b>, or a judge can reinstate it.` : ' Until a judge or the police reinstate it.'}</div>`;
    else if (c.status === 'revoked') why = `<div class="slv-why"><b>Revoked</b>${info.reason ? ': ' + esc(info.reason) : ''}. Only a court or the police can give it back.</div>`;
    else if (c.status === 'expired') why = '<div class="slv-why"><b>Expired.</b> Renew it at the County Clerk window.</div>';
    else if (c.status === 'replaced') why = '<div class="slv-why"><b>This card was replaced.</b> A newer card exists: this one is void.</div>';
    else if (info.expiresAt && info.expiresAt - Date.now() / 1000 < (info.renewDays || 14) * 86400) why = `<div class="slv-why" style="background:rgba(245,197,24,.08);border-color:rgba(245,197,24,.3)"><b style="color:#f5c518">Renew soon:</b> it expires on ${d8(info.expiresAt)}. At the County Clerk window.</div>`;
    return `<div class="slv-in"><div class="slv-cardwrap"><div class="slv-card">${V.flipped ? back(c) : card(c)}</div></div>
      <div class="slv-side"><div class="slv-h"><div class="slv-ico">SA</div><div><div class="slv-t">${d.mine ? 'Your driver license' : 'Driver license'}</div><div class="slv-s">SA County Clerk · ${esc(classText(c.classes)) || 'no class'}</div></div></div>
        <span class="slv-pill ${st[1]}"><i></i>${esc(st[0])}</span>${why}
        <div class="slv-kv"><div><span>License no.</span><b>${esc(c.number || '—')}</b></div><div><span>Expires</span><b>${esc(c.exp || '—')}</b></div>
          <div><span>Class</span><b>${esc(c.classes || '—')}</b></div><div><span>Issued at</span><b>${esc(cap(String(c.office || '').split('·').pop().trim()) || 'County Clerk')}</b></div></div>
        ${d.mine ? `<div class="slv-pts"><div class="l">Points (last ${info.window || 30} days)<b>${pts} / ${max}</b></div><div class="slv-bar"><i style="width:${Math.min(100, pts / max * 100)}%"></i></div></div>` : ''}
        <div class="slv-btns">
          <button class="slv-btn pri" data-a="show"><span class="slg x">X</span>Show to the people next to you<small>within ${Number(d.showRange || 3)} m</small></button>
          <button class="slv-btn" data-a="flip"><span class="slg y">Y</span>${V.flipped ? 'Flip to the front' : 'Flip the card'}</button>
          <button class="slv-btn" data-a="close"><span class="slg b">B</span>Put it away</button></div>
        <div class="slv-msg" style="min-height:18px;margin-top:10px;font-size:13px;color:#9fb0cf"></div></div></div>`;
  }
  function viewerDraw() {
    if (!V) return;
    V.root.innerHTML = viewerHtml();
    drawBars(V.root);
    V.root.querySelectorAll('[data-a]').forEach((b) => b.onclick = () => act(b.dataset.a));
  }
  async function act(a) {
    if (!V) return;
    if (a === 'flip') { V.flipped = !V.flipped; viewerDraw(); return; }
    if (a === 'close') { post('dlClose'); return; }
    if (a === 'show') {
      const msg = V.root.querySelector('.slv-msg');
      if (msg) msg.textContent = 'Showing…';
      const r = await post('dlShow', { slot: V.data.slot, sub: V.data.sub });
      if (!V) return;
      const m2 = V.root.querySelector('.slv-msg');
      if (m2) { m2.textContent = r && r.ok ? `Shown to ${r.data.shown} ${r.data.shown === 1 ? 'person' : 'people'}.` : ((r && r.why) || 'Nobody saw it'); m2.style.color = r && r.ok ? '#5fd38a' : '#ff8f93'; }
    }
  }
  function viewerOpen(d) {
    viewerClose();
    const root = document.createElement('div');
    root.className = 'slv';
    document.body.appendChild(root);
    V = { root, data: d || {}, flipped: false };
    const c = V.data.card || {};
    viewerDraw();
    if (c.addr) nameStreets([c.addr], viewerDraw);
    window.ESPadPage = { tabs: [], keys: [['X', 'Show'], ['F', 'Flip'], ['Esc', 'Put it away']], onX: () => { act('show'); return true; }, onY: () => { act('flip'); return true; }, close: () => act('close') };
  }
  function viewerClose() { if (V) { V.root.remove(); V = null; delete window.ESPadPage; } }

  // ---------------------------------------------------------------- shown to you (no focus: the game reads G and Backspace)
  let SH = null;
  function shownOpen(d) {
    shownClose();
    const c = d.card || {}, st = ST[c.status] || ['', ''];
    const root = document.createElement('div');
    root.className = 'sls';
    const secs = Math.max(5, d.seconds || 15);
    const draw = () => {
      root.innerHTML = `<div class="sls-h"><div class="sls-av">${c.photo ? `<img src="${esc(c.photo)}">` : ''}</div><div><div class="sls-t">A driver license is shown to you</div><div class="sls-s">${esc(cap(c.first))} ${esc(cap(c.last))} · SA County Clerk · ${Number(d.dist || 0).toFixed(1)} m away</div></div><div class="sls-time"><span>${secs}</span> s</div></div>
        <div class="sls-card">${card(c)}</div>
        ${c.status !== 'valid' ? `<div class="sls-leo" style="color:#ff8f93"><b style="color:#ff6b70">●</b> ${esc(c.banner || st[0])}</div>` : ''}
        ${d.law ? `<div class="sls-leo"><b>●</b> You are on duty: <b>Run ${esc(c.number || '')}</b> opens their MDT file</div>` : ''}
        <div class="sls-tm"><i style="width:100%;transition:width ${secs}s linear"></i></div>
        <div class="sls-f">${d.law ? '<div class="slv-btn pri"><kbd>G</kbd><span class="slg x" style="background:#6d7a92">◀</span>Run in MDT</div>' : ''}<div class="slv-btn"><kbd>⌫</kbd><span class="slg b">B</span>Hand it back</div></div>`;
    };
    draw();
    document.body.appendChild(root);
    SH = { root, d, left: secs };
    requestAnimationFrame(() => { const i = root.querySelector('.sls-tm i'); if (i) i.style.width = '0%'; });
    SH.t = setInterval(() => { if (!SH) return; SH.left -= 1; const n = root.querySelector('.sls-time span'); if (n) n.textContent = Math.max(0, SH.left); }, 1000);
    if (c.addr) nameStreets([c.addr], () => { if (SH && SH.root === root) { const keep = root.querySelector('.sls-tm i'); const w = keep && keep.style.width; draw(); const i = root.querySelector('.sls-tm i'); if (i) { i.style.transition = 'none'; i.style.width = (SH.left / secs * 100) + '%'; requestAnimationFrame(() => { i.style.transition = `width ${SH.left}s linear`; i.style.width = '0%'; }); } } });
  }
  function shownClose() { if (SH) { clearInterval(SH.t); SH.root.remove(); SH = null; } }

  window.addEventListener('message', (e) => {
    const m = e.data || {};
    if (m.action === 'dlView') viewerOpen(m.data);
    else if (m.action === 'dlViewClose') viewerClose();
    else if (m.action === 'dlShown') shownOpen(m.data || {});
    else if (m.action === 'dlShownClose') shownClose();
  });
  document.addEventListener('keydown', (e) => {
    if (!V) return;
    if (e.key === 'Escape') { e.preventDefault(); act('close'); }
    else if (e.key === 'g' || e.key === 'G' || e.key === 'x' || e.key === 'X') { e.preventDefault(); act('show'); }
    else if (e.key === 'f' || e.key === 'F' || e.key === 'y' || e.key === 'Y') { e.preventDefault(); act('flip'); }
  });

  window.EsLicense = { card, back, drawBars, esc, addrLines, nameStreets, ST, classText, d8, cap };

  // ---------------------------------------------------------------- the MDT: a person's Driver license and Homes cards, the owner's license on a vehicle
  const M = window.MDT;
  if (!M) return;
  const { $, $$, call, toast, modal, pill, empty, can, RO, HOOK, busy, said, date, ago } = M;
  const PST = { valid: ['Valid', 'on'], suspended: ['Suspended', 'bad'], revoked: ['Revoked', 'bad'], expired: ['Expired', 'warn'], none: ['No license', ''] };
  const ACT = { issue: 'Issued', class: 'Class added', renew: 'Renewed', replace: 'New card', suspend: 'Suspended', revoke: 'Revoked', reinstate: 'Reinstated', points: 'Points' };

  function dlForm(p, kind, dl, after) {
    const T = { issue: ['Issue a driver license', 'Issue', false], suspend: ['Suspend the driver license', 'Suspend', true], revoke: ['Revoke the driver license', 'Revoke', true],
      reinstate: ['Reinstate the driver license', 'Reinstate', false], points: ['Add or take away points', 'Save', false] }[kind];
    const have = String((dl.license && dl.license.classes) || '');
    const defs = dl.classDefs || [];
    modal(`<div class="m-title">${T[0]}</div><div class="hint mb">${esc(p.name)} · they are told in game and by text.</div>
      ${kind === 'issue' ? `<div class="field"><label>Classes</label><div class="seg" id="dl-cls">${defs.map((c) => `<button data-c="${esc(c.key)}" class="${have.includes(c.key) ? 'on' : ''}" ${have.includes(c.key) ? 'disabled' : ''} title="${esc(c.desc)}">${esc(c.key)} · ${esc(c.desc.split(',')[0])}</button>`).join('')}</div><div class="hint">No fee and no test from the MDT. A new card goes to their pockets when they are on the server.</div></div>` : ''}
      ${kind === 'suspend' ? '<div class="field"><label>For how many days <span class="hint">(0 = until reinstated)</span></label><input id="dl-days" type="number" min="0" max="365" value="7"></div>' : ''}
      ${kind === 'points' ? '<div class="field"><label>Points <span class="hint">(negative takes points away)</span></label><input id="dl-pts" type="number" min="-50" max="50" value="2"></div>' : ''}
      <div class="field"><label>${kind === 'issue' ? 'Note <span class="hint">(optional)</span>' : 'Reason'}</label><textarea id="dl-why" maxlength="200" placeholder="${kind === 'issue' ? 'Road test passed…' : kind === 'reinstate' ? 'Why it is valid again' : 'Shown on their record'}"></textarea></div>
      <div class="row end"><button class="btn ghost" data-x>Cancel</button><button class="btn ${T[2] ? 'danger' : 'accent'}" id="dl-go" data-primary>${T[1]}</button></div>`, (cardEl, closeIt) => {
      $$('#dl-cls [data-c]', cardEl).forEach((b) => b.onclick = () => b.classList.toggle('on'));
      $('#dl-go', cardEl).onclick = (e) => busy(e.currentTarget, async () => {
        const d = { charId: p.charId, act: kind, reason: $('#dl-why', cardEl).value };
        if (kind === 'issue') d.classes = $$('#dl-cls [data-c].on:not([disabled])', cardEl).map((b) => b.dataset.c);
        if (kind === 'suspend') d.days = +$('#dl-days', cardEl).value || 0;
        if (kind === 'points') d.points = +$('#dl-pts', cardEl).value || 0;
        const r = await call('dlAct', d);
        if (said(r, { issue: 'Driver license issued', suspend: 'License suspended', revoke: 'License revoked', reinstate: 'License reinstated', points: 'Points saved' }[kind])) { closeIt(); if (after) after(); }
      });
    });
  }

  function licenseCard(p, dl) {
    const L = dl.license, st = PST[dl.status] || [dl.status, ''], pts = dl.points || { total: 0, items: [] };
    const max = Math.max(1, pts.suspendAt || 12), manage = dl.canManage && !RO();
    const acts = manage ? [
      `<button class="btn small ghost" data-dl="issue">${L ? '+ Class' : '+ Issue license'}</button>`,
      L && dl.status !== 'suspended' && dl.status !== 'revoked' ? '<button class="btn small ghost" data-dl="suspend">Suspend</button>' : '',
      L && dl.status !== 'revoked' ? '<button class="btn small ghost" data-dl="revoke">Revoke</button>' : '',
      L && (dl.status === 'suspended' || dl.status === 'revoked') ? '<button class="btn small accent" data-dl="reinstate">Reinstate</button>' : '',
      '<button class="btn small ghost" data-dl="points">± Points</button>'].join('') : '';
    const cv = dl.card ? Object.assign({}, dl.card, { photo: p.mugshot || p.portrait || null, addr: dl.addr || dl.card.addr }) : null;
    return `<div class="card span2c dl-card" id="pp-dl"><div class="card-head"><div class="card-title">Driver license ${pill(st[0], st[1])}</div><div class="row">${acts}</div></div>
      ${L ? `<div class="dl-grid"><div class="dl-mini" title="As printed now">${cv ? card(cv) : ''}</div>
        <div class="dl-facts"><div class="facts"><span><i>Number</i><b class="mono">${esc(L.number)}</b></span><span><i>Classes</i>${esc(classText(L.classes))}</span>
          <span><i>Issued</i>${date(L.issuedAt)}</span><span><i>Expires</i>${date(L.expiresAt)}</span></div>
          ${dl.status === 'suspended' || dl.status === 'revoked' ? `<div class="tr-info bad mt">⚠ ${esc(st[0])}${L.suspendedUntil ? ' until ' + date(L.suspendedUntil) : dl.status === 'suspended' ? ' until reinstated' : ''}${L.reason ? ' · ' + esc(L.reason) : ''}${L.by ? ' · ' + esc(L.by) : ''}</div>` : ''}
          <div class="dl-pts"><div class="l">Points · last ${pts.window || 30} days<b>${pts.total} / ${max}</b></div><div class="slv-bar"><i style="width:${Math.min(100, pts.total / max * 100)}%"></i></div></div>
          ${(pts.items || []).length ? `<div class="dl-list">${pts.items.slice(0, 8).map((x) => `<div class="li"><span class="pill ${x.pts > 0 ? 'warn' : 'on'}">${x.pts > 0 ? '+' : ''}${x.pts}</span><div class="li-main"><b>${esc(x.what || '')}</b><span class="hint">${esc(x.ref || '')} · ${date(x.at)}</span></div></div>`).join('')}</div>` : '<div class="hint mt">No points.</div>'}
        </div></div>
        ${(dl.log || []).length ? `<details class="dl-log"><summary>History (${dl.log.length})</summary>${dl.log.map((x) => `<div class="li"><span class="pill ${x.action === 'suspend' || x.action === 'revoke' ? 'bad' : x.action === 'reinstate' || x.action === 'issue' ? 'on' : ''}">${esc(ACT[x.action] || x.action)}</span><div class="li-main"><b>${esc(x.note || '')}</b><span class="hint">${esc(x.byName || '')} · ${date(x.at)}</span></div></div>`).join('')}</details>` : ''}`
      : `${empty('No San Andreas driver license on record. They get one at the County Clerk window.', '🪪')}${pts.total ? `<div class="hint">Points on file: ${pts.total}</div>` : ''}`}</div>`;
  }

  function homesCard(p, dl) {
    const P2 = dl.properties || { owned: [], keys: [] };
    const manage = dl.canManage && !RO();
    const row = (v, own) => {
      const a = { pid: v.id, x: v.x, y: v.y, z: v.z };
      const prim = own && v.id === P2.primaryId;
      return `<div class="li" data-home="${v.id}"><span class="pill ${prim ? 'on' : own ? '' : 'off'}">${prim ? '★ Primary' : own ? 'Owner' : 'Key'}</span><div class="li-main"><b>${esc(v.label || v.name || 'Property #' + v.id)}</b><span class="hint" data-street="${v.id}">${v.building ? esc(v.building) + ' · ' : ''}…</span></div>
        ${v.x != null ? `<button class="btn small ghost" data-gps="${v.x},${v.y}">GPS</button>` : ''}${manage && own && !prim ? `<button class="btn small ghost" data-prim="${v.id}">Make primary</button>` : ''}</div>`;
    };
    let body;
    if (!P2.available) body = empty('Housing is not running (whip_core properties): no addresses.', '⌂');
    else if (!P2.owned.length && !P2.keys.length) body = empty('Owns no property: their license reads NO FIXED ADDRESS.', '⌂');
    else body = P2.owned.map((v) => row(v, true)).join('') + P2.keys.map((v) => row(v, false)).join('');
    return `<div class="card" id="pp-homes"><div class="card-head"><div class="card-title">Address &amp; homes</div>${dl.addr ? '<span class="hint">primary = the address on their license</span>' : ''}</div>${body}</div>`;
  }

  const prevPerson = HOOK.person;
  HOOK.person = (box, p, reload) => {
    if (prevPerson) prevPerson(box, p, reload);
    const dl = p.dl;
    if (!dl || !dl.enabled || $('#pp-dl', box)) return;
    const grid = $('.cols2', box);
    if (!grid) return;
    grid.insertAdjacentHTML('afterbegin', licenseCard(p, dl) + homesCard(p, dl));
    const tags = $('.prof-main .res-tags', box);
    if (tags) tags.insertAdjacentHTML('beforeend', dl.status === 'valid' ? pill('DL ' + (dl.license ? dl.license.classes : ''), 'on') : pill(dl.status === 'none' ? 'No driver license' : 'DL ' + (PST[dl.status] || [dl.status])[0], dl.status === 'none' ? '' : (dl.status === 'expired' ? 'warn' : 'bad')));
    drawBars(box);
    $$('[data-dl]', box).forEach((b) => b.onclick = () => dlForm({ charId: p.charId, name: p.name }, b.dataset.dl, dl, reload));
    $$('[data-gps]', box).forEach((b) => b.onclick = () => { const [x, y] = b.dataset.gps.split(',').map(Number); M.post('waypoint', { x, y }).then(() => toast('Marked on your GPS', 'ok')); });
    $$('[data-prim]', box).forEach((b) => b.onclick = () => busy(b, async () => { if (said(await call('dlAct', { charId: p.charId, act: 'residence', propertyId: +b.dataset.prim }), 'Primary home changed')) reload(); }));
    // street names from the game
    const P2 = dl.properties || { owned: [], keys: [] };
    const all = P2.owned.concat(P2.keys).map((v) => ({ pid: v.id, x: v.x, y: v.y, z: v.z, building: v.building }));
    nameStreets(all.concat(dl.addr ? [dl.addr] : []), () => {
      if (!box.isConnected) return;
      all.forEach((a) => { const el = $(`[data-street="${a.pid}"]`, box); if (el) el.textContent = [a.building, [a.street, a.zone].filter(Boolean).join(', ')].filter(Boolean).join(' · ') || 'Unknown street'; });
      const mini = $('.dl-mini', box);
      if (mini && dl.card) { mini.innerHTML = card(Object.assign({}, dl.card, { photo: p.mugshot || p.portrait || null, addr: dl.addr || dl.card.addr })); }
    });
  };

  const prevVehicle = HOOK.vehicle;
  HOOK.vehicle = (box, x, reload) => {
    if (prevVehicle) prevVehicle(box, x, reload);
    const b = x.ownerDl;
    if (!b) return;
    const tags = $('.res-tags', box);
    const st = PST[b.status] || [b.status, ''];
    if (tags) tags.insertAdjacentHTML('afterbegin', pill(b.status === 'none' ? 'Owner: no driver license' : 'Owner driver license: ' + st[0].toUpperCase(), b.status === 'valid' ? 'on' : b.status === 'none' || b.status === 'expired' ? 'warn' : 'bad'));
  };
})();
