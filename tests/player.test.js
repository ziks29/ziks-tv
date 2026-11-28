const assert=require('node:assert/strict');
const {test}=require('node:test');
const {createScreen}=require('../html/player.js');
function mock() { return {src:'',currentTime:0, muted:false, paused:true,readyState:4, removed:false, listeners:{}, play(){this.paused=false;return Promise.resolve()}, pause(){this.paused=true}, load(){}, removeAttribute(name){if(name==='src'){this.src='';this.removed=true}}, addEventListener(n,fn){this.listeners[n]=fn}} }
test('muted video starts at server offset and pauses at exact position',async()=>{
 const video=mock(), screen=createScreen(video,()=>{});
 await screen.apply({revision:1,url:'https://example.com/a.mp4',offset:43,playing:true});
 assert.equal(video.muted,true);assert.ok(Math.abs(video.currentTime-43)<.01);assert.equal(video.paused,false);
 await screen.apply({revision:2,url:'https://example.com/a.mp4',offset:48,playing:false});
 assert.equal(video.paused,true);assert.equal(video.currentTime,48);
});
test('volume guard restores the level when something else changes the element',()=>{
 const video=mock(),logs=[],screen=createScreen(video,m=>logs.push(m));
 screen.volume(.01);assert.equal(video.volume,.01);assert.equal(video.muted,false);
 video.volume=.6;video.listeners.volumechange();            // drift to the screen volume
 assert.equal(video.volume,.01,'put back to the personal level');assert.ok(logs.some(l=>/volume drift/.test(l)),'drift is reported');
 video.volume=.5;screen.tick();assert.equal(video.volume,.01,'tick also corrects it');
 screen.volume(0);video.muted=false;video.listeners.volumechange();assert.equal(video.muted,true,'level 0 stays muted');
 for(let i=0;i<9;i++){video.volume=.9;video.listeners.volumechange()}
 assert.ok(logs.filter(l=>/volume drift/.test(l)).length<=5,'log is capped');
});
test('stale revision cannot rewind video',async()=>{
 const video=mock(),screen=createScreen(video,()=>{});
 await screen.apply({revision:3,url:'https://example.com/a.mp4',offset:25,playing:true});
 await screen.apply({revision:2,url:'https://example.com/a.mp4',offset:5,playing:true});
 assert.ok(Math.abs(video.currentTime-25)<.01);
});
test('stop clears source',async()=>{
 const video=mock(),screen=createScreen(video,()=>{});
 await screen.apply({revision:1,url:'https://example.com/a.mp4',offset:0,playing:true});
 await screen.apply({revision:2,url:null,offset:0,playing:false});
 assert.equal(video.src,'');assert.equal(video.removed,true);assert.equal(video.paused,true);
});
test('metadata delayed by 4 seconds catches up on join',()=>{
 let clock=10000;
 const video=mock();video.readyState=0;
 const screen=createScreen(video,()=>{},()=>clock);
 screen.apply({revision:1,url:'https://example.com/a.mp4',offset:20,playing:true});
 clock=14000;video.readyState=4;video.listeners.loadedmetadata();
 assert.equal(video.currentTime,24);
});

test('idle screen is a white whiteboard until a video plays',()=>{
 const video=mock(); const states=[];
 const screen=createScreen(video,()=>{},()=>0,idle=>states.push(idle));
 assert.equal(states.at(-1),true,'white on creation');
 screen.apply({revision:1,url:'https://example.com/a.mp4',offset:0,playing:true});
 assert.equal(states.at(-1),false,'video visible while playing');
 screen.apply({revision:2,url:null,offset:0,playing:false});
 assert.equal(states.at(-1),true,'white again after stop');
});
test('video error falls back to white',()=>{
 const video=mock(); const states=[];
 const screen=createScreen(video,()=>{},()=>0,idle=>states.push(idle));
 screen.apply({revision:1,url:'https://example.com/a.mp4',offset:0,playing:true});
 video.listeners.error();
 assert.equal(states.at(-1),true);
});

