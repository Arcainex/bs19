// BeyondSurvival - controller navigation for NUI menus.
// Include with <script src="nui://bs_ui/html/shared/gamepad.js"></script> and call BSGamepad.enable() when the
// server has UI.Gamepad.enabled on. Off by default; mouse and keyboard behaviour is untouched.
//
// Page hooks (all optional):
//   [data-gp]        make any element reachable        [data-gp-tab] / role="tab"   LB / RB cycle these
//   [data-gp-scope]  while visible, navigation stays inside it (dialogs)
//   --gp-accent      focus ring colour; falls back to the page accent variable
(function () {
    'use strict';
    if (window.BSGamepad) return;

    var SEL = 'button,a[href],input,select,textarea,[tabindex],[data-gp],[data-gp-tab],[role="tab"],[role="button"]';
    var TAB_ON = '.on,.active,.is-active,.selected,[aria-selected="true"],[aria-current]';
    var ACCENTS = ['--gp-accent', '--acc', '--t-acc', '--bs-accent', '--accent'];
    var TEXT_TYPES = { text: 1, search: 1, number: 1, password: 1, email: 1, url: 1, tel: 1 };
    var BTN = { A: 0, B: 1, X: 2, Y: 3, LB: 4, RB: 5, UP: 12, DOWN: 13, LEFT: 14, RIGHT: 15 };
    var STICK = 0.55, SCROLL_DEAD = 0.2, SCROLL_SPEED = 950, REPEAT_FIRST = 380, REPEAT_NEXT = 130;
    var KEY_ROWS = ['1234567890', 'qwertyuiop', 'asdfghjkl-', 'zxcvbnm._@'];
    var LABELS = { shift: '⇧', space: '␣', back: '⌫', enter: '⏎' };

    var on = false, awake = false, primed = false, raf = 0, timer = 0;
    var opts = {}, cur = null, lastPt = null, prev = {}, heldDir = null, nextAt = 0, lastT = 0, lostAt = 0, tick = 0;
    var selEdit = false, osk = null, oskTarget = null, oskShift = false, scrollCache = null, scrollCacheAt = 0;

    var css = '.bsgp-on .bsgp-focus{outline:2px solid var(--bsgp-acc,#e08c46)!important;outline-offset:1px!important;' +
        'box-shadow:0 0 0 4px rgba(0,0,0,.45),0 0 12px var(--bsgp-acc,#e08c46)!important}' +
        '.bsgp-on .bsgp-focus.bsgp-edit{outline-style:dashed!important}' +
        '.bsgp-osk{position:fixed;left:50%;bottom:6%;transform:translateX(-50%);z-index:2147483000;padding:10px;' +
        'background:#15171a;border:1px solid #2c3036;border-radius:6px;box-shadow:0 12px 40px rgba(0,0,0,.6);' +
        'font:500 16px/1 Arial,"Segoe UI Symbol",sans-serif;color:#e8e8e8;user-select:none}' +
        '.bsgp-osk-val{min-height:30px;max-width:520px;margin-bottom:8px;padding:7px 9px;box-sizing:border-box;overflow:hidden;' +
        'white-space:nowrap;text-overflow:ellipsis;direction:rtl;text-align:left;background:#0d0e10;border:1px solid #2c3036;border-radius:4px}' +
        '.bsgp-osk-row{display:flex;gap:5px;margin-top:5px}' +
        '.bsgp-osk button{flex:1 1 0;min-width:46px;height:42px;margin:0;padding:0;background:#23262b;color:#e8e8e8;' +
        'border:1px solid #32363d;border-radius:4px;font:inherit;cursor:pointer}' +
        '.bsgp-osk button:hover{background:#2d3138}.bsgp-osk button.bsgp-wide{flex:4 1 0}.bsgp-osk button.bsgp-held{background:#3a3f47}';
    var st = document.createElement('style');
    st.textContent = css;
    (document.head || document.documentElement).appendChild(st);

    // ---- geometry -------------------------------------------------------------------------------------------------

    function rectOf(el) { return el.getBoundingClientRect(); }
    function sized(el) { var r = rectOf(el); return r.width > 0 && r.height > 0; }
    function centre(r) { return { x: r.left + r.width / 2, y: r.top + r.height / 2 }; }
    function scrollable(el, cs) {
        cs = cs || getComputedStyle(el);
        var y = /(auto|scroll)/.test(cs.overflowY) && el.scrollHeight > el.clientHeight + 1;
        var x = /(auto|scroll)/.test(cs.overflowX) && el.scrollWidth > el.clientWidth + 1;
        return y || x;
    }

    function scopeEl() {
        if (osk) return osk;
        var list = document.querySelectorAll('[data-gp-scope]'), found = null;
        for (var i = 0; i < list.length; i++) if (sized(list[i]) && getComputedStyle(list[i]).visibility !== 'hidden') found = list[i];
        return found;
    }

    // 0 = not reachable, 1 = on screen, 2 = scrolled out of a scrolling ancestor (reachable, it scrolls into view)
    function reach(el, strict) {
        if (el.disabled || el.getAttribute('aria-disabled') === 'true') return 0;
        if (el.tagName === 'INPUT' && el.type === 'hidden') return 0;
        if (el.getAttribute('tabindex') === '-1' && !el.hasAttribute('data-gp') && !el.hasAttribute('data-gp-tab')) return 0;
        var r = rectOf(el);
        if (r.width <= 0 || r.height <= 0) return 0;
        var cs = getComputedStyle(el);
        if (cs.visibility === 'hidden' || cs.pointerEvents === 'none') return 0;
        var c = centre(r), out = false;
        for (var p = el.parentElement; p && p !== document.documentElement; p = p.parentElement) {
            var pcs = getComputedStyle(p);
            if (pcs.overflowX === 'visible' && pcs.overflowY === 'visible') continue;
            var pr = rectOf(p);
            if (c.x < pr.left || c.x > pr.right || c.y < pr.top || c.y > pr.bottom) {
                if (!scrollable(p, pcs)) return 0;
                out = true;
            }
        }
        if (out) return 2;
        if (!strict) return 1;
        if (c.x < 0 || c.y < 0 || c.x > window.innerWidth || c.y > window.innerHeight) return 1;
        var hit = document.elementFromPoint(c.x, c.y);
        if (!hit) return 1;
        return (hit === el || el.contains(hit) || hit.contains(el)) ? 1 : 0;
    }

    function candidates() {
        var scope = scopeEl(), root = scope || document, all = root.querySelectorAll(SEL), strict = [], loose = [];
        for (var i = 0; i < all.length; i++) {
            var el = all[i];
            if (!scope && el.closest && el.closest('.bsgp-osk')) continue;
            if (!reach(el, false)) continue;
            loose.push(el);
            if (reach(el, true)) strict.push(el);
        }
        // If the hit test rejects everything (unusual page scaling), fall back to the plain list.
        return strict.length ? strict : loose;
    }

    function neighbour(dir) {
        var list = candidates();
        if (!cur || !cur.isConnected) return nearest(list, lastPt);
        var c = rectOf(cur), cc = centre(c), best = null, bestScore = Infinity;
        var horiz = dir === 'left' || dir === 'right', sign = (dir === 'right' || dir === 'down') ? 1 : -1;
        for (var i = 0; i < list.length; i++) {
            var el = list[i];
            if (el === cur || el.contains(cur) || cur.contains(el)) continue;
            var r = rectOf(el), rc = centre(r);
            var along = horiz ? (rc.x - cc.x) * sign : (rc.y - cc.y) * sign;
            if (along <= 1) continue;
            var gap = horiz ? (sign > 0 ? r.left - c.right : c.left - r.right) : (sign > 0 ? r.top - c.bottom : c.top - r.bottom);
            var ortho = horiz ? Math.max(0, r.top - c.bottom, c.top - r.bottom) : Math.max(0, r.left - c.right, c.left - r.right);
            if (ortho > along * 2) continue;
            var drift = horiz ? Math.abs(rc.y - cc.y) : Math.abs(rc.x - cc.x);
            var score = Math.max(0, gap) + ortho * 3 + drift * 0.15 + along * 0.05;
            if (score < bestScore) { bestScore = score; best = el; }
        }
        return best;
    }

    function nearest(list, pt) {
        if (!list.length) return null;
        var best = null, bestD = Infinity;
        for (var i = 0; i < list.length; i++) {
            var c = centre(rectOf(list[i]));
            var d = pt ? (c.x - pt.x) * (c.x - pt.x) + (c.y - pt.y) * (c.y - pt.y) : c.y * 4 + c.x;
            if (d < bestD) { bestD = d; best = list[i]; }
        }
        return best;
    }

    // ---- focus ----------------------------------------------------------------------------------------------------

    function accent() {
        var nodes = [document.documentElement, document.body];
        for (var n = 0; n < nodes.length; n++) {
            if (!nodes[n]) continue;
            var cs = getComputedStyle(nodes[n]);
            for (var i = 0; i < ACCENTS.length; i++) {
                var v = cs.getPropertyValue(ACCENTS[i]).trim();
                if (v) { document.documentElement.style.setProperty('--bsgp-acc', v); return; }
            }
        }
        document.documentElement.style.removeProperty('--bsgp-acc');
    }

    function setCur(el) {
        if (cur && cur !== el) cur.classList.remove('bsgp-focus', 'bsgp-edit');
        selEdit = false;
        cur = el || null;
        if (!cur) return;
        cur.classList.add('bsgp-focus');
        if (!osk) {
            var act = document.activeElement;
            if (cur.tabIndex >= 0 && typeof cur.focus === 'function') { try { cur.focus({ preventScroll: true }); } catch (e) { cur.focus(); } }
            else if (act && act !== document.body && typeof act.blur === 'function') act.blur();
        }
        if (cur.scrollIntoView) { try { cur.scrollIntoView({ block: 'nearest', inline: 'nearest' }); } catch (e) { cur.scrollIntoView(false); } }
        lastPt = centre(rectOf(cur));
    }

    function wake() {
        awake = true;
        accent();
        document.documentElement.classList.add('bsgp-on');
        if (!cur || !cur.isConnected || !reach(cur, false)) {
            var list = candidates(), act = document.activeElement;
            setCur(act && list.indexOf(act) !== -1 ? act : nearest(list, lastPt));
        } else cur.classList.add('bsgp-focus');
    }

    function sleep() {
        if (!awake) return;
        awake = false;
        selEdit = false;
        document.documentElement.classList.remove('bsgp-on');
        if (cur) cur.classList.remove('bsgp-edit');
    }

    // ---- actions --------------------------------------------------------------------------------------------------

    function fire(el, type) { el.dispatchEvent(new Event(type, { bubbles: true })); }
    function isText(el) {
        if (!el || el.readOnly || el.disabled) return false;
        if (el.tagName === 'TEXTAREA') return true;
        return el.tagName === 'INPUT' && TEXT_TYPES[el.type] === 1;
    }
    function isRange(el) { return el && el.tagName === 'INPUT' && el.type === 'range'; }

    function sendKey(key, code) {
        var target = document.activeElement || document.body || document;
        ['keydown', 'keyup'].forEach(function (type) {
            target.dispatchEvent(new KeyboardEvent(type, { key: key, code: key, keyCode: code, which: code, bubbles: true, cancelable: true }));
        });
    }

    function move(dir) {
        if (!cur || !cur.isConnected) { setCur(nearest(candidates(), lastPt)); return; }
        if (selEdit && cur.tagName === 'SELECT') {
            if (dir === 'up' || dir === 'down') {
                var i = cur.selectedIndex + (dir === 'down' ? 1 : -1), n = cur.options.length;
                while (i >= 0 && i < n && cur.options[i].disabled) i += dir === 'down' ? 1 : -1;
                if (i >= 0 && i < n) { cur.selectedIndex = i; fire(cur, 'input'); fire(cur, 'change'); }
            }
            return;
        }
        if (isRange(cur) && (dir === 'left' || dir === 'right')) {
            var before = cur.value;
            if (dir === 'right') cur.stepUp(); else cur.stepDown();
            if (cur.value !== before) { fire(cur, 'input'); fire(cur, 'change'); }
            return;
        }
        var next = neighbour(dir);
        if (next) setCur(next);
    }

    function activate() {
        if (!cur || !cur.isConnected) { setCur(nearest(candidates(), lastPt)); return; }
        if (cur.tagName === 'SELECT') {
            selEdit = !selEdit;
            cur.classList.toggle('bsgp-edit', selEdit);
            return;
        }
        if (!osk && isText(cur)) { openOsk(cur); return; }
        cur.click();
    }

    function back() {
        if (osk) { closeOsk(true); return; }
        if (selEdit) { selEdit = false; if (cur) cur.classList.remove('bsgp-edit'); return; }
        sendKey('Escape', 27);
    }

    function tabs() {
        var root = scopeEl() || document, marked = root.querySelectorAll('[data-gp-tab]');
        var all = marked.length ? marked : root.querySelectorAll('[role="tab"]'), out = [];
        for (var i = 0; i < all.length; i++) if (reach(all[i], false)) out.push(all[i]);
        return out;
    }

    function cycleTab(step) {
        if (osk) return;
        var list = tabs();
        if (list.length < 2) return;
        var idx = -1;
        for (var i = 0; i < list.length; i++) if (list[i].matches(TAB_ON)) { idx = i; break; }
        if (idx < 0 && cur) idx = list.indexOf(cur);
        var to = idx < 0 ? (step > 0 ? 0 : list.length - 1) : (idx + step + list.length) % list.length;
        list[to].click();
        // Pages usually rebuild their tab strip on click: pick the same slot up again afterwards.
        setTimeout(function () {
            if (!on || !awake) return;
            var again = tabs();
            if (again[to]) setCur(again[to]);
        }, 40);
    }

    function scrollTarget() {
        for (var p = cur && cur.isConnected ? cur.parentElement : null; p; p = p.parentElement) if (scrollable(p)) return p;
        var now = Date.now();
        if (scrollCache && scrollCache.isConnected && now - scrollCacheAt < 1000) return scrollCache;
        scrollCacheAt = now; scrollCache = null;
        var all = (scopeEl() || document.body || document.documentElement).querySelectorAll('*'), bestA = 0;
        for (var i = 0; i < all.length; i++) {
            var el = all[i];
            if (el.scrollHeight <= el.clientHeight + 1 && el.scrollWidth <= el.clientWidth + 1) continue;
            if (!scrollable(el)) continue;
            var r = rectOf(el), a = r.width * r.height;
            if (a > bestA) { bestA = a; scrollCache = el; }
        }
        return scrollCache;
    }

    // ---- on-screen keyboard ---------------------------------------------------------------------------------------

    function oskPreview() {
        if (!osk || !oskTarget) return;
        var v = oskTarget.value || '';
        osk.firstChild.textContent = oskTarget.type === 'password' ? v.replace(/./g, '•') : v;
    }

    function oskWrite(value) {
        var max = oskTarget.maxLength;
        if (max > 0 && value.length > max) return;
        oskTarget.value = value;
        fire(oskTarget, 'input');
        oskPreview();
    }

    function oskPress(key) {
        if (!oskTarget || !oskTarget.isConnected) { closeOsk(false); return; }
        var v = oskTarget.value || '';
        if (key === 'shift') {
            oskShift = !oskShift;
            var keys = osk.querySelectorAll('button[data-k]');
            for (var i = 0; i < keys.length; i++) {
                var k = keys[i].getAttribute('data-k');
                if (k.length === 1) keys[i].textContent = oskShift ? k.toUpperCase() : k;
                else if (k === 'shift') keys[i].classList.toggle('bsgp-held', oskShift);
            }
            return;
        }
        if (key === 'back') { if (v.length) oskWrite(v.slice(0, -1)); return; }
        if (key === 'enter') {
            var target = oskTarget;
            closeOsk(true);
            ['keydown', 'keyup'].forEach(function (type) {
                target.dispatchEvent(new KeyboardEvent(type, { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true }));
            });
            return;
        }
        oskWrite(v + (key === 'space' ? ' ' : (oskShift ? key.toUpperCase() : key)));
    }

    function oskButton(row, key, label, wide) {
        var b = document.createElement('button');
        b.type = 'button';
        b.tabIndex = -1;
        b.setAttribute('data-gp', '');
        b.setAttribute('data-k', key);
        b.textContent = label;
        if (wide) b.className = 'bsgp-wide';
        row.appendChild(b);
    }

    function openOsk(input) {
        closeOsk(false);
        var labels = opts.labels || {};
        oskTarget = input; oskShift = false;
        osk = document.createElement('div');
        osk.className = 'bsgp-osk';
        var val = document.createElement('div');
        val.className = 'bsgp-osk-val';
        osk.appendChild(val);
        for (var r = 0; r < KEY_ROWS.length; r++) {
            var row = document.createElement('div');
            row.className = 'bsgp-osk-row';
            for (var i = 0; i < KEY_ROWS[r].length; i++) oskButton(row, KEY_ROWS[r][i], KEY_ROWS[r][i], false);
            osk.appendChild(row);
        }
        var last = document.createElement('div');
        last.className = 'bsgp-osk-row';
        oskButton(last, 'shift', labels.shift || LABELS.shift, false);
        oskButton(last, 'space', labels.space || LABELS.space, true);
        oskButton(last, 'back', labels.back || LABELS.back, false);
        oskButton(last, 'enter', labels.enter || LABELS.enter, false);
        osk.appendChild(last);
        osk.addEventListener('mousedown', function (e) { e.preventDefault(); });
        osk.addEventListener('click', function (e) {
            var b = e.target.closest ? e.target.closest('button[data-k]') : null;
            if (b) oskPress(b.getAttribute('data-k'));
        });
        (document.body || document.documentElement).appendChild(osk);
        oskPreview();
        if (cur) cur.classList.remove('bsgp-focus');
        cur = null;
        setCur(osk.querySelector('button[data-k="g"]') || osk.querySelector('button'));
    }

    function closeOsk(commit) {
        if (!osk) return;
        var target = oskTarget;
        if (osk.parentNode) osk.parentNode.removeChild(osk);
        osk = null; oskTarget = null; cur = null;
        if (target && target.isConnected) {
            if (commit) fire(target, 'change');
            if (on && awake) setCur(target);
        }
    }

    // ---- polling --------------------------------------------------------------------------------------------------

    function read() {
        var pads = navigator.getGamepads ? navigator.getGamepads() : [];
        var s = { b: {}, lx: 0, ly: 0, rx: 0, ry: 0 };
        for (var i = 0; i < pads.length; i++) {
            var p = pads[i];
            if (!p || !p.connected) continue;
            for (var name in BTN) {
                var btn = p.buttons[BTN[name]];
                if (btn && (btn.pressed || btn.value > 0.5)) s.b[name] = true;
            }
            var ax = p.axes || [];
            if (Math.abs(ax[0] || 0) > Math.abs(s.lx)) s.lx = ax[0];
            if (Math.abs(ax[1] || 0) > Math.abs(s.ly)) s.ly = ax[1];
            if (Math.abs(ax[2] || 0) > Math.abs(s.rx)) s.rx = ax[2];
            if (Math.abs(ax[3] || 0) > Math.abs(s.ry)) s.ry = ax[3];
        }
        return s;
    }

    function direction(s) {
        if (s.b.UP) return 'up';
        if (s.b.DOWN) return 'down';
        if (s.b.LEFT) return 'left';
        if (s.b.RIGHT) return 'right';
        var ax = Math.abs(s.lx), ay = Math.abs(s.ly);
        if (ax < STICK && ay < STICK) return null;
        return ax > ay ? (s.lx > 0 ? 'right' : 'left') : (s.ly > 0 ? 'down' : 'up');
    }

    function pollable() {
        if (document.visibilityState !== 'visible') return false;
        if (opts.requireFocus !== false && !document.hasFocus()) return false;
        if (typeof opts.isOpen === 'function') { try { if (!opts.isOpen()) return false; } catch (e) { return false; } }
        return true;
    }

    function schedule() {
        if (!on) return;
        raf = requestAnimationFrame(frame);
    }

    function frame(now) {
        raf = 0;
        if (!on) return;
        if (!pollable()) {
            primed = false;
            if (osk) closeOsk(false);
            timer = setTimeout(function () { timer = 0; schedule(); }, 250);
            return;
        }
        var s = read(), dir = direction(s), dt = Math.min(0.05, lastT ? (now - lastT) / 1000 : 0.016);
        lastT = now;
        if (!primed) {
            // Whatever is held when the menu appears (the press that opened it) must not act here.
            primed = true; prev = s.b; heldDir = dir; nextAt = Infinity;
            schedule();
            return;
        }
        var pressed = [];
        for (var name in BTN) if (s.b[name] && !prev[name]) pressed.push(name);
        prev = s.b;
        var step = null;
        if (dir !== heldDir) { heldDir = dir; nextAt = now + REPEAT_FIRST; step = dir; }
        else if (dir && now >= nextAt) { nextAt = now + REPEAT_NEXT; step = dir; }

        if (!awake) {
            if (pressed.length || step) wake();
            schedule();
            return;
        }

        if (cur && cur.isConnected && sized(cur)) {
            if (!cur.classList.contains('bsgp-focus')) cur.classList.add('bsgp-focus');
            if ((++tick % 12) === 0) lastPt = centre(rectOf(cur));
        } else if (now - lostAt > 120) {
            lostAt = now;
            if (osk && !osk.isConnected) closeOsk(false);
            setCur(nearest(candidates(), lastPt));
        }

        if (step) move(step);
        for (var i = 0; i < pressed.length; i++) {
            var b = pressed[i];
            if (b === 'A') activate();
            else if (b === 'B') back();
            else if (b === 'LB') cycleTab(-1);
            else if (b === 'RB') cycleTab(1);
            else if (b === 'X' && osk) oskPress('back');
            else if (b === 'Y' && osk) oskPress('space');
        }

        var sx = Math.abs(s.rx) > SCROLL_DEAD ? s.rx : 0, sy = Math.abs(s.ry) > SCROLL_DEAD ? s.ry : 0;
        if (sx || sy) {
            var box = scrollTarget();
            if (box) { box.scrollTop += sy * SCROLL_SPEED * dt; box.scrollLeft += sx * SCROLL_SPEED * dt; }
        }
        schedule();
    }

    window.addEventListener('mousemove', function (e) {
        if (!awake) return;
        if (e.movementX === 0 && e.movementY === 0) return;
        sleep();
    }, true);

    window.BSGamepad = {
        // options: isOpen() -> bool (poll only while the page's root is shown), labels { shift, space, back, enter },
        // requireFocus = false to poll without document focus.
        enable: function (o) {
            if (o) opts = o;
            if (on) return;
            on = true; primed = false; lastT = 0;
            schedule();
        },
        disable: function () {
            on = false;
            if (raf) cancelAnimationFrame(raf);
            if (timer) clearTimeout(timer);
            raf = 0; timer = 0;
            closeOsk(false);
            sleep();
            if (cur) cur.classList.remove('bsgp-focus', 'bsgp-edit');
            cur = null; lastPt = null;
        },
        // Call after the page rebuilt its content if the ring should re-anchor immediately.
        refresh: function () {
            if (!on || !awake) return;
            accent();
            if (!cur || !cur.isConnected || !reach(cur, false)) setCur(nearest(candidates(), lastPt));
        },
        isActive: function () { return on && awake; },
    };
})();
