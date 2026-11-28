// Sync engine for one <video>: copied from ziks-autocinema/html/screen.js (createScreen + layout). Keep in step with it.
(function(root,factory){
  if(typeof module==='object' && module.exports) module.exports=factory();
  else root.TVPlayer=factory();
})(typeof window==='undefined'?globalThis:window, function(){
  // DUI page is 16:9 but gets stretched onto the placed area (aspect = width/height).
  // Size the 16:9 video box (in % of page) so it looks right after that stretch.
  const MODES={fit:1,fill:1,stretch:1};
  // content = the film's own aspect (videoWidth/videoHeight). 4:3, 2.39:1 etc. are detected
  // automatically; unknown/online player -> 16:9 (it letterboxes inside its own 16:9 player).
  function layout(aspect,mode,content){
    const c=Number(content)>=0.5&&Number(content)<=4?Number(content):16/9;
    const k=(Number(aspect)>0?Number(aspect):16/9)/c;
    if(mode==='stretch')return {w:100,h:100};
    if(mode==='fill')return {w:Math.max(1,1/k)*100,h:Math.max(1,k)*100};
    return {w:Math.min(1,1/k)*100,h:Math.min(1,k)*100};
  }
  // loader(video,url) -> true when it attached the source itself (HLS via hls.js); detach() on stop.
  function createScreen(video, report, clock=()=>performance.now(), onIdle=()=>{}, loader=null, onEnded=()=>{}){
    let revision=-1, pending=null, level=0, loaded=null, endedRev=-1;
    // Live = no fixed end (native Infinity, or hls.js reports a live playlist). Never seek live streams.
    function live(){return video.duration===Infinity||!!(loader&&loader.live&&loader.live())}
    function finiteDur(){const d=video.duration;return Number.isFinite(d)&&d>0?d:0}
    // Past the end: hold the last frame. play() on an ended element restarts at 0 -> endless loop.
    function atEnd(t){const d=finiteDur();if(!d||live()||t<d-0.5)return false;
      if(!video.paused)video.pause();try{if(Math.abs((video.currentTime||0)-d)>1)video.currentTime=Math.max(0,d-0.05)}catch(e){}
      if(endedRev!==revision){endedRev=revision;onEnded(revision)}return true}
    video.muted=true; video.defaultMuted=true; video.volume=0;
    function target(){return pending.offset+(pending.playing?Math.max(0,(clock()-pending.receivedAt)/1000):0)}
    onIdle(true);
    function sync(){
      if(!pending || !pending.url) return;
      const t=target();
      if(live()){if(pending.playing){const p=video.play();if(p&&p.catch)p.catch(e=>report('video playback blocked: '+String(e)))}else video.pause();return}
      if(atEnd(t))return;
      try {
        const diff=Math.abs((video.currentTime||0)-t);
        if(diff>0.45) video.currentTime=t;
      } catch(e) { /* loadedmetadata will retry */ }
      if(pending.playing) {
        const p=video.play();
        if(p && p.catch) p.catch(e=>report('video playback blocked: '+String(e)));
      } else video.pause();
    }
    video.addEventListener('loadedmetadata',sync);
    // Volume guard: the element must always sit at the level Lua asked for. If anything else changes it
    // (HLS/MSE reattach, the browser, a late async handler) put it straight back and log the first few drifts.
    let drifts=0;
    function enforce(){
      const wantMuted=level<=0;
      if(Math.abs((Number(video.volume)||0)-level)>0.001||!!video.muted!==wantMuted){
        if(drifts<5){drifts++;report('volume drift: element '+video.volume+(video.muted?' (muted)':'')+' -> '+level)}
        video.volume=level;video.muted=wantMuted;
      }
    }
    video.addEventListener('volumechange',enforce);
    video.addEventListener('ended',()=>{if(pending&&!live()&&endedRev!==revision){endedRev=revision;onEnded(revision)}});
    video.addEventListener('error',()=>{
      onIdle(true);
      report('video load failed: '+(video.error && video.error.code || 'unknown'));
    });
    return {
      apply(state){
        if(!state || typeof state.revision!=='number' || state.revision<revision) return;
        revision=state.revision;
        if(!state.url){pending=null;loaded=null;video.pause();if(loader&&loader.detach)loader.detach();video.removeAttribute('src');video.load();onIdle(true);return;}
        onIdle(false);
        pending={url:state.url,offset:Math.max(0,Number(state.offset)||0),playing:!!state.playing,receivedAt:clock()};
        if(loaded!==state.url){
          loaded=state.url;video.pause();
          if(!(loader&&loader.attach(video,state.url))){if(loader&&loader.detach)loader.detach();video.src=state.url;video.load();}
        }
        if(video.readyState>=1) sync();
      },
      getRevision(){return revision},
      // Picture and sound come from this one element, so they can never drift apart.
      volume(v){level=Math.min(1,Math.max(0,Number(v)||0));video.volume=level;video.muted=level<=0},
      // Periodic check against the shared server clock (late join, buffering, tab throttling).
      tick(){
        enforce();
        if(!pending||!pending.url||video.readyState<1||video.seeking)return;
        if(live()){if(pending.playing&&video.paused){const p=video.play();if(p&&p.catch)p.catch(()=>{})}return}
        if(atEnd(target()))return;
        if(Math.abs((video.currentTime||0)-target())>1)video.currentTime=target();
        if(pending.playing&&video.paused){const p=video.play();if(p&&p.catch)p.catch(()=>{})}
      },
      duration(){return live()?0:finiteDur()}
    };
  }
  return {createScreen,layout,MODES};
});
