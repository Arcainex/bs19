// bs_building NUI: build menus (wheel, bar, catalogue), placement hint, keypad, inspect, generator, pour game, vending, staff panel.
const RES = (typeof GetParentResourceName === 'function') ? GetParentResourceName() : 'bs_building';
const $ = (id) => document.getElementById(id);
const post = (name, body) => fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}) }).then(r => r.json()).catch(() => ({}));
const tr = (k, v, fb) => (typeof t === 'function' ? t(k, Object.assign({ fallback: fb !== undefined ? fb : k }, v || {})) : (fb || k));
const esc = (s) => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const show = (id, on) => $(id).classList.toggle('hidden', !on);
const visible = (id) => !$(id).classList.contains('hidden');
const BUILD_ICONS = {
    pageNext: 'M4 12h16M13 5l7 7-7 7',
    house: 'M3 11 12 4l9 7v10H3V11zm6 10v-7h6v7',
    door: 'M5 3h14v18H5V3zm3 0v18m7-9h1',
    shield: 'M12 2 20 5v6c0 5-3 8-8 11-5-3-8-6-8-11V5l8-3z',
    box: 'M3 7 12 3l9 4v11l-9 4-9-4V7zm0 0 9 4 9-4m-9 4v11',
    power: 'M13 2 5 13h6l-1 9 9-12h-6V2z',
    bed: 'M3 18V7m0 8h18v3H3zm2-3V7h6v5m2 0V9h7v3m1 6v3M3 18v3',
    wrench: 'M15 3a5 5 0 0 0-4 8L3 19l2 2 8-8a5 5 0 0 0 6-6l-3 3-3-1-1-3 3-3z',
    flag: 'M5 22V3m0 1c6-3 8 3 15 0v11c-7 3-9-3-15 0',
    // One per kind of piece, same 24x24 line style (Building.PlaceMath.PieceIcon picks the name).
    foundation: 'M3 13l4-4h10l4 4v7H3v-7zm0 0h18M7 13v7m5-7v7m5-7v7',
    floor: 'M2 16l5-7h15l-5 7H2zm5.5 0 5-7m-.5 7 5-7',
    wall: 'M4 4h16v16H4V4zm0 5h16M4 14.5h16M10 4v5m4 0v5.5m-4 0V20',
    window: 'M4 4h16v16H4V4zm4 4h8v7H8V8zm4 0v7m-4-3.5h8',
    doorway: 'M3 4h18v16h-6v-10H9v10H3V4z',
    doorframe: 'M6 21V4h12v17M3.5 21h5m7 0h5M6 7h12',
    gate: 'M3 4v17M21 4v17M3 7h18v11H3V7zm0 0 18 11M12 7v11',
    roof: 'M2 13l10-9 10 9-2 2-8-7-8 7zM5 15v5h14v-5M9 20v-6h6v6M16 7V4h3v6',
    stairs: 'M3 20h4v-4h4v-4h4V8h4V4h2M3 20h18',
    walkway: 'M2 9h20v4H2V9zm4 0v4m4-4v4m4-4v4m4-4v4M4 13v7m16-7v7',
    ladder: 'M7 2v20M17 2v20M7 6h10M7 10h10M7 14h10M7 18h10',
    pillar: 'M7 3h10M7 21h10M9 3v18m6-18v18',
    fence: 'M5 21V7l2-3 2 3v14m6 0V7l2-3 2 3v14M3 10h18M3 17h18',
    barricade: 'M5 10v11m14-11v11M2 21h6m8 0h6M2 4h20v7H2zM3 11l5-7m1 7 5-7m1 7 5-7M5 16h14',
    spikes: 'M2 19l2.5-8 2.5 8 2.5-8 2.5 8 2.5-8 2.5 8 2.5-8 2.5 8M1 19h22',
    tower: 'M6 21l2-11h8l2 11M5 10h14M7 10V5h10v5m-8 5h6',
    scaffold: 'M4 3v18m8-18v18m8-18v18M4 8h16M4 15h16M4 8l8 7m0-7 8 7',
    storage: 'M3 8h18v12H3V8zm-1-4h20v4H2V4zm8 8h4',
    crate: 'M3 5h18v15H3V5zm0 0 18 15M21 5 3 20',
    shelf: 'M4 3v18m16-18v18M4 8h16M4 14h16M4 20h16M7 8V5.5h4V8m3 6v-3h3v3',
    vending: 'M5 2h14v20H5V2zm3 3h8v8H8V5zm0 11h4m3 0v2',
    generator: 'M3 8h18v11H3V8zm3 11v2m12-2v2M13.5 10.5 10 14h4l-3.5 3.5',
    light: 'M9 18h6m-5 3h4M12 3a6 6 0 0 0-4 10.5V16h8v-2.5A6 6 0 0 0 12 3z',
    floodlight: 'M4 3h16v9H4zM8 6v3m4-3v3m4-3v3M2 9v3l4 3h12l4-3V9M12 15v6m-5 0 5-4 5 4',
    pylon: 'M12 2v20M5 6h14M7 10h10M8 22l4-12 4 12',
    junction: 'M6 3h12v14H6V3zm7 3-3 5h4l-3 5m-2 4h6m-3-3v3',
    sleepbag: 'M4 5h16v14H4V5zm0 5h16M8 5v5',
    tent: 'M2 20 9 5l7 15H2zM9 5h7l6 15h-6M6 20l3-7 3 7M7 2l2 3 2-3M1 21l1-1m20 0 1 1',
    chair: 'M7 3v18m0-8h10v8M7 9h6',
    table: 'M3 8h18M3 11h18M5 11v9m14-9v9',
    couch: 'M4 10V7q0-3 3-3h10q3 0 3 3v3M12 5v8M2 12a2 2 0 0 1 4 0v2h12v-2a2 2 0 0 1 4 0v6H2zM5 18v3m14-3v3',
    campfire: 'M3 21l18-5M3 16l18 5M12 2c1 5-5 5-3 9L6 9c-2 8 14 8 12-1l-2 2c1-3-1-6-4-8zM11 14l1-3 2 3',
    water: 'M12 3s6 7 6 11a6 6 0 0 1-12 0c0-4 6-11 6-11z',
    lock: 'M6 11h12v10H6V11zm2 0V7a4 4 0 0 1 8 0v4m-4 4v2',
    workbench: 'M3 11h18M5 11v9m14-9v9M8 11V7h5v4m2-7 3 3-2 2-3-3 2-2z',
    plate: 'M3 5h18v14H3V5zm3 3h.01M18 8h.01M6 16h.01M18 16h.01',
    pipe: 'M9 2v13a3 3 0 0 0 6 0V2',
};
const buildIcon = (name, cls = '') => `<svg class="${cls}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${BUILD_ICONS[name] || BUILD_ICONS.house}"/></svg>`;
const categoryIcon = (cats, id) => (cats || []).find(c => c.id === id)?.icon || 'house';
const piecePreview = (id) => /^bs_k_[a-z0-9_]+$/.test(id) ? `previews/${id}.webp` : null;

