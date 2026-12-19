// bs_vehicles - vehicle dossier panel. Driven by client/cl_panel.lua; every label comes from the resource's
// locale files through nui://bs_ui/html/js/i18n.js, every reading comes from the payload already localised.
(() => {
    'use strict';

    const RES = (typeof GetParentResourceName === 'function') ? GetParentResourceName() : 'bs_vehicles';
    const t = (key, vars) => (window.BSI18n ? window.BSI18n.t(key, vars) : key);
    const icon = (name) => (window.BSIcons ? window.BSIcons.get(name, 'misc') : '');
    const clamp = (v) => Math.max(0, Math.min(100, Number(v) || 0));

    let data = null;
    let sel = null;
    let working = false;

    function post(endpoint, body) {
        return fetch(`https://${RES}/${endpoint}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(body || {}),
        }).then((r) => r.json()).catch(() => ({}));
    }

    // Shell, built once.
    const root = document.createElement('div');
    root.id = 'vehPanel';
    root.hidden = true;
    root.innerHTML = `
<div class="vp__scrim"></div>
<section class="vp">
    <span class="vp__mark vp__mark--tl"></span><span class="vp__mark vp__mark--tr"></span>
    <span class="vp__mark vp__mark--bl"></span><span class="vp__mark vp__mark--br"></span>
    <header class="vp__top">
        <div>
            <div class="vp__title" id="vpModel"></div>
            <div class="vp__sub" id="vpSub"></div>
        </div>
        <span class="vp__plate" id="vpPlate"></span>
        <div class="vp__tags" id="vpTags"></div>
        <button class="vp__close" id="vpClose"></button>
    </header>
    <div class="vp__body">
        <div class="vp__col">
            <div class="vp__box">
                <div class="vp__bhead"><span id="vpReadHead"></span></div>
                <div class="vp__gauges" id="vpGauges"></div>
            </div>
            <div class="vp__box vp__shopbox" id="vpShopBox" hidden>
                <div class="vp__bhead"><span id="vpShopHead"></span><i id="vpShopNote"></i></div>
                <div class="vp__shop" id="vpShop"></div>
            </div>
            <div class="vp__box vp__box--grow">
                <div class="vp__bhead"><span id="vpCondHead"></span><i id="vpCondNote"></i></div>
                <div class="vp__scroll" id="vpParts"></div>
            </div>
        </div>
        <div class="vp__col">
            <div class="vp__box vp__box--grow">
                <div class="vp__bhead"><span id="vpSelHead"></span></div>
                <div class="vp__detail" id="vpDetail"></div>
            </div>
            <div class="vp__box" style="flex: 0 1 44%;">
                <div class="vp__bhead"><span id="vpUpHead"></span><i id="vpUpNote"></i></div>
                <div class="vp__ups" id="vpUps"></div>
            </div>
        </div>
    </div>
    <footer class="vp__foot">
        <span><kbd id="vpKey"></kbd> <span id="vpHint"></span></span>
        <span class="vp__sum" id="vpSum"></span>
        <span class="vp__err" id="vpErr"></span>
    </footer>
</section>`;
    document.body.append(root);

    const el = (id) => root.querySelector('#' + id);
    const dom = {
        model: el('vpModel'), sub: el('vpSub'), plate: el('vpPlate'), tags: el('vpTags'), close: el('vpClose'),
        readHead: el('vpReadHead'), gauges: el('vpGauges'), condHead: el('vpCondHead'), condNote: el('vpCondNote'),
        parts: el('vpParts'), selHead: el('vpSelHead'), detail: el('vpDetail'), upHead: el('vpUpHead'),
        upNote: el('vpUpNote'), ups: el('vpUps'), key: el('vpKey'), hint: el('vpHint'), err: el('vpErr'),
        shopBox: el('vpShopBox'), shopHead: el('vpShopHead'), shopNote: el('vpShopNote'), shop: el('vpShop'),
        sum: el('vpSum'),
    };

    // Field repairs count down while the dossier is open: each patch carries the moment it runs out.
    function fmtLeft(sec) {
        sec = Math.max(0, Math.floor(sec));
        const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60;
        if (h > 0) return `${h}h ${String(m).padStart(2, '0')}m`;
        return `${m}:${String(s).padStart(2, '0')}`;
    }
    function tickLeft() {
        if (root.hidden) return;
        for (const node of root.querySelectorAll('[data-until]')) {
            node.textContent = fmtLeft((Number(node.dataset.until) - Date.now()) / 1000);
        }
    }
    setInterval(tickLeft, 1000);

    function chipList(list, extraCls) {
        const box = document.createElement('div');
        box.className = 'vp__cost' + (extraCls ? ' ' + extraCls : '');
        for (const need of list || []) {
            const chip = document.createElement('span');
            chip.className = 'vp__chip' + (need.have ? ' is-have' : '');
            chip.textContent = `${need.label} x${need.amount}`;
            box.append(chip);
        }
        return box;
    }

    function faultList(faults) {
        const box = document.createElement('div');
        box.className = 'vp__faults';
        for (const f of faults || []) {
            const chip = document.createElement('span');
            chip.className = 'vp__fault' + (f.level ? ' vp__fault--' + f.level : '');
            chip.textContent = f.text;
            box.append(chip);
        }
        return box;
    }

    function levelClass(level) { return level === 'gone' || level === 'poor' || level === 'worn' ? level : 'good'; }

    function track(value, level, missing, extra) {
        const box = document.createElement('div');
        box.className = 'vp__track vp__track--' + levelClass(level) + (missing ? ' vp__track--miss' : '') + (extra || '');
        const fill = document.createElement('i');
        fill.style.width = missing ? '0%' : clamp(value) + '%';
        box.append(fill);
        return box;
    }

    function gauge(label, value, reading, level) {
        const wrap = document.createElement('div');
        wrap.className = 'vp__gauge';
        const head = document.createElement('div');
        head.className = 'vp__glabel';
        const name = document.createElement('span');
        name.textContent = label;
        const val = document.createElement('b');
        val.textContent = reading;
        head.append(name, val);
        wrap.append(head, track(value, level, false, ' vp__track--lg'));
        return wrap;
    }

    function find(id) {
        if (!data || id === null || id === undefined) return null;
        return (data.parts || []).find((p) => p.id === id) || (data.upgrades || []).find((u) => u.id === id) || null;
    }

    function select(id) { sel = id; paint(); }

    function act(id, action) {
        if (working) return;
        working = true;
        dom.err.textContent = '';
        post('vehPanelAction', { id, action }).then((res) => {
            working = false;
            if (res && res.error) dom.err.textContent = String(res.error);
        });
    }

    function button(key, action, id, cls, note) {
        const b = document.createElement('button');
        b.className = 'vp__act' + (cls ? ' ' + cls : '');
        b.textContent = t(key);
        if (note) {
            const s = document.createElement('small');
            s.textContent = note;
            b.append(s);
        }
        b.onclick = () => act(id, action);
        return b;
    }

    function fact(label, value) {
        const row = document.createElement('div');
        row.className = 'vp__fact';
        const a = document.createElement('span');
        a.textContent = label;
        const b = document.createElement('b');
        b.textContent = value;
        row.append(a, b);
        return row;
    }

    function paintDetail() {
        dom.detail.replaceChildren();
        const part = find(sel);
        if (!part) {
            const off = document.createElement('div');
            off.className = 'vp__off';
            off.textContent = t('vp.pick');
            dom.detail.append(off);
            return;
        }

        const head = document.createElement('div');
        head.className = 'vp__dhead';
        const ico = document.createElement('span');
        ico.className = 'vp__ico';
        ico.innerHTML = icon(part.icon || 'wrench');
        const name = document.createElement('span');
        name.className = 'vp__dname';
        name.textContent = part.label || '';
        const state = document.createElement('span');
        state.className = 'vp__dstate vp__read--' + levelClass(part.level);
        state.textContent = part.missing ? t('vp.missing')
            : (part.value === null || part.value === undefined ? (part.state || '') : Math.floor(clamp(part.value)) + '%');
        head.append(ico, name, state);
        dom.detail.append(head);

        if (part.value !== null && part.value !== undefined) {
            dom.detail.append(track(part.value, part.level, part.missing, ' vp__track--lg'));
        }

        if (part.state) {
            const line = document.createElement('div');
            line.className = 'vp__sub';
            line.textContent = part.state;
            dom.detail.append(line);
        }

        if (part.symptom) {
            const sym = document.createElement('p');
            sym.className = 'vp__dsym';
            sym.textContent = part.symptom;
            dom.detail.append(sym);
        }

        // What is wrong, as the car shows it.
        if ((part.faults || []).length) dom.detail.append(faultList(part.faults));

        // A roadside fix in place: how long it holds, how far it goes, how likely it is to give way.
        if (part.patch) {
            const box = document.createElement('div');
            box.className = 'vp__patch';
            const head = document.createElement('div');
            head.className = 'vp__glabel';
            const name = document.createElement('span');
            name.textContent = t(part.patch.field ? 'vp.patch_field' : 'vp.patch_rough');
            const left = document.createElement('b');
            left.dataset.until = String(part.patch.until || Date.now());
            left.textContent = fmtLeft(part.patch.left || 0);
            head.append(name, left);
            const line = document.createElement('div');
            line.className = 'vp__pnote';
            line.textContent = part.patch.field
                ? t('vp.patch_terms', { cap: part.patch.cap ?? '', risk: part.patch.risk ?? 0 })
                : t('vp.patch_rough_terms');
            box.append(head, line);
            dom.detail.append(box);
        }

        const facts = document.createElement('div');
        facts.className = 'vp__facts';
        if (part.item) facts.append(fact(t('vp.part_item'), part.item));
        if (typeof part.carried === 'number') facts.append(fact(t('vp.in_bag'), String(part.carried)));
        if (part.fitted !== null && part.fitted !== undefined) {
            facts.append(fact(t('vp.state'), part.fitted ? t('vp.fitted') : t('vp.missing')));
        }
        if (typeof part.wear === 'number' && part.wear > 0) facts.append(fact(t('vp.wear_km'), part.wear.toFixed(2)));
        if (typeof part.time === 'number' && part.time > 0) facts.append(fact(t('vp.work_time'), Math.round(part.time / 1000) + 's'));
        if (facts.childElementCount) dom.detail.append(facts);

        if ((part.need || []).length) {
            const label = document.createElement('div');
            label.className = 'vp__glabel';
            label.textContent = t('vp.cost');
            const cost = document.createElement('div');
            cost.className = 'vp__cost';
            for (const need of part.need) {
                const chip = document.createElement('span');
                chip.className = 'vp__chip' + (need.have ? ' is-have' : '');
                chip.textContent = `${need.label} x${need.amount}`;
                cost.append(chip);
            }
            dom.detail.append(label, cost);
        }

        // What fixes it: the roadside fix (quick, capped, temporary) and the workshop (slow, solid).
        if (part.field) {
            const label = document.createElement('div');
            label.className = 'vp__glabel';
            const a = document.createElement('span');
            a.textContent = t('vp.field_needs');
            label.append(a);
            if (part.field.wait) {
                const b = document.createElement('b');
                b.textContent = t('vp.wait_s', { s: Math.ceil(part.field.wait) });
                label.append(b);
            }
            dom.detail.append(label, chipList(part.field.need));
            if (part.field.any) {
                const alt = document.createElement('div');
                alt.className = 'vp__pnote' + (part.field.anyHave ? ' is-have' : '');
                alt.textContent = t('vp.or_kit', { kit: part.field.any });
                dom.detail.append(alt);
            }
        } else if (part.fieldNone && data.repairs) {
            const none = document.createElement('div');
            none.className = 'vp__pnote';
            none.textContent = part.fieldNone;
            dom.detail.append(none);
        }
        if (part.shop) {
            const label = document.createElement('div');
            label.className = 'vp__glabel';
            const a = document.createElement('span');
            a.textContent = t('vp.shop_needs');
            label.append(a);
            if (part.shop.time) {
                const b = document.createElement('b');
                b.textContent = Math.round(part.shop.time / 1000) + 's';
                label.append(b);
            }
            dom.detail.append(label, chipList(part.shop.need));
        }

        const can = part.can || {};
        const acts = document.createElement('div');
        acts.className = 'vp__acts';
        acts.append(button('vp.inspect', 'inspect', part.id, 'vp__act--ghost'));
        if (can.fit !== undefined) {
            const b = button('vp.fit', 'fit', part.id);
            b.disabled = !can.fit;
            acts.append(b);
        }
        if (can.remove !== undefined) {
            const b = button('vp.remove', 'remove', part.id, 'vp__act--bad');
            b.disabled = !can.remove;
            acts.append(b);
        }
        if (can.repair !== undefined) {
            const b = button('vp.repair', 'repair', part.id, '', part.repairNote);
            b.disabled = !can.repair;
            acts.append(b);
        }
        if (can.field !== undefined) {
            const b = button('vp.field', 'field', part.id, 'vp__act--field');
            b.disabled = !can.field;
            acts.append(b);
        }
        if (can.shop !== undefined) {
            const b = button('vp.shop', 'shop', part.id);
            b.disabled = !can.shop;
            acts.append(b);
        }
        if (can.tempfix !== undefined) {
            const b = button('vp.tempfix', 'tempfix', part.id, 'vp__act--ghost');
            b.disabled = !can.tempfix;
            acts.append(b);
        }
        dom.detail.append(acts);
    }

    // The workshop strip: the bay this car stands on, the hoist, and everything it can do in one go.
    function tag(text, level) {
        const span = document.createElement('span');
        span.className = 'vp__tag' + (level ? ' vp__tag--' + level : '');
        span.textContent = text;
        return span;
    }

    function paintShop() {
        const s = data.shop;
        dom.shopBox.hidden = !s;
        dom.shop.replaceChildren();
        if (!s) return;
        dom.shopHead.textContent = t('vp.workshop');
        dom.shopNote.textContent = s.label || t('vp.no_bay');

        const state = document.createElement('div');
        state.className = 'vp__shopstate';
        state.append(tag(s.moving ? t('vp.hoist_moving') : s.up ? t('vp.hoist_up') : s.onBay ? t('vp.hoist_down') : t('vp.hoist_none'),
            s.up ? 'ok' : s.moving ? 'warn' : ''));
        if (s.toolLabel) state.append(tag(s.tool ? s.toolLabel : t('vp.need_tool', { item: s.toolLabel }), s.tool ? 'ok' : 'bad'));
        if (s.busy) state.append(tag(t('vp.bay_busy'), 'bad'));
        dom.shop.append(state);

        const hint = document.createElement('div');
        hint.className = 'vp__pnote';
        hint.textContent = !s.onBay ? t('vp.bay_hint') : !s.atBay ? t('vp.bay_near')
            : s.up ? (s.jobs ? t('vp.shop_jobs', { n: s.jobs }) : t('vp.shop_clean')) : t('vp.raise_hint');
        dom.shop.append(hint);
        if (s.up && s.jobs) dom.shop.append(chipList(s.allNeed));

        const acts = document.createElement('div');
        acts.className = 'vp__acts vp__acts--tight';
        if (!s.up) {
            const up = button('vp.raise', 'hoist_up', 'hoist');
            up.disabled = !s.canUp;
            acts.append(up);
        } else {
            const all = button('vp.overhaul', 'shop', 'all');
            all.disabled = !s.allCan;
            const down = button('vp.lower', 'hoist_down', 'hoist', 'vp__act--ghost');
            down.disabled = !s.canDown;
            acts.append(all, down);
        }
        dom.shop.append(acts);
    }

    function paint() {
        if (!data) return;

        dom.model.textContent = data.model || '';
        dom.sub.textContent = t('vp.sub');
        dom.plate.textContent = data.plate || '';
        dom.close.textContent = t('vp.close');
        dom.readHead.textContent = t('vp.readings');
        dom.condHead.textContent = t('vp.condition');
        dom.selHead.textContent = t('vp.selected');
        dom.upHead.textContent = t('vp.upgrades');
        dom.key.textContent = t('vp.key_esc');
        dom.hint.textContent = t('vp.hint');

        dom.tags.replaceChildren();
        for (const tag of data.tags || []) {
            const span = document.createElement('span');
            span.className = 'vp__tag' + (tag.level ? ' vp__tag--' + tag.level : '');
            span.textContent = tag.text;
            dom.tags.append(span);
        }

        dom.gauges.replaceChildren();
        dom.gauges.append(gauge(t('vp.overall'), data.overall, Math.floor(clamp(data.overall)) + '%', data.overallLevel));
        if (typeof data.fuel === 'number') {
            dom.gauges.append(gauge(t('vp.fuel'), data.fuel, Math.floor(clamp(data.fuel)) + '%',
                data.fuel <= 10 ? 'gone' : data.fuel <= 25 ? 'poor' : 'good'));
        }

        const parts = data.parts || [];
        dom.condNote.textContent = t('vp.n_parts', { n: parts.length });
        dom.parts.replaceChildren();
        for (const part of parts) {
            const row = document.createElement('button');
            row.className = 'vp__part is-' + levelClass(part.level) + (part.id === sel ? ' is-sel' : '');
            row.onclick = () => select(part.id);

            const ico = document.createElement('span');
            ico.className = 'vp__ico';
            ico.innerHTML = icon(part.icon || 'wrench');

            const name = document.createElement('span');
            name.className = 'vp__pname';
            name.textContent = part.label || part.id;
            if (part.missing) {
                const sub = document.createElement('small');
                sub.textContent = t('vp.missing');
                name.append(sub);
            } else if (part.patch) {
                // A roadside fix shows its clock right in the list.
                const sub = document.createElement('small');
                sub.className = 'vp__ptag';
                const left = document.createElement('span');
                left.dataset.until = String(part.patch.until || Date.now());
                left.textContent = fmtLeft(part.patch.left || 0);
                sub.append(t(part.patch.field ? 'vp.patch_field' : 'vp.patch_rough') + ' ', left);
                name.append(sub);
            } else if ((part.faults || []).length) {
                const sub = document.createElement('small');
                sub.textContent = part.faults[0].text;
                name.append(sub);
            }

            const read = document.createElement('span');
            read.className = 'vp__read vp__read--' + levelClass(part.level);
            read.textContent = part.missing || part.value === null || part.value === undefined
                ? '--' : Math.floor(clamp(part.value)) + '%';
            const word = document.createElement('small');
            word.textContent = part.missing ? t('vp.missing') : (part.state || '');
            read.append(word);

            row.append(ico, name, track(part.value, part.level, part.missing), read);
            dom.parts.append(row);
        }

        const ups = data.upgrades || [];
        const on = ups.filter((u) => u.fitted).length;
        dom.upNote.textContent = data.partsOn ? t('vp.n_fitted', { n: on, total: ups.length }) : '';
        dom.ups.replaceChildren();
        if (!data.partsOn) {
            const off = document.createElement('span');
            off.className = 'vp__empty';
            off.textContent = t('vp.parts_off');
            dom.ups.append(off);
        } else if (!ups.length) {
            const none = document.createElement('span');
            none.className = 'vp__empty';
            none.textContent = t('vp.no_upgrades');
            dom.ups.append(none);
        } else {
            for (const up of ups) {
                const card = document.createElement('button');
                card.className = 'vp__up' + (up.id === sel ? ' is-sel' : '')
                    + (!up.fitted && !up.carried ? ' is-off' : '');
                card.onclick = () => select(up.id);
                const ico = document.createElement('span');
                ico.className = 'vp__ico';
                ico.innerHTML = icon(up.icon || 'wrench');
                const name = document.createElement('span');
                name.className = 'vp__uname';
                name.textContent = up.label || up.id;
                const state = document.createElement('span');
                state.className = 'vp__ustate' + (up.fitted ? ' vp__ustate--on' : up.carried ? ' vp__ustate--bag' : '');
                state.textContent = up.fitted ? t('vp.fitted')
                    : up.carried ? t('vp.in_bag_n', { n: up.carried }) : t('vp.not_carried');
                card.append(ico, name, state);
                dom.ups.append(card);
            }
        }

        paintShop();
        dom.sum.textContent = (data.summary || []).join('  ·  ');
        paintDetail();
    }

    function close() {
        if (root.hidden) return;
        root.hidden = true;
        data = null;
        sel = null;
        post('vehPanelClose', {});
    }

    window.addEventListener('message', ({ data: msg }) => {
        if (!msg) return;
        if (msg.action === 'vehiclePanelClose') {
            root.hidden = true;
            data = null;
            sel = null;
            return;
        }
        if (msg.action === 'vehiclePanelHide') { root.hidden = true; return; }
        if (msg.action !== 'vehiclePanel') return;

        data = msg;
        working = false;
        const at = Date.now();
        for (const part of data.parts || []) {
            if (part.patch) part.patch.until = at + (Number(part.patch.left) || 0) * 1000;
        }
        dom.err.textContent = msg.error || '';
        const keep = sel && find(sel);
        if (!keep) {
            const first = (msg.parts || [])[0];
            sel = first ? first.id : null;
        }
        root.hidden = false;
        paint();
    });

    dom.close.onclick = close;
    window.addEventListener('keydown', (e) => {
        if (root.hidden) return;
        if (e.key === 'Escape' || e.key === 'Backspace') close();
    });
    if (window.BSI18n) window.BSI18n.onChange(() => { if (!root.hidden) paint(); });
})();
