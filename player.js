// 物理キーとタッチのどちらからも、同じ Godot の入力処理を使う。
(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const {body} = document, canvas = $('canvas'), dialog = document.querySelector('dialog');
  const tide = body.dataset.game === 'tide';
  const buttons = [...document.querySelectorAll('[data-key]')];
  const stick = document.querySelector('.stick');
  const config = {"args":[],"canvasResizePolicy":2,"emscriptenPoolSize":8,"ensureCrossOriginIsolationHeaders":true,"executable":"game","experimentalVK":false,"fileSizes":{"game.pck":17031912,"game.wasm":32012415},"focusCanvas":true,"gdextensionLibs":[],"godotPoolSize":4};
  const directions = new Set(), keys = new Map();
  let ready = false, playing = false, paused = false, pending = false, ending = false;
  let restartAfterGuide = false, drag = null, failed = false;
  const focus = () => canvas.focus({preventScroll:true});
  const label = code => code === 'Space' ? ' ' : code.startsWith('Key') ? code.slice(3).toLowerCase()
    : code.startsWith('Digit') ? code.slice(5) : code;
  function send(code, pressed) {
    if (!ready || failed) return;
    const key = label(code);
    const which = {Enter:13,Space:32,ArrowLeft:37,ArrowUp:38,ArrowRight:39,ArrowDown:40}[code] || key.toUpperCase().charCodeAt(0);
    canvas.dispatchEvent(new KeyboardEvent(pressed ? 'keydown' : 'keyup',
      {key,code,keyCode:which,which,bubbles:true,cancelable:true}));
  }
  const tap = code => {send(code,true);setTimeout(()=>send(code,false),80)};
  function button(code) {return buttons.find(b=>b.dataset.key===code)}
  function display() {
    if (!tide) return;
    const menu = !playing || paused || ending || pending;
    for(const b of buttons) {
      const code = b.dataset.key;
      b.hidden = code==='Enter' ? playing : code==='KeyP' ? !playing || pending || ending :
        code==='KeyR' ? !(ending || paused) : code.startsWith('Digit') ? !pending :
        code==='Space' || code==='KeyE' ? menu : false;
    }
    button('KeyP').lastElementChild.textContent = paused ? '再開' : '一時停止';
  }
  function sync() {
    if (!tide || !window.TideField || !ready || failed) return;
    const state = window.TideField.snapshot();
    const view = new DataView(state.buffer,state.byteOffset,state.byteLength);
    const stat = i => view.getInt32(i * 8,true);
    const pick = stat(29)>0, over = stat(3)<=0 || stat(30)>0;
    if (stat(0)>0 && !playing) {playing=true;display()}
    if (pending!==pick || over!==ending) {
      pending=pick; ending=over; paused=false; display();
    }
  }
  addEventListener('keydown', e=>{
    if (!ready || e.repeat || e.target!==canvas) return;
    button(e.code)?.classList.add('pressed');
    if (tide) {
      if (e.code==='Enter'||e.code==='KeyR') {playing=true;paused=false}
      if (e.code==='KeyP'&&playing&&!pending&&!ending) paused=!paused;
      if (e.code==='KeyR') pending=ending=false;
      display();
    }
  },true);
  addEventListener('keyup',e=>button(e.code)?.classList.remove('pressed'),true);
  function steer(x,y){
    for (const [code,held] of [['ArrowLeft',x<-.32],['ArrowRight',x>.32],['ArrowUp',y<-.32],['ArrowDown',y>.32]]){
      if (directions.has(code)===held) continue;
      if(held) directions.add(code); else directions.delete(code);
      send(code,held);
    }
  }
  function move(e) {
    if(e.pointerId!==drag) return;
    const r=stick.getBoundingClientRect(), x=e.clientX-r.left-r.width/2,y=e.clientY-r.top-r.height/2;
    const d=Math.hypot(x,y),radius=r.width*.30, scale=1/Math.max(radius,d);
    stick.firstChild.style.transform='translate('+x*scale*radius+'px,'+y*scale*radius+'px)';
    steer(x*scale,y*scale);
  }
  function center(){
    drag=null;stick.firstChild.style.transform='';steer(0,0);
  }
  stick.addEventListener('pointerdown',e=>{
    if(!ready || drag!==null || (e.pointerType==='mouse' && e.button!==0))return;
    e.preventDefault();focus();drag=e.pointerId;stick.setPointerCapture(drag);move(e);
  });
  stick.addEventListener('pointermove',move);
  for(const type of ['lostpointercapture','pointerup','pointercancel'])stick.addEventListener(type,e=>{if(e.pointerId===drag)center()});
  for (const b of buttons) {
    const code=b.dataset.key;
    b.addEventListener('pointerdown',e=>{
      if(!ready || e.button!==0) return;
      e.preventDefault();focus();b.setPointerCapture(e.pointerId);keys.set(e.pointerId,code);send(code,true);
    });
    function release(e) {
      if (keys.get(e.pointerId)!==code)return;
      keys.delete(e.pointerId);send(code,false);
    }
    for(const type of ['pointerup','pointercancel','lostpointercapture']) b.addEventListener(type,release);
    b.addEventListener('click',e=>{if(e.detail===0 && ready){focus();tap(code)}});
    b.disabled=true;
  }
  canvas.addEventListener('pointerdown',e=>{
    if(!ready || failed || e.button!==0)return;
    focus();
    if(!tide)return;
    sync();
    // HUD は 1920 × 1080 の論理座標。強化や再開は絵の上でも選べる。
    const rect=canvas.getBoundingClientRect();
    const x=(e.clientX-rect.left)*1920/rect.width;
    const y=(e.clientY-rect.top)*1080/rect.height;
    if(!playing)tap('Enter');
    else if(ending && x>=1152 && x<1482 && y>=857 && y<938)tap('KeyR');
    else if(paused && x>=794 && x<1126 && y>=584 && y<665)tap('KeyP');
    else if(pending && y>=329 && y<779){
      for(let i=0;i<3;i++)if(x>=278+i*460 && x<722+i*460)tap('Digit'+(i+1));
    }
  });
  $('pad').addEventListener('contextmenu',e=>e.preventDefault());
  function clear() {
    center();
    for(const code of keys.values())send(code,false);
    keys.clear();buttons.forEach(b=>b.classList.remove('pressed'));
  }
  function pause() {
    clear();
    if (tide && ready && playing && !paused && !pending && !ending){tap('KeyP');return true}
    return false;
  }
  window.addEventListener('blur',pause);
  document.addEventListener('visibilitychange',()=>{if(document.hidden)pause()});
  $('guide').onclick=()=>{restartAfterGuide=pause();dialog.showModal()};
  dialog.addEventListener('close',()=>{
    if (ready) focus();
    if(restartAfterGuide&&paused)tap('KeyP');
  });
  const full=$('fullscreen');
  if (!document.fullscreenEnabled) full.hidden=true;
  full.onclick=async()=>{
    try{if(document.fullscreenElement)await document.exitFullscreen();else await $('app').requestFullscreen()}
    catch{full.hidden=true}
    if(ready)focus();
  };
  document.addEventListener('fullscreenchange',()=>full.setAttribute('aria-label',document.fullscreenElement?'全画面を解除':'全画面にする'));
  const timeout = setTimeout(()=>fail("Loading timed out"),150000);
  function fail(reason) {
    clearTimeout(timeout);
    if (failed) return;
    console.error(reason);failed=true;
    body.dataset.ready='failed';
    $('loading').hidden=false;
    $('tip').textContent='ゲームを起動できませんでした。';
    $('hint').textContent='WebGL 2 に対応したブラウザと通信状況をご確認ください。';
    $('progress').hidden=true;
    document.querySelector('.retry').hidden=false;
  }
  async function launch(){
    display();
    if (!window.Engine || Engine.getMissingFeatures({threads:false}).length) throw Error('Missing browser features');
    if(tide)await loadField();
    const engine=new Engine({...config,canvas,canvasResizePolicy:0,focusCanvas:true});
    await engine.startGame({
      canvas,
      onProgress: (bytes,total)=>{
        if(!total || failed)return;
        const percent=Math.min(100,Math.floor(100*bytes/total));
        $('progress').value=percent;
        $('tip').textContent=percent<100 ? 'ゲームを読み込み中　'+percent+'%' : 'もう少しで始まります…';
      },
      onExit:code=>fail('Godot exited: '+code)
    });
    if(failed)return;
    clearTimeout(timeout);
    ready=true;body.dataset.ready='yes';$('loading').hidden=true;
    if(!dialog.open)focus();
    buttons.forEach(b=>b.disabled=false);
    if(tide)setInterval(sync,150);
  }
  launch().catch(fail);
})();
