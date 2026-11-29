// es_mdt 2.6.0: the license counter (2.6.1: run by the San Andreas County Clerk: the whip_jobs "County clerk window" or an older "DMV desk" spot, or Config.Licenses.desks). A new license or class
// (with the written test when the class asks for one), renew, a new card, the address (a home they own, picked from a list).
// The card on the left is a live preview of what they get. Controller: every choice is a button (html/pad.js rings them).
(function () {
  'use strict';
  const E = window.EsLicense; if (!E) return;
  const { esc, card, ST, d8, cap } = E;
  const res = (() => { try { return GetParentResourceName(); } catch (e) { return 'es_mdt'; } })();
  const post = (name, body) => fetch(`https://${res}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json; charset=UTF-8' }, body: JSON.stringify(body || {}) })
    .then((r) => r.json()).catch(() => ({ ok: false, why: 'The game did not answer' }));
  const money = (n) => '$' + Number(n || 0).toLocaleString('en-US');
  let D = null;   // { root, s (state), tab, pick:Set, pid, method, test, msg }

  function tabsFor(s) {
    const t = [];
    if (!s.license) t.push(['new', 'New license']);
    else {
      if (s.status !== 'revoked' && s.status !== 'suspended') t.push(['class', 'Add a class']);
      t.push(['renew', 'Renew']);
      t.push(['replace', 'New card']);
      t.push(['address', 'Address']);
    }
    return t;
  }
  function preview() {
    const s = D.s, c = Object.assign({}, s.card || {});
    if (D.tab === 'new' || D.tab === 'class') {
      const have = String((s.license && s.license.classes) || '');
      const keys = (s.classes || []).map((x) => x.key).filter((k) => have.includes(k) || D.pick.has(k));
      c.classes = keys.join('') || '—';
    }
    const prop = ((s.properties && s.properties.owned) || []).find((p) => p.id === D.pid);
    c.addr = prop ? { pid: prop.id, name: prop.name, label: prop.label, building: prop.building, x: prop.x, y: prop.y, z: prop.z } : (D.tab === 'renew' && s.card ? s.card.addr : null);
    if (!s.license) { c.number = 'S•••••••'; c.dd = 'PRINTED AT THE DESK'; }
    if (D.tab !== 'renew' && D.tab !== 'replace' && D.tab !== 'address') c.status = s.license ? s.card.status : 'valid';
    else if (D.tab === 'renew' || D.tab === 'replace' || D.tab === 'address') c.status = s.status === 'expired' && D.tab === 'renew' ? 'valid' : (s.card.status === 'replaced' ? 'valid' : s.card.status);
    if (D.tab === 'renew') { const t = new Date(Date.now() + (s.validDays || 90) * 86400000); c.exp = d8(t / 1000); c.iss = d8(Date.now() / 1000); }
    return c;
  }
  function feeNow() {
    const s = D.s;
    if (D.tab === 'new' || D.tab === 'class') return (s.classes || []).filter((c) => D.pick.has(c.key)).reduce((a, c) => a + c.fee, 0);
    if (D.tab === 'renew') return s.renewFee || 0;
    return s.replaceFee || 0;
  }
  function needsTest() { return D.s.test && !D.s.testPassed && (D.tab === 'new' || D.tab === 'class') && (D.s.classes || []).some((c) => D.pick.has(c.key) && c.test); }

  function body() {
    const s = D.s, have = String((s.license && s.license.classes) || '');
    if (D.tab === 'new' || D.tab === 'class') {
      return `<div class="dmv-h4">Pick the class${D.tab === 'new' ? 'es' : ''} you want</div><div class="dmv-cls">${(s.classes || []).map((c) => {
        const own = have.includes(c.key), need = c.requires && !have.includes(c.requires) && !D.pick.has(c.requires);
        return `<button class="dmv-c${own ? ' own' : ''}${D.pick.has(c.key) ? ' on' : ''}" data-cls="${esc(c.key)}" ${own || need ? 'disabled' : ''}>
          <b>${esc(c.key)}</b><div><strong>${esc(c.label)}</strong><span>${esc(c.desc)}</span><em>${own ? 'You have it' : need ? 'Needs class ' + esc(c.requires) + ' first' : money(c.fee) + (c.test ? ' · written test' : '')}</em></div></button>`; }).join('')}</div>
        ${needsTest() ? `<div class="dmv-note">A written test comes first: ${s.testQ || 5} questions about the roads of San Andreas.</div>` : (s.testPassed ? '<div class="dmv-note ok">✓ Written test passed</div>' : '')}
        ${addrPick(false)}`;
    }
    if (D.tab === 'renew') return `<div class="dmv-h4">Renew your license</div><div class="dmv-note${s.canRenew ? '' : ' bad'}">${s.canRenew ? `A new card, good for ${s.validDays} days from today.` : `It expires on ${d8(s.license.expiresAt)}. You can renew in the last ${s.renewDays} days before that.`}</div>${addrPick(false)}`;
    if (D.tab === 'replace') return `<div class="dmv-h4">A new card</div><div class="dmv-note">Lost or damaged? A new card with the same number and dates. Your old card stops working.</div>${addrPick(false)}`;
    return `<div class="dmv-h4">The address on your card</div><div class="dmv-note">Your address is a home you own. Pick one: you get a new card with it.</div>${addrPick(true)}`;
  }
  function addrPick(big) {
    const P = D.s.properties || { owned: [] };
    if (!P.available) return '<div class="dmv-h4">Address</div><div class="dmv-note">The city has no property records right now: the card reads NO FIXED ADDRESS.</div>';
    if (!P.owned.length) return '<div class="dmv-h4">Address</div><div class="dmv-note">You own no property, so your card reads <b>NO FIXED ADDRESS</b>. Buy or rent a home, then come back for a new card.</div>';
    return `<div class="dmv-h4">Address ${big ? '' : '<span>(a home you own)</span>'}</div><div class="dmv-homes">${P.owned.map((p) => `<button class="dmv-home${p.id === D.pid ? ' on' : ''}" data-pid="${p.id}"><i>${p.id === D.pid ? '●' : '○'}</i><div><b>${esc(p.label || p.name)}</b><span data-st="${p.id}">${esc(p.building || '')}${p.street ? ' · ' + esc(p.street) + ', ' + esc(p.zone || '') : ''}</span></div>${p.id === P.primaryId ? '<em>on file</em>' : ''}</button>`).join('')}</div>`;
  }
  function payBar() {
    const s = D.s, fee = feeNow();
    const can = D.tab === 'renew' ? s.canRenew : (D.tab === 'new' || D.tab === 'class') ? D.pick.size > 0 : true;
    const label = needsTest() ? 'Take the written test' : (D.tab === 'address' ? 'Print the new card' : D.tab === 'renew' ? 'Renew' : D.tab === 'replace' ? 'Print a new card' : 'Pay and print');
    return `<div class="dmv-pay"><div class="dmv-total"><span>Total</span><b>${money(fee)}</b></div>
      <div class="dmv-meth">${(s.methods || ['cash', 'bank']).map((m) => `<button data-m="${m}" class="${D.method === m ? 'on' : ''}">${m === 'bank' ? '▤ Bank' : '$ Cash'}</button>`).join('')}</div>
      <button class="dmv-go" data-go ${can ? '' : 'disabled'}>${esc(label)}</button></div>`;
  }
  function draw() {
    if (!D) return;
    const s = D.s, st = ST[s.status] || ['', ''];
    const tabs = tabsFor(s);
    if (!tabs.find((t) => t[0] === D.tab)) D.tab = tabs[0][0];
    const pts = s.points || { total: 0 }, max = Math.max(1, pts.suspendAt || 12);
    D.root.innerHTML = `<div class="dmv-in"><div class="dmv-left"><div class="dmv-cardwrap">${card(preview())}</div>
        <div class="dmv-cap">${s.license ? 'Preview of your card' : 'Preview: your number is given when it is printed'}</div></div>
      <div class="dmv-side"><div class="slv-h"><div class="slv-ico">SA</div><div><div class="slv-t">County Clerk · Driver licenses</div><div class="slv-s">${esc(s.desk || 'Driver licenses')} · ${esc(s.name || '')}</div></div><button class="dmv-x" data-close title="Close">✕</button></div>
        <div class="dmv-status"><span class="slv-pill ${st[1]}"><i></i>${esc(st[0])}</span>
          ${s.license ? `<span>${esc(s.license.number)} · class ${esc(s.license.classes)} · expires ${d8(s.license.expiresAt)}</span>` : '<span>No license on record yet</span>'}</div>
        ${s.status === 'suspended' ? `<div class="slv-why"><b>Suspended</b>${s.license.reason ? ': ' + esc(s.license.reason) : ''}.${s.license.suspendedUntil ? ' Valid again on <b>' + d8(s.license.suspendedUntil) + '</b>.' : ''} You can still get a new card.</div>` : ''}
        ${s.status === 'revoked' ? `<div class="slv-why"><b>Revoked</b>${s.license.reason ? ': ' + esc(s.license.reason) : ''}. Only a court or the police can give it back.</div>` : ''}
        ${s.license ? `<div class="slv-pts"><div class="l">Points · last ${pts.window || 30} days<b>${pts.total} / ${max}</b></div><div class="slv-bar"><i style="width:${Math.min(100, pts.total / max * 100)}%"></i></div></div>` : ''}
        <div class="dmv-tabs">${tabs.map(([k, l]) => `<button data-tab="${k}" class="${D.tab === k ? 'on' : ''}">${l}</button>`).join('')}</div>
        <div class="dmv-body">${body()}</div>
        ${payBar()}
        <div class="dmv-msg ${D.msgKind || ''}">${esc(D.msg || '')}</div>
        <div class="dmv-foot">${esc(s.permitLabel || 'Firearm permit')}: <b>${esc(String(s.permit || 'none').toUpperCase())}</b>${s.permit === 'active' ? '' : ' · apply at a police front desk'}</div></div></div>`;
    wire();
    const homes = ((s.properties && s.properties.owned) || []).map((p) => ({ pid: p.id, x: p.x, y: p.y, z: p.z }));
    const pv = preview();
    E.nameStreets(homes.concat(pv.addr ? [pv.addr] : []), () => {
      if (!D) return;
      ((s.properties && s.properties.owned) || []).forEach((p) => { const a = homes.find((h) => h.pid === p.id); if (a) { p.street = a.street; p.zone = a.zone; } });
      const el = D.root.querySelector('.dmv-cardwrap'); if (el) el.innerHTML = card(preview());
      ((s.properties && s.properties.owned) || []).forEach((p) => { const sp = D.root.querySelector(`[data-st="${p.id}"]`); if (sp) sp.textContent = [p.building, [p.street, p.zone].filter(Boolean).join(', ')].filter(Boolean).join(' · '); });
    });
  }
  function wire() {
    const R = D.root;
    R.querySelectorAll('[data-tab]').forEach((b) => b.onclick = () => { D.tab = b.dataset.tab; D.pick.clear(); D.msg = ''; draw(); });
    R.querySelectorAll('[data-cls]').forEach((b) => b.onclick = () => { const k = b.dataset.cls; if (D.pick.has(k)) { D.pick.delete(k); (D.s.classes || []).forEach((c) => { if (c.requires === k) D.pick.delete(c.key); }); } else D.pick.add(k); draw(); });
    R.querySelectorAll('[data-pid]').forEach((b) => b.onclick = () => { D.pid = +b.dataset.pid; draw(); });
    R.querySelectorAll('[data-m]').forEach((b) => b.onclick = () => { D.method = b.dataset.m; draw(); });
    const go = R.querySelector('[data-go]'); if (go) go.onclick = () => submit();
    const x = R.querySelector('[data-close]'); if (x) x.onclick = () => post('dmvClose');
  }
  async function submit() {
    if (D.busy) return;
    if (needsTest()) return testStart();
    D.busy = true; D.msg = 'One moment…'; D.msgKind = ''; draw();
    const action = D.tab;
    const r = await post('dmv', { name: 'dmvBuy', data: { action, classes: Array.from(D.pick), method: D.method, propertyId: D.pid || undefined } });
    if (!D) return;
    D.busy = false;
    if (r && r.ok) {
      const done = r.data.done || {};
      D.s = r.data; D.pick.clear();
      D.msg = `Done: ${done.fee ? money(done.fee) + ' paid by ' + done.method + '. ' : ''}Your new card is ${done.ground ? 'on the floor (your pockets are full)' : 'in your pockets'}.`; D.msgKind = 'ok';
      D.tab = tabsFor(D.s)[0][0];
    } else { D.msg = (r && r.why) || 'That did not work'; D.msgKind = 'bad'; }
    draw();
  }

  // ---------------------------------------------------------------- the written test
  async function testStart() {
    D.busy = true; D.msg = 'Getting the test…'; draw();
    const r = await post('dmv', { name: 'dmvTest', data: {} });
    if (!D) return;
    D.busy = false;
    if (!r || !r.ok) { D.msg = (r && r.why) || 'No test right now'; D.msgKind = 'bad'; draw(); return; }
    D.test = { q: r.data.questions, pass: r.data.pass, i: 0, ans: [] };
    testDraw();
  }
  function testDraw() {
    const T = D.test, q = T.q[T.i];
    D.root.innerHTML = `<div class="dmv-test"><div class="slv-h"><div class="slv-ico">SA</div><div><div class="slv-t">Written test</div><div class="slv-s">Question ${T.i + 1} of ${T.q.length} · ${T.pass} right to pass</div></div><button class="dmv-x" data-close>✕</button></div>
      <div class="dmv-prog">${T.q.map((_, i) => `<i class="${i < T.i ? 'done' : i === T.i ? 'now' : ''}"></i>`).join('')}</div>
      <div class="dmv-q">${esc(q.q)}</div><div class="dmv-ans">${q.a.map((a, i) => `<button data-ans="${i + 1}"><b>${'ABC'[i] || i + 1}</b>${esc(a)}</button>`).join('')}</div></div>`;
    D.root.querySelectorAll('[data-ans]').forEach((b) => b.onclick = () => testAnswer(+b.dataset.ans));
    D.root.querySelector('[data-close]').onclick = () => { D.test = null; draw(); };
  }
  async function testAnswer(n) {
    const T = D.test;
    T.ans.push(n);
    if (T.i + 1 < T.q.length) { T.i += 1; testDraw(); return; }
    const r = await post('dmv', { name: 'dmvTestAnswer', data: { answers: T.ans } });
    if (!D) return;
    D.test = null;
    if (r && r.ok && r.data.passed) { D.s.testPassed = true; D.msg = `Passed: ${r.data.right} of ${r.data.of}. Now pay for your license.`; D.msgKind = 'ok'; }
    else if (r && r.ok) { D.msg = `Not passed: ${r.data.right} of ${r.data.of} (${r.data.pass} needed). Read up and try again.`; D.msgKind = 'bad'; }
    else { D.msg = (r && r.why) || 'The test could not be marked'; D.msgKind = 'bad'; }
    draw();
  }

  function open(d) {
    close();
    const root = document.createElement('div');
    root.className = 'dmv slv';
    document.body.appendChild(root);
    const s = d.state || {};
    D = { root, s, tab: null, pick: new Set(), pid: (s.properties && s.properties.primaryId) || null, method: (s.methods || ['cash'])[0], msg: '' };
    draw();
    window.ESPadPage = { tabs: ['.dmv-tabs button'], keys: [['Esc', 'Close']] };
  }
  function close() { if (D) { D.root.remove(); D = null; delete window.ESPadPage; } }
  window.addEventListener('message', (e) => {
    const m = e.data || {};
    if (m.action === 'dmvOpen') open(m.data || {});
    else if (m.action === 'dmvClose') close();
  });
  document.addEventListener('keydown', (e) => {
    if (!D || e.key !== 'Escape') return;
    e.preventDefault();
    if (D.test) { D.test = null; draw(); } else post('dmvClose');
  });
  window.EsDmv = { open, close };
})();