function costHtml(costs, free) {
    if (free) return `<li><span>${esc(tr('ui.free_build', null, 'Free build (admin)'))}</span><b></b></li>`;
    return (costs || []).map(c => `<li class="${c.have < c.need ? 'short' : ''}"><span>${esc(c.label)}</span><b>${c.have}/${c.need}</b></li>`).join('');
}
function tierChip(el, label) {
    el.textContent = label || '';
    el.classList.toggle('hidden', !label);
}

// ---------------------------------------------------------------- wheel
const W = { data: null, cats: [], cat: null };
const NS = 'http://www.w3.org/2000/svg';

function arc(r0, r1, a0, a1) {
    const p = (r, a) => [Math.cos(a) * r, Math.sin(a) * r];
    const big = a1 - a0 > Math.PI ? 1 : 0;
    const [x0, y0] = p(r1, a0), [x1, y1] = p(r1, a1), [x2, y2] = p(r0, a1), [x3, y3] = p(r0, a0);
    return `M${x0},${y0} A${r1},${r1} 0 ${big} 1 ${x1},${y1} L${x2},${y2} A${r0},${r0} 0 ${big} 0 ${x3},${y3} Z`;
}

function hub(title, blurb, costs, foot, tier, free) {
    $('hubTitle').textContent = title || '';
    $('hubBlurb').textContent = blurb || '';
    $('hubCost').innerHTML = costs ? costHtml(costs, free) : '';
    $('hubFoot').textContent = foot || '';
    tierChip($('hubTier'), tier);
}

function baseFoot(d) {
    d = d || W.data;
    if (!d) return '';
    const parts = [tr('ui.pieces', { n: d.built, max: d.max }, `${d.built}/${d.max} pieces`)];
    if (d.mode === 'claim') {
        if (!d.hasFlag) parts.push(tr('ui.no_flag', null, 'no flag yet'));
        else if (!d.inClaim) parts.push(tr('ui.outside', null, 'outside your claim'));
    }
    if (d.raids) parts.push(d.raidOpen ? tr('ui.raid_open', null, 'RAID OPEN') : tr('ui.raid_at', { w: d.raidWindow }, `raids ${d.raidWindow}`));
    return parts.join(' - ');
}

// A label in at most two lines of about `max` characters, split on spaces.
function wrapLabel(text, max) {
    const words = String(text || '').split(/\s+/).filter(Boolean);
    const lines = [];
    for (const w of words) {
        const cur = lines[lines.length - 1];
        if (cur !== undefined && (cur + ' ' + w).length <= max) lines[lines.length - 1] = cur + ' ' + w;
        else lines.push(w);
    }
    if (lines.length > 2) lines.splice(1, lines.length - 1, lines.slice(1).join(' '));
    return lines.map(l => (l.length > max + 1 ? l.slice(0, max) + '.' : l));
}

// Ring in SVG units (viewBox -310..310): segments from r0 to r1. Each segment holds an upright stack at its
// middle: icon, the name in one or two lines, a small line under it. Sizes follow the room a segment has
// (its arc, at most its depth), so 6 or 16 pieces both read.
const RING = { r0: 150, r1: 300, mid: 226 };
function drawRing(items, onPick, onHover) {
    const svg = $('ring');
    svg.innerHTML = '';
    const n = Math.max(items.length, 1);
    const step = (Math.PI * 2) / n;
    const room = Math.min(step * RING.mid, 138);                       // usable width in a segment
    const fs = Math.max(12, Math.min(17, room / 7.2));                 // font size
    const max = Math.max(6, Math.floor((room - 6) / (fs * 0.64)));     // characters per line
    const iconPx = Math.max(28, Math.min(42, room * 0.34));
    items.forEach((it, i) => {
        const a0 = -Math.PI / 2 - step / 2 + i * step + 0.01, a1 = a0 + step - 0.02;
        const mid = (a0 + a1) / 2;
        const at = (r) => [Math.cos(mid) * r, Math.sin(mid) * r];
        const g = document.createElementNS(NS, 'g');
        g.setAttribute('class', 'seg' + (it.poor ? ' poor' : ''));
        const path = document.createElementNS(NS, 'path');
        path.setAttribute('class', 'bg');
        path.setAttribute('d', arc(RING.r0, RING.r1, a0, a1));
        g.appendChild(path);
        const iconName = it.icon && BUILD_ICONS[it.icon] ? it.icon : (it.catIcon || 'house');
        const lines = wrapLabel(it.label, max);
        const subFs = Math.max(11, fs - 3);
        const lineH = fs * 1.12;
        const height = iconPx + 6 + lines.length * lineH + (it.sub ? subFs + 5 : 0);
        const [cx, cy] = at(RING.mid);
        let y = cy - height / 2;
        const ico = document.createElementNS(NS, 'path');
        ico.setAttribute('class', 'seg-icon');
        ico.setAttribute('d', BUILD_ICONS[iconName] || BUILD_ICONS.house);
        const k = iconPx / 24;
        ico.setAttribute('transform', `translate(${cx - 12 * k} ${y}) scale(${k})`);
        ico.setAttribute('stroke-width', (2.2 / k).toFixed(2));
        g.appendChild(ico);
        y += iconPx + 6 + lineH / 2;
        lines.forEach((line) => {
            const tx = document.createElementNS(NS, 'text');
            tx.setAttribute('x', cx);
            tx.setAttribute('y', y);
            tx.setAttribute('font-size', fs);
            tx.textContent = line;
            g.appendChild(tx);
            y += lineH;
        });
        if (it.sub) {
            const s = document.createElementNS(NS, 'text');
            s.setAttribute('class', 'sub');
            s.setAttribute('x', cx); s.setAttribute('y', y - lineH / 2 + 5 + subFs / 2);
            s.setAttribute('font-size', subFs);
            s.textContent = it.sub;
            g.appendChild(s);
        }
        const title = document.createElementNS(NS, 'title');
        title.textContent = it.label;
        g.appendChild(title);
        g.addEventListener('mouseenter', () => onHover(it));
        g.addEventListener('click', () => onPick(it));
        svg.appendChild(g);
    });
}

