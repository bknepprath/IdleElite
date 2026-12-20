// Local, isolated test. Run with node web_save_durability.test.cjs <prior itch web root> <test web root>.
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const {test} = require('node:test');
const os = require('node:os');
const checkpointKey = 'idle-elite:checkpoint:v1';
function playwright() {
  const runtime = path.join(os.homedir(), '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules');
  return require(require.resolve('playwright', {paths:[__dirname, runtime]}));
}
const [prior, current] = process.argv.slice(2,4).map(p => path.resolve(p));
const directory = '/userfs/godot/app_userdata/Idle Elite/';
const primary = directory + 'idle_elite_save.json';
const digest = text => crypto.createHash('sha256').update(text).digest('hex');
const encode = payload => {
  const payload_json = JSON.stringify(payload);
  return JSON.stringify({...payload,save_envelope_version:1,payload_json,checksum:digest(payload_json)});
};
const decode = raw => {
  if(!raw) return null;
  const envelope = JSON.parse(raw);
  if(!envelope.payload_json) return envelope;
  assert.equal(digest(envelope.payload_json),envelope.checksum);
  return JSON.parse(envelope.payload_json);
};
const skills=['fight','fishing','build','woodcutting','thieving'];
function fixture() {
  return {
    save_schema_version:2,save_reset_generation:0,save_revision:101,
    skills:Object.fromEntries(skills.map(id=>[id,{xp:250000,level:1}])),
    mastery:{'fishing:anchor-tiny-boat-dock':{xp:2468,level:1}},
    stamina:Object.fromEntries(skills.map(id=>[id,85])),
    stamina_bank:Object.fromEntries(skills.map(id=>[id,3])),
    mats:{softwood:321,hardwood:45},selected_skill_id:'fight',
    running_skill_id:'fight',running_action_id:'push-ups',action_progress:0.8,
    manual_activity_unlocks:{'build:add-roof-to-something-roofless':true},
    built_modules:{'fight:duel-fence-post':true},onboarding_tutorial_complete:true,
    leaderboard_player_id:'web-owner-fixture',leaderboard_display_name:'WebKeeper',
    leaderboard_name_key:'webkeeper',leaderboard_profile_claimed:true,
    leaderboard_name_claim_verified:true,leaderboard_auth_provider:'anonymous',
    leaderboard_auth_refresh_token:'local-test-only',leaderboard_auth_bound_uid:'web-owner-fixture',
    saved_at:Math.floor(Date.now()/1000)-120,offline_progress_enabled:false,
    sfx_volume:0,music_volume:0
  };
}
const mime={'.html':'text/html','.js':'text/javascript','.wasm':'application/wasm','.png':'image/png','.pck':'application/octet-stream'};
const abortTransaction=process.env.ABORT_USERFS==='1';
const server=http.createServer((req,res)=>{
  const url=new URL(req.url,'http://127.0.0.1/');
  const headers={'Cache-Control':'no-store','Cross-Origin-Resource-Policy':'cross-origin'};
  if (url.pathname==='/host'||url.pathname==='/setup') {
    res.writeHead(200,{...headers,'Content-Type':'text/html'});
    return res.end(url.pathname==='/host'?'<iframe style="width:95vw;height:95vh" src="'+origin+'/setup"></iframe>':'<!doctype html><title>Storage</title>');
  }
  const match=/^\/html\/(21414923|21531273|next)\/(index[.][a-z0-9.-]+|GameAnalytics\.js)$/.exec(url.pathname);
  if(!match){res.writeHead(404);return res.end();}
  const file=path.join(match[1]==='21414923'?prior:current,match[2]);
  if(!fs.existsSync(file)){res.writeHead(404);return res.end();}
  res.writeHead(200,{...headers,'Content-Type':mime[path.extname(file)]||'application/octet-stream'});
  fs.createReadStream(file).pipe(res);
});
let browser, context, origin, host, errors = [];
const sleep = ms => new Promise(resolve=>setTimeout(resolve,ms));
async function until(fn,description,ms=40000) {
  const end=Date.now()+ms;
  do {
    const value = await fn();
    if(value) return value;
    await sleep(170);
  }while(Date.now()<end);
  throw new Error('Timed out waiting for '+description);
}
async function storage(frame,op='read',text) {
  return frame.evaluate(async({op,text,primary,directory})=>{
    const db=await new Promise((resolve,reject)=>{
      const req=indexedDB.open('/userfs',21);
      req.onupgradeneeded=()=>req.result.createObjectStore('FILE_DATA').createIndex('timestamp','timestamp',{unique:false});
      req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error);
    });
    try {
      return await new Promise((resolve,reject)=>{
        const reading=op==='read'||op==='recovery';
        const tx=db.transaction('FILE_DATA',reading?'readonly':'readwrite');
        const store=tx.objectStore('FILE_DATA');
        let result=null;
        if(reading){
          const req=store.get(op==='read'?primary:directory+'idle_elite_save.recovery.json');
          req.onsuccess=()=>{if(req.result)result=new TextDecoder().decode(req.result.contents);};
        }else{
          if(op==='seed'){
            store.clear();
            for(const name of ['/userfs/godot', '/userfs/godot/app_userdata',directory.slice(0,-1)]){
              store.put({timestamp:new Date(),mode:16895}, name);
            }
          }
          const dest=op==='backup'?directory+'idle_elite_save.backup-2.json':primary;
          if(text)store.put({timestamp:new Date(),mode:33206,contents:new TextEncoder().encode(text)},dest);
        }
        tx.oncomplete=()=>resolve(result);
        tx.onabort=()=>reject(tx.error);
      });
    }finally{db.close();}
  },{op,text,primary,directory});
}
async function newFrame(){
  const page=await context.newPage();
  page.on('pageerror',e=>{errors.push(e.message);console.error('page-error',e.message.slice(0,155));});
  page.on('console',m=>{
    if(abortTransaction && /Failed to save IDB/.test(m.text()) && !/No such file/.test(m.text()) && page===abortingPage) return;
    if(/SCRIPT ERROR|Parse Error|blocked a save|Idle Elite save failed|abort\(|checksum|Failed to save IDB/.test(m.text())){
      if(errors.length<5)console.log('game',m.text().slice(0,180));
      errors.push(m.text());
    }
  });
  await page.goto(host+'/host');
  return page.frames().find(f=>f.url()===origin+'/setup');
}
async function start(){
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  origin='http://127.0.0.1:'+server.address().port;
  host='http://localhost:'+server.address().port;
  browser=await playwright().chromium.launch({channel:process.env.BROWSER_CHANNEL || 'msedge',headless:true,args:['--mute-audio','--enable-automation']});
  const session=await browser.newBrowserCDPSession();
  assert((await session.send('Browser.getBrowserCommandLine')).arguments.includes('--mute-audio'));
  await session.detach();
  console.log('sandbox ready',browser.version(),'muted, external network disabled');
}
async function sandbox(disableBroadcast){
  context=await browser.newContext({serviceWorkers:'block',viewport:{width:1280,height:780}});
  await context.route('**/*',route=>[origin,host].includes(new URL(route.request().url()).origin)?route.continue():route.abort());
  await context.addInitScript(({primary,directory,abortTransaction,disableBroadcast})=>{
    // Observe only our local synthetic fixture. Hold all game files at their
    // previous version on demand, as if the browser discarded an unfinished sync.
    // A suspended tab can miss a broadcast. Exercise the independent owner check.
    if(disableBroadcast) Object.defineProperty(window,'BroadcastChannel',{value:undefined});
    const put=IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put=function(value,key){
      if(this.transaction.db.name==='/userfs'&&this.name==='FILE_DATA'&&String(key).startsWith(directory)){
        if(key===primary) window.lastAttempt=new TextDecoder().decode(value.contents);
        if(window.dropSync) {
          if(!abortTransaction) return this.get(key);
          if(key===primary) {
            const tx=this.transaction;
            tx.addEventListener('abort',()=>window.aborts=(window.aborts||0)+1,{once:true});
            queueMicrotask(()=>tx.abort());
          }
        }
      }
      return put.apply(this,arguments);
    };
  },{primary,directory,abortTransaction,disableBroadcast});
}
async function read(frame){return decode(await storage(frame));}
async function attempt(frame){return decode(await frame.evaluate(()=>window.lastAttempt));}
async function opened(frame,base){
  // The previous page can finish a queued transaction after navigation. An
  // increased revision alone does not establish that this window has saved.
  return until(async()=>{
    const own=await attempt(frame);
    if(!own||own.save_revision<=base) return null;
    const p=await read(frame);
    return p?.save_revision>base?p:null;
  },'a committed save from the active page',60000);
}
async function forceSave(frame){
  return frame.evaluate(()=>window.dispatchEvent(new Event('pagehide')));
}
async function play(frame,ver='21531273'){
  await frame.goto(origin+'/html/'+ver+'/index.html');
  await until(()=>frame.evaluate(()=>typeof window.__idleEliteOnHidden==='function'),'game to bind web saves');
}

async function checkpoint(frame) {
  const raw=await frame.evaluate(key=>localStorage.getItem(key),checkpointKey);
  assert(raw && !/WebKeeper|web-owner-fixture|local-test-only|refresh_token|leaderboard_|chat_/.test(raw),
    'checkpoint must exist without login or chat details');
  return decode(raw);
}

function verifyProfile(save, expected) {
  for(const field of ['leaderboard_player_id','leaderboard_auth_bound_uid','leaderboard_auth_refresh_token']){
    assert.equal(save[field],expected[field],field);
  }
  for(const id of skills) assert(save.skills[id].xp>=expected.skills[id].xp,'lost XP in '+id);
  assert.equal(save.mats.hardwood,expected.mats.hardwood);
  assert.equal(save.mats.softwood,expected.mats.softwood);
  assert.equal(save.mastery['fishing:anchor-tiny-boat-dock'].xp,2468);
  assert.equal(save.built_modules['fight:duel-fence-post'],true);
}

let abortingPage;
async function interruptedUpgrade() {
  const first=await newFrame(), base=fixture();
  await storage(first,'seed',encode(base));
  await play(first,'21414923');
  const old=await opened(first,base.save_revision);
  verifyProfile(old,base);
  await first.goto(origin+'/setup');
  await play(first);
  const loaded=await opened(first,old.save_revision);
  verifyProfile(loaded,old);
  // Earn real XP on the new version, then leave the in-memory save ahead of IndexedDB.
  await until(async()=>(await checkpoint(first)).skills.fight.xp>loaded.skills.fight.xp,'a normal autosave');
  await forceSave(first);
  await sleep(650);
  abortingPage=first.page();
  await first.evaluate(()=>{window.dropSync=true;window.dispatchEvent(new Event('pageshow'));});
  const priorSave=await read(first);
  const earned=await until(async()=>{
    const c=await checkpoint(first);
    return c.skills.fight.xp>priorSave.skills.fight.xp?c:null;
  },'XP earned during lost sync');
  await forceSave(first);
  const attempted=await until(async()=>{
    const p=await attempt(first);
    return p?.skills.fight.xp>=earned.skills.fight.xp?p:null;
  },'an interrupted file write');
  if(abortTransaction) await until(()=>first.evaluate(()=>window.aborts>0),'an actual aborted IndexedDB transaction');
  const onDisk=await read(first), latest=await checkpoint(first);
  assert(latest.save_revision>=attempted.save_revision,'checkpoint lagged behind attempted file');
  assert(attempted.skills.fight.xp>onDisk.skills.fight.xp,'fault did not interrupt the sync');
  assert(latest.skills.fight.xp>=attempted.skills.fight.xp);
  // Different path on the same third-party origin, like a replacement itch upload.
  await play(first,'next');
  abortingPage=null;
  const restored=await opened(first,latest.save_revision);
  verifyProfile(restored,attempted);
  assert(restored.skills.fight.xp>=latest.skills.fight.xp,'reload lost checkpoint XP');
  console.log('interrupted sync XP',onDisk.skills.fight.xp,'attempted',attempted.skills.fight.xp,'restored',restored.skills.fight.xp);

  const second=await newFrame();
  await play(second);
  const next=await opened(second,restored.save_revision);
  verifyProfile(next,restored);
  await until(()=>first.evaluate(()=>!!document.getElementById('idle-elite-save-banner')),'inactive tab notification');
  assert.equal(await first.evaluate(()=>window.__idleEliteBrowserSave.owns()),false);
  const rev=(await attempt(first))?.save_revision;
  await first.evaluate(()=>window.dispatchEvent(new Event('pageshow')));
  await forceSave(first);
  await first.page().close();
  assert((await checkpoint(second)).save_revision>=next.save_revision);
  assert((await read(second)).save_revision>=next.save_revision);
  assert(await second.evaluate(()=>window.__idleEliteBrowserSave.owns()));
  console.log('two tabs without BroadcastChannel, previous revision',rev,'active revision',next.save_revision);
  await second.goto(origin+'/setup');
  const last=await read(second);
  await second.evaluate(key=>localStorage.setItem(key,'{"save_envelope_version":1,"checksum":"broken","payload_json":"{}"}'),checkpointKey);
  await play(second,'next');
  const clean=await opened(second,last.save_revision);
  verifyProfile(clean,last);
  assert((await checkpoint(second)).save_revision>=clean.save_revision);
  console.log('damaged checkpoint ignored and replaced');
  await second.goto(origin+'/setup');
  // Leave the last real checkpoint intact and roll the primary back two days.
  // No rotating backup may disguise a failed checkpoint recovery in this case.
  const before=await checkpoint(second);
  const stale=await read(second);
  stale.save_revision=2;
  stale.saved_at-=48*3600;
  stale.skills.fight={xp:2000,level:1};
  stale.mats.hardwood=130;
  await storage(second,'seed',encode(stale));
  await play(second,'next');
  const recovered=await opened(second,stale.save_revision);
  assert(recovered.save_revision>before.save_revision);
  verifyProfile(recovered,clean);
  assert(recovered.skills.fight.xp>=before.skills.fight.xp);
  console.log('48-hour stale primary recovered, XP',recovered.skills.fight.xp,'hardwood',recovered.mats.hardwood);
  await second.goto(origin+'/setup');
  // The synchronous backup can be one format older than the game now loading.
  const legacy=await checkpoint(second);
  legacy.save_schema_version=1;
  await second.evaluate(({key,value})=>localStorage.setItem(key,value),{key:checkpointKey,value:encode(legacy)});
  await storage(second,'seed',encode(stale));
  await play(second,'next');
  const migrated=await opened(second,stale.save_revision);
  verifyProfile(migrated,recovered);
  assert(migrated.save_revision>legacy.save_revision && migrated.save_schema_version===2);
  await second.goto(origin+'/setup');
  // A stale game must leave a future version's save in its original slot.
  const valid=await second.evaluate(key=>localStorage.getItem(key),checkpointKey);
  const future=encode({...decode(valid),save_schema_version:3});
  await second.evaluate(({key,value})=>localStorage.setItem(key,value),{key:checkpointKey,value:future});
  const diskBeforeFuture=await storage(second);
  await play(second,'next');
  await second.locator('dialog#idle-elite-save-banner').getByRole('button',{name:'Retry'}).waitFor();
  await forceSave(second);
  await second.goto(origin+'/setup');
  assert.equal(await second.evaluate(key=>localStorage.getItem(key),checkpointKey),future);
  assert.equal(await storage(second),diskBeforeFuture);
  await second.evaluate(({key,value})=>localStorage.setItem(key,value),{key:checkpointKey,value:valid});
  console.log('older backup migrated, newer backup and existing profile protected');
  const lastGood=await read(second);
  // The same failure with Web Storage blocked must still use an intact
  // hourly backup from the previous version's original IndexedDB layout.
  await storage(second,'seed',encode(stale));
  await storage(second,'backup',encode(lastGood));
  await second.page().addInitScript(()=>Object.defineProperty(window,'localStorage',{
    get(){throw new DOMException('Blocked in test','SecurityError');}
  }));
  await play(second);
  const blocked=await opened(second,lastGood.save_revision);
  verifyProfile(blocked,lastGood);
  const retained=decode(await storage(second,'recovery'));
  assert.equal(retained?.save_revision,lastGood.save_revision,'recovery snapshot removed during sync');
  verifyProfile(retained,lastGood);
  await second.goto(origin+'/setup');
  const committed=await read(second);
  await play(second,'next');
  const verified=await opened(second,committed.save_revision);
  verifyProfile(verified,committed);
  await until(async()=>!(await storage(second,'recovery')),'a clean launch to retire the snapshot');
  console.log('hourly backup recovered with Web Storage blocked and retired on a clean reboot');
  await second.page().close();
}

async function namedCheckpointRecovery() {
  const frame=await newFrame(), seed=fixture();
  const recoveryKey='idle-elite:recovery:v1:';
  const banner=frame.locator('#idle-elite-save-banner');
  const source=()=>frame.evaluate(key=>localStorage.getItem(key),checkpointKey);
  await storage(frame,'seed',encode(seed));
  await play(frame);
  await opened(frame,seed.save_revision);
  await forceSave(frame);
  await frame.goto(origin+'/setup');
  const original=await source(), before=await checkpoint(frame);
  assert.equal(before.web_checkpoint_guest,false);
  assert(before.skills.fight.xp>=seed.skills.fight.xp);
  const archiveKey=recoveryKey+digest(original);
  const archive=()=>frame.evaluate(key=>localStorage.getItem(key),archiveKey);
  // Leave Web Storage intact but erase this isolated fixture's IndexedDB files.
  await storage(frame,'seed');
  assert.equal(await read(frame),null);
  await frame.page().addInitScript(prefix=>{
    if(!sessionStorage.getItem('simulate-full-storage')) return;
    const write=Storage.prototype.setItem;
    Storage.prototype.setItem=function(key,value){
      if(String(key).startsWith(prefix)) throw new DOMException('Full','QuotaExceededError');
      return write.apply(this,arguments);
    };
  },recoveryKey);
  await frame.evaluate(()=>sessionStorage.setItem('simulate-full-storage','1'));
  await play(frame,'next');
  await banner.getByRole('button',{name:'Download backup'}).waitFor();
  await forceSave(frame);
  await frame.goto(origin+'/setup');
  assert.equal(await source(),original,'a failed archive must leave the original unchanged');
  assert.equal(await read(frame),null,'a failed archive must not create a guest save');
  await frame.evaluate(()=>sessionStorage.removeItem('simulate-full-storage'));
  // Retry the same lost database. Verify the pending download survives a second launch.
  let revision=0;
  for(let boot=0;boot<2;boot++) {
    await play(frame,'next');
    const fresh=await opened(frame,revision);
    assert(!fresh.leaderboard_profile_claimed && !fresh.leaderboard_name_claim_verified);
    assert.equal(fresh.skills.fight.xp,0,'a fresh guest cannot inherit named gameplay automatically');
    await banner.getByRole('button',{name:'Download backup'}).waitFor();
    await forceSave(frame);
    assert.equal(await archive(),original,'the entire original is still available');
    if(boot===0){
      await banner.getByRole('button',{name:'Close',exact:true}).click();
      await frame.goto(origin+'/setup');
      revision=(await read(frame)).save_revision;
    }
  }
  const downloading=frame.page().waitForEvent('download');
  await banner.getByRole('button',{name:'Download backup'}).click();
  const download=await downloading;
  const text=fs.readFileSync(await download.path(),'utf8');
  const copy=decode(text);
  assert(!/WebKeeper|web-owner-fixture|local-test-only|refresh_token|leaderboard_|chat_|web_checkpoint_|web_recovery_archive_id/.test(text));
  assert.deepEqual(copy.skills,before.skills);
  assert.deepEqual(copy.mats,before.mats);
  assert.deepEqual(copy.mastery,before.mastery);
  async function selectBackup(file) {
    const choosing=frame.page().waitForEvent('filechooser');
    await banner.getByRole('button',{name:'Restore from file'}).click();
    await (await choosing).setFiles(file);
  }
  await selectBackup({name:'other.json',mimeType:'application/json',buffer:Buffer.from(encode(seed))});
  await banner.getByText('Choose the backup downloaded here.').waitFor();
  assert.equal((await read(frame)).skills.fight.xp,0,'a different file must not replace the current guest');
  await selectBackup(await download.path());
  const restored=await opened(frame,copy.save_revision);
  assert(restored.skills.fight.xp>=before.skills.fight.xp,'the downloaded save must boot with all prior XP');
  assert(!restored.leaderboard_profile_claimed);
  assert.equal(await archive(),original);
  assert.equal(await banner.count(),0);
  console.log('named checkpoint preserved across quota failure and two boots, downloaded and reloaded',before.skills.fight.xp,restored.skills.fight.xp);
  await frame.goto(origin+'/setup');
  await checkRecoveryScope(frame,original,archiveKey);
  await frame.page().close();
}

async function checkRecoveryScope(frame,original,archiveKey) {
  const banner=frame.locator('#idle-elite-save-banner');
  const archive=()=>frame.evaluate(key=>localStorage.getItem(key),archiveKey);
  // Start with only the named checkpoint. Temporarily deny access to it without
  // affecting IndexedDB, so a guest can play during the first launch.
  await storage(frame,'seed');
  await frame.evaluate(({key,original,archiveKey})=>{
    localStorage.removeItem(archiveKey);
    localStorage.setItem(key,original);
    sessionStorage.setItem('deny-storage','1');
  },{key:checkpointKey,original,archiveKey});
  await frame.page().addInitScript(()=>{
    if(location.pathname.startsWith('/html/') && sessionStorage.getItem('deny-storage')) {
      Object.defineProperty(window,'localStorage',{get(){throw new DOMException('Denied','SecurityError');}});
    }
  });
  await play(frame,'next');
  const guest=await opened(frame,0);
  assert.equal(guest.web_checkpoint_unchecked,true);
  await frame.goto(origin+'/setup');
  await frame.evaluate(()=>sessionStorage.removeItem('deny-storage'));
  assert.equal(await archive(),null);
  await play(frame,'next');
  await banner.getByRole('button',{name:'Download backup'}).waitFor();
  const currentGuest=await opened(frame,guest.save_revision);
  assert.equal(await archive(),original);
  assert.equal(currentGuest.web_recovery_archive_id,digest(original));
  assert(!currentGuest.web_checkpoint_unchecked && !currentGuest.leaderboard_profile_claimed);
  console.log('temporarily blocked Web Storage, original checkpoint protected on next boot');
  // Even a stale local pointer must not follow the player into a different
  // account or a reset or support-repaired game.
  for(const change of ['different account','save_reset_generation','save_repair_generation']) {
    await frame.goto(origin+'/setup');
    const other=fixture();
    if(change==='different account') {
      other.leaderboard_player_id=other.leaderboard_auth_bound_uid='different-web-owner';
    } else {
      for(const key of Object.keys(other)) if(key.startsWith('leaderboard_')) delete other[key];
      other[change]=1;
    }
    other.web_recovery_archive_id=digest(original);
    await storage(frame,'seed',encode(other));
    await play(frame,'next');
    const fresh=await opened(frame,other.save_revision);
    assert.equal(await banner.count(),0,change+' cannot see the old recovery prompt');
    assert(!fresh.web_recovery_archive_id && !fresh.web_checkpoint_unchecked,change+' cannot inherit a recovery pointer');
    assert.equal(await archive(),original);
  }
  console.log('recovery archive isolated from another account, reset and repair');
}

async function guestRecovery() {
  const old=await newFrame(),guest=fixture();
  for(const k of Object.keys(guest)) if(k.startsWith('leaderboard_')) delete guest[k];
  await storage(old,'seed',encode(guest));
  await play(old,'21414923');
  const previous=await opened(old,guest.save_revision);
  await forceSave(old);
  const currentFrame=await newFrame();
  await play(currentFrame);
  await until(()=>old.evaluate(()=>document.getElementById('idle-elite-save-banner')?.innerText.includes('another tab')),
    'the previous release to stop writing');
  const started=await opened(currentFrame,previous.save_revision);
  assert(started.skills.fight.xp>=previous.skills.fight.xp);
  await old.page().close();
  await until(async()=>(await checkpoint(currentFrame)).skills.fight.xp>started.skills.fight.xp,'guest progress');
  await forceSave(currentFrame);
  const saved=await checkpoint(currentFrame);
  assert.equal(saved.web_checkpoint_guest,true);
  await currentFrame.goto(origin+'/setup');
  await storage(currentFrame,'seed');
  assert.equal(await read(currentFrame),null);
  await play(currentFrame,'next');
  const restored=await opened(currentFrame,0);
  assert(restored.save_revision>saved.save_revision);
  assert(restored.skills.fight.xp>=saved.skills.fight.xp);
  assert.equal(restored.mats.softwood,guest.mats.softwood);
  assert.equal(restored.mats.hardwood,guest.mats.hardwood);
  assert.equal(restored.mastery['fishing:anchor-tiny-boat-dock'].xp,2468);
  assert(!restored.leaderboard_profile_claimed && !restored.leaderboard_name_claim_verified);
  console.log('prior tab retired and unclaimed guest game recovered without IndexedDB');
  await currentFrame.page().close();
}

test('a refreshed embedded web game keeps unsynced progress across an upload change',
  {skip:!prior||!current?'supply previous and current web export directories':false,timeout:360000},async()=>{
    try {
      for(const root of [prior,current]) for(const file of ['index.html','index.js','index.pck','index.wasm']){
        assert(fs.existsSync(path.join(root,file)),root+' is missing '+file);
      }
      await start();
      await sandbox(true);
      await interruptedUpgrade();
      await context.close();
      await sandbox(false);
      await guestRecovery();
      await context.close();
      await sandbox(false);
      await namedCheckpointRecovery();
      assert.deepEqual(errors,[]);
    } finally {
      if(browser) await browser.close();
      if(server.listening) server.close();
    }
  });
