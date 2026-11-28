(function(root,factory){if(typeof module==='object'&&module.exports)module.exports=factory();else root.CinemaYouTube=factory()})(typeof window==='undefined'?globalThis:window,function(){
function createYouTube(makePlayer,report,clock=()=>performance.now(),onEnded=()=>{},onState=()=>{}){
 let player=null,ready=false,pending=null,loaded=null,revision=-1,volume=0,generation=0,endedRev=-1,liveEdged=null;
 function isLive(){try{const d=player.getVideoData&&player.getVideoData();return !!(d&&d.isLive)}catch(e){return false}}
 function dur(){try{const d=player.getDuration();return d>0?d:0}catch(e){return 0}}
 function state(){try{return player.getPlayerState?player.getPlayerState():-1}catch(e){return -1}}
 function noCaptions(){try{player.unloadModule('captions');player.unloadModule('cc');player.setOption('captions','track',{})}catch(e){}}
 // The player treats volume 0 as "muted": unMute() on a 0-volume player restores its last/100% level, so calling
 // setVolume(0)+unMute() on every tick made 0% jump to full volume until the next Lua volume message.
 // At 0 mute for real; only unMute when there is something to hear.
 function applyVolume(){
  if(!player)return;
  try{if(volume<=0){if(player.mute)player.mute();player.setVolume(0)}else{player.setVolume(volume*100);if(!player.isMuted||player.isMuted())player.unMute()}}catch(e){}
 }
 function sync(){
  if(!player||!ready||!pending)return;
  const seconds=Math.max(0,(pending.offset||0)+(pending.playing?(clock()-pending.receivedAt)/1000:0));
  applyVolume();
  if(loaded!==pending.youtubeId){loaded=pending.youtubeId;const request={videoId:loaded,startSeconds:seconds};if(pending.playing)player.loadVideoById(request);else player.cueVideoById(request);setTimeout(noCaptions,1500);setTimeout(noCaptions,4000)}
  else if(isLive()){
   // Live: never sync to the server clock (that seeks into the DVR window and loops); ride the live edge.
   if(liveEdged!==loaded){liveEdged=loaded;const d=dur();try{if(d&&d-player.getCurrentTime()>30)player.seekTo(d,true)}catch(e){}}
   if(pending.playing){if(state()!==1&&state()!==3)player.playVideo()}else player.pauseVideo();
  }
  else {
   const d=dur();
   // Past the end: hold the last frame. playVideo() on an ended video restarts it from 0 -> loop.
   if(d&&seconds>=d-1){if(state()!==0)player.pauseVideo();if(endedRev!==revision){endedRev=revision;onEnded(revision)}return}
   if(Math.abs(player.getCurrentTime()-seconds)>1)player.seekTo(seconds,true);if(pending.playing)player.playVideo();else player.pauseVideo()}
 }
 return {apply(state){
  if(!state||state.revision<revision)return;revision=state.revision;
  pending={...state,receivedAt:clock()};
  if(!player){const gen=++generation;player=makePlayer({onReady(){if(gen!==generation)return;ready=true;sync()},onStateChange(e){if(gen!==generation)return;try{onState(e.data)}catch(x){}if(e.data===1)noCaptions();if(e.data===0&&!isLive()&&endedRev!==revision){endedRev=revision;onEnded(revision)}},onError(e){if(gen===generation)report('Video error '+e.data+' — video unavailable, embedding blocked, or player identification failed.')},onAutoplayBlocked(){if(gen===generation)report('Autoplay blocked. Use another video or check the FiveM browser settings.')}})}
  sync();
 },tick(){if(player&&ready&&pending&&loaded===pending.youtubeId){try{const st=player.getPlayerState();if(st===3)return;sync()}catch(e){}}},title(){try{if(!player||!ready||!pending||loaded!==pending.youtubeId)return null;const v=player.getVideoData&&player.getVideoData();return v&&v.video_id===loaded&&typeof v.title==='string'&&v.title?v.title:null}catch(e){return null}},duration(){try{const d=player&&ready?player.getDuration():0;return d>0?d:0}catch(e){return 0}},volume(value){volume=Math.min(1,Math.max(0,Number(value)||0));if(ready&&player)applyVolume()},stop(){generation++;if(player)player.destroy();player=null;ready=false;pending=null;loaded=null;revision=-1;volume=0;endedRev=-1;liveEdged=null}};
}
let apiPromise;
function loadAPI(){if(window.YT&&window.YT.Player)return Promise.resolve();if(apiPromise)return apiPromise;apiPromise=new Promise((resolve,reject)=>{window.onYouTubeIframeAPIReady=resolve;const tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';tag.onerror=()=>reject(Error('Player API could not load'));document.head.appendChild(tag);setTimeout(()=>{if(!(window.YT&&window.YT.Player))reject(Error('Player API load timeout'))},15000)});return apiPromise}
function makeBrowserPlayer(events){
 const wrapper=document.getElementById('youtube');wrapper.textContent='';const node=document.createElement('div');wrapper.appendChild(node);
 let timer;
 const wrapped={...events,onReady(event){clearTimeout(timer);events.onReady(event)},onError(event){clearTimeout(timer);events.onError(event)}};
 const player=new YT.Player(node,{width:'100%',height:'100%',host:'https://www.youtube.com',playerVars:{autoplay:0,playsinline:1,controls:0,disablekb:1,iv_load_policy:3,cc_load_policy:0,rel:0,fs:0,modestbranding:1,origin:window.location.origin},events:wrapped});
 timer=setTimeout(()=>events.onError({data:'player load timeout'}),20000);
 const destroy=player.destroy.bind(player);player.destroy=()=>{clearTimeout(timer);destroy()};
 return player;
}
return {createYouTube,loadAPI,makeBrowserPlayer};
});