function showCats() {
    W.cat = null;
    const items = W.cats.map(c => {
        const list = W.data.pieces.filter(p => p.cat === c.id);
        return { id: c.id, icon: c.icon, label: tr('cat.' + c.id, null, c.id), sub: `${list.length}`, list };
    }).filter(c => c.list.length > 0);
    drawRing(items, (c) => showPieces(c.id), (c) => hub(c.label, tr('cat.' + c.id + '.d', null, ''), null, baseFoot()));
    hub(tr('ui.build', null, 'Build'), tr('ui.pick_cat', null, 'Pick a category'), null, baseFoot());
}

function pieceNote(p) {
    if (p.construction ? p.construction === 'direct' : W.data && W.data.instant) return p.snap ? tr('ui.note_snap', null, 'Snaps to your other pieces. Pays on place.') : tr('ui.note_free', null, 'Place it anywhere. Pays on place.');
    return tr('ui.frame_note', null, 'Places a frame. Deposit, then hammer.');
}

function showPieces(cat, page = 0) {
    W.cat = cat;
    const free = W.data.freeBuild;
    const catIcon = categoryIcon(W.cats, cat);
    const items = W.data.pieces.filter(p => p.cat === cat).map(p => Object.assign({}, p, { catIcon, poor: (p.construction !== 'blueprint' && !p.afford) || !!p.blocked, sub: p.blocked ? tr('ui.blocked', null, 'blocked') : (p.tierLabel || (p.afford ? '' : tr('ui.short', null, 'short'))) }));
    // Cap the wheel at eight slices. The last slice cycles through pages.
    const pages = items.length > 8 ? Math.ceil(items.length / 7) : 1;
    const visibleItems = pages === 1 ? items : items.slice(page * 7, page * 7 + 7);
    const next = { icon: 'pageNext', label: (page + 1) + ' / ' + pages };
    if (pages > 1) visibleItems.push(next);
    drawRing(visibleItems, (p) => {
        if (p === next) return showPieces(cat, (page + 1) % pages);
        if (p.blocked) { hub(p.label, p.blocked, p.costs, '', p.tierLabel, free); return; } post('wheelPick', { id: p.id }); closeWheel(); },
        (p) => p === next
            ? hub(tr('cat.' + cat, null, cat), next.label, null, baseFoot())
            : hub(p.label, p.blocked || p.blurb, p.costs, pieceNote(p), p.tierLabel, free));
    hub(tr('cat.' + cat, null, cat), tr('ui.pick_piece', null, 'Pick a piece'), null, baseFoot());
}

function closeWheel() { show('wheel', false); }

document.addEventListener('contextmenu', (e) => {
    e.preventDefault();
    if (visible('wheel')) {
        if (W.cat) showCats(); else { closeWheel(); post('wheelClose'); }
    }
});

// ---------------------------------------------------------------- bottom bar (no focus, the game sends the arrows)
const B = { data: null, cats: [], cat: null, idx: 1 };
function barCats(data) {
    return (B.catsCfg || []).map(c => ({ id: c.id, list: data.pieces.filter(p => p.cat === c.id) })).filter(c => c.list.length > 0);
}
function barRender() {
    const d = B.data;
    if (!d) return;
    B.cats = barCats(d);
    const cat = B.cats.find(c => c.id === B.cat) || B.cats[0];
    if (!cat) return;
    $('barCats').innerHTML = B.cats.map(c => `<span class="${c.id === cat.id ? 'on' : ''}">${buildIcon(categoryIcon(B.catsCfg, c.id))}${esc(tr('cat.' + c.id, null, c.id))}</span>`).join('');
    const sel = Math.max(1, Math.min(B.idx, cat.list.length));
    $('barItems').innerHTML = cat.list.map((p, i) => `<div class="bi${i + 1 === sel ? ' on' : ''}${((p.construction !== 'blueprint' && !p.afford) || p.blocked) ? ' poor' : ''}">
        <div class="bi-name">${esc(p.label)}</div><div class="bi-detail">${i + 1} / ${cat.list.length} · ${p.construction === 'blueprint' ? esc(tr('ui.mode_plan', null, 'Material plan')) : esc(tr('ui.mode_direct', null, 'Direct placement'))}</div>${p.blurb ? `<p class="bi-detail">${esc(p.blurb)}</p>` : ''}
        ${p.tierLabel ? `<div class="tier-chip">${esc(p.tierLabel)}</div>` : ''}
        <ul class="cost">${p.blocked ? `<li class="short"><span>${esc(p.blocked)}</span><b></b></li>` : costHtml(p.costs, d.freeBuild)}</ul></div>`).join('');
    const on = $('barItems').querySelector('.bi.on');
    if (on) on.scrollIntoView({ block: 'nearest', inline: 'center' });
}

