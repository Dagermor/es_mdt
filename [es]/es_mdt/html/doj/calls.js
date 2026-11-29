// es_mdt 2.7.0: Calls on the DOJ tablet. A dispatcher can send a call to the DOJ (Dispatch center: Who gets it → DOJ); DOJ
// members on duty get the call card in game and see the call here: answer an assignment (Accept / Decline), attach and set
// the GPS, add notes, close it. These are the MDT's own callbacks ('mdt:<name>' in client/main.lua); the server decides.
(function () {
  'use strict';
  const D = window.DOJ; if (!D) return;
  const { S, $, $$, esc, call, post, toast, said, busy, ago, pill, empty, loading, views, rerender, modal, RO } = D;
  const PRI = { 1: ['P1', 'bad'], 2: ['P2', 'warn'], 3: ['P3', ''] };
  const C = { sel: null };
  const priPill = (p) => { const x = PRI[p] || PRI[2]; return `<span class="pill ${x[1]} cl-pri">${x[0]}</span>`; };

  views.calls = async (h, arg, alive) => {
    const r = await call('mdt:calls', { status: 'active' });
    if (!alive()) return;
    const list = (r.ok && r.data.calls) || [];
    const outs = (r.ok && r.data.outcomes) || [];
    if (C.sel && !list.some((c) => c.id === C.sel)) C.sel = null;
    if (!C.sel && list.length) C.sel = (list.find((c) => c.assignedMe) || list[0]).id;
    h.innerHTML = `<div class="v-head"><div><div class="v-title">Calls</div><div class="v-sub">Calls dispatch sent to the DOJ. On duty you get the call card in game too.${S.me && !S.me.onDuty && !S.me.staff ? ' <b>Go on duty to take a call.</b>' : ''}</div></div></div>
      ${!r.ok ? empty(r.why, '⚠') : !list.length ? empty('No calls for the DOJ right now', '☎') : `<div class="cl-split"><div class="cl-list">${list.map((c) => `<div class="card cl-item click${c.id === C.sel ? ' sel' : ''} p${c.priority}" data-cl="${c.id}">
          <div class="row gap-s">${priPill(c.priority)}<b>#${c.id} ${esc(c.title)}</b>${c.assignedMe ? pill('📻 Assigned to you', 'gold') : ''}<span class="spacer"></span><span class="hint">${ago(c.createdAt)}</span></div>
          ${c.message ? `<div class="hint cl-msg">${esc(c.message)}</div>` : ''}
          <div class="row gap-s"><span class="hint">📍 ${esc(c.street || 'On the map')}</span><span class="spacer"></span>${(c.units || []).length ? c.units.map((u) => pill(u.callsign || u.name.split(' ')[0])).join('') : pill('No one yet', 'warn')}</div></div>`).join('')}</div>
        <div class="cl-detail" id="cl-detail">${loading()}</div></div>`}`;
    $$('[data-cl]', h).forEach((el) => el.onclick = () => { C.sel = +el.dataset.cl; $$('[data-cl]', h).forEach((x) => x.classList.toggle('sel', x === el)); detail(outs); });
    if (C.sel) detail(outs);
  };

  async function detail(outs) {
    const box = $('#cl-detail'); if (!box) return;
    const id = C.sel;
    const r = await call('mdt:call', { id });
    if (!$('#cl-detail') || C.sel !== id) return;
    if (!r.ok) { box.innerHTML = empty(r.why, '⚠'); return; }
    const c = r.data, active = c.status === 'active', ro = RO() || !(S.me && (S.me.onDuty || S.me.staff));
    const a = c.assignedMe;
    box.innerHTML = `<div class="card cl-head p${c.priority}">
        <div class="row gap-s">${priPill(c.priority)}<span class="hint">${ago(c.createdAt)}</span><span class="spacer"></span>${active ? pill('Active', 'on') : pill('Closed', 'off')}</div>
        <div class="v-title cl-title">#${c.id} ${esc(c.title)}</div>
        ${a && active ? `<div class="cl-asg"><span>📻</span><div><b>Assignment from dispatch</b><div class="hint">${esc(a.by || 'Dispatch')} wants you on this call${a.note ? ' · “' + esc(a.note) + '”' : ''} · <span class="cl-left" data-left="${a.left || 0}">${a.left || 0}s</span> to answer</div></div>
          <button class="btn gold" id="cl-yes" ${ro ? 'disabled' : ''}>✓ Accept + GPS</button><button class="btn ghost" id="cl-no" ${ro ? 'disabled' : ''}>Decline</button></div>` : ''}
        ${c.message ? `<div class="narr">“${esc(c.message)}”</div>` : ''}
        <dl class="kv"><dt>Location</dt><dd>${esc(c.street || '—')}</dd><dt>Caller</dt><dd>${esc(c.callerName || '—')}</dd><dt>Phone</dt><dd>${esc(c.callerPhone || '—')}</dd>${c.details && c.details.via ? `<dt>Came in by</dt><dd>${esc(c.details.via)}</dd>` : ''}</dl>
        <div class="row gap-s mt">${c.x != null ? '<button class="btn" id="cl-gps">⌖ Waypoint</button>' : ''}
          ${active && !ro && !a ? (c.attached ? '<button class="btn ghost" id="cl-detach">Leave the call</button>' : '<button class="btn gold" id="cl-attach">＋ Take the call &amp; route</button>') : ''}
          <span class="spacer"></span>${active && c.canClose && !ro ? '<button class="btn danger" id="cl-close">Close call</button>' : ''}</div></div>
      <div class="cols2 mt"><div class="card"><div class="card-title">On this call</div>${(c.units || []).length ? c.units.map((u) => `<div class="row gap-s cl-u"><b>${esc(u.callsign || '')}</b><span>${esc(u.name)}</span><span class="hint">${esc(u.deptShort || '')}</span></div>`).join('') : '<div class="hint">Nobody yet</div>'}</div>
        <div class="card"><div class="card-title">Notes</div><div class="cl-tl">${(c.notesList || []).slice().reverse().slice(0, 10).map((n) => `<div><b>${esc(n.by)}:</b> ${esc(n.note)} <span class="hint">${ago(n.createdAt)}</span></div>`).join('') || '<div class="hint">No notes yet</div>'}</div>
          ${active && !ro ? '<div class="row gap-s mt"><input type="text" id="cl-note" maxlength="500" placeholder="Add a note… (Enter)"><button class="btn small" id="cl-note-go">Add</button></div>' : ''}</div></div>`;
    const again = () => rerender();
    const yes = $('#cl-yes'), no = $('#cl-no');
    if (yes) yes.onclick = () => busy(yes, async () => { if (said(await call('mdt:assignReply', { id, accept: true, route: true }), 'Accepted · GPS set')) again(); });
    if (no) no.onclick = () => busy(no, async () => { if (said(await call('mdt:assignReply', { id, accept: false }), 'Declined · dispatch was told')) again(); });
    if ($('#cl-gps')) $('#cl-gps').onclick = () => post('waypoint', { x: c.x, y: c.y }).then(() => toast('Waypoint set', 'ok'));
    if ($('#cl-attach')) $('#cl-attach').onclick = (e) => busy(e.currentTarget, async () => { if (said(await call('mdt:callAttach', { id, route: true }), 'On the call · GPS set')) again(); });
    if ($('#cl-detach')) $('#cl-detach').onclick = (e) => busy(e.currentTarget, async () => { if (said(await call('mdt:callDetach', { id }), 'Left the call')) again(); });
    const addNote = () => { const inp = $('#cl-note'); const t = inp.value.trim(); if (!t) return; call('mdt:callNote', { id, note: t }).then((x) => { if (said(x, 'Note added')) detail(outs); }); };
    if ($('#cl-note-go')) { $('#cl-note-go').onclick = addNote; $('#cl-note').onkeydown = (e) => { if (e.key === 'Enter') { e.preventDefault(); addNote(); } }; }
    if ($('#cl-close')) $('#cl-close').onclick = () => {
      const list = (outs || []).map((o) => (typeof o === 'string' ? { label: o } : o)).filter((o) => o && o.label);
      let pick = null;
      modal(`<div class="m-title"><span class="m-ico">☎</span>Close call #${c.id}</div><p class="m-text">How did it end?</p>
        <div class="choice" id="cl-oc">${list.map((o) => `<button type="button" data-o="${esc(o.label)}"><b>${esc(o.icon ? o.icon + ' ' : '')}${esc(o.label)}</b></button>`).join('')}</div>
        <div class="field mt"><label>Note <span class="hint">· optional unless the outcome asks for one</span></label><input type="text" id="cl-cn" maxlength="500"></div>
        <div class="row end"><button class="btn ghost" data-x>Cancel</button><button class="btn danger" id="cl-cgo">Close call</button></div>`, (card, closeIt) => {
        $$('[data-o]', card).forEach((b) => b.onclick = () => { pick = b.dataset.o; $$('[data-o]', card).forEach((x) => x.classList.toggle('on', x === b)); });
        $('#cl-cgo', card).onclick = (e) => busy(e.currentTarget, async () => {
          if (!pick) return toast('Pick how it ended', 'err');
          if (said(await call('mdt:callClose', { id, outcome: pick, note: $('#cl-cn', card).value }), 'Call closed')) { closeIt(); again(); }
        });
      });
    };
  }
  setInterval(() => $$('.cl-left').forEach((t) => { const n = Math.max(0, (+t.dataset.left || 0) - 1); t.dataset.left = n; t.textContent = n + 's'; }), 1000);
})();
