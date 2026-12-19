// Event Monitor: live view of the SecureEvent call log kept by bs_core.
(() => {
  'use strict';
  const ui = () => window.BSConfigUI;
  const E = (v) => ui().esc(String(v ?? ''));
  const T = (k, fb, vars) => ui().T('cfg.em.' + k, fb, vars);
  const rpc = (action, payload) => ui().rpc('ext', 'bs_core', action, payload);

  const REFRESH_MS = 2000;
  let main = null, timer = null, busy = false;
  const filter = { event: '', player: '', refusals: false, live: true };

  const reasons = {
    not_loaded: 'No character loaded',
    dead: 'Dead or downed',
    rate: 'Too fast (rate limit)',
    far: 'Too far away',
    permission: 'No permission',
  };

  function reasonText(row) {
    const r = row.reason;
    if (!r) return '';
    if (row.kind === 'error') return String(r);
    if (reasons[r]) return T('r.' + r, reasons[r]);
    let m = /^param:(\d+):(\w+)$/.exec(r);
    if (m) return T('r.param', 'Argument {n} is not a valid {type}', { n: m[1], type: m[2] });
    m = /^handler:(.*)$/.exec(r);
    if (m) return T('r.handler', 'Handler: {why}', { why: m[1] });
    return String(r);
  }

  function badge(row) {
    if (row.kind === 'ok') return `<span class="badge live">${E(T('ok', 'ok'))}</span>`;
    if (row.kind === 'error') return `<span class="badge pen">${E(T('error', 'error'))}</span>`;
    return `<span class="badge mod">${E(T('refused', 'refused'))}</span>`;
  }

  function stop() { if (timer) { clearInterval(timer); timer = null; } }

  // The page is gone once another rail entry replaced it or the console closed.
  function alive() {
    const app = document.getElementById('app');
    return !!main && main.isConnected && !!main.querySelector('#emRows') && app && !app.classList.contains('hidden');
  }

  function drawRows(data) {
    const body = main.querySelector('#emRows'), info = main.querySelector('#emInfo');
    if (!body || !info) return;
    const t = data.totals || {};
    info.textContent = T('summary', '{shown} of {matched} matching rows. Since start: {calls} calls, {refused} refused, {errors} errors. Log holds {size} rows.',
      { shown: data.rows.length, matched: data.matched, calls: t.calls || 0, refused: t.refused || 0, errors: t.errors || 0, size: data.size });
    if (!data.monitor) {
      body.innerHTML = `<tr><td colspan="6" class="empty">${E(T('off', 'The call log is switched off (Config.Secure.monitor in bs_core/config/config_secure.lua).'))}</td></tr>`;
      return;
    }
    if (!data.rows.length) {
      body.innerHTML = `<tr><td colspan="6" class="empty">${E(T('none', 'Nothing recorded yet.'))}</td></tr>`;
      return;
    }
    body.innerHTML = data.rows.map((x) => `<tr>
      <td>${E(new Date(x.at * 1000).toLocaleTimeString())}</td>
      <td class="k">${E(x.event)}<div class="shint" style="margin:0">${E(x.resource)}</div></td>
      <td>${E(x.name)} <span style="color:var(--ash2)">#${E(x.src)}</span></td>
      <td>${badge(x)}${x.count > 1 ? ` <span class="mm">x${E(x.count)}</span>` : ''}</td>
      <td class="k">${E(reasonText(x))}</td>
      <td>${E(x.ms)}</td>
    </tr>`).join('');
  }

  async function load(action) {
    if (busy || !alive()) return;
    busy = true;
    let r;
    try {
      r = await rpc(action || 'events.get', { event: filter.event, player: filter.player, refusals: filter.refusals });
    } finally { busy = false; }
    if (!alive()) return;
    if (!r || !r.ok) { ui().toast((r && r.error) || T('fail', 'The event log is unavailable.'), true); return; }
    drawRows(r.data);
  }

  function schedule() {
    stop();
    if (!filter.live) return;
    timer = setInterval(() => { if (!alive()) return stop(); load(); }, REFRESH_MS);
  }

  function draw() {
    main.innerHTML = `<h2 class="cat">${E(T('title', 'Event monitor'))}</h2>
      <p class="shint">${E(T('hint', 'Every call to a protected server event: who sent it, whether it was let through, why not, and how long the handler took. Repeated refusals from one player are folded into one row.'))}</p>
      <section class="card"><h4>${E(T('filters', 'Filters'))}</h4>
        <div class="ctl" style="padding:12px 14px;flex-wrap:wrap">
          <input id="emEvent" type="text" style="width:220px" maxlength="64" placeholder="${E(T('f_event', 'Event or resource'))}" value="${E(filter.event)}">
          <input id="emPlayer" type="text" style="width:180px" maxlength="64" placeholder="${E(T('f_player', 'Player name or id'))}" value="${E(filter.player)}">
          <div class="tog${filter.refusals ? ' on' : ''}" data-em="refusals"></div><span class="mm">${E(T('f_refusals', 'Refusals and errors only'))}</span>
          <div class="tog${filter.live ? ' on' : ''}" data-em="live"></div><span class="mm">${E(T('f_live', 'Live'))}</span>
          <button class="btn" data-em="refresh">${E(T('refresh', 'Refresh'))}</button>
          <button class="btn danger" data-em="clear">${E(T('clear', 'Clear log'))}</button>
        </div></section>
      <section class="card"><h4>${E(T('calls', 'Calls'))}</h4>
        <div style="overflow-x:auto"><table class="audit"><thead><tr>
          <th>${E(T('c_time', 'Time'))}</th><th>${E(T('c_event', 'Event'))}</th><th>${E(T('c_player', 'Player'))}</th>
          <th>${E(T('c_result', 'Result'))}</th><th>${E(T('c_reason', 'Reason'))}</th><th>${E(T('c_ms', 'ms'))}</th>
        </tr></thead><tbody id="emRows"><tr><td colspan="6" class="empty">${E(ui().T('cfg.loading', 'Loading...'))}</td></tr></tbody></table></div>
        <p class="shint" id="emInfo" style="padding:10px 14px;margin:0"></p></section>`;
  }

  document.addEventListener('input', (e) => {
    if (!main || !main.contains(e.target)) return;
    if (e.target.id === 'emEvent') filter.event = e.target.value.trim();
    else if (e.target.id === 'emPlayer') filter.player = e.target.value.trim();
    else return;
    load();
  });

  document.addEventListener('click', async (e) => {
    const b = e.target.closest('[data-em]');
    if (!b || !main || !main.contains(b)) return;
    const what = b.dataset.em;
    if (what === 'refusals' || what === 'live') {
      filter[what] = !filter[what];
      b.classList.toggle('on', filter[what]);
      if (what === 'live') schedule();
      return load();
    }
    if (what === 'refresh') return load();
    if (what === 'clear') {
      if (await ui().confirmBox(T('clear', 'Clear log'), T('clear_q', 'Empty the event log and reset its counters?'))) load('events.clear');
    }
  });

  async function render(m) {
    main = m;
    draw();
    await load();
    schedule();
  }

  window.BSConfigExt = (window.BSConfigExt || []).concat([{ id: '_ext_events', get label() { return T('title', 'Event monitor'); }, render }]);
})();