// ---------------------------------------------------------------- catalogue
const C = { data: null, cats: [], tab: 'all', sel: null, results: [] };
function catRender() {
    const d = C.data;
    if (!d) return;
    const q = ($('catSearch').value || '').trim().toLowerCase();
    const present = C.cats.filter(c => d.pieces.some(p => p.cat === c.id));
    $('catTabs').innerHTML = [`<span data-tab="all" class="${C.tab === 'all' ? 'on' : ''}">${esc(tr('ui.all', null, 'All'))}</span>`]
        .concat(present.map(c => `<span data-tab="${c.id}" class="${C.tab === c.id ? 'on' : ''}">${buildIcon(c.icon)}${esc(tr('cat.' + c.id, null, c.id))}</span>`)).join('');
    $('catTabs').querySelectorAll('[data-tab]').forEach(el => el.onclick = () => { C.tab = el.dataset.tab; catRender(); });
    const list = d.pieces.filter(p => (C.tab === 'all' || p.cat === C.tab) && (!q || (p.label + ' ' + (p.blurb || '') + ' ' + tr('cat.' + p.cat, null, p.cat)).toLowerCase().includes(q)));
    C.results = list;
    if (C.sel && !list.some(p => p.id === C.sel)) { C.sel = null; show('catInfo', false); }
    $('catCount').textContent = baseFoot(d);
    $('catList').innerHTML = list.map(p => `<div class="ci${C.sel === p.id ? ' on' : ''}${((p.construction !== 'blueprint' && !p.afford) || p.blocked) ? ' poor' : ''}" data-id="${esc(p.id)}">
        <div class="ci-top">${piecePreview(p.id) ? `<img class="ci-thumb" src="${piecePreview(p.id)}" alt="" loading="lazy">` : buildIcon(p.icon || categoryIcon(C.cats, p.cat), 'ci-icon')}<b>${esc(p.label)}</b>${p.tierLabel ? `<span class="tier-chip">${esc(p.tierLabel)}</span>` : ''}</div>
        <div class="ci-cost">${(p.costs || []).map(c => `<span class="${c.have < c.need && !d.freeBuild ? 'short' : ''}">${esc(c.label)} ${c.have}/${c.need}</span>`).join('')}</div></div>`).join('')
        || `<p class="muted" style="padding:14px">${esc(tr('ui.no_match', null, 'Nothing matches.'))}</p>`;
    $('catList').querySelectorAll('.ci').forEach(el => {
        el.onmouseenter = () => catSelect(el.dataset.id, false);
        el.onclick = () => catSelect(el.dataset.id, true);
        el.ondblclick = () => catPlace(el.dataset.id);
    });
}
function catSelect(id, sticky) {
    const p = C.data.pieces.find(x => x.id === id);
    if (!p) return;
    if (sticky) { C.sel = id; $('catList').querySelectorAll('.ci').forEach(el => el.classList.toggle('on', el.dataset.id === id)); }
    else if (C.sel && C.sel !== id) return;
    post('catHover', { id });
    show('catInfo', true);
    $('ciCat').textContent = tr('cat.' + p.cat, null, p.cat).toUpperCase();
    $('ciName').textContent = p.label;
    const preview = piecePreview(p.id);
    $('ciPreview').innerHTML = preview ? `<img src="${preview}" alt="${esc(p.label)}">` : buildIcon(p.icon || categoryIcon(C.cats, p.cat));
    show('ciPreview', true);
    $('ciTier').innerHTML = (p.tiers || []).map(t => `<span class="tier-chip${t.id === p.tier ? '' : ' dim'}" title="${esc(t.name)}">${esc(t.label)}</span>`).join(p.tiers && p.tiers.length > 1 ? '<i>&rsaquo;</i>' : '');
    $('ciBlurb').textContent = p.blocked || p.blurb || '';
    $('ciHp').textContent = p.hp || '-';
    $('ciCost').innerHTML = costHtml(p.costs, C.data.freeBuild);
    $('ciNote').textContent = pieceNote(p);
    $('ciPlace').disabled = !!p.blocked;
    $('ciPlace').onclick = () => catPlace(id);
}
function catPlace(id) {
    const p = C.data && C.data.pieces.find(x => x.id === id);
    if (!p || p.blocked) return;
    show('cat', false);
    post('catPick', { id });
}
$('catSearch').addEventListener('input', () => catRender());
$('catClose').onclick = () => { show('cat', false); post('menuClose'); };
document.addEventListener('keydown', (e) => {
    if (!visible('cat') || !C.results.length) return;
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault();
        const current = C.results.findIndex(p => p.id === C.sel);
        const step = e.key === 'ArrowDown' ? 1 : -1;
        const next = current < 0 ? 0 : (current + step + C.results.length) % C.results.length;
        catSelect(C.results[next].id, true);
        $('catList').querySelector('.ci.on')?.scrollIntoView({ block: 'nearest' });
    } else if (e.key === 'Enter' && C.sel) {
        e.preventDefault();
        catPlace(C.sel);
    }
});

// ---------------------------------------------------------------- keypad
let code = '';
function kpShow() { $('kpDisplay').textContent = (code + '____').slice(0, 4).replace(/\d/g, '*'); }
function kpDone(v) { show('keypad', false); post('keypad', { code: v }); }
(function buildKeys() {
    const g = $('kpGrid');
    [1, 2, 3, 4, 5, 6, 7, 8, 9, '', 0, '<'].forEach(k => {
        const b = document.createElement('button');
        b.textContent = k;
        if (k === '') { b.style.visibility = 'hidden'; }
        b.addEventListener('click', () => {
            if (k === '<') code = code.slice(0, -1);
            else if (code.length < 4) code += String(k);
            kpShow();
        });
        g.appendChild(b);
    });
    $('kpClear').onclick = () => { code = ''; kpShow(); };
    $('kpCancel').onclick = () => kpDone(false);
    $('kpOk').onclick = () => kpDone(code);
})();

// ---------------------------------------------------------------- hint
function key(k, label) { return `<span><b>${k}</b> <i>${esc(label)}</i></span>`; }
function hintRender(s) {
    if (!s) { show('hint', false); return; }
    show('hint', true);
    $('hintTitle').textContent = s.label;
    tierChip($('hintTier'), s.tier);
    const state = s.state || (s.valid ? 'ok' : 'blocked');
    $('hintState').textContent = s.valid ? (s.snapped ? tr('ui.snapped', null, 'Snapped - good spot') : tr('ui.ok_here', null, 'Good spot')) : (s.reason || '');
    $('hintState').classList.toggle('bad', state === 'blocked');
    $('hintState').classList.toggle('wait', state === 'pending');
    $('hint').dataset.state = state;
    // What it costs against what you carry, before the click. A frame takes nothing now, so its gaps are amber, not red.
    const frame = s.pay === 'frame';
    const list = s.costs || [];
    const short = s.free ? 0 : list.filter(c => c.have < c.need).length;
    const payBits = [];
    if (s.pay) payBits.push(frame ? tr('ui.pay_frame', null, 'Frame now, finish with these') : tr('ui.pay_place', null, 'Paid on place'));
    if (s.pool) payBits.push(tr('ui.pay_pool', { m: s.pool }, `bag + storage ${s.pool} m`));
    $('hintPayText').textContent = payBits.join(' · ');
    const sum = $('hintPaySum');
    sum.textContent = list.length && !s.free ? (short ? tr('ui.pay_short', { n: short }, `${short} short`) : tr('ui.pay_ready', null, 'All on hand')) : '';
    sum.className = 'pay-sum' + (short ? (frame ? ' later' : ' bad') : ' good');
    show('hintPay', payBits.length > 0 || sum.textContent !== '');
    $('hintCost').innerHTML = costHtml(s.costs, s.free);
    $('hintCost').classList.toggle('later', frame);
    const on = s.snap ? tr('ui.on', null, 'ON') : tr('ui.off', null, 'OFF');
    const rot = tr('ui.k_rotate', null, 'rotate') + (s.step ? ` ${s.step}°` : '');
    const keys = [key('LMB', tr('ui.k_place', null, 'place')), key('WHEEL', rot)];
    if (s.snaps) keys.push(key('SHIFT', `${tr('ui.k_snap', null, 'snap')} ${on}`));
    else keys.push(key('SHIFT', `${tr('ui.k_surface', null, 'surface')} ${on}`));
    // height and nudge work whenever the piece is not sitting on a snap point (wood kit pieces placed freely too)
    if (!s.snapped) {
        keys.push(key('PGUP/PGDN', `${tr('ui.k_height', null, 'height')} ${s.lift > 0 ? '+' : ''}${s.lift}cm`));
        keys.push(key(s.bar ? 'NUM 4/6/8/5' : '&larr;&rarr;&uarr;&darr;', tr('ui.k_nudge', null, 'nudge')));
        keys.push(key('ALT', tr('ui.k_fine', null, 'fine')));
        keys.push(key('R', tr('ui.k_reset', null, 'reset')));
    }
    keys.push(key('RMB', tr('ui.k_cancel', null, 'cancel')));
    $('hintKeys').innerHTML = keys.join('');
    $('hint').classList.toggle('raised', !!s.bar);
}

