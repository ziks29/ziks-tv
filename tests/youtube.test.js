const {test}=require('node:test');const assert=require('node:assert/strict');
const {createYouTube}=require('../html/youtube.js');
test('YouTube lifecycle uses single player, late readiness and distance volume',()=>{
 let events,clock=0;const calls=[];const player={loadVideoById:x=>calls.push(['load',x]),cueVideoById:x=>calls.push(['cue',x]),seekTo:x=>calls.push(['seek',x]),playVideo:()=>calls.push(['play']),pauseVideo:()=>calls.push(['pause']),destroy:()=>calls.push(['destroy']),setVolume:x=>calls.push(['volume',x]),unMute:()=>{},getCurrentTime:()=>10};
 const yt=createYouTube(e=>{events=e;return player},()=>{},()=>clock);
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,offset:10,playing:true});clock=3000;events.onReady();
 assert.equal(calls.find(c=>c[0]==='load')[1].startSeconds,13);
 yt.volume(.25);assert.deepEqual(calls.at(-1),['volume',25]);
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:2,offset:20,playing:false});assert.deepEqual(calls.at(-1),['pause']);
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,offset:0,playing:true});assert.deepEqual(calls.at(-1),['pause']);
 yt.stop();assert.deepEqual(calls.at(-1),['destroy']);
});
test('embed and autoplay errors are surfaced',()=>{
 let events;const errors=[];const yt=createYouTube(e=>{events=e;return {destroy(){}}},x=>errors.push(x));
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,playing:true});events.onError({data:153});events.onAutoplayBlocked();assert.match(errors[0],/153/);assert.match(errors[1],/autoplay/i);
});

test('YouTube tick re-syncs drift, skips while buffering, reports duration',()=>{
 let events,clock=0,cur=10,state=1;const calls=[];
 const player={loadVideoById:x=>calls.push(['load',x]),cueVideoById(){},seekTo:x=>calls.push(['seek',x]),playVideo:()=>calls.push(['play']),pauseVideo(){},destroy(){},setVolume(){},unMute(){},getCurrentTime:()=>cur,getPlayerState:()=>state,getDuration:()=>600};
 const yt=createYouTube(e=>{events=e;return player},()=>{},()=>clock);
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,offset:10,playing:true});events.onReady();
 clock=20000;cur=25;yt.tick();assert.deepEqual(calls.filter(c=>c[0]==='seek').at(-1),['seek',30]);
 const n=calls.length;state=3;cur=0;yt.tick();assert.equal(calls.length,n,'buffering: leave alone');
 assert.equal(yt.duration(),600);
});

test('YouTube: ended video holds, never restarts from 0, reports once',()=>{
 let events,clock=0,cur=595,state=1;const calls=[];const ends=[];
 const player={loadVideoById:x=>calls.push(['load',x]),cueVideoById(){},seekTo:x=>calls.push(['seek',x]),playVideo:()=>calls.push(['play']),pauseVideo:()=>calls.push(['pause']),destroy(){},setVolume(){},unMute(){},getCurrentTime:()=>cur,getPlayerState:()=>state,getDuration:()=>600,getVideoData:()=>({isLive:false})};
 const yt=createYouTube(e=>{events=e;return player},()=>{},()=>clock,r=>ends.push(r));
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:4,offset:590,playing:true});events.onReady();
 clock=20000;state=0;cur=600;calls.length=0;yt.tick();yt.tick();
 assert.equal(calls.filter(c=>c[0]==='play'||c[0]==='seek').length,0,'no restart/seek after end');
 events.onStateChange({data:0});assert.deepEqual(ends,[4]);
 // admin seeks back -> plays again
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:5,offset:100,playing:true});assert.ok(calls.some(c=>c[0]==='seek'&&c[1]===100));
});
test('YouTube live: never seeks to the server clock',()=>{
 let events,clock=0,state=1;const calls=[];
 const player={loadVideoById:x=>calls.push(['load',x]),cueVideoById(){},seekTo:x=>calls.push(['seek',x]),playVideo:()=>calls.push(['play']),pauseVideo:()=>calls.push(['pause']),destroy(){},setVolume(){},unMute(){},getCurrentTime:()=>7200,getPlayerState:()=>state,getDuration:()=>7205,getVideoData:()=>({isLive:true})};
 const yt=createYouTube(e=>{events=e;return player},()=>{},()=>clock,()=>assert.fail('live never ends'));
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,offset:0,playing:true});events.onReady();
 for(let i=1;i<6;i++){clock=i*2000;yt.tick()}
 assert.equal(calls.filter(c=>c[0]==='seek').length,0);assert.equal(yt.duration(),7205);
});

