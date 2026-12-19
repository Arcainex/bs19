// Staff loot workbench: tables, furniture rules and bounded ground supplies.
(() => {
  'use strict';
  const ui = () => window.BSConfigUI;
  const esc = value => ui().esc(String(value ?? ''));
  const rpc = (res, action, data) => ui().rpc('ext', res, action, data);
  const T = (key, fallback) => ui().T('cfg.loot.' + key, fallback);
  let root, state, tables, filter = '', section = 'tables';
  // Lua sends an empty table as [], so an empty prop-rule or category list arrives here as an
  // array. Keys set on an array are dropped by JSON.stringify, which is why a new prop rule
  // toasted "saved" and was gone on reopen. Force the shapes the editor expects.
  const asMap = v => (v && typeof v === 'object' && !Array.isArray(v)) ? v : {};
  const asList = v => Array.isArray(v) ? v : [];
  function normalise(rules) {
    rules.categories = asMap(rules.categories);
    rules.modelRules = asMap(rules.modelRules);
    rules.locations = asList(rules.locations);
    rules.ground = rules.ground || {};
    rules.ground.points = asList(rules.ground.points);
    rules.ground.zones = asList(rules.ground.zones);
  }
  const collection = () => section==='models' ? state.rules.modelRules : state.rules[section] || state.rules.ground[section];
  const addTitle = () => ({tables:T('add_table','Add table'),categories:T('add_category','Add category'),models:T('add_model','Add prop rule'),
    locations:T('add_location','Add furniture zone'),points:T('add_point','Add ground point'),zones:T('add_zone','Add procedural area')}[section] || T('add','Add'));
  const field = (id, label, value, type = 'text') => `<label>${esc(label)}</label><input id="${id}" type="${type}" value="${esc(value)}">`;
  const categoryOptions = selected => Object.keys(state.rules.categories).map(id => `<option${id === selected ? ' selected' : ''}>${esc(id)}</option>`).join('');
  const feedback = result => ui().toast(result?.ok ? T('saved', 'Loot settings saved') : result?.error || T('save_failed', 'Could not save'), !result?.ok);
  // "Saved" has to mean "this is what the server now holds". The reply carries the stored rules
  // back, so the editor adopts them instead of redrawing its own copy: anything the server
  // coerced or refused shows up immediately rather than at the next restart (release row 141).
  async function saveRules() {
    const result = await rpc('bs_interactions', 'save', state.rules);
    feedback(result);
    if (!result?.ok) return;
    if (result.rules) { state.rules = result.rules; normalise(state.rules); }
    draw();
  }
  function draw() {
    if (!root || !state) return;
    const tabs = [['tables',T('tab_tables','Loot tables')],['categories',T('tab_categories','Location categories')],['models',T('tab_models','Prop rules')],
      ['locations',T('tab_locations','Furniture zones')],['points',T('tab_points','Ground points')],['zones',T('tab_zones','Procedural areas')]];
    const addLabel = addTitle();
    // One tab for the whole subject (release row 141): the schema settings that used to sit in
    // Economy & Loot are drawn here from the shared renderer, above the workbench, so scavenging
    // tuning and the rules it applies to are never in two places again.
    root.innerHTML = `<h2 class="cat">${esc(T('title','Scavenging & loot'))}</h2><p class="shint">${esc(T('intro','Everything scavenging: the dials first, then what each place contains. Furniture and ground supplies share depletion across players; ground supplies appear only in the main world.'))}</p>
      ${ui().rows('loot')}
      <h2 class="cat">${esc(T('workbench','Loot workbench'))}</h2>
      <div class="card" style="padding:12px;display:flex;gap:8px;flex-wrap:wrap">${tabs.map(([id,title]) => `<button class="btn${section===id?' primary':''}" data-loot-tab="${id}">${esc(title)}</button>`).join('')}</div>
      <div class="card" style="padding:14px"><div style="display:flex;gap:8px;align-items:center"><input id="loot-filter" placeholder="${esc(T('find','Find a table, place or prop'))}" value="${esc(filter)}" style="flex:1"><button class="btn primary" data-loot="new">${esc(addLabel)}</button></div><div id="loot-cards" style="display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:10px;margin-top:14px"></div></div>
      <div class="card" style="padding:14px"><h4>${esc(T('ground_title','Visible ground supplies'))}</h4><p class="shint">${esc(T('ground_hint','Authored points and deterministic scatter inside staff-defined areas. Models are local and capped; loot ownership and refill times remain on the server.'))}</p><label><input type="checkbox" id="loot-enabled"${state.rules.ground.enabled?' checked':''}> ${esc(T('ground_enable','Enable ground supplies'))}</label><div style="display:grid;grid-template-columns:repeat(3,1fr);gap:12px">${field('loot-cap',T('ground_cap','Maximum visible props'),state.rules.ground.maxVisible,'number')}${field('loot-distance',T('ground_distance','Draw distance (m)'),state.rules.ground.streamDistance,'number')}${field('loot-respawn',T('ground_respawn','Refill delay (seconds)'),state.rules.ground.respawn,'number')}</div><button class="btn primary" data-loot="ground">${esc(T('ground_save','Save ground settings'))}</button></div>`;
    const list = section==='tables' ? tables.tables : section==='categories' ? Object.entries(state.rules.categories).map(([id,table])=>({id,table})) : section==='models' ? Object.entries(state.rules.modelRules).map(([id,category])=>({id,category})) : state.rules[section] || state.rules.ground[section];
    root.querySelector('#loot-cards').innerHTML = list.filter(x=>JSON.stringify(x).toLowerCase().includes(filter.toLowerCase())).map(x=>`<div style="background:rgba(18,19,16,.7);border:1px solid #514632;padding:14px"><h4 style="margin:0 0 8px">${esc(x.id)}</h4><div class="shint">${section==='tables'?`${x.entries.length} entries · ${x.rolls.min}–${x.rolls.max} draws`:esc(x.table||x.category||'')}${x.x!==undefined?`<br>${x.x.toFixed(1)}, ${x.y.toFixed(1)}, ${x.z.toFixed(1)}`:''}</div><button class="btn" data-loot="edit" data-id="${esc(x.id)}">${esc(T('edit','Edit'))}</button>${section!=='tables'?` <button class="btn danger" data-loot="remove" data-id="${esc(x.id)}">${esc(T('remove','Remove'))}</button>`:''}</div>`).join('') || `<p class="shint">${esc(T('empty','No entries yet. Add a rule to this section.'))}</p>`;
  }
  function edit(id) {
    if (section==='tables') return editTable(id);
    const list=collection();
    const current=section==='categories'?{id,table:list[id]}:section==='models'?{id,category:list[id]}:list.find(x=>x.id===id)||{};
    let form=field('loot-id',section==='models'?T('model_field','GTA prop model'):T('id_field','Stable id'),id||'');
    if(section==='categories') form+=`<label>${esc(T('table_field','Loot table'))}</label><select id="loot-table">${tables.tables.map(t=>`<option${t.id===current.table?' selected':''}>${esc(t.id)}</option>`).join('')}</select>`;
    else form+=`<label>${esc(T('category_field','Category'))}</label><select id="loot-category">${categoryOptions(current.category)}</select>`;
    if(!['categories','models'].includes(section)) {
      form+=`<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px">${['x','y','z'].map(k=>field('loot-'+k,k.toUpperCase(),current[k]??0,'number')).join('')}</div>`;
      if(section!=='points') form+=field('loot-radius',T('radius_field','Radius (m)'),current.radius||2,'number');
      if(section==='zones') form+=field('loot-count',T('count_field','Number of supplies (1-16)'),current.count||4,'number');
    }
    ui().modal(id?T('edit','Edit')+' '+id:addTitle(),form,[{label:ui().T('cfg.cancel','Cancel'),fn:()=>ui().closeModal()},{label:T('save','Save'),primary:true,fn:async()=>{
      const v=k=>document.getElementById('loot-'+k).value;
      const nextId=v('id').trim();
      if(!/^[\w-]{1,64}$/.test(nextId)) return ui().toast(T('bad_id','Use a short id with letters, numbers and underscores'),true);
      if(section==='categories') {if(id&&id!==nextId) delete list[id];list[nextId]=v('table');}
      else if(section==='models'){if(id&&id!==nextId) delete list[id];list[nextId]=v('category');}
      else {const p={id:nextId,category:v('category'),x:Number(v('x')),y:Number(v('y')),z:Number(v('z'))};if(section!=='points')p.radius=Number(v('radius'));if(section==='zones')p.count=Number(v('count'));const index=list.findIndex(p=>p.id===id);if(index<0)list.push(p);else list[index]=p;}
      ui().closeModal();await saveRules();
    }}]);
  }
  function editTable(id) {
    const t=tables.tables.find(t=>t.id===id)||{rolls:{min:0,max:2},entries:[]};
    ui().modal(id?T('edit','Edit')+' '+id:T('new_table','New loot table'),`${field('loot-tableid',T('table_id','Table id'),id||'')}<div style="display:flex;gap:10px">${field('loot-min',T('min_draws','Minimum draws'),t.rolls.min,'number')}${field('loot-max',T('max_draws','Maximum draws'),t.rolls.max,'number')}</div><label>${esc(T('entries','Entries'))}</label><p class="shint">${esc(T('entries_hint','One item per line: item, minimum amount, maximum amount, weight. Larger weights appear more often.'))}</p><textarea id="loot-entries" style="width:100%;min-height:240px">${esc(t.entries.map(e=>[e.item,...e.amount,e.weight].join(', ')).join('\n'))}</textarea><p class="shint">${esc(T('entries_limits','Existing item names only. Maximum 20 draws and 128 entries.'))}</p>`,[{label:ui().T('cfg.cancel','Cancel'),fn:()=>ui().closeModal()},{label:T('save_table','Save table'),primary:true,fn:async()=>{
      const value=k=>document.getElementById('loot-'+k).value;
      const entries=value('entries').split('\n').map(x=>x.trim()).filter(Boolean).map(line=>{const [item,min,max,weight]=line.split(',').map(x=>x.trim());return{item,amount:[Number(min),Number(max)],weight:Number(weight)};});
      const result=await rpc('bs_economy','save',{id:value('tableid'),table:{rolls:{min:Number(value('min')),max:Number(value('max'))},entries}});feedback(result);
      if(result?.ok){ui().closeModal();tables=await rpc('bs_economy','get');draw();}
    }}]);
  }
  document.addEventListener('click',async event=>{
    if(!root?.contains(event.target)) return;
    const tab=event.target.closest('[data-loot-tab]');if(tab){section=tab.dataset.lootTab;filter='';draw();return;}
    const button=event.target.closest('[data-loot]');if(!button)return;
    const action=button.dataset.loot,id=button.dataset.id;
    if(action==='edit'||action==='new')edit(action==='edit'?id:undefined);
    if(action==='remove') {const list=collection();if(['models','categories'].includes(section))delete list[id];else list.splice(list.findIndex(x=>x.id===id),1);await saveRules();}
    if(action==='ground'){const g=state.rules.ground;g.enabled=document.getElementById('loot-enabled').checked;g.maxVisible=Number(document.getElementById('loot-cap').value);g.streamDistance=Number(document.getElementById('loot-distance').value);g.respawn=Number(document.getElementById('loot-respawn').value);await saveRules();}
  });
  document.addEventListener('input',event=>{if(event.target.id==='loot-filter'){filter=event.target.value;const pos=event.target.selectionStart;draw();const input=document.getElementById('loot-filter');input.focus();input.setSelectionRange(pos,pos);}});
  window.BSConfigExt=(window.BSConfigExt||[]).concat([{id:'_ext_loot',label:'Scavenging & loot',render:async main=>{
    root=main;main.innerHTML=`<p class="shint">${esc(T('loading','Loading supplies...'))}</p>`;
    [state,tables]=await Promise.all([rpc('bs_interactions','get'),rpc('bs_economy','get')]);
    if (state && state.rules) normalise(state.rules);
    if(!state?.ok||!tables?.ok){main.innerHTML=`<p class="shint">${esc(T('unavailable','Loot editor unavailable. Start interactions and economy first.'))}</p>`;return;}draw();
  }}]);
})();