// ---------------------------------------------------------------- inspect
let inspectTimer = null;
function inspect(m) {
    const p = m.piece;
    $('inTitle').textContent = m.label;
    tierChip($('inTier'), m.tierLabel);
    $('inBar').style.width = Math.max(0, Math.min(100, (p.hp / p.mhp) * 100)) + '%';
    let body = `<div>${tr('ui.health', null, 'Health')}: <b>${p.hp}/${p.mhp}</b></div>`;
    if (!p.b) {
        body += `<div>${tr('ui.frame', null, 'Frame - needs materials and a hammer')}</div>`;
        (m.costs || []).forEach(c => { body += `<div>${esc(tr('item.' + c.item, null, c.item))}: <b>${(p.dep && p.dep[c.item]) || 0}/${c.amount}</b></div>`; });
    }
    if (p.lm === 'faction') body += `<div>${tr('ui.lock_faction', null, 'Faction lock')}</div>`;
    else if (p.lm === 'none') body += `<div>${tr('ui.lock_none', null, 'Unlocked')}</div>`;
    else if (p.lk) body += `<div>${tr('ui.locked', null, 'Code locked')}</div>`;
    if (p.fuel !== undefined && p.fuel !== null) body += `<div>${tr('ui.fuel', null, 'Fuel')}: <b>${Math.floor(p.fuel)}</b> ${p.on ? tr('ui.running', null, '(running)') : ''}</div>`;
    const pw = m.power;
    if (pw && pw.gen) body += `<div>${tr('ui.load', null, 'Load')}: <b>${pw.used}/${pw.out}</b></div>`;
    if (pw && pw.need !== undefined) body += `<div>${tr('ui.power', null, 'Power')}: <b class="${pw.pw ? 'ok' : 'no'}">${pw.pw ? tr('ui.powered', null, 'powered') : tr('ui.no_power', null, 'no power')}</b>${pw.lit ? '' : ' (' + tr('ui.switched_off', null, 'switched off') + ')'}</div>`;
    if (pw && pw.node) body += `<div>${tr('ui.power', null, 'Power')}: <b class="${pw.pw ? 'ok' : 'no'}">${pw.pw ? tr('ui.powered', null, 'powered') : tr('ui.no_power', null, 'no power')}</b> - ${tr('ui.wires', { n: pw.wires }, pw.wires + ' wires')}</div>`;
    if (m.water) body += `<div>${tr('ui.water', null, 'Water')}: <b>${Math.floor(m.water)}</b></div>`;
    if (p.ab) {
        const h = Math.max(0, Math.round((p.ab - Date.now() / 1000) / 3600));
        body += `<div style="color:var(--danger)">${tr('ui.abandoned', { h }, `Abandoned - gone in ${h} h`)}</div>`;
    } else if (p.decay) body += `<div style="color:var(--danger)">${tr('ui.decaying', null, 'Decaying - nobody has visited')}</div>`;
    $('inBody').innerHTML = body;
    show('inspect', true);
    clearTimeout(inspectTimer);
    inspectTimer = setTimeout(() => show('inspect', false), 7000);
}

// ---------------------------------------------------------------- generator
const G = { data: null };
function genMsg(text, ok) { $('gnMsg').textContent = text || ''; $('gnMsg').classList.toggle('ok', !!ok); }
function genRender() {
    const d = G.data;
    $('gnTitle').textContent = d.label;
    const st = d.running ? tr('ui.gen_running', null, 'RUNNING') : (d.mode === 'battery' ? tr('ui.gen_battery', null, 'ON BATTERY') : tr('ui.gen_stopped', null, 'STOPPED'));
    $('gnState').textContent = st;
    $('gnState').classList.toggle('good', !!d.running);
    $('gnFuelTxt').textContent = `${d.fuel}/${d.tank}`;
    $('gnFuel').style.width = Math.min(100, d.fuel / Math.max(1, d.tank) * 100) + '%';
    $('gnBurn').textContent = tr('ui.gen_burn', { n: d.fuelHour, out: d.output }, `Burns up to ${d.fuelHour}/h, gives ${d.output} power`);
    $('gnLoadTxt').textContent = `${d.used}/${d.out}`;
    $('gnLoad').style.width = (d.out > 0 ? Math.min(100, d.used / d.out * 100) : 0) + '%';
    $('gnMode').textContent = d.mode === 'battery' ? tr('ui.gen_on_bat', null, 'Engine off, batteries carry the load') : (d.out === 0 ? tr('ui.gen_no_out', null, 'Nothing is getting power') : '');
    const slots = [];
    // jerrycan slot
    slots.push(`<div class="gs${d.res > 0 ? ' full' : ''}"><div class="gs-ico">&#9981;</div><div class="gs-name">${esc(tr('ui.gen_can', null, 'Jerrycan'))}</div>
        <div class="gs-val">${d.res}/${d.resCap}</div>
        <div class="gs-btns"><button data-a="reserve" ${d.held > 0 && d.res < d.resCap ? '' : 'disabled'}>${esc(tr('ui.gen_store', null, 'STORE'))}</button>
        <button data-a="reserveTake" ${d.res > 0 ? '' : 'disabled'}>${esc(tr('ui.gen_take', null, 'TAKE'))}</button></div>
        <div class="gs-note">${esc(tr('ui.gen_auto', null, 'Tops the tank up by itself'))}</div></div>`);
    (d.bats || []).forEach((b, i) => {
        if (b) slots.push(`<div class="gs full"><div class="gs-ico">&#128267;</div><div class="gs-name">${esc(tr('ui.gen_bat', null, 'Battery'))}</div>
            <div class="gs-val">${b.charge}%</div><div class="gs-btns"><button data-a="batOut" data-s="${i + 1}">${esc(tr('ui.gen_take', null, 'TAKE'))}</button></div></div>`);
        else slots.push(`<div class="gs"><div class="gs-ico dim">&#128267;</div><div class="gs-name">${esc(tr('ui.gen_bat_empty', null, 'Empty slot'))}</div>
            <div class="gs-val">-</div><div class="gs-btns"><button data-a="batIn" ${d.batteries > 0 ? '' : 'disabled'}>${esc(tr('ui.gen_insert', null, 'INSERT'))}</button></div></div>`);
    });
    $('gnSlots').innerHTML = slots.join('');
    $('gnSlots').querySelectorAll('[data-a]').forEach(b => b.onclick = async () => genApply(await post('genAct', { action: b.dataset.a, slot: Number(b.dataset.s) || null })));
    $('gnToggle').textContent = d.on ? tr('ui.gen_stop', null, 'STOP') : tr('ui.gen_start', null, 'START');
    $('gnToggle').classList.toggle('bad', !!d.on);
    $('gnToggle').classList.toggle('go', !d.on);
    $('gnRefuel').disabled = d.held <= 0 || d.fuel >= d.tank;
}
function genApply(r) {
    if (r && r.ok) { G.data = r; genRender(); genMsg(''); }
    else genMsg((r && r.error) || tr('build.err.failed', null, 'That did not work.'));
}
$('gnToggle').onclick = async () => genApply(await post('genAct', { action: 'toggle' }));
$('gnRefuel').onclick = () => { show('gen', false); post('genRefuel'); };
$('gnClose').onclick = () => { show('gen', false); post('genClose'); };

