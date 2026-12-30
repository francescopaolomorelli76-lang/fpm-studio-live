import Foundation

/// Pagina per i telefoni della Sfida karaoke: iscrizione (nome + canzone), coda, leggio con il testo, classifica.
enum ContestWeb {
    static let html = #"""
<!doctype html><html lang="it"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#070a1f"><title>Sfida karaoke</title>
<style>
:root{--bg:#070a1f;--panel:#12163a;--ink:#f2f4ff;--soft:#a4a8d4;--c:#22e4ff;--v:#8b5cff;--m:#e040fb;--gold:#ffd166}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;background:radial-gradient(120% 70% at 50% 0%,#1b1550,var(--bg) 60%) fixed;color:var(--ink);font-family:-apple-system,system-ui,Roboto,sans-serif;min-height:100vh}
.wrap{max-width:760px;margin:0 auto;padding:max(14px,env(safe-area-inset-top)) 14px 30px}
h1{margin:4px 0 0;text-align:center;font-size:24px;background:linear-gradient(90deg,var(--c),var(--v),var(--m));-webkit-background-clip:text;color:transparent}
.sub{text-align:center;color:var(--soft);font-size:13px;letter-spacing:.1em;text-transform:uppercase;margin-bottom:12px}
.card{background:var(--panel);border:1px solid rgba(139,92,255,.35);border-radius:18px;padding:14px;margin-bottom:12px}
.card h2{margin:0 0 8px;font-size:17px}
input{width:100%;font-size:18px;padding:12px 14px;border-radius:12px;border:1px solid rgba(34,228,255,.4);background:#0b0f2b;color:var(--ink);margin-bottom:10px}
.list{max-height:45vh;overflow:auto;border-radius:12px}
.song{padding:11px 12px;border-bottom:1px solid rgba(255,255,255,.06);display:flex;flex-direction:column}
.song b{font-size:15px}.song small{color:var(--soft)}
.song.sel{background:linear-gradient(90deg,rgba(34,228,255,.25),rgba(224,64,251,.25));border-radius:10px}
.btn{display:block;width:100%;font-size:18px;font-weight:800;padding:15px;border:0;border-radius:14px;margin-top:10px;color:#fff;background:linear-gradient(90deg,var(--c),var(--v),var(--m))}
.btn.alt{background:rgba(255,255,255,.08);font-size:14px;padding:10px}
.msg{color:#ffb4a2;text-align:center;min-height:20px;font-weight:700}
.big{font-size:22px;font-weight:900;text-align:center}
.turn{font-size:34px;font-weight:900;text-align:center;color:var(--gold);text-shadow:0 0 18px rgba(255,209,102,.6);animation:p 1.2s infinite}
@keyframes p{50%{transform:scale(1.06)}}
.lyr{text-align:center;padding:8px 4px}
.lyr .ch{color:var(--c);font-weight:800;font-size:22px;min-height:28px}
.lyr .l{font-size:clamp(26px,7vw,52px);font-weight:900;line-height:1.15}
.lyr .l .s{background:linear-gradient(90deg,var(--c),var(--m));-webkit-background-clip:text;color:transparent}
.lyr .n{font-size:clamp(18px,4.6vw,32px);color:var(--soft);margin-top:10px}
.row{display:flex;justify-content:space-between;padding:7px 2px;border-bottom:1px solid rgba(255,255,255,.06);font-size:14px}
.row span:last-child{color:var(--gold);font-weight:800}
.podio{font-size:20px;font-weight:900;text-align:center;line-height:1.7}
.meter{height:14px;border-radius:7px;background:#0b0f2b;overflow:hidden;margin-top:8px}
.meter div{height:100%;background:linear-gradient(90deg,#06d6a0,#ffd166,#e63946);width:0}
</style></head><body><div class="wrap">
<h1>🎤 Sfida Karaoke</h1><div class="sub" id="venue"></div>
<div id="stage" class="card" hidden></div>
<div id="join" class="card" hidden>
  <h2>Iscriviti alla sfida</h2>
  <input id="nm" maxlength="30" placeholder="Il tuo nome (lo vedranno sul maxi schermo)" autocomplete="nickname">
  <input id="q" placeholder="Cerca la canzone (titolo o artista)">
  <div class="list" id="list"></div>
  <div class="msg" id="msg"></div>
  <button class="btn" id="go">Partecipo! 🎤</button>
</div>
<div id="me" class="card" hidden></div>
<div id="lyrics" class="card lyr" hidden><div class="ch" id="ch"></div><div class="l" id="ln"></div><div class="n" id="nx"></div></div>
<div id="board" class="card" hidden></div>
</div>
<script>
const base=location.pathname.replace(/\/$/,'');
let cid=localStorage.getItem('gara_cid');if(!cid){cid=Math.random().toString(36).slice(2)+Date.now().toString(36);localStorage.setItem('gara_cid',cid)}
nm.value=localStorage.getItem('gara_nome')||'';nm.oninput=()=>localStorage.setItem('gara_nome',nm.value);
let songs=[],sel=null,S=null,editing=false,tmr=null;
const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
async function get(p){const r=await fetch(base+p,{cache:'no-store'});return r.json()}
function draw(){const t=q.value.toLowerCase().trim();const found=songs.filter(s=>!t||(s.t+' '+s.a).toLowerCase().includes(t)).slice(0,80);
 list.innerHTML=found.map(s=>'<div class="song'+(s.i===sel?' sel':'')+'" data-i="'+s.i+'"><b>'+esc(s.t)+'</b><small>'+esc(s.a)+'</small></div>').join('')||'<div class="song"><small>Nessuna canzone trovata</small></div>';
 [...list.children].forEach(d=>d.onclick=()=>{if(d.dataset.i!==undefined){sel=+d.dataset.i;draw()}})}
q.oninput=draw;
go.onclick=async()=>{if(!nm.value.trim()){msg.textContent='Scrivi il tuo nome';return}if(sel===null){msg.textContent='Scegli una canzone';return}
 const j=await get('/join?cid='+encodeURIComponent(cid)+'&name='+encodeURIComponent(nm.value.trim())+'&song='+sel);
 if(j.error){msg.textContent=j.error;return}msg.textContent='';editing=false;refresh()};
async function leave(){await get('/leave?cid='+encodeURIComponent(cid));refresh()}
function change(){editing=true;refresh()}
async function refresh(){try{S=await get('/state?cid='+encodeURIComponent(cid))}catch(e){clearTimeout(tmr);tmr=setTimeout(refresh,2500);return}
 venue.textContent=S.venue||'';
 const me=S.me, onStage=me&&me.onStage;
 // Sul palco
 if(S.current){stage.hidden=false;stage.innerHTML='<div class="sub">Sul palco</div><div class="big">'+esc(S.current.name)+'</div><div style="text-align:center;color:var(--soft)">'+esc(S.current.song)+'</div>'+
   (S.phase==='applause'?'<div class="meter"><div style="width:'+Math.round(S.level*100)+'%"></div></div><div style="text-align:center;margin-top:6px">👏 Applausometro… '+S.seconds+' s</div>':'')+
   (S.phase==='scored'&&S.last>=0?'<div class="big" style="color:var(--gold);margin-top:8px">'+S.last+' punti</div>':'')}else stage.hidden=true;
 // Iscrizione / la mia posizione
 join.hidden=!(S.phase!=='finished'&&(editing||!me));
 if(!join.hidden&&!songs.length){songs=await get('/songs');draw()}
 if(me&&!editing){document.getElementById('me').hidden=false;document.getElementById('me').innerHTML=
   onStage?'<div class="turn">Tocca a te!</div><div style="text-align:center;margin-top:6px">'+esc(me.song)+'</div>':
   me.score>=0?'<div class="big">Hai cantato '+esc(me.song)+'</div><div class="big" style="color:var(--gold)">'+me.score+' punti</div>':
   '<div class="big">Sei iscritto, '+esc(me.name)+'!</div><div style="text-align:center;color:var(--soft)">'+esc(me.song)+'</div><div class="big" style="margin-top:8px">'+(me.position?('Posizione in coda: '+me.position):'')+'</div><button class="btn alt" onclick="change()">Cambia canzone</button><button class="btn alt" onclick="leave()">Ritirati</button>'}
 else document.getElementById('me').hidden=true;
 // Leggio
 if(S.lyrics&&(onStage||S.current)){lyrics.hidden=false;ch.textContent=S.lyrics.chord||'';const L=S.lyrics.line||'';ln.innerHTML='<span class="s">'+esc(L.slice(0,S.lyrics.sung))+'</span>'+esc(L.slice(S.lyrics.sung));nx.textContent=S.lyrics.next||''}else lyrics.hidden=true;
 // Classifica / coda
 if(S.phase==='finished'&&S.ranking){const medal=['🥇','🥈','🥉'];const n=S.ranking.length;const shown=S.ranking.map((r,i)=>i>=Math.min(n,3)-S.revealed?(medal[i]||(i+1)+'°')+' '+esc(r.name)+' – '+r.score+' punti<br><small style="color:var(--soft)">'+esc(r.song)+'</small>':(medal[i]||'')+' …').join('<br>');
   board.hidden=false;board.innerHTML='<h2>Classifica finale</h2><div class="podio">'+shown+'</div>'}
 else if(S.queue.length||S.done.length){board.hidden=false;board.innerHTML='<h2>Cantanti</h2>'+S.done.concat(S.queue).map(r=>'<div class="row"><span>'+esc(r.name)+' · '+esc(r.song)+'</span><span>'+(r.score>=0?r.score+' pt':'in attesa')+'</span></div>').join('')}
 else board.hidden=true;
 // Chi canta vede solo "Tocca a te!" e il testo, grande.
 if(onStage&&S.phase==='performing'){stage.hidden=true;board.hidden=true;document.querySelector('.lyr .l').style.fontSize='clamp(34px,9vw,64px)'}
 else document.querySelector('.lyr .l').style.fontSize='';
 clearTimeout(tmr);tmr=setTimeout(refresh,onStage||S.phase==='applause'?400:1500)}
refresh();
</script></body></html>
"""#
}
