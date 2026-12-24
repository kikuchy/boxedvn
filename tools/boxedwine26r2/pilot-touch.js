(() => {
  const deck = document.getElementById('dropzone');
  const canvas = document.getElementById('canvas');
  if (!deck || !canvas) return;
  const options = {capture:true, passive:false};
  const timing = (() => {
    if (new URLSearchParams(window.location.search).get('inkTiming') !== '1') return null;
    const out=document.createElement('output');
    out.style.cssText='display:block;white-space:pre-wrap;font:14px system-ui;padding:8px;color:#172d50;background:#eef4fd';
    out.textContent='計測中：空のキャンバスに指で線を1本引いてください';
    const controls=document.getElementById('controls');
    if(controls)controls.appendChild(out);
    let run=null, token=0;
    const clock=() => performance.now();
    const add=(xs,v)=>{ if(Number.isFinite(v)&&v>=0&&xs.length<300)xs.push(v); };
    const summary=xs=>{
      if(!xs.length)return 'なし';
      const a=xs.slice().sort((x,y)=>x-y);
      return [a[Math.ceil(a.length*.5)-1],a[Math.ceil(a.length*.95)-1],a.at(-1)].map(Math.round).join('/');
    };
    return {
      begin(){
        const id=++token;
        run={begin:clock(),events:[],guest:[],frames:[],last:0};
        const monitor=t=>{
          if(!run || id!==token)return;
          if(run.last)add(run.frames,t-run.last);
          run.last=t;
          if(clock()-run.begin<10000)requestAnimationFrame(monitor);
        };
        requestAnimationFrame(monitor);
      },
      move(event, entered, finished){
        if(!run)return;
        let stamp=event.timeStamp;
        if(stamp>1e12)stamp-=performance.timeOrigin;
        if(stamp>0)add(run.events,entered-stamp);
        add(run.guest,finished-entered);
      },
      end(){
        if(!run)return;
        const last=run;run=null;++token;
        out.textContent='描画計測（中央値/95%/最大、ms）：入力待ち '+summary(last.events)+
          '｜Wineへ渡す処理 '+summary(last.guest)+'｜ブラウザのフレーム間隔 '+summary(last.frames)+
          '｜移動 '+last.guest.length+' 件';
      }
    };
  })();
  let contact = null;
  let compat = null;
  const surface = () => {
    const front = document.getElementById('boxedwine-webgl-canvas-0');
    if (front && front.width && front.height) {
      const style = window.getComputedStyle(front);
      if (style.display !== 'none' && style.visibility !== 'hidden') return front;
    }
    return canvas;
  };
  const inside = target => target instanceof HTMLCanvasElement && deck.contains(target);
  function point(e,s) {
    const r = s.getBoundingClientRect();
    return [
      Math.max(0, Math.min(s.width-1, Math.round((e.clientX-r.left)*s.width/r.width))),
      Math.max(0, Math.min(s.height-1, Math.round((e.clientY-r.top)*s.height/r.height)))
    ];
  }
  function consume(e) { e.preventDefault(); e.stopImmediatePropagation(); }
  function remember(e) { compat={x:e.clientX,y:e.clientY,ends:Date.now()+450}; }
  function finish(e) {
    if (!contact || (e && e.pointerId !== contact.id)) return;
    const p=e?.type === 'pointerup' ? point(e,contact.surface) : contact.point;
    if (e) { remember(e); consume(e); }
    contact=null;
    window.Module._boxedwineEmscriptenMouseButton(0,0,...p,0);
    timing?.end();
  }
  window.addEventListener('pointerdown', e => {
    if (e.pointerType !== 'touch' || !e.isPrimary || !inside(e.target) || contact) return;
    const m=window.Module,s=surface(),r=s.getBoundingClientRect();
    if (!m?._boxedwineEmscriptenMouseButton || !m.__boxedwineInputHandlersInstalled || !r.width || !r.height) return;
    consume(e); remember(e);
    const p=point(e,s);
    contact={id:e.pointerId,surface:s,point:p};
    timing?.begin();
    try { e.target.setPointerCapture(e.pointerId); } catch {}
    m._boxedwineEmscriptenMouseMove(...p,0);
    m._boxedwineEmscriptenMouseButton(1,0,...p,0);
  }, options);
  window.addEventListener('pointermove',e=>{
    if (!contact || e.pointerType !== 'touch' || e.pointerId !== contact.id) return;
    consume(e); remember(e);
    const entered=timing ? performance.now() : 0;
    contact.point=point(e,contact.surface);
    window.Module._boxedwineEmscriptenMouseMove(...contact.point,0);
    if (timing) timing.move(e,entered,performance.now());
  },options);
  for (const type of ['pointerup','pointercancel','lostpointercapture']) window.addEventListener(type,finish,options);
  window.addEventListener('blur',()=>finish(null));
  // Safari can deliver a legacy touch path as well as Pointer Events. Do not
  // block stylus touches: the core's pressure bridge owns Apple Pencil.
  for (const type of ['touchstart','touchmove','touchend','touchcancel']) window.addEventListener(type,e=>{
    const touches=Array.from(e.changedTouches||[]);
    if (touches.length && touches.every(t=>t.touchType==='direct' && inside(t.target))) consume(e);
  },options);
  // Prevent a compat mouse event from replaying a tap that was already sent.
  for (const type of ['mousemove','mousedown','mouseup','click','dblclick']) window.addEventListener(type,e=>{
    if (!e.isTrusted || !inside(e.target)) return;
    if (e.sourceCapabilities?.firesTouchEvents || (compat && Date.now()<compat.ends &&
        Math.abs(e.clientX-compat.x)<8 && Math.abs(e.clientY-compat.y)<8)) consume(e);
  },options);
})();