// ---------------------------------------------------------------- pour game
const PG = { on: false, round: 0, rounds: 4, scores: [], pos: 0, dir: 1, speed: 0.9, zone: [40, 60], raf: 0, last: 0 };
function pourZone() {
    const w = 22 - PG.round * 3;
    const a = 10 + Math.random() * (80 - w);
    PG.zone = [a, a + w];
    $('pourZone').style.left = a + '%';
    $('pourZone').style.width = w + '%';
}
function pourDots() {
    $('pourDots').innerHTML = Array.from({ length: PG.rounds }, (_, i) => {
        const s = PG.scores[i];
        return `<span class="${s === undefined ? '' : (s > 0.6 ? 'good' : (s > 0 ? 'meh' : 'bad'))}"></span>`;
    }).join('');
}
function pourTick(ts) {
    if (!PG.on) return;
    const dt = PG.last ? Math.min(50, ts - PG.last) : 16;
    PG.last = ts;
    PG.pos += PG.dir * PG.speed * dt / 10;
    if (PG.pos >= 100) { PG.pos = 100; PG.dir = -1; }
    if (PG.pos <= 0) { PG.pos = 0; PG.dir = 1; }
    $('pourNeedle').style.left = PG.pos + '%';
    PG.raf = requestAnimationFrame(pourTick);
}
function pourHit() {
    if (!PG.on) return;
    const [a, b] = PG.zone;
    const mid = (a + b) / 2, half = (b - a) / 2;
    const s = PG.pos >= a && PG.pos <= b ? Math.max(0.35, 1 - Math.abs(PG.pos - mid) / half * 0.65) : 0;
    PG.scores.push(s);
    PG.round++;
    pourDots();
    try { const snd = splash.cloneNode(); snd.volume = s > 0 ? 0.35 : 0.2; snd.play(); } catch (e) {}
    if (PG.round >= PG.rounds) return pourEnd();
    PG.speed += 0.25;
    pourZone();
}
function pourEnd() {
    PG.on = false;
    cancelAnimationFrame(PG.raf);
    const score = PG.scores.length ? PG.scores.reduce((x, y) => x + y, 0) / PG.rounds : 0;
    setTimeout(() => { show('pour', false); post('pourDone', { score }); }, 350);
}
function pourStart(rounds) {
    Object.assign(PG, { on: true, round: 0, rounds: rounds || 4, scores: [], pos: 0, dir: 1, speed: 0.9, last: 0 });
    pourZone(); pourDots();
    show('pour', true);
    PG.raf = requestAnimationFrame(pourTick);
    clearTimeout(PG.timer);
    PG.timer = setTimeout(() => { if (PG.on) { while (PG.scores.length < PG.rounds) PG.scores.push(0); pourEnd(); } }, 15000);
}
document.addEventListener('keydown', (e) => {
    if (!PG.on) return;
    if (e.code === 'Space' || e.key === 'e' || e.key === 'E' || e.key === 'Enter') { e.preventDefault(); pourHit(); }
    if (e.key === 'Escape') { while (PG.scores.length < PG.rounds) PG.scores.push(0); pourEnd(); }
});
$('pour').addEventListener('mousedown', () => pourHit());

