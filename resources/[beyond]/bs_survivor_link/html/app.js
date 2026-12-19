(()=>{
// Survivor roster. Orders, stance, ammo, trade and recruiting are on the companion wheel (bs_radial, same as F5).
const $=id=>document.getElementById(id);
let state=null,working=false,hudAllowed=true,hudState=null,receivedAt=0,icons={},dict={};
const waits=new Map();
const RES=typeof GetParentResourceName==='function'?GetParentResourceName():'bs_survivor_link';
async function post(route,body={}){try{const r=await fetch(`https://${RES}/${route}`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});return await r.json()}catch(_){return {ok:false}}}
const t=(k,f,vars)=>{let s=dict[k]||f||k;if(vars)for(const [n,v]of Object.entries(vars))s=s.split('{'+n+'}').join(v);return s};
const text=(node,value)=>{node.textContent=value};
const SVG='http://www.w3.org/2000/svg';
function glyph(name){const svg=document.createElementNS(SVG,'svg');svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('aria-hidden','true');const p=document.createElementNS(SVG,'path');p.setAttribute('d',icons[name]||icons.dot||'');svg.append(p);return svg}
function paintIcons(){document.querySelectorAll('[data-icon]').forEach(b=>{b.querySelector('svg')?.remove();b.prepend(glyph(b.dataset.icon))})}
function translate(){document.querySelectorAll('[data-i18n]').forEach(n=>{if(dict[n.dataset.i18n])n.textContent=dict[n.dataset.i18n]});if(state)renderRoster()}
const order=c=>t('link.o_'+(c.command||'follow'),c.command||'Follow');
const stance=c=>t('link.stance_'+(c.stance||'defensive'),c.stance||'Defensive');
const life=s=>s==='alive'?null:t('link.p_'+s,s||'');
async function action(route,body){if(working)return;working=true;text($('status'),t('link.p_working','Working...'));const r=await post(route,body);working=false;text($('status'),r.ok?t('link.p_done','Done'):r.error||t('link.unavailable','Unavailable'));return r}
function remaining(char){return Math.max(0,Math.ceil((waits.get(String(char.id))||0)-(Date.now()-receivedAt)/1000))}
function duration(s){return `${Math.floor(s/60)}:${String(s%60).padStart(2,'0')}`}
function renderRoster(){
 const data=state;if(!data?.ok)return;const box=$('roster');box.replaceChildren();const c=data.companion;
 text($('rosterCount'),t('link.p_count','{n} saved survivors',{n:data.characters.length}));
 for(const [index,char]of data.characters.entries()){
  const active=String(char.id)===String(data.active),linked=c&&String(c.id)===String(char.id),wait=remaining(char);
  const row=document.createElement('article');row.className='survivor'+(active?' active':linked?' linked':'');row.style.setProperty('--i',index);
  const key=document.createElement('span');key.className='key';text(key,String(index+1));
  const label=document.createElement('div');label.className='record-details';
  const tag=document.createElement('span');tag.className='tag';
  text(tag,active?t('link.p_in_control','In control'):linked?(life(c.life?.status)||t('link.p_companion','Companion')):wait?t('link.p_recovering','Recovering'):t('link.p_available','Available'));
  const name=document.createElement('h2'),detail=document.createElement('p');text(name,`${char.first_name} ${char.last_name}`);
  text(detail,t('link.p_level','{class} / Level {n}',{class:char.classLabel||char.class||t('link.p_survivor','Survivor'),n:char.level||1}));
  label.append(tag,name,detail);row.append(key,glyph('face'),label);
  const side=document.createElement('div');side.className='record-action';
  if(!active&&!linked){const button=document.createElement('button');text(button,wait?t('link.p_available_in','Available in {t}',{t:duration(wait)}):t('link.p_call','Call survivor'));button.disabled=!!c||wait>0;button.onclick=()=>action('summon',{id:char.id});side.append(button);if(c&&!wait){const hint=document.createElement('small');text(hint,t('link.p_dismiss_first','Dismiss your companion first'));side.append(hint)}}
  else{const badge=document.createElement('span');badge.className='record-badge';text(badge,active?t('link.p_active','Active survivor'):order(c));side.append(badge)}
  row.append(side);box.append(row);
 }
 const status=c?.life?.status,alive=status==='alive';
 $('companionActions').hidden=!c;$('gear').disabled=!c||status==='dead';$('switch').disabled=!alive;$('revive').disabled=status!=='downed'||!!c?.life?.flat;$('dismiss').disabled=!c||status==='downed';
 const notice=$('cooldownNotice'),recovering=data.characters.filter(char=>remaining(char)>0);
 notice.hidden=!recovering.length;text(notice,recovering.length?t('link.p_cooldown','Companion recall available in {t}.',{t:duration(Math.min(...recovering.map(remaining)))}):'');
 text($('subtitle'),c?`${c.name} / ${life(status)||order(c)} / ${stance(c)}`:t('link.p_sub_none','Call a saved survivor to join you. One companion at a time.'));
}
function roster(data){state=data;if(!data?.ok){text($('status'),data?.error||t('link.unavailable','Unavailable'));return}receivedAt=Date.now();waits.clear();for(const char of data.characters||[])waits.set(String(char.id),Math.max(0,Math.max(Number(char.linkAvailableIn)||0,Number(data.cooldown)||0)));renderRoster()}
setInterval(()=>{if(!$('root').hidden&&state?.ok&&[...waits.values()].some(v=>v>0))renderRoster()},1000);
function show(open){$('root').hidden=!open;$('veil').hidden=!open}
$('close').onclick=()=>post('close');$('switch').onclick=()=>action('switch');$('dismiss').onclick=()=>action('dismiss');$('revive').onclick=()=>action('revive');$('gear').onclick=()=>action('gear');$('wheel').onclick=()=>post('wheel');
window.addEventListener('keydown',e=>{if(e.key==='Escape')post('close')});
post('bs_i18n').then(r=>{if(r&&r.dict){dict=r.dict;translate()}});
window.addEventListener('message',({data:d})=>{
 if(d.action==='bs_i18n'){dict=d.dict||{};translate()}
 if(d.action==='open'){if(d.icons){icons=d.icons;paintIcons()}roster(d.data);text($('status'),'');show(true)}
 if(d.action==='close')show(false);
 if(d.action==='roster')roster(d.data);
 if(d.action==='hudVisibility'){hudAllowed=d.visible===true;$('indicator').hidden=!hudAllowed||!hudState?.data||!hudState?.showHud}
 if(d.action==='state'){hudState=d;$('indicator').hidden=!hudAllowed||!d.data||!d.showHud;if(d.data){text($('hudName'),d.data.name);text($('hudState'),life(d.data.life.status)||order(d.data))}if(state){state.companion=d.data;renderRoster()}}
});
})();
