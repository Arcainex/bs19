// Carter's Inventory (design by Carter): a second layout for the same page.
// Nothing here owns data or rules. While the layout is on, the legacy panels (same elements, same ids, same listeners)
// are moved into the Carter shell; switching back puts every one of them back where it was. app.js keeps drawing them.
(function () {
    'use strict';
    const $id = (id) => document.getElementById(id);
    const tr = (key, fallback, vars) => (typeof t === 'function' ? t(key, Object.assign({ fallback }, vars || {})) : fallback);
    const escHtml = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

    const pane = document.querySelector('.pane[data-pane="carry"]');
    const topbar = document.querySelector('.topbar');
    const carried = $id('playerGrid') && $id('playerGrid').closest('.board');
    if (!pane || !topbar || !carried) return;   // markup from another version: stay on the legacy layout

    const state = { enabled: false, view: 'legacy', active: false, art: {}, location: '' };
    const moved = [];   // { node, mark } in move order

    // shell

    const shell = document.createElement('div');
    shell.className = 'cv';
    shell.id = 'carterView';
    shell.innerHTML = `
        <section class="cv-left c-panel" data-cv="left"></section>
        <section class="cv-mid">
            <header class="cv-mid__head">
                <h2 class="c-title" data-i18n="cv.survivor">SURVIVOR</h2>
                <div class="cv-mid__who" data-cv="who"></div>
            </header>
            <div class="cv-gear" data-cv="gear"></div>
            <div class="cv-stats" data-cv="stats"></div>
            <div class="cv-cards">
                <div class="cv-pop c-panel" id="cvPop" data-cv="pop"></div>
                <button type="button" class="cv-card" data-pop="sheet">
                    <i class="cv-card__ico cv-ico--sheet"></i>
                    <span class="cv-card__txt"><b data-i18n="ui.character">CHARACTER</b><small id="cvSheetSub"></small></span>
                    <i class="cv-card__chev"></i>
                </button>
                <button type="button" class="cv-card" data-pop="med">
                    <i class="cv-card__ico cv-ico--pulse"></i>
                    <span class="cv-card__txt"><b data-i18n="ui.field_medical">FIELD MEDICAL</b><small id="cvMedSub"></small></span>
                    <i class="cv-card__chev"></i>
                </button>
            </div>
        </section>
        <section class="cv-right">
            <div class="cv-container" data-cv="container"></div>
            <section class="cv-inspect c-panel" id="cvInspect">
                <header class="cv-inspect__head">
                    <h2 class="c-title" data-i18n="cv.inspection">ITEM INSPECTION</h2>
                    <span class="cv-inspect__cat" id="cvInspCat"></span>
                </header>
                <div class="cv-inspect__art" id="cvInspArt"><i></i><i></i></div>
                <div class="cv-inspect__body">
                    <h3 class="cv-inspect__name" id="cvInspName"></h3>
                    <p class="cv-inspect__desc" id="cvInspDesc"></p>
                    <div class="cv-inspect__measures" id="cvInspMeasures"></div>
                </div>
                <p class="cv-inspect__empty" data-i18n="cv.select_hint">Select an item to see its details.</p>
                <div class="cv-inspect__actions" data-cv="actions"></div>
            </section>
            <div class="cv-bags c-panel" data-cv="bags"></div>
            <div class="cv-vicinity" data-cv="vicinity"></div>
        </section>
        <section class="cv-strip">
            <div class="cv-group cv-group--quick">
                <header class="cv-group__head">
                    <h3 class="c-title" data-i18n="cv.quick_access">QUICK ACCESS</h3>
                    <span data-i18n="cv.drag_to_assign">DRAG TO ASSIGN</span>
                </header>
                <div data-cv="bar"></div>
            </div>
            <div class="cv-group cv-group--boost" data-cv="boosters"></div>
            <div class="cv-group cv-group--gadget" data-cv="gadgets"></div>
        </section>
        <footer class="cv-foot">
            <div class="cv-foot__hint" data-cv="hint"></div>
            <span class="cv-credit" data-i18n="cv.credit">DESIGN BY CARTER</span>
            <div class="cv-switch" role="group">
                <button type="button" class="cv-switch__btn" data-view="carter" data-i18n="cv.name">CARTER'S INVENTORY</button>
                <button type="button" class="cv-switch__btn" data-view="legacy" data-i18n="cv.legacy">LEGACY</button>
            </div>
        </footer>`;
    pane.appendChild(shell);
    const slot = (name) => shell.querySelector(`[data-cv="${name}"]`);

    const brand = document.createElement('img');
    brand.className = 'cv-brand';
    brand.src = 'images/carter/bs19.png';
    brand.alt = 'BS19';
    topbar.prepend(brand);
    const place = document.createElement('span');
    place.className = 'cv-loc';
    place.innerHTML = '<i></i><span id="cvLoc"></span>';
    const title = topbar.querySelector('.topbar__title');
    if (title) title.after(place);

    // Legacy footer: one link to switch over (only when the server allows the layout).
    const legacyFoot = pane.querySelector(':scope > .foot');
    const legacyLink = document.createElement('button');
    legacyLink.type = 'button';
    legacyLink.className = 'cv-legacy-link hidden';
    legacyLink.dataset.view = 'carter';
    legacyLink.setAttribute('data-i18n', 'cv.name');
    legacyLink.textContent = "CARTER'S INVENTORY";
    if (legacyFoot) legacyFoot.appendChild(legacyLink);

    if (window.BSI18n) window.BSI18n.apply(document);

    // moving panels in and out

    function move(node, target, before) {
        if (!node || !target) return;
        const mark = document.createComment('cv');
        node.parentNode.insertBefore(mark, node);
        moved.push({ node, mark });
        if (before) target.insertBefore(node, before); else target.appendChild(node);
    }
    function mount() {
        const head = carried.querySelector('.board__head');
        const weightFoot = $id('weight') && $id('weight').closest('.board__foot');
        move(carried, slot('left'));
        if (head && weightFoot) move(weightFoot, head, head.querySelector('h2') ? head.querySelector('h2').nextSibling : null);
        move($id('statName'), slot('who'));
        move($id('statClass'), slot('who'));
        move($id('gearPanel'), slot('gear'));
        move($id('statRows'), slot('stats'));
        move($id('sheetPanel'), slot('pop'));
        move($id('medicalPanel'), slot('pop'));
        move($id('containerBoard'), slot('container'));
        move($id('quickBar'), slot('actions'));
        move($id('bagBoxes'), slot('bags'));
        move($id('vicinityBoard'), slot('vicinity'));
        move($id('hotbarStrip') && $id('hotbarStrip').closest('.bar'), slot('bar'));
        move($id('boosterPanel'), slot('boosters'));
        move($id('gadgetPanel'), slot('gadgets'));
        move(pane.querySelector(':scope > .foot .foot__hint'), slot('hint'));
    }
    function unmount() {
        closePop();
        while (moved.length) {
            const { node, mark } = moved.pop();
            if (mark.parentNode) mark.parentNode.replaceChild(node, mark);
        }
    }

    function apply(view) {
        state.view = view === 'carter' ? 'carter' : 'legacy';
        const want = state.enabled && state.view === 'carter';
        if (want !== state.active) {
            state.active = want;
            if (want) mount(); else unmount();
            document.body.classList.toggle('carter', want);
        }
        legacyLink.classList.toggle('hidden', !state.enabled);
        shell.querySelectorAll('.cv-switch__btn').forEach((b) => b.classList.toggle('is-active', b.dataset.view === state.view));
        const row = $id('cvSettingRow');
        if (row) row.classList.toggle('cv-off', !state.enabled);   // not .hidden: the settings search rewrites that class
        refresh();
    }

    function choose(view) {
        if (!state.enabled) return;
        if (typeof S !== 'undefined' && S.settings) S.settings.invView = view;
        if (typeof paintSettings === 'function') paintSettings();
        if (typeof post === 'function') post('settings', { patch: { invView: view } });
        apply(view);
    }
    shell.querySelectorAll('.cv-switch__btn').forEach((b) => b.addEventListener('click', () => choose(b.dataset.view)));
    legacyLink.addEventListener('click', () => choose('carter'));
    // Settings tab row: app.js saves it (wireSeg); this only switches the layout on screen.
    document.addEventListener('click', (e) => {
        const b = e.target.closest && e.target.closest('.seg[data-setting="invView"] button[data-value]');
        if (b) apply(b.dataset.value);
    });

    // CHARACTER / FIELD MEDICAL cards open their legacy panel above them

    let popOpen = null;
    function closePop() {
        popOpen = null;
        shell.classList.remove('cv--pop');
        shell.querySelectorAll('.cv-card').forEach((c) => c.classList.remove('is-open'));
    }
    shell.querySelectorAll('.cv-card').forEach((card) => card.addEventListener('click', () => {
        const which = card.dataset.pop;
        if (popOpen === which) { closePop(); return; }
        popOpen = which;
        shell.classList.add('cv--pop');
        shell.querySelectorAll('.cv-card').forEach((c) => c.classList.toggle('is-open', c === card));
        const sheet = $id('sheetPanel'), med = $id('medicalPanel');
        if (sheet) sheet.classList.toggle('cv-pop--on', which === 'sheet');
        if (med) med.classList.toggle('cv-pop--on', which === 'med');
    }));
    document.addEventListener('pointerdown', (e) => {
        if (!popOpen) return;
        if (e.target.closest && (e.target.closest('#cvPop') || e.target.closest('.cv-card'))) return;
        closePop();
    }, true);

    // item art: Carter's pictures where the config lists one, the normal icon set otherwise

    function artHtml(item, category) {
        const file = state.art && state.art[item];
        const fallback = (typeof BSIcons !== 'undefined') ? BSIcons.get(item, category) : '';
        if (typeof file !== 'string' || !/^[\w.-]+\.(webp|png)$/i.test(file)) return fallback;
        return `<img class="cv-art" src="images/carter/${escHtml(file)}" alt="" data-item="${escHtml(item)}" data-cat="${escHtml(category || '')}" />`;
    }
    // a picture that does not load falls back to the icon
    document.addEventListener('error', (e) => {
        const img = e.target;
        if (!img || img.tagName !== 'IMG' || !img.classList.contains('cv-art')) return;
        const host = img.parentNode;
        if (host && typeof BSIcons !== 'undefined') host.innerHTML = BSIcons.get(img.dataset.item, img.dataset.cat || undefined);
    }, true);
    function paintSlotArt() {
        if (!state.active || !state.art || !Object.keys(state.art).length || typeof entryAt !== 'function') return;
        shell.querySelectorAll('.slot.has-item[data-inv][data-slot]').forEach((node) => {
            const entry = entryAt(node.dataset.inv, Number(node.dataset.slot));
            const icon = node.querySelector('.slot__icon, .lslot__icon');
            if (!entry || !icon || !state.art[entry.item] || icon.dataset.cvArt === entry.item) return;
            icon.dataset.cvArt = entry.item;
            icon.innerHTML = artHtml(entry.item, entry.category);
        });
    }

    // ITEM INSPECTION: reads the selection app.js keeps (sel / entryAt); USE / SPLIT / DROP are app.js's own buttons

    let inspected = '';
    function paintInspect() {
        const box = $id('cvInspect');
        const entry = (typeof sel !== 'undefined' && sel && typeof entryAt === 'function') ? entryAt(sel.inv, sel.slot) : null;
        box.classList.toggle('is-empty', !entry);
        if (!entry) { inspected = ''; return; }
        const amount = Number(entry.amount) || 1;
        const w = entry.rot ? (entry.h || 1) : (entry.w || 1), h = entry.rot ? (entry.w || 1) : (entry.h || 1);
        const rows = [
            [tr('cv.weight', 'WEIGHT'), `${((Number(entry.weight) || 0) * amount).toFixed(1)} KG`],
            [tr('cv.size', 'SIZE'), `${w} × ${h}`],
        ];
        if (entry.durability != null && !entry.capacity) rows.push([tr('cv.condition', 'CONDITION'), `${Math.round(entry.durability)}%`]);
        else if (entry.capacity) rows.push([tr('cv.fill', 'FILL'), typeof slotCountLabel === 'function' ? slotCountLabel(entry) : '']);
        else if (entry.battery != null) rows.push([tr('cv.battery', 'BATTERY'), `${Math.round(entry.battery)}%`]);
        else rows.push([tr('cv.quantity', 'QUANTITY'), `${amount} / ${Math.max(amount, Number(entry.stack) || 1)}`]);
        const blurbs = (typeof CAT_BLURB !== 'undefined') ? CAT_BLURB : {};
        const desc = tr('item.' + entry.item + '.desc', '') || entry.description || tr('blurb.' + entry.category, blurbs[entry.category] || '');
        const cat = typeof catName === 'function' ? catName(entry.category) : String(entry.category || '').toUpperCase();
        const key = JSON.stringify([entry.item, entry.label, rows, desc, cat, state.art[entry.item] || '']);
        if (key === inspected) return;
        inspected = key;
        $id('cvInspCat').textContent = cat;
        $id('cvInspCat').dataset.cat = entry.category || 'misc';
        const artBox = $id('cvInspArt');
        artBox.querySelectorAll('.cv-inspect__pic').forEach((n) => n.remove());
        const pic = document.createElement('div');
        pic.className = 'cv-inspect__pic';
        pic.innerHTML = artHtml(entry.item, entry.category);
        artBox.appendChild(pic);
        $id('cvInspName').textContent = entry.label || entry.item;
        $id('cvInspDesc').textContent = desc;
        $id('cvInspMeasures').innerHTML = rows.map(([k, v]) => `<div><span>${escHtml(k)}</span><b>${escHtml(v)}</b></div>`).join('');
    }

    // stat rings: app.js draws bars; the ring reads the same fill width

    function paintStats() {
        document.querySelectorAll('#statRows .stat').forEach((row) => {
            const fill = row.querySelector('.stat__fill');
            const pct = fill ? parseFloat(fill.style.width) || 0 : 0;
            row.style.setProperty('--pct', String(Math.max(0, Math.min(100, pct))));
        });
    }

    function paintCards() {
        const pts = $id('sheetPoints'), med = $id('medicalState');
        $id('cvSheetSub').textContent = (pts && pts.textContent.trim()) || tr('cv.sheet_sub', 'SKILLS & MODIFIERS');
        // worst hurt zone first (the same injuries Field Medical marks on the body), then the overall condition
        let sub = (med && med.textContent.trim()) || '';
        const hurt = (typeof Body !== 'undefined' && Body.injuries) ? Object.entries(Body.injuries).filter(([, n]) => n > 0) : [];
        if (hurt.length && typeof zoneName === 'function') {
            hurt.sort((a, b) => b[1] - a[1]);
            sub = `${zoneName(hurt[0][0])} · ${sub}`;
        }
        $id('cvMedSub').textContent = sub;
        const medCard = shell.querySelector('.cv-card[data-pop="med"]');
        medCard.classList.toggle('is-alert', !!(med && (med.classList.contains('is-critical') || med.classList.contains('is-watch'))) || hurt.length > 0);
    }

    // single items carry no count badge; the worn pack's picture on its OPEN card
    function paintPlates() {
        if (typeof entryAt !== 'function') return;
        shell.querySelectorAll('.grid .slot.has-item[data-inv][data-slot]').forEach((node) => {
            const e = entryAt(node.dataset.inv, Number(node.dataset.slot));
            const one = !!e && Number(e.amount) === 1 && !e.capacity && e.battery == null;
            if (one) node.dataset.cvOne = '1'; else delete node.dataset.cvOne;
        });
        const open = $id('packOpen');
        if (!open) return;
        let pic = open.querySelector('.cv-packart');
        const def = (typeof S !== 'undefined' && S.player && S.player.equip) ? S.player.equip.find((x) => x.id === 'backpack') : null;
        const worn = def && S.player.slots ? S.player.slots[String(def.slot)] : null;
        const item = worn ? worn.item : '';
        if (!pic) { pic = document.createElement('span'); pic.className = 'cv-packart'; open.prepend(pic); }
        if (pic.dataset.item !== item) { pic.dataset.item = item; pic.innerHTML = item ? artHtml(item, worn.category) : ''; }
    }

    function refresh() {
        if (!state.active) return;
        paintPlates();
        const cont = $id('containerBoard');
        shell.classList.toggle('cv--container', !!cont && !cont.hidden);
        const bags = $id('bagBoxes');
        slot('bags').classList.toggle('is-none', !bags || bags.classList.contains('hidden'));
        paintInspect();
        paintStats();
        paintCards();
        paintSlotArt();
    }
    let queued = false;
    function soon() {
        if (queued) return;
        queued = true;
        requestAnimationFrame(() => { queued = false; refresh(); });
    }

    // app.js listens first (its script loads before this one), so these run after its redraws
    window.addEventListener('message', (e) => {
        const d = e.data || {};
        if (d.action === 'open') {
            const c = d.carter || {};
            state.enabled = c.enabled === true;
            state.art = (c.art && typeof c.art === 'object' && !Array.isArray(c.art)) ? c.art : {};
            state.location = typeof c.location === 'string' ? c.location : '';
            $id('cvLoc').textContent = state.location.toUpperCase();
            place.classList.toggle('hidden', !state.location);
            inspected = '';
            apply(c.view);
            return;
        }
        if (d.action === 'close') { closePop(); return; }
        if (['update', 'hotbar', 'boosters', 'gadgets', 'subjectStats', 'skillsChanged', 'trade', 'injuries'].includes(d.action)) soon();
    });
    document.addEventListener('click', soon);
    document.addEventListener('mouseup', soon);
    const quickName = $id('quickName');
    if (quickName) new MutationObserver(soon).observe(quickName, { childList: true, characterData: true, subtree: true });
    ['playerGrid', 'vestGrid', 'containerGrid'].forEach((id) => {
        const n = $id(id);
        if (n) new MutationObserver(soon).observe(n, { childList: true });
    });
    const statRows = $id('statRows');
    if (statRows) new MutationObserver(paintStats).observe(statRows, { childList: true });
    ['sheetPoints', 'medicalState'].forEach((id) => {
        const n = $id(id);
        if (n) new MutationObserver(soon).observe(n, { childList: true, characterData: true, subtree: true });
    });
    if (window.BSI18n) window.BSI18n.onChange(() => { inspected = ''; soon(); });

    window.BSCarter = Object.freeze({ active: () => state.active, apply });
})();