// ---------------------------------------------------------------- admin
const A = { data: null, fac: null };
function adminRender() {
    const d = A.data;
    $('adRaid').textContent = d.raidOpen ? tr('ui.raid_open', null, 'RAID OPEN') : tr('ui.raid_closed', null, 'RAIDS CLOSED');
    $('adRaid').classList.toggle('on', !!d.raidOpen);
    $('adRaid').classList.toggle('hidden', !d.raids);
    $('adBases').innerHTML = d.bases.map(b => {
        const days = b.lastVisit ? Math.floor((Date.now() / 1000 - b.lastVisit) / 86400) : '?';
        const visit = d.decay ? ` &middot; ${tr('ui.visit', { d: days }, days + 'd since visit')}` : '';
        const bal = b.balance > 0 ? ` &middot; $${b.balance}` : '';
        return `<div class="ad-item${A.fac === b.key ? ' on' : ''}" data-fac="${esc(b.key)}"><b>${esc(b.label)}</b>
            <span>${b.count} ${tr('ui.pieces_word', null, 'pieces')} &middot; ${b.frames} ${tr('ui.frames', null, 'frames')}${visit}${bal}</span>
            ${b.decaying ? `<span class="dec"> &middot; ${tr('ui.decaying_short', null, 'decaying')}</span>` : ''}</div>`;
    }).join('') || `<p class="muted" style="padding:12px">${tr('ui.no_bases', null, 'No bases yet.')}</p>`;
    document.querySelectorAll('.ad-item').forEach(el => el.onclick = () => adminBase(el.dataset.fac));
}
async function adminBase(fac) {
    A.fac = fac;
    adminRender();
    const b = A.data.bases.find(x => x.key === fac);
    const res = await post('adminPieces', { fac });
    const opts = A.data.factions.map(f => `<option value="${esc(f.id)}">${esc(f.label)}</option>`).join('');
    $('adDetail').innerHTML = `<h3 style="font:600 18px var(--serif)">${esc(b ? b.label : fac)}</h3>
        <div class="ad-actions">
            <button data-a="tp">${tr('ui.teleport', null, 'TELEPORT')}</button>
            ${A.data.decay ? `<button data-a="decay">${tr('ui.reset_decay', null, 'RESET DECAY')}</button>` : ''}
            <select id="adTo">${opts}</select><button data-a="transfer">${tr('ui.transfer', null, 'TRANSFER')}</button>
            <button class="bad" data-a="delete">${tr('ui.delete_base', null, 'DELETE BASE')}</button>
        </div>
        <table><tr><th>ID</th><th>${tr('ui.piece', null, 'PIECE')}</th><th>HP</th><th></th></tr>
        ${(res.pieces || []).map(p => `<tr><td>${p.id}</td><td>${esc(tr('piece.' + p.piece, null, p.piece))}${p.built ? '' : ' (frame)'}</td><td>${p.hp}/${p.mhp}</td>
            <td><button data-tp="${p.id}">TP</button> <button class="bad" data-del="${p.id}">${tr('ui.delete', null, 'DEL')}</button></td></tr>`).join('')}</table>`;
    const act = async (action, a, bb) => {
        const r = await post('adminAct', { action, a, b: bb });
        if (r && r.list && r.list.ok) { A.data = r.list; adminRender(); if (action !== 'deleteBase') adminBase(fac); else $('adDetail').innerHTML = ''; }
    };
    $('adDetail').querySelectorAll('[data-a]').forEach(btn => btn.onclick = () => {
        const a = btn.dataset.a;
        if (a === 'tp' && b) act('teleport', { x: b.x, y: b.y, z: b.z });
        if (a === 'decay') act('resetDecay', fac);
        if (a === 'transfer') act('transfer', fac, $('adTo').value);
        if (a === 'delete' && btn.dataset.sure) act('deleteBase', fac);
        else if (a === 'delete') { btn.dataset.sure = '1'; btn.textContent = tr('ui.sure', null, 'CLICK AGAIN'); }
    });
    $('adDetail').querySelectorAll('[data-tp]').forEach(btn => btn.onclick = () => {
        const p = (res.pieces || []).find(x => x.id == btn.dataset.tp);
        if (p) act('teleport', { x: p.x, y: p.y, z: p.z });
    });
    $('adDetail').querySelectorAll('[data-del]').forEach(btn => btn.onclick = () => act('deletePiece', Number(btn.dataset.del)));
}
$('adClose').onclick = () => { show('admin', false); post('adminClose'); };

// ---------------------------------------------------------------- vending
const V = { data: null };
function vendMsg(text, ok) { $('vdMsg').textContent = text || ''; $('vdMsg').classList.toggle('ok', !!ok); }
function vendRender() {
    const d = V.data;
    $('vdTitle').textContent = tr('piece.vending_crate', null, 'Vending crate');
    $('vdCash').textContent = tr('ui.vend_cash', { amount: d.cash }, `Your cash: ${d.cash}`);
    show('vdOwner', !!d.owner);
    if (d.owner) $('vdCollect').textContent = tr('ui.vend_collect', { amount: d.balance || 0 }, `COLLECT ${d.balance || 0}`);
    const rows = (d.items || []).map(it => {
        const left = tr('ui.vend_left', { n: it.amount }, `${it.amount} left`);
        if (d.owner) {
            if (!it.sellable) {
                return `<div class="vd-row off"><div class="nm">${esc(it.label)}<small>${left} - ${esc(tr('build.err.vend_items', null, 'Only stackable items can be sold here.'))}</small></div></div>`;
            }
            return `<div class="vd-row"><div class="nm">${esc(it.label)}<small>${left}${it.price > 0 ? '' : ' - ' + esc(tr('ui.vend_not_listed', null, 'not for sale'))}</small></div>
                <button class="step" data-step="-10" data-item="${esc(it.item)}">-</button>
                <input type="text" inputmode="numeric" maxlength="8" value="${it.price}" data-item="${esc(it.item)}">
                <button class="step" data-step="10" data-item="${esc(it.item)}">+</button>
                <button class="go" data-set="${esc(it.item)}">${tr('ui.vend_set', null, 'SET')}</button></div>`;
        }
        return `<div class="vd-row"><div class="nm">${esc(it.label)}<small>${left}</small></div><span class="pr">$${it.price}</span>
            <input type="text" inputmode="numeric" maxlength="4" value="1" data-item="${esc(it.item)}">
            <button class="go" data-buy="${esc(it.item)}">${tr('ui.vend_buy', null, 'BUY')}</button></div>`;
    }).join('');
    $('vdList').innerHTML = rows || `<p class="muted" style="padding:14px 16px">${d.owner ? tr('ui.vend_empty_owner', null, 'Empty. Press STOCK and put items in, then open the crate again to set prices.') : tr('ui.vend_empty', null, 'Nothing for sale.')}</p>`;
    const inputOf = (item) => [...$('vdList').querySelectorAll('input')].find(i => i.dataset.item === item);
    const num = (el, def) => { const n = Math.floor(Number(String(el.value).replace(/[^0-9]/g, ''))); return Number.isFinite(n) ? n : def; };
    $('vdList').querySelectorAll('input').forEach(inp => {
        inp.addEventListener('input', () => { inp.value = inp.value.replace(/[^0-9]/g, ''); });
        inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') { const b = $('vdList').querySelector(`[data-set="${CSS.escape(inp.dataset.item)}"],[data-buy="${CSS.escape(inp.dataset.item)}"]`); if (b) b.click(); } });
    });
    $('vdList').querySelectorAll('[data-step]').forEach(btn => btn.onclick = () => {
        const inp = inputOf(btn.dataset.item);
        inp.value = Math.max(0, Math.min(d.maxPrice || 100000, num(inp, 0) + Number(btn.dataset.step)));
    });
    $('vdList').querySelectorAll('[data-buy]').forEach(btn => btn.onclick = async () => {
        const qty = Math.max(1, num(inputOf(btn.dataset.buy), 1));
        vendApply(await post('vendBuy', { item: btn.dataset.buy, qty }));
    });
    $('vdList').querySelectorAll('[data-set]').forEach(btn => btn.onclick = async () => {
        const price = Math.max(0, num(inputOf(btn.dataset.set), 0));
        vendApply(await post('vendPrice', { item: btn.dataset.set, price }), true);
    });
}
function vendApply(r, saved) {
    if (r && r.ok) { V.data = r; vendRender(); vendMsg(saved ? tr('build.vend_price_set', null, 'Price saved.') : '', true); }
    else vendMsg((r && r.error) || tr('build.err.failed', null, 'That did not work.'));
}
function vendClose() { show('vend', false); post('vendClose'); }
$('vdClose').onclick = vendClose;
$('vdStock').onclick = () => { show('vend', false); post('vendStock'); };
$('vdCollect').onclick = async () => vendApply(await post('vendCollect'));