test('YouTube volume 0 stays muted: never unMute at 0 (YT restores 100% on unMute)',()=>{
 let events,clock=0,vol=100,muted=false,state=1;const calls=[];
 const player={loadVideoById(){},cueVideoById(){},seekTo(){},playVideo(){},pauseVideo(){},destroy(){},
  setVolume:x=>{vol=x},mute:()=>{muted=true;calls.push('mute')},
  unMute:()=>{muted=false;calls.push('unMute');if(vol===0)vol=100},isMuted:()=>muted,
  getCurrentTime:()=>10,getPlayerState:()=>state,getDuration:()=>600};
 const yt=createYouTube(e=>{events=e;return player},()=>{},()=>clock);
 yt.volume(0);yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,offset:10,playing:true});events.onReady();
 for(let i=0;i<5;i++){clock+=2000;yt.tick();assert.ok(muted&&vol===0,'tick '+i+': still silent')}
 assert.ok(!calls.includes('unMute'),'unMute never called at 0');
 yt.volume(.4);assert.ok(!muted&&vol===40,'back to 40% unmuted');
 clock+=2000;yt.tick();assert.equal(vol,40);
 yt.volume(0);assert.ok(muted&&vol===0);clock+=2000;yt.tick();assert.ok(muted&&vol===0);
});
test('title(): the player title only for the loaded video, null otherwise',()=>{
 let events,clock=0;let data={video_id:'M7lc1UVf-VE',title:'Real'};
 const player={loadVideoById(){},cueVideoById(){},seekTo(){},playVideo(){},pauseVideo(){},destroy(){},setVolume(){},mute(){},unMute(){},getPlayerState:()=>1,getCurrentTime:()=>0,getDuration:()=>100,getVideoData:()=>data,getVideoLoadedFraction:()=>0,isMuted:()=>false,getVolume:()=>100,getOptions:()=>[],setOption(){},unloadModule(){}};
 const yt=createYouTube(e=>{events=e;return player},()=>{},()=>clock);
 assert.equal(yt.title(),null);
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,offset:0,playing:true});events.onReady();
 assert.equal(yt.title(),'Real');
 data={video_id:'other',title:'Wrong'};assert.equal(yt.title(),null);
 data={video_id:'M7lc1UVf-VE',title:''};assert.equal(yt.title(),null);
 yt.stop();assert.equal(yt.title(),null);
});
test('onState reports every player state of the current player only (the page draws its own cover from it)',()=>{
 let events;const seen=[];
 const player={loadVideoById(){},cueVideoById(){},seekTo(){},playVideo(){},pauseVideo(){},destroy(){},setVolume(){},mute(){},unMute(){},getPlayerState:()=>1,getCurrentTime:()=>0,getDuration:()=>100,getVideoData:()=>({}),isMuted:()=>false,getVolume:()=>100,unloadModule(){},getOptions:()=>[],setOption(){}};
 const yt=createYouTube(e=>{events=e;return player},()=>{},()=>0,()=>{},c=>seen.push(c));
 yt.apply({youtubeId:'M7lc1UVf-VE',revision:1,offset:0,playing:true});
 events.onStateChange({data:3});events.onStateChange({data:1});events.onStateChange({data:2});
 assert.deepEqual(seen,[3,1,2]);
 const old=events;yt.stop();old.onStateChange({data:1});assert.deepEqual(seen,[3,1,2],'a destroyed player is ignored');
});
