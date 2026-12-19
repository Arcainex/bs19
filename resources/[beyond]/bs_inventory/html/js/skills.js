// SKILLS tab: the survivor field manual. Each skill is a chapter of a printed manual. Its qualification chart places
// every perk at the level it needs and wires it to the perk it comes after; XP is pencilled along the level rule and
// owned perks are stamped. Talks to client/cl_skills.lua through skillsList / skillsTrain / skillsUnlock / skillsRespec.
(() => {
    const root = document.getElementById('skillsRoot');
    if (!root) return;
    const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
    const T = (key, fallback, vars) => {
        let s = window.BSI18n?.t ? BSI18n.t(key, {fallback}) : fallback;
        if (vars) s = String(s).replace(/\{(\w+)\}/g, (m, n) => vars[n] !== undefined ? vars[n] : m);
        return s;
    };
    const ORDER = ['combat', 'survival', 'crafting', 'medical', 'lockpicking', 'fishing', 'parkour', 'fighting'];
    let data = null, selected = '', busy = false, error = '', opened = false, pendingConfirm = null;
    let flash = null, trained = null, soundEnabled = true, peek = null, sizeKey = '', lastW = 0, plan = null;
    const pick = {};
    try { soundEnabled = localStorage.getItem('bs-skills-sound') !== 'off'; } catch {}
    const still = () => { try { return matchMedia('(prefers-reduced-motion: reduce)').matches; } catch { return false; } };
    const pad2 = n => String(Math.max(0, Number(n) || 0)).padStart(2, '0');
    const num = n => Number(n) || 0;

    // Pictograms. One printed style for every chapter and perk: ink strokes on a 24 grid, one flat area (.f) in the
    // second ink and knock-outs (.k) in paper. A perk a server adds without a drawing gets its chapter's mark.
    const CAT = {
        combat: '<path d="M4.2 19.8 15.6 8.4"/><path d="M15.6 8.4c.9-1.7 2.9-2.4 4.4-1.3"/><path class="f" d="M19.9 18.5l-1.4 1.4L6.4 9.3C5.1 7.9 5.3 6.8 6 6.1s1.8-.9 3.2.4z"/>',
        survival: '<circle cx="12" cy="12" r="8.6"/><path class="f" d="M12 5.4l2.3 6.6H9.7z"/><path d="M9.7 12 12 18.6 14.3 12"/><path d="M12 1.6v1.8M12 20.6v1.8M1.6 12h1.8M20.6 12h1.8"/>',
        crafting: '<path d="M4.4 19.6 13.8 10.2"/><path class="f" d="M12.3 6.1l5.6 5.6-2.2 2.2-5.6-5.6z"/><path d="M19.6 19.6 10.6 10.6"/><path d="M10.6 10.6A3.4 3.4 0 0 1 5.6 5.7l2 2 1.6-.4.4-1.6-2-2a3.4 3.4 0 0 1 3 4.9"/>',
        medical: '<path d="M4 7.5h16v12H4z"/><path d="M9 7.5V5h6v2.5"/><path class="f" d="M10.6 10h2.8v2.4h2.4v2.8h-2.4v2.4h-2.8v-2.4H8.2v-2.8h2.4z"/>',
        lockpicking: '<path d="M8 11V8a4 4 0 0 1 8 0v3"/><path d="M5.5 11h13v9.5h-13z"/><path class="f" d="M12 13.6a1.5 1.5 0 0 1 .8 2.8v2.2h-1.6v-2.2a1.5 1.5 0 0 1 .8-2.8z"/><path d="M14.5 17.2 22 21.5"/>',
        fishing: '<path d="M15 3.5v9.8a4.5 4.5 0 0 1-9 0v-1.6"/><path d="M6 11.7 3.9 13.8M6 11.7l2 1.6"/><circle class="f" cx="15" cy="3.2" r="1.7"/><path d="M2.5 21c1.6-1.3 3.2-1.3 4.8 0s3.2 1.3 4.8 0 3.2-1.3 4.8 0 3.2 1.3 4.6 0"/>',
        parkour: '<circle class="f" cx="15.6" cy="4.3" r="2"/><path d="M14.6 7.4 11 12.2M13.2 9.3l4.3 1.7M12.6 9 8.4 8.2M11 12.2 5.6 10.6M11 12.2l3.4 3.4-1.2 4.6"/><path d="M2.5 15.5h9.5M4 15.5v5M10.5 15.5v5"/>',
        fighting: '<path d="M6.6 11V8.6a1.8 1.8 0 0 1 3.6 0V11M10.2 10V7.6a1.8 1.8 0 0 1 3.6 0V10M13.8 10V8.2a1.8 1.8 0 0 1 3.6 0V11"/><path d="M6.6 11H5.4a1.8 1.8 0 0 0 0 3.6"/><path class="f" d="M5.4 14.6h12v.6a6 6 0 0 1-6 6h-1.2a4.8 4.8 0 0 1-4.8-4.8z"/>',
        generic: '<path d="M4 4h16v16H4z"/><path class="f" d="M10.5 7h3v3.5H17v3h-3.5V17h-3v-3.5H7v-3h3.5z"/>',
    };
    const tally = n => `<path d="${Array.from({length: n}, (_, i) => `M${18.6 + i * 1.9} 15.5v5`).join('')}" class="t"/>`;
    const CARRY = '<circle class="f" cx="8.6" cy="3.6" r="1.8"/><path class="f" d="M3.4 6.6h12.2a1.5 1.5 0 0 1 0 3H3.4z"/><circle class="f" cx="17.6" cy="6.2" r="1.6"/><path d="M8.6 9.6v5.2l-2 6M8.6 14.8l2.2 6"/>';
    const PERK = {
        steady_hands: '<path class="f" d="M3 6.5h16.5v3.6h-8.8l-.8 1.4H8L6.8 18.6H3.4l1.5-8.5H3z"/><path d="M10.2 10.1v2.4c0 .8.6 1.3 1.3 1.3h1.3"/><path d="M14.5 15h7M16.5 18.5h5"/>',
        heavy_swing: '<path d="M6.5 20.5 17.2 7c.9-1.2 2.7-1.4 3.5-.3"/><path d="M3.2 13A9 9 0 0 1 8.8 4.4M2.8 8A12 12 0 0 1 5.6 3.8"/>',
        executioner: '<circle cx="12" cy="11.5" r="9"/><path d="M12 .8v3.2M12 19v3.2M1.3 11.5h3.2M19.5 11.5h3.2"/><path class="f" d="M12 5.6a4.6 4.6 0 0 1 4.6 4.6v2l-1.1.9v2.3H8.5v-2.3l-1.1-.9v-2a4.6 4.6 0 0 1 4.6-4.6z"/><circle class="k" cx="10.2" cy="10.6" r="1.1"/><circle class="k" cx="13.8" cy="10.6" r="1.1"/>',
        butcher: '<path class="f" d="M3 5h12v8.6H5.6L3 11z"/><circle class="k" cx="6.2" cy="7.8" r="1.1"/><path d="M15 7.6h4.6a1.3 1.3 0 0 1 0 2.6H15"/><path d="M5 17.5h10M7 20.5h6"/>',
        field_armourer: '<path class="f" d="M4.5 11h6v9.5h-6z"/><path d="M4.5 11c0-3 1.3-5.6 3-6.8 1.7 1.2 3 3.8 3 6.8"/><path d="M13.5 20.5l5.6-5.6"/><path d="M19.1 14.9a3 3 0 1 1 1.9-4.9l-1.8 1.4.4 1.3 1.3.4 1.4-1.8"/>',
        iron_stomach: '<path d="M6 6.5v11.2c0 1.4 2.7 2.6 6 2.6s6-1.2 6-2.6V6.5"/><ellipse cx="12" cy="6.5" rx="6" ry="2.5"/><path class="f" d="M6 10.5h12v4.8H6z"/>',
        scoped_focus: '<path d="M2.5 12S6 7 12 7s9.5 5 9.5 5-3.5 5-9.5 5-9.5-5-9.5-5z"/><circle class="f" cx="12" cy="12" r="3"/><path d="M12 1.5v3M12 19.5v3"/>',
        dodge_roll: '<path d="M18.6 9.4A7 7 0 1 0 19 14.5"/><path class="f" d="M21.4 5.4l-.6 5.4-5-1.6z"/><path d="M2.5 21.5h19"/>',
        scavenger: '<path d="M4 10h16v10.5H4z"/><path d="M4 10 2.4 6.4h8.2L12 10M20 10l1.6-3.6h-8.2L12 10"/><path class="f" d="M9.6 13.5h4.8v3H9.6z"/>',
        break_fall: '<path d="M5.5 2.5v6.5"/><path class="f" d="M2.8 8.6h5.4L5.5 12.4z"/><path d="M6.4 17.4a4.2 4.2 0 1 1 7.8 2.1"/><path class="f" d="M15.7 17.5l-1 3.9-3.1-2.3z"/><path d="M2 21.5h20"/>',
        ghost: '<path d="M2.5 12S6 7 12 7s9.5 5 9.5 5-3.5 5-9.5 5-9.5-5-9.5-5z"/><circle class="f" cx="12" cy="12" r="2.7"/><path d="M4 20.5 20 3.5"/>',
        fireman_carry: CARRY + tally(1),
        fireman_carry_2: CARRY + tally(2),
        fireman_carry_3: CARRY + tally(3),
        efficient: '<path d="M12 2.5v3.2M12 18.3v3.2M2.5 12h3.2M18.3 12h3.2M5.3 5.3l2.3 2.3M16.4 16.4l2.3 2.3M5.3 18.7l2.3-2.3M16.4 7.6l2.3-2.3"/><circle class="f" cx="12" cy="12" r="5.2"/><circle class="k" cx="12" cy="12" r="1.9"/>',
        fortifier: '<path d="M2.5 6h19M2.5 12h19M2.5 18h19M6 3.5v17M18 3.5v17"/><path class="f" d="M2.6 10.2 20.8 4l.6 2-18.2 6.2z"/>',
        field_medic: '<circle cx="12" cy="13.5" r="7.6"/><path d="M9.8 2.5h4.4M12 2.5v3.4M18.6 6.6l1.6-1.6"/><path class="f" d="M10.9 9.3h2.2v3.1h3.1v2.2h-3.1v3.1h-2.2v-3.1H7.8v-2.2h3.1z"/>',
        triage: '<circle cx="8.5" cy="12" r="5.8"/><circle class="f" cx="8.5" cy="12" r="2.2"/><path d="M8.5 6.2h12.3v11.6H8.5"/><path class="f" d="M13.2 8.6h2.6v6.8h-2.6z"/>',
        pk_basics: '<path d="M2.5 17h9M4 17v4M10 17v4"/><path d="M1.8 14.5C4.6 6 11.4 5.6 14.6 12" stroke-dasharray="2.2 2"/><path class="f" d="M16.4 14.6l-4-1.6 3.2-2.2z"/><path d="M14 21h8"/>',
        pk_advanced: '<path class="f" d="M14.5 3h6.2v18h-6.2z"/><path d="M2.5 21c4.8 0 8.8-4.4 10.8-12.5" stroke-dasharray="2.2 2"/><path d="M10.8 8.6l2.5-2.8 1 3.6"/><path d="M2 21h12"/>',
        pk_high_reach: '<path class="f" d="M2.5 5.5h11v3.2h-11z"/><path d="M8 21V11.5"/><path d="M4.8 14.3 8 11.1l3.2 3.2"/><path d="M15.5 5.5h6"/>',
        pk_long_slide: '<path d="M2 19h20"/><path d="M3.5 15.5h11.5"/><path class="f" d="M15 12.4l6 3.1-6 3.1z"/><path d="M3.5 12h5M5.5 8.6h4.5"/>',
        pk_wall_runner: '<path class="f" d="M2.5 3h19v5.2h-19z"/><path d="M2.5 13.2H16" stroke-dasharray="2.4 2"/><path class="f" d="M15.6 10.2l5.4 3-5.4 3z"/><path d="M2.5 21h19"/>',
        pk_double_wall: '<path class="f" d="M2 3h4.2v18H2zM17.8 3H22v18h-4.2z"/><path d="M7.8 19.5 16.2 13 7.8 6.5" stroke-dasharray="2.2 2"/><path d="M14.4 5.2 16.8 4l-.4 2.7"/>',
        pk_cat_balance: '<path class="f" d="M2 14h20v3.4H2z"/><path d="M5 9.5h14"/><path d="M7.6 6.9 5 9.5l2.6 2.6M16.4 6.9 19 9.5l-2.6 2.6"/><path d="M5 21h14"/>',
        pk_spring_heels: '<path d="M5.5 21h13"/><path d="M8 18.3h8L8 15.8h8L8 13.3h8L8 10.8h8"/><path class="f" d="M6.5 6h11v2.8h-11z"/><path d="M12 5.5V2"/>',
        pk_steady_breath: '<path d="M2.5 8.6h10.2A3 3 0 1 0 9.7 5.6"/><path d="M2.5 12.6h14.5a3 3 0 1 1-3 3"/><path d="M2.5 16.6h6"/><circle class="f" cx="20" cy="6.6" r="1.7"/>',
        pk_iron_grip: '<path class="f" d="M2 4.5h20v2.8H2z"/><path d="M6.5 7.3v3.9a2 2 0 0 0 4 0V7.3M10.5 7.3v3.9a2 2 0 0 0 4 0V7.3M14.5 7.3v3.4a2 2 0 0 0 4 0V7.3"/><path d="M8.5 13.2V21M15.5 13.2V21"/>',
        pk_soft_landing: '<path d="M12 2v8.8"/><path class="f" d="M8.4 9.6h7.2L12 13.8z"/><path d="M2.8 18.2c3.4-2.8 15-2.8 18.4 0"/><path d="M2 21.5h20"/>',
        pk_pack_mule: '<path d="M6.5 8.5a5.5 5.5 0 0 1 11 0v12h-11z"/><path d="M9.8 8.5V5.8a2.2 2.2 0 0 1 4.4 0v2.7"/><path class="f" d="M8.8 13h6.4v4.4H8.8z"/><path d="M4 21.5h16"/>',
        pk_second_wind: '<path d="M2.5 10h9.6a3 3 0 1 0-3-3"/><path d="M2.5 14h13a3 3 0 1 1-3 3"/><path class="f" d="M17.6 2.5h2.4v2.8h2.8v2.4H20v2.8h-2.4V7.7h-2.8V5.3h2.8z"/>',
        pk_marathon: '<path d="M3.5 21.5 9 2.5M20.5 21.5 15 2.5"/><path d="M12 19v2.5M12 13.2v2.6M12 7.8v2.2M12 3v1.6"/><path class="f" d="M15.6 3.5h5l-1.1 1.7 1.1 1.7h-5z"/>',
        pk_cat_landing: '<path class="f" d="M12 12.2c3.1 0 5.7 2.7 5.7 5.2 0 1.8-1.8 2.6-3.2 2.1-1.4-.5-1.7-.8-2.5-.8s-1.1.3-2.5.8c-1.4.5-3.2-.3-3.2-2.1 0-2.5 2.6-5.2 5.7-5.2z"/><circle class="f" cx="5.6" cy="9.8" r="1.9"/><circle class="f" cx="9.4" cy="6" r="2"/><circle class="f" cx="14.6" cy="6" r="2"/><circle class="f" cx="18.4" cy="9.8" r="1.9"/>',
        pk_quick_recovery: '<circle cx="12" cy="12" r="6.2"/><path d="M12 2v3.6M12 18.4V22M2 12h3.6M18.4 12H22"/><path class="f" d="M11.2 8.2h1.6v3.5l2.4 1.6-.9 1.3-3.1-2.1z"/>',
        pk_breakaway: '<path d="M9.6 14.4 7 17a3 3 0 0 1-4.2-4.2l2.6-2.6a3 3 0 0 1 4.2 0"/><path class="f" d="M14.2 9.8 17 7a3 3 0 0 1 4.2 4.2l-2.8 2.8a3 3 0 0 1-4.2 0l1.3-1.3a1.2 1.2 0 0 0 1.6 0l2.8-2.8a1.2 1.2 0 0 0-1.6-1.6l-2.8 2.8z"/><path d="M10.4 4.2l.8 2.6M4.2 9.6l2.6.6M13.6 19.8l-.8-2.6M19.8 14.4l-2.6-.6"/>',
        pk_adrenaline: '<path d="M2 13h4.2l2.1-5.4 3.4 10.6 3.1-13.4 2.6 8.2H22"/>',
        pk_shake_off: '<circle class="f" cx="12" cy="4.6" r="2"/><path d="M12 7.8v7.4l-3 6.3M12 15.2l3 6.3M7.6 10.6l4.4-1.6 4.4 1.6"/><path d="M4.4 7 2.6 8.6M4.6 12 2.4 12.4M19.6 7l1.8 1.6M19.4 12l2.2.4"/>',
        pk_low_profile: '<path d="M2 6.5h20" stroke-dasharray="2.2 2"/><circle class="f" cx="8.6" cy="11.6" r="1.9"/><path d="M10.2 13.2 15 14.8l-1.4 5.4M15 14.8l3.4 2.6 1 3M10.8 14.4l-3 3"/><path d="M2 21.5h20"/>',
        pk_ghost_runner: '<circle cx="14.5" cy="12" r="6.2"/><path d="M14.5 3.8v3.6M14.5 16.6v3.6M20.7 12h1.8M8.3 12h1.8"/><circle class="f" cx="14.5" cy="12" r="1.4"/><path d="M1.5 9h4.2M1 12h4.2M1.5 15h4.2"/>',
        pk_escape_artist: '<path d="M4 21V3h9.5v4M13.5 17v4H4"/><path class="f" d="M4 3l6.4 2.2V22L4 21z"/><path d="M14 12h8"/><path d="M19 8.8l3.2 3.2-3.2 3.2"/>',
    };
    const svg = (body, cls) => `<svg class="mn-ico${cls ? ' ' + cls : ''}" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><g>${body}</g></svg>`;
    const catIcon = id => svg(CAT[id] || CAT.generic);
    const perkIcon = (p, tree) => {
        let body = PERK[p.id];
        if (!body) { const m = /^(.*)_(\d)$/.exec(p.id); if (m && PERK[m[1]]) body = PERK[m[1]] + tally(+m[2]); }
        return svg(body || CAT[tree] || CAT.generic);
    };

    // Seeded randomness: the hand-drawn marks and the worn page edge look the same on every render.
    const hash = s => { let h = 2166136261; for (const c of String(s)) { h ^= c.charCodeAt(0); h = Math.imul(h, 16777619); } return h >>> 0; };
    const rng = seed => () => { seed = (seed + 0x6D2B79F5) >>> 0; let t = seed; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };

    // A pencil loop around a perk you can take now: two quick passes that never quite close.
    function pencilLoop(id, w, h) {
        const r = rng(hash(id)), cx = w / 2, cy = h / 2;
        let d = '';
        for (let pass = 0; pass < 2; pass++) {
            const start = -2.2 + r() * .6, sweep = Math.PI * 2 * (pass ? .78 : 1.06), ph = r() * 6, n = 30;
            for (let i = 0; i <= n; i++) {
                const a = start + sweep * i / n;
                const k = 1 + .045 * Math.sin(a * 2 + ph) + .025 * Math.sin(a * 3 + ph * 2) - pass * .035;
                d += `${i ? 'L' : 'M'}${(cx + Math.cos(a) * (w / 2 - 2) * k).toFixed(1)} ${(cy + Math.sin(a) * (h / 2 - 2) * k).toFixed(1)}`;
            }
        }
        return `<svg class="mn-loop" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" aria-hidden="true"><path d="${d}"/></svg>`;
    }

    // A pencil tick for a met requirement.
    const tick = id => { const r = rng(hash(id + 't')); const j = () => (r() - .5) * 1.2; return `<svg viewBox="0 0 14 14" aria-hidden="true"><path d="M${(2 + j()).toFixed(1)} ${(7.5 + j()).toFixed(1)}L${(5.6 + j()).toFixed(1)} ${(11 + j()).toFixed(1)}L${(12.5 + j()).toFixed(1)} ${(1.5 + j()).toFixed(1)}"/></svg>`; };

    // The page edge: straight at the binding, small nicks and the odd tear elsewhere, a folded bottom-right corner.
    function edge(seed) {
        const r = rng(hash(seed)), pts = ['0 0', '100% 0'];
        const side = (n, f) => { for (let i = 1; i < n; i++) { const deep = r() < .08 ? 2.5 + r() * 3 : r() * 1.5; pts.push(f(i / n, deep)); } };
        side(26, (t, d) => `calc(100% - ${d.toFixed(1)}px) ${(t * 96).toFixed(2)}%`);
        pts.push('100% calc(100% - 30px)', 'calc(100% - 30px) 100%');
        side(30, (t, d) => `${((1 - t) * 96).toFixed(2)}% calc(100% - ${d.toFixed(1)}px)`);
        pts.push('0 100%');
        side(26, (t, d) => `${d.toFixed(1)}px ${((1 - t) * 100).toFixed(2)}%`);
        return `polygon(${pts.join(',')})`;
    }

    const post = async (action, body = {}) => {
        const response = await fetch(`https://${GetParentResourceName()}/${action}`, {method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify(body)});
        if (!response.ok) throw new Error(T('sk.failed', 'That did not go through. Try again.'));
        return response.json();
    };

    async function refresh() {
        try {
            const next = await post('skillsList');
            if (!next.ok) throw new Error(next.error || T('sk.unavailable', 'Skills are unavailable.'));
            data = next; error = '';
        } catch (e) { error = e.message; }
        render();
    }

    // One state per perk. Shape and marks carry the meaning; colour only repeats it.
    function stateOf(p, points) {
        if (p.owned) return p.pending ? 'inactive' : 'owned';
        if (p.trainer) return p.available ? 'trainer' : 'locked';
        if (!p.available) return 'locked';
        if (p.pending) return 'inactive';
        return points >= num(p.cost) ? 'open' : 'short';
    }
    const stateWord = (p, st) => ({
        owned: T('sk.st_owned', 'LEARNED'), inactive: T('sk.st_inactive', 'NOT ACTIVE YET'), open: T('sk.st_open', 'READY TO UNLOCK'),
        short: T('sk.st_short', 'NEED {n} PT', {n: num(p.cost)}), trainer: T('sk.st_trainer', 'TRAINER ONLY'), locked: T('sk.st_locked', 'LOCKED'),
    })[st];

    const treeList = () => Object.entries(data?.skills || {}).sort(([a], [b]) => ((ORDER.indexOf(a) + 1 || 99) - (ORDER.indexOf(b) + 1 || 99)) || a.localeCompare(b));

    // Sizes follow the space the inventory gives the tab (1080p, 900p, 720p class), not the window.
    const SIZES = {
        l: { badge: 44, font: 13, gut: 11, gap: 5, line: 15, foot: 2, labelMax: 156, rowMax: 128 },
        m: { badge: 40, font: 12.5, gut: 10, gap: 4, line: 15, foot: 2, labelMax: 140, rowMax: 112 },
        s: { badge: 32, font: 11.5, gut: 9, gap: 3, line: 14, foot: 1, labelMax: 118, rowMax: 84 },
    };
    const sizeOf = () => {
        const w = root.clientWidth || 1170, h = root.clientHeight || 960;
        return w >= 1060 && h >= 860 ? 'l' : w >= 900 && h >= 720 ? 'm' : 's';
    };
    // Label width from the real face when the canvas can measure it; a generous estimate otherwise.
    let ruleCtx = null;
    const labelPx = (s, z) => {
        const text = String(s).toUpperCase();
        try {
            ruleCtx = ruleCtx || document.createElement('canvas').getContext('2d');
            ruleCtx.font = `700 ${z.font}px 'BS Cond', 'Bahnschrift Condensed', 'Arial Narrow', sans-serif`;
            return Math.ceil(ruleCtx.measureText(text).width + text.length * z.font * .05 + 10);
        } catch { return Math.ceil(text.length * z.font * .56 + 10); }
    };

    // The chart. x is the level a perk needs; rows only keep labels apart. A perk that follows another sits on the same
    // row when nothing is in between, otherwise it is wired through the gap above its own row. Parkour keeps its branches.
    function layout(tree, z, W, avail) {
        const perks = tree.perks || [], maxLv = Math.max(1, num(tree.maxLevel) || 20);
        const byId = Object.fromEntries(perks.map(p => [p.id, p]));
        const groups = [];
        perks.forEach(p => { const g = p.branch || ''; if (!groups.includes(g)) groups.push(g); });
        groups.sort((a, b) => (b === '') - (a === ''));
        const named = groups.length > 1, half = z.badge / 2;
        const padL = (named ? 26 : 0) + half + 18, padR = half + 12;
        const lvPx = Math.max(8, (W - padL - padR) / maxLv);
        const xOf = lv => padL + Math.min(maxLv, Math.max(0, num(lv))) * lvPx;
        const ext = p => {
            const x = xOf(p.requires), w = Math.min(z.labelMax, Math.max(z.badge, labelPx(p.label, z)));
            const flip = x - half + w > W - 2;
            return flip ? { x, w, flip, a: x + half - w, b: x + half } : { x, w, flip, a: x - half, b: x - half + w };
        };
        const byLevel = (a, b) => num(a.requires) - num(b.requires) || (a.order || 99) - (b.order || 99) || a.id.localeCompare(b.id);
        const place = spread => groups.map(g => {
            const members = perks.filter(p => (p.branch || '') === g);
            const inGroup = id => members.some(m => m.id === id);
            const order = [];
            const walk = p => { if (order.includes(p)) return; order.push(p); members.filter(c => c.needsPerk === p.id).sort(byLevel).forEach(walk); };
            members.filter(p => !(p.needsPerk && inGroup(p.needsPerk))).sort(byLevel).forEach(walk);
            members.forEach(p => { if (!order.includes(p)) order.push(p); });
            const lanes = [], at = {}, chain = {};
            const free = (i, a, b, except) => !(lanes[i] || []).some(s => s.id !== except && a < s.b + 8 && b + 8 > s.a);
            order.forEach(p => {
                const e = ext(p), parent = p.needsPerk && inGroup(p.needsPerk) ? byId[p.needsPerk] : null;
                let lane = -1;
                if (parent && at[parent.id] !== undefined) {
                    const pl = at[parent.id], pe = ext(parent);
                    if (!e.flip && pe.x < e.x && free(pl, e.a - 12, e.b) && free(pl, pe.x + half, e.b, parent.id)) {
                        lane = pl; chain[p.id] = true;
                        lanes[pl].push({ a: pe.x + half, b: e.b, id: p.id });
                    }
                }
                if (lane < 0 && !spread) for (let i = 0; i < lanes.length && lane < 0; i++) if (free(i, e.a - 12, e.b)) lane = i;
                if (lane < 0) lane = lanes.length;
                (lanes[lane] = lanes[lane] || []).push({ a: e.a - 12, b: e.b, id: p.id });
                at[p.id] = lane;
            });
            return { g, lanes: lanes.length, at, chain, members };
        });
        const lines = perks.some(p => labelPx(p.label, z) > z.labelMax) ? 2 : 1;
        const content = z.badge + z.gap + z.line * lines;
        const base = z.gut + content + z.foot, gapG = named ? 12 : 0;
        const fits = pl => pl.reduce((n, x) => n + x.lanes, 0) * base + gapG * (pl.length - 1) <= avail;
        let placed = place(true);
        if (!fits(placed)) placed = place(false);
        const rows = placed.reduce((n, x) => n + x.lanes, 0);
        const rowH = Math.max(base, Math.min(z.rowMax, rows ? (avail - 8 - gapG * (placed.length - 1)) / rows : base));
        const nodes = [], bands = [];
        let y = 0, row = 0;
        placed.forEach((G, gi) => {
            if (gi) y += gapG;
            const top = y;
            for (let i = 0; i < G.lanes; i++) {
                const rowTop = y, badgeTop = rowTop + Math.max(z.gut, Math.round((rowH - content) / 2));
                G.members.filter(p => G.at[p.id] === i).forEach(p => {
                    const e = ext(p);
                    nodes.push({ p, x: e.x, w: e.w, flip: e.flip, y: badgeTop, rowTop, row: row, chain: !!G.chain[p.id] });
                });
                y += rowH; row++;
            }
            // The band rule sits in the gap between branches, clear of the wires that run along a row's top.
            bands.push({ g: G.g, top: gi ? top - gapG / 2 : 0, bottom: y + (gi < placed.length - 1 ? gapG / 2 : 0), members: G.members });
        });
        return { nodes, bands, named, height: Math.ceil(y) + 6, W, xOf, lvPx, maxLv, half, padL, lines, rowH, byId };
    }

    // The level rule across the top of the chart: printed ticks, pencil hatching for the XP you have.
    function ruler(tree, L) {
        const lv = Math.min(num(tree.level), L.maxLv), maxed = num(tree.level) >= L.maxLv;
        const frac = maxed ? 0 : num(tree.xpToNext) ? Math.min(1, num(tree.xp) / num(tree.xpToNext)) : 0;
        const every = L.lvPx >= 22 ? 1 : 2;
        let ticks = '';
        for (let i = 0; i <= L.maxLv; i++) {
            const show = i % every === 0 || i === lv;
            ticks += `<i class="mn-tick${i % 5 === 0 ? ' is-major' : ''}${i === lv ? ' is-you' : ''}" style="left:${L.xOf(i).toFixed(1)}px">${show ? `<span class="sk-num">${i}</span>` : ''}</i>`;
        }
        const x0 = L.xOf(0), xl = L.xOf(lv), xn = maxed ? xl : L.xOf(lv + 1);
        const grow = trained && trained.tree === selected ? ` is-grow" style="--from:${Math.max(0, L.xOf(trained.lv) + (L.xOf(trained.lv + 1) - L.xOf(trained.lv)) * trained.frac - x0).toFixed(1)}px;` : '" style="';
        return `<span class="mn-hatch${grow}left:${x0}px;width:${(xl - x0).toFixed(1)}px"></span>
            ${frac > 0 ? `<span class="mn-hatch mn-hatch--part" style="left:${xl.toFixed(1)}px;width:${((xn - xl) * frac).toFixed(1)}px"></span>` : ''}
            <span class="mn-ruler__line" style="left:${x0}px;width:${(L.xOf(L.maxLv) - x0).toFixed(1)}px"></span>${ticks}
            <span class="mn-ruler__you" style="left:${xl.toFixed(1)}px">${pencilLoop(selected + lv, 30, 24)}</span>`;
    }

    // Wires: solid once the perk they come from is yours, dashed before. Square corners, like the rest of the print.
    function wires(L, z) {
        const ch = 10, at = Object.fromEntries(L.nodes.map(n => [n.p.id, n]));
        const paths = L.nodes.filter(n => n.p.needsPerk && at[n.p.needsPerk]).map(n => {
            const P = at[n.p.needsPerk], yp = P.y + L.half, yc = n.y + L.half;
            let d;
            if (n.chain) d = `M${(P.x + L.half).toFixed(1)} ${yp}H${(n.x - L.half - 2).toFixed(1)}`;
            else {
                const gy = Math.round(n.rowTop + (n.y - n.rowTop) / 2);
                d = `M${(P.x - L.half).toFixed(1)} ${yp}H${(P.x - L.half - ch).toFixed(1)}V${gy}H${(n.x - L.half - ch).toFixed(1)}V${yc}H${(n.x - L.half - 2).toFixed(1)}`;
            }
            return `<path class="mn-wire${P.p.owned ? ' is-live' : ''}" d="${d}" marker-end="url(#mnArrow${P.p.owned ? 'L' : ''})"/>`;
        }).join('');
        return `<svg class="mn-wires" width="${L.W}" height="${L.height}" viewBox="0 0 ${L.W} ${L.height}" aria-hidden="true">
            <defs><marker id="mnArrowL" viewBox="0 0 6 6" refX="5" refY="3" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 0L6 3 0 6z" class="mn-head-live"/></marker>
            <marker id="mnArrow" viewBox="0 0 6 6" refX="5" refY="3" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 0L6 3 0 6z" class="mn-head-dim"/></marker></defs>${paths}</svg>`;
    }

    function node(n, tree, points, z, current) {
        const p = n.p, st = stateOf(p, points);
        const cost = p.owned || p.trainer ? '' : `<i class="mn-cost sk-num">${num(p.cost)}</i>`;
        const mark = p.trainer && !p.owned ? `<i class="mn-whistle">${esc(T('sk.trainer_mark', 'T'))}</i>` : '';
        const loop = st === 'open' ? pencilLoop(p.id, z.badge + 18, z.badge + 16) : '';
        return `<button class="mn-node mn-node--${st}${n.flip ? ' is-flip' : ''}${flash === p.id ? ' is-new' : ''}${p.id === current ? ' is-pick' : ''}" data-node="${esc(p.id)}"
            style="left:${(n.flip ? n.x + L_half(z) - n.w : n.x - L_half(z)).toFixed(1)}px;top:${n.y}px;width:${n.w}px" aria-label="${esc(p.label)}, ${esc(T('sk.level', 'LV {n} / {max}', {n: num(p.requires), max: tree.maxLevel}))}, ${esc(stateWord(p, st))}">
            <span class="mn-badge">${perkIcon(p, selected)}${cost}${mark}${p.owned ? '<i class="mn-seal" aria-hidden="true"></i>' : ''}${loop}</span>
            <span class="mn-node__name">${esc(p.label)}</span></button>`;
    }
    const L_half = z => z.badge / 2;

    function plotHtml(tree, points, L, z) {
        const current = currentPick(tree, points)?.id;
        const lv = Math.min(num(tree.level), L.maxLv);
        const bands = L.named ? L.bands.map((b, i) => `<div class="mn-band${i % 2 ? ' is-alt' : ''}" style="top:${b.top}px;height:${b.bottom - b.top}px">
                <span class="mn-band__name" style="max-height:${Math.max(30, b.bottom - b.top - 14)}px">${esc(T('sk.branch_' + (b.g || 'none'), (b.g || 'training').toUpperCase()))}${b.bottom - b.top >= 110 ? ` <i class="sk-num">${b.members.filter(p => p.owned).length}/${b.members.length}</i>` : ''}</span></div>`).join('') : '';
        return `${bands}<i class="mn-youline" style="left:${L.xOf(lv).toFixed(1)}px;height:${L.height}px" aria-hidden="true"></i>
            ${wires(L, z)}<i class="mn-drop" aria-hidden="true"></i>${L.nodes.map(n => node(n, tree, points, z, current)).join('')}`;
    }

    // The perk the drill card shows: what the mouse is over, else what was picked, else the best next step.
    function currentPick(tree, points) {
        const perks = tree.perks || [];
        const want = peek || pick[selected];
        return perks.find(p => p.id === want)
            || perks.find(p => stateOf(p, points) === 'open')
            || perks.find(p => !p.owned && p.available)
            || perks.find(p => !p.owned) || perks[0] || null;
    }

    function card(tree, points) {
        const p = currentPick(tree, points);
        if (!p) return '';
        const st = stateOf(p, points), perks = tree.perks || [];
        const lvOk = num(p.requires) <= num(tree.level);
        const parent = p.needsPerk ? perks.find(x => x.id === p.needsPerk) : null;
        const reqs = [[lvOk, T('sk.req_level', 'LEVEL {n}', {n: num(p.requires)}), lvOk ? '' : T('sk.req_you', 'YOU ARE {n}', {n: num(tree.level)})]];
        if (parent) reqs.push([!!parent.owned, T('sk.after', 'After {perk}', {perk: parent.label}), '']);
        if (p.trainer) reqs.push([!!p.owned, T(p.trainer === 'advanced' ? 'sk.req_trainer_adv' : 'sk.req_trainer', p.trainer === 'advanced' ? 'A HIDDEN TRAINER' : 'A SAFEZONE TRAINER'), '']);
        else reqs.push([p.owned || points >= num(p.cost), T(num(p.cost) === 1 ? 'sk.req_pt1' : 'sk.req_pts', num(p.cost) === 1 ? '{n} POINT' : '{n} POINTS', {n: num(p.cost)}), p.owned || points >= num(p.cost) ? '' : T('sk.req_have', 'YOU HAVE {n}', {n: points})]);
        const idx = perks.indexOf(p) + 1, sec = treeList().findIndex(([id]) => id === selected) + 1;
        let act;
        if (st === 'open') act = `<button class="mn-btn mn-btn--sign" data-perk="${esc(p.id)}" ${busy ? 'disabled' : ''}>${esc(T('sk.unlock_cost', 'UNLOCK · {n} PT', {n: num(p.cost)}))}</button>`;
        else if (p.owned) act = `<span class="mn-stamp${flash === p.id ? ' is-new' : ''}">${esc(T('sk.stamp', 'QUALIFIED'))}</span>${p.pending ? `<span class="mn-pencil">${esc(T('sk.st_inactive', 'NOT ACTIVE YET'))}</span>` : ''}`;
        else if (st === 'short') act = `<button class="mn-btn mn-btn--sign" disabled>${esc(T('sk.unlock_cost', 'UNLOCK · {n} PT', {n: num(p.cost)}))}</button><span class="mn-pencil">${esc(T('sk.st_short', 'NEED {n} PT', {n: num(p.cost)}))}</span>`;
        else act = `<span class="mn-verdict mn-verdict--${st}">${esc(stateWord(p, st))}</span>`;
        return `<div class="mn-card__plate mn-card__plate--${st}">${perkIcon(p, selected)}</div>
            <div class="mn-card__text"><span class="mn-card__ref sk-num">${esc(T('sk.perk_ref', 'PERK {n}', {n: `${pad2(sec)}.${pad2(idx)}`}))}</span>
                <h2>${esc(p.label)}</h2><p>${esc(p.description)}</p></div>
            <ul class="mn-req">${reqs.map(([ok, text, aside], i) => `<li class="${ok ? 'is-met' : ''}"><span class="mn-box">${ok ? tick(p.id + i) : ''}</span><span>${esc(text)}${aside ? ` <em class="sk-num">${esc(aside)}</em>` : ''}</span></li>`).join('')}</ul>
            <div class="mn-card__act">${act}</div>`;
    }

    function side(trees, points) {
        return `<aside class="mn-side">
            <div class="mn-voucher${points ? ' has-points' : ''}"><span>${esc(T('sk.points', 'UNSPENT POINTS'))}</span><b class="sk-num">${points}</b></div>
            <nav class="mn-tabs" aria-label="${esc(T('sk.index', 'Skill list'))}">${trees.map(([id, t]) => {
                const ready = (t.perks || []).some(p => stateOf(p, points) === 'open');
                const max = num(t.level) >= num(t.maxLevel);
                return `<button class="mn-tab${String(t.label).length >= 11 ? ' mn-tab--long' : ''}${id === selected ? ' is-active' : ''}" data-tree="${esc(id)}" ${id === selected ? 'aria-current="true"' : ''}>
                    <span class="mn-tab__ico">${catIcon(id)}</span><span class="mn-tab__name${String(t.label).length >= 11 ? ' is-long' : ''}">${esc(t.label)}</span>
                    ${ready ? `<i class="mn-tab__ready" title="${esc(T('sk.ready', 'Perk ready to unlock'))}">+</i>` : ''}
                    <span class="mn-tab__lv sk-num">${max ? esc(T('sk.max', 'MAX')) : pad2(t.level)}</span>
                    <i class="mn-tab__bar"><i style="width:${Math.min(100, 100 * num(t.level) / (num(t.maxLevel) || 20))}%"></i></i></button>`;
            }).join('')}</nav></aside>`;
    }

    function sheet(tree, points, sec) {
        const perks = tree.perks || [], training = data.training || {}, respec = data.respec || {};
        const maxed = num(tree.level) >= num(tree.maxLevel);
        const learned = perks.filter(p => p.owned).length;
        const canTrain = !busy && training.enabled && points >= (training.cost || 1) && !maxed;
        return `<article class="mn-sheet" data-sheet="${esc(selected)}">
            <div class="mn-under" aria-hidden="true"></div>
            <div class="mn-paper" style="clip-path:${edge(selected)}">
                <div class="mn-binding" aria-hidden="true"><i></i><i></i></div>
                <header class="mn-head">
                    <div class="mn-run"><span>${esc(T('sk.manual', 'SURVIVOR FIELD MANUAL'))}</span><span class="sk-num">${esc(T('sk.section', 'SECTION {n}', {n: pad2(sec)}))}</span>
                        ${perks.length ? `<span class="mn-run__count">${esc(T('sk.learned_n', 'LEARNED'))} <b class="sk-num">${learned}/${perks.length}</b></span>` : ''}
                        <span class="mn-run__fill"></span>
                        ${perks.length ? `<button class="mn-quiet mn-quiet--line" data-action="respec" ${busy || !respec.enabled || !learned ? 'disabled' : ''}>${esc(T('sk.reset', 'RESET PERKS · {n} XP', {n: respec.cost || 0}))}</button>` : ''}
                        <button class="mn-quiet" data-action="sound" aria-pressed="${soundEnabled}" aria-label="${esc(T('sk.sound_label', 'Skill sounds'))}">${esc(soundEnabled ? T('sk.sound_on', 'SOUND ON') : T('sk.sound_off', 'SOUND OFF'))}</button></div>
                    <div class="mn-title">
                        <div class="mn-plate">${catIcon(selected)}</div>
                        <div class="mn-title__txt"><h1>${esc(tree.label)}</h1><p>${esc(tree.blurb)}</p></div>
                        <div class="mn-level${trained && trained.tree === selected ? ' is-up' : ''}">
                            <span class="mn-cap">${esc(T('sk.level_cap', 'LEVEL'))}</span>
                            <div class="mn-level__num"><b class="sk-num">${pad2(tree.level)}</b><i class="sk-num">/${num(tree.maxLevel)}</i></div>
                            <span class="mn-level__xp sk-num">${maxed ? '' : esc(T('sk.xp_to', '{xp} / {need} XP', {xp: num(tree.xp), need: num(tree.xpToNext)}))}</span>
                            ${maxed ? `<span class="mn-stamp mn-stamp--max">${esc(T('sk.maxed', 'MAXED'))}</span>` : `<button class="mn-btn mn-btn--main" data-action="train" ${canTrain ? '' : 'disabled'}>${esc(T('sk.train', 'TRAIN +1 LV · {n} PT', {n: training.cost || 1}))}</button>`}
                        </div>
                    </div>
                </header>
                <div class="mn-ruler"></div>
                <section class="mn-chart" data-scroll>
                    <div class="mn-plot"></div>
                    <div class="mn-mark" aria-hidden="true">${catIcon(selected)}</div>
                </section>
                <i class="mn-more" aria-hidden="true"></i>
                ${perks.length ? '<section class="mn-card" aria-live="polite"></section>' : ''}
                <span class="sk-num mn-folio" aria-hidden="true">${pad2(sec)}</span>
            </div>
            <i class="mn-dogear" aria-hidden="true"></i>
        </article>`;
    }

    function fillChart(tree, points) {
        const chart = root.querySelector('.mn-chart');
        if (!chart) return;
        const plotEl = chart.querySelector('.mn-plot'), rulerEl = root.querySelector('.mn-ruler');
        const W = plotEl.clientWidth || 800, avail = Math.max(120, chart.clientHeight - 16);
        // Dense chapters tighten the badges a step or two before they fall back to scrolling.
        let z = SIZES[sizeKey];
        plan = layout(tree, z, W, avail);
        for (let i = 0; i < 3 && plan.height > avail + 4 && z.badge - 4 >= (sizeKey === 's' ? 24 : 30); i++) {
            z = { ...z, badge: z.badge - 4, gut: Math.max(7, z.gut - 2), gap: Math.max(3, z.gap - 1) };
            plan = layout(tree, z, W, avail);
        }
        chart.style.setProperty('--mn-badge', z.badge + 'px');
        chart.style.setProperty('--mn-gap', z.gap + 'px');
        plan.z = z;
        rulerEl.innerHTML = ruler(tree, plan);
        if (!(tree.perks || []).length) {
            const none = selected === 'fishing'
                ? T('sk.none_fishing', 'No perks. Each level widens the timing window, shortens the wait and improves rare-catch odds.')
                : T('sk.none', 'No perks in this skill. Each level raises the XP its work pays.');
            plotEl.innerHTML = `<div class="mn-notes"><span class="mn-cap">${esc(T('sk.notes', 'FIELD NOTES'))}</span><p>${esc(none)}</p></div>`;
            chart.classList.add('is-empty');
            return;
        }
        plotEl.style.height = plan.height + 'px';
        // A short chapter sits in the middle of the page instead of hanging off the rule.
        plotEl.style.marginTop = plan.height < avail - 40 ? Math.round((avail - plan.height) * .3) + 'px' : '';
        plotEl.innerHTML = plotHtml(tree, points, plan, z);
        chart.classList.toggle('is-roomy', plan.height < avail - 150);
        // More below: the chart fades out at its foot and a printed arrow shows until you reach the end.
        const more = () => {
            const over = chart.scrollHeight > chart.clientHeight + 4, end = chart.scrollTop + chart.clientHeight >= chart.scrollHeight - 6;
            chart.classList.toggle('is-over', over && !end);
            root.querySelector('.mn-more')?.classList.toggle('is-on', over && !end);
        };
        chart.onscroll = more;
        more();
    }

    // Refreshes the drill card and the pencil drop line without rebuilding the page (keeps focus and scroll).
    function updateCard() {
        const tree = data?.skills?.[selected], cardEl = root.querySelector('.mn-card');
        if (!tree || !cardEl) return;
        const points = num(data.points), p = currentPick(tree, points);
        cardEl.innerHTML = card(tree, points);
        root.querySelectorAll('.mn-node').forEach(b => b.classList.toggle('is-pick', !!p && b.dataset.node === p.id));
        const drop = root.querySelector('.mn-drop'), n = plan && p && plan.nodes.find(x => x.p.id === p.id);
        if (drop) {
            drop.style.display = n ? '' : 'none';
            if (n) { drop.style.left = n.x.toFixed(1) + 'px'; drop.style.height = Math.max(0, n.y - 2) + 'px'; }
        }
    }

    function render(dir) {
        if (pendingConfirm) return;
        // Keep focus and scroll across the rebuild (keyboard and controller users lose their place otherwise).
        const focus = document.activeElement && root.contains(document.activeElement) ? document.activeElement : null;
        const focusKey = focus ? ['tree', 'node', 'perk', 'action'].map(k => focus.dataset[k] ? `[data-${k}="${focus.dataset[k]}"]` : '').join('') : '';
        const list = root.querySelector('[data-scroll]'), keepScroll = list && list.dataset.for === selected ? list.scrollTop : 0;
        const leaf = dir && !still() ? root.querySelector('.mn-sheet')?.cloneNode(true) : null;
        const trees = treeList();
        if (!trees.some(([id]) => id === selected)) selected = trees[0]?.[0] || '';
        const tree = data?.skills?.[selected], points = num(data?.points);
        sizeKey = sizeOf(); lastW = root.clientWidth;
        root.className = `skillbook mn mn--${sizeKey}${busy ? ' is-working' : ''}`;
        const sec = trees.findIndex(([id]) => id === selected) + 1;
        root.innerHTML = `${error ? `<p class="mn-error" role="alert">${esc(error)} <button class="mn-btn" data-action="refresh">${esc(T('sk.retry', 'RETRY'))}</button></p>` : ''}
            <div class="mn-desk">${data ? side(trees, points) : ''}<div class="mn-stage">${tree ? sheet(tree, points, sec) : `<p class="mn-loading">${esc(T('sk.loading', 'Loading...'))}</p>`}</div></div>
            <svg class="mn-defs" width="0" height="0" aria-hidden="true"><filter id="mnInk" x="-5%" y="-5%" width="110%" height="110%"><feTurbulence type="fractalNoise" baseFrequency="1.3" numOctaves="1" seed="4"/><feDisplacementMap in="SourceGraphic" scale="1.1"/></filter></svg>`;
        // The card goes in first: its height decides how much room the chart has.
        if (tree) { plan = null; const c = root.querySelector('.mn-card'); if (c) c.innerHTML = card(tree, points); fillChart(tree, points); updateCard(); }
        const nextList = root.querySelector('[data-scroll]');
        if (nextList) { nextList.dataset.for = selected; nextList.scrollTop = keepScroll; }
        const back = focusKey && root.querySelector(focusKey);
        if (back && !back.disabled) back.focus({preventScroll: true});
        else if (focus && (focus.dataset.perk || focus.dataset.node)) (root.querySelector(`[data-node="${flash || focus.dataset.perk || ''}"]`) || root.querySelector('.mn-tab.is-active'))?.focus({preventScroll: true});
        if (leaf) turnPage(leaf, dir);
        // The tab can still be settling on the first frame; redraw the chart if its width moved.
        if (tree) { requestAnimationFrame(settle); setTimeout(settle, 80); }
        window.BSGamepad?.refresh?.();
    }
    function settle() {
        const tree = data?.skills?.[selected], plotEl = root.querySelector('.mn-sheet:not(.mn-leaf) .mn-plot');
        if (tree && plan && plotEl && plotEl.clientWidth && Math.abs(plotEl.clientWidth - plan.W) > 2) { fillChart(tree, num(data.points)); updateCard(); }
    }

    // Page turn between chapters: forward, the old page lifts off the top binding; back, the new page drops onto it.
    function turnPage(leaf, dir) {
        const stage = root.querySelector('.mn-stage'), fresh = stage?.querySelector('.mn-sheet');
        if (!stage || !fresh) return;
        leaf.setAttribute('aria-hidden', 'true');
        leaf.querySelectorAll('[id]').forEach(el => el.removeAttribute('id'));
        leaf.querySelectorAll('button').forEach(b => { b.tabIndex = -1; });
        if (dir > 0) { leaf.classList.add('mn-leaf', 'is-lift'); stage.append(leaf); }
        else { leaf.classList.add('mn-leaf'); stage.prepend(leaf); fresh.classList.add('is-drop'); }
        const done = () => { leaf.remove(); fresh.classList.remove('is-drop'); };
        setTimeout(done, 420);
    }

    function go(id) {
        if (!id || id === selected) return;
        const keys = treeList().map(([k]) => k);
        const dir = keys.indexOf(id) > keys.indexOf(selected) ? 1 : -1;
        selected = id; peek = null;
        render(dir);
        root.querySelector('.mn-tab.is-active')?.focus({preventScroll: true});
    }

    function confirmReset() {
        settle();
        return new Promise(resolve => {
            const dialog = document.createElement('div');
            dialog.className = 'sk-confirm';
            dialog.setAttribute('role', 'alertdialog');
            dialog.setAttribute('data-gp-scope', '');
            dialog.innerHTML = `<div class="mn-slip"><i class="mn-tape"></i><i class="mn-tape mn-tape--r"></i><h2>${esc(T('sk.reset_title', 'RESET PERKS'))}</h2>
                <p>${esc(T('sk.confirm', 'Every perk goes and its points come back. Costs {n} XP. Levels stay.', {n: num(data.respec?.cost)}))}</p>
                <div><button class="mn-btn" data-answer="no">${esc(T('sk.keep', 'KEEP PERKS'))}</button><button class="mn-btn mn-btn--main" data-answer="yes">${esc(T('sk.do_reset', 'RESET'))}</button></div></div>`;
            pendingConfirm = answer => { dialog.remove(); pendingConfirm = null; resolve(answer); };
            dialog.addEventListener('click', e => {
                e.stopPropagation();
                const answer = e.target.closest('[data-answer]');
                if (answer) pendingConfirm(answer.dataset.answer === 'yes');
            });
            dialog.addEventListener('keydown', e => { if (e.key === 'Escape') { e.stopPropagation(); pendingConfirm(false); } });
            root.append(dialog); dialog.querySelector('button').focus();
        });
    }

    root.addEventListener('click', async e => {
        const tab = e.target.closest('[data-tree]');
        if (tab) { go(tab.dataset.tree); return; }
        const nd = e.target.closest('[data-node]');
        if (nd) {
            const again = pick[selected] === nd.dataset.node && !peek;
            pick[selected] = nd.dataset.node; peek = null; updateCard();
            // A second press on a perk you can take goes straight to its UNLOCK button.
            if (again || e.detail === 0) { const sign = root.querySelector('.mn-btn--sign:not(:disabled)'); if (again && sign) sign.focus(); }
            return;
        }
        const button = e.target.closest('button');
        if (!button || button.disabled || busy) return;
        const action = button.dataset.action;
        if (action === 'refresh') return refresh();
        if (action === 'sound') { soundEnabled = !soundEnabled; try { localStorage.setItem('bs-skills-sound', soundEnabled ? 'on' : 'off'); } catch {} render(); return; }
        if (!button.dataset.perk && action !== 'train' && action !== 'respec') return;
        if (action === 'respec') {
            busy = true;
            const approved = await confirmReset();
            busy = false;
            if (!approved) { render(); root.querySelector('[data-action="respec"]')?.focus(); return; }
        }
        const tree = data?.skills?.[selected];
        const before = tree ? { tree: selected, lv: num(tree.level), frac: num(tree.xpToNext) ? Math.min(1, num(tree.xp) / num(tree.xpToNext)) : 0 } : null;
        busy = true; render();
        try {
            const result = await post(button.dataset.perk ? 'skillsUnlock' : action === 'train' ? 'skillsTrain' : 'skillsRespec', {tree:selected, perk:button.dataset.perk, sound:soundEnabled});
            if (!result.ok) throw new Error(result.error || T('sk.failed', 'That did not go through. Try again.'));
            flash = button.dataset.perk || null;
            if (flash) { pick[selected] = flash; peek = null; }   // keep the card on the perk just stamped
            trained = action === 'train' ? before : null;
            setTimeout(() => { flash = null; trained = null; }, 900);
            await refresh();
        } catch (err) { error = err.message; }
        finally { busy = false; render(); }
    });

    // Mouse over a perk previews it on the drill card; leaving the chart goes back to the picked one.
    root.addEventListener('mouseover', e => {
        const nd = e.target.closest?.('[data-node]');
        const next = nd ? nd.dataset.node : e.target.closest?.('.mn-plot') ? peek : null;
        if (next !== peek) { peek = next; updateCard(); }
    });
    root.addEventListener('focusin', e => {
        const nd = e.target.closest?.('[data-node]');
        if (nd && pick[selected] !== nd.dataset.node) { pick[selected] = nd.dataset.node; peek = null; updateCard(); }
    });

    // Nearest perk in the pressed direction, judged on the badge centres.
    function step(from, key) {
        const c = el => { const r = el.querySelector('.mn-badge').getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2 }; };
        const c0 = c(from), horiz = key === 'ArrowLeft' || key === 'ArrowRight', sign = key === 'ArrowRight' || key === 'ArrowDown' ? 1 : -1;
        let best = null, bd = Infinity;
        root.querySelectorAll('.mn-sheet:not(.mn-leaf) .mn-node').forEach(n => {
            if (n === from) return;
            const p = c(n), main = (horiz ? p.x - c0.x : p.y - c0.y) * sign, cross = Math.abs(horiz ? p.y - c0.y : p.x - c0.x);
            if (main <= 4) return;
            const d = main + cross * 2.4;
            if (d < bd) { bd = d; best = n; }
        });
        return best;
    }

    root.addEventListener('keydown', e => {
        if (pendingConfirm) return;
        const keys = treeList().map(([k]) => k), i = keys.indexOf(selected);
        if (e.key === 'PageDown' || e.key === 'PageUp') { e.preventDefault(); go(keys[(i + (e.key === 'PageDown' ? 1 : -1) + keys.length) % keys.length]); return; }
        const tab = e.target.closest?.('.mn-tab'), nd = e.target.closest?.('.mn-node');
        if (tab && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) { e.preventDefault(); go(keys[(i + (e.key === 'ArrowDown' ? 1 : -1) + keys.length) % keys.length]); return; }
        if (tab && e.key === 'ArrowRight') { e.preventDefault(); (root.querySelector('.mn-node.is-pick') || root.querySelector('.mn-node'))?.focus(); return; }
        if (nd && e.key.startsWith('Arrow')) {
            e.preventDefault();
            const next = step(nd, e.key);
            if (next) { next.focus({preventScroll: true}); next.scrollIntoView({block: 'nearest'}); }
            else if (e.key === 'ArrowLeft') root.querySelector('.mn-tab.is-active')?.focus();
            else if (e.key === 'ArrowDown') root.querySelector('.mn-card button:not(:disabled)')?.focus();
        }
    });

    // The inventory can be rescaled from Settings; redraw the chart when the tab's size really changes.
    let resizeFrame = 0;
    if (window.ResizeObserver) new ResizeObserver(() => {
        cancelAnimationFrame(resizeFrame);
        resizeFrame = requestAnimationFrame(() => {
            if (!data || pendingConfirm || !root.clientWidth || !tabOpen()) return;
            if (Math.abs(root.clientWidth - lastW) > 24 || sizeOf() !== sizeKey) render();
        });
    }).observe(root);

    const tabOpen = () => document.querySelector('.tab.is-active')?.dataset.tab === 'skills';
    new MutationObserver(() => { if (tabOpen() && !opened) { opened = true; refresh(); } else if (!tabOpen()) opened = false; }).observe(document.querySelector('.tabs'), {attributes:true, subtree:true, attributeFilter:['class']});
    window.addEventListener('message', e => {
        if (e.data?.action === 'close') { pendingConfirm?.(false); busy = false; data = null; opened = false; peek = null; root.innerHTML = ''; }
        if (e.data?.action === 'skillsChanged' && tabOpen()) refresh();
        if (e.data?.action === 'open') { data = null; opened = false; if (e.data.tab === 'skills') { opened = true; refresh(); } }
    });
    window.BSI18n?.onChange?.(() => { if (data) render(); });
    const sheetHead = document.querySelector('.sheet__head');
    if (sheetHead) {
        sheetHead.tabIndex = 0; sheetHead.setAttribute('role', 'button'); sheetHead.setAttribute('aria-label', T('sk.open', 'Open Skills'));
        sheetHead.addEventListener('click', () => document.querySelector('[data-tab="skills"]')?.click());
        sheetHead.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); sheetHead.click(); } });
    }
})();