// ---------------------------------------------------------------- sound
const hammer = new Audio('hammer.wav');
const splash = new Audio('pour.ogg');
// Generator hum: one looping source per running generator, volume and pan set by the game
const Hum = { ctx: null, buffer: null, revision: 0, nodes: {} };
async function humBuf() {
    if (!Hum.buffer) {
        Hum.ctx = Hum.ctx || new (window.AudioContext || window.webkitAudioContext)();
        Hum.buffer = fetch('gen_loop.ogg')
            .then(response => {
                if (!response.ok) throw new Error('Generator audio unavailable');
                return response.arrayBuffer();
            })
            .then(data => Hum.ctx.decodeAudioData(data))
            .catch(() => { Hum.buffer = null; return null; });
    }
    return Hum.buffer;
}
async function humSet(list) {
    const revision = ++Hum.revision;
    if (!list.length && !Object.keys(Hum.nodes).length) return;
    const buf = await humBuf();
    if (!buf || revision !== Hum.revision) return;
    if (list.length && Hum.ctx.state === 'suspended') Hum.ctx.resume().catch(() => {});
    const now = Hum.ctx.currentTime;
    const keep = {};
    (list || []).forEach(h => {
        keep[h.id] = true;
        let n = Hum.nodes[h.id];
        if (!n) {
            const src = Hum.ctx.createBufferSource();
            src.buffer = buf; src.loop = true;
            src.playbackRate.value = 0.94 + Math.random() * 0.12;
            const gain = Hum.ctx.createGain(); gain.gain.value = 0;
            const pan = Hum.ctx.createStereoPanner ? Hum.ctx.createStereoPanner() : null;
            src.connect(gain);
            if (pan) { gain.connect(pan); pan.connect(Hum.ctx.destination); } else gain.connect(Hum.ctx.destination);
            src.start(0, Math.random() * buf.duration);
            n = Hum.nodes[h.id] = { src, gain, pan };
        }
        n.gain.gain.setTargetAtTime(Math.max(0, Math.min(1, h.vol)) * 0.55, now, 0.15);
        if (n.pan) n.pan.pan.setTargetAtTime(Math.max(-1, Math.min(1, h.pan)), now, 0.1);
    });
    Object.keys(Hum.nodes).forEach(id => {
        if (keep[id]) return;
        const n = Hum.nodes[id];
        n.gain.gain.setTargetAtTime(0, now, 0.2);
        setTimeout(() => { try { n.src.stop(); } catch (e) {} }, 900);
        delete Hum.nodes[id];
    });
}

// ---------------------------------------------------------------- messages
window.addEventListener('message', (e) => {
    const m = e.data || {};
    switch (m.action) {
        case 'wheel':
            W.data = m.data; W.cats = m.cats || [];
            show('wheel', true);
            showCats();
            break;
        case 'wheelClose': closeWheel(); break;
        case 'catalogue':
            C.data = m.data; C.cats = m.cats || []; C.tab = 'all'; C.sel = null;
            $('catSearch').value = '';
            show('catInfo', false);
            show('cat', true);
            catRender();
            setTimeout(() => $('catSearch').focus(), 50);
            break;
        case 'previewSelection': C.sel=null; C.tab='all'; $('catSearch').value=''; catRender(); if(m.id) catSelect(m.id,true); break;
        case 'barScale': document.documentElement.style.setProperty('--build-bar-size',String(m.value)); break;
        case 'bar':
            document.documentElement.style.setProperty('--build-bar-size',String(m.barScale || 1));
            B.data = m.data; B.catsCfg = m.cats || []; B.cat = m.cat; B.idx = m.idx || 1;
            show('bar', true);
            barRender();
            break;
        case 'barSel': B.cat = m.cat; B.idx = m.idx || 1; barRender(); break;
        case 'barData': B.data = m.data; B.cat = m.cat; B.idx = m.idx || 1; barRender(); break;
        case 'menuClose': closeWheel(); show('bar', false); show('cat', false); break;
        case 'hint': hintRender(m.state); break;
        case 'keypad':
            code = ''; kpShow();
            show('keypad', true);
            break;
        case 'inspect': inspect(m); break;
        case 'gen': G.data = m.data; genMsg(''); show('gen', true); genRender(); break;
        case 'genClose': show('gen', false); break;
        case 'pour': pourStart(m.rounds); break;
        case 'admin':
            A.data = m.data; A.fac = null;
            $('adDetail').innerHTML = '';
            show('admin', true);
            adminRender();
            break;
        case 'adminHide': show('admin', false); break;
        case 'vend':
            V.data = m.data; vendMsg('');
            show('vend', true);
            vendRender();
            break;
        case 'vendClose': show('vend', false); break;
        case 'sound':
            try { const s = hammer.cloneNode(); s.volume = m.volume || 0.5; s.play(); } catch (err) {}
            break;
        case 'hum': humSet(m.list); break;
    }
});

document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || PG.on) return;
    if (visible('wheel')) { closeWheel(); post('wheelClose'); }
    if (visible('cat')) { show('cat', false); post('menuClose'); }
    if (visible('keypad')) kpDone(false);
    if (visible('admin')) { show('admin', false); post('adminClose'); }
    if (visible('vend')) vendClose();
    if (visible('gen')) { show('gen', false); post('genClose'); }
});
document.addEventListener('keydown', (e) => {
    if (!visible('keypad')) return;
    if (/^\d$/.test(e.key) && code.length < 4) { code += e.key; kpShow(); }
    if (e.key === 'Backspace') { code = code.slice(0, -1); kpShow(); }
    if (e.key === 'Enter') kpDone(code);
});

// Drag / resize the staff base panel.
if (window.BSWindow) BSWindow.make(document.getElementById('admin'), { id: 'bs_building_admin', handle: '#admin header', minW: 560, minH: 360 });

$('previewReturn').onclick = () => post('previewReturn', {});