test('direct video plays its own sound: one decoder, volume follows distance',()=>{
 const video=mock(),screen=createScreen(video,()=>{});
 assert.equal(video.muted,true,'silent until a volume arrives');
 screen.volume(.4);assert.equal(video.volume,.4);assert.equal(video.muted,false);
 screen.volume(0);assert.equal(video.muted,true);
});
test('drift tick pulls video back to the shared clock',()=>{
 let clock=0;const video=mock(),screen=createScreen(video,()=>{},()=>clock);
 screen.apply({revision:1,url:'https://example.com/a.mp4',offset:100,playing:true});
 clock=10000;video.currentTime=104;screen.tick();assert.equal(video.currentTime,110,'>1s drift corrected');
 video.currentTime=109.6;screen.tick();assert.equal(video.currentTime,109.6,'small drift left alone');
 video.seeking=true;video.currentTime=50;screen.tick();assert.equal(video.currentTime,50,'no fight while seeking');
});
test('duration reported only when known',()=>{
 const video=mock(),screen=createScreen(video,()=>{});
 video.duration=NaN;assert.equal(screen.duration(),0);video.duration=5400;assert.equal(screen.duration(),5400);
});

test('direct/KP: past the end holds last frame, no loop, reports once; live never seeks',()=>{
 const {createScreen}=require('../html/player.js');
 let clock=0;const ends=[];const v=mock();v.duration=100;
 const scr=createScreen(v,()=>{},()=>clock,()=>{},null,r=>ends.push(r));
 scr.apply({url:'https://x.example.com/a.mp4',revision:3,offset:95,playing:true});
 clock=10000;v.currentTime=100;v.paused=true; // element ended
 let plays=0;v.play=function(){plays++;this.paused=false;return Promise.resolve()};
 scr.tick();scr.tick();assert.equal(plays,0,'never play() an ended element');assert.deepEqual(ends,[3]);
 // live HLS: duration Infinity -> no seeking even when far from server clock
 const l=mock();l.duration=Infinity;l.currentTime=5000;let seeks=0;
 Object.defineProperty(l,'ct',{get(){return 0}});
 const sl=createScreen(l,()=>{},()=>clock,()=>{},{attach:()=>false,live:()=>true},()=>assert.fail('live never ends'));
 sl.apply({url:'https://x.example.com/live.m3u8',revision:1,offset:0,playing:true});
 const before=l.currentTime;clock=30000;sl.tick();assert.equal(l.currentTime,before,'live not seeked');assert.equal(sl.duration(),0);
});
test('screen hands HLS to the loader once, detaches on stop',()=>{
 const calls=[];const video={src:'',currentTime:0,muted:false,paused:true,readyState:0,listeners:{},play(){this.paused=false},pause(){this.paused=true},load(){},removeAttribute(){this.src=''},addEventListener(n,f){this.listeners[n]=f}};
 const loader={attach(v,url){calls.push('attach '+url);return /m3u8/.test(url)},detach(){calls.push('detach')}};
 const screen=createScreen(video,()=>{},()=>0,()=>{},loader);
 screen.apply({revision:1,url:'https://x.test/a/master.m3u8?t=1',offset:0,playing:true});
 screen.apply({revision:2,url:'https://x.test/a/master.m3u8?t=1',offset:30,playing:true});
 assert.deepEqual(calls,['attach https://x.test/a/master.m3u8?t=1'],'seek must not reload the stream');
 assert.equal(video.src,'','hls.js owns the source, not video.src');
 screen.apply({revision:3,url:null,playing:false});assert.equal(calls.at(-1),'detach');
 screen.apply({revision:4,url:'https://x.test/b.mp4',offset:0,playing:true});assert.equal(video.src,'https://x.test/b.mp4');
});
