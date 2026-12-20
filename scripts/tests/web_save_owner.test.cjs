const {test}=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'../save_state/web_storage_guard.gd'),'utf8').match(/JavaScriptBridge.eval\("""([\s\S]*?)"""/)[1].replace('%s','idle-elite-save-owner');
function environment(channels,storage) {
  let lost=0, listeners=0;
  const handlers={};
  const window={__idleEliteOnOwnerLost:()=>lost++,addEventListener(name,fn){listeners++;handlers[name]=fn;}};
  Object.defineProperty(window,'localStorage',{get:()=>storage?.()});
  const context={window,navigator:{},document:{addEventListener(){listeners++;}},BroadcastChannel:!channels?undefined:class {
    constructor(name){this.name=name;this.closed=false;channels.push(this);}
    postMessage(data){for(const c of channels)if(c!==this&&!c.closed&&c.name===this.name&&c.onmessage)c.onmessage({data});}
    close(){this.closed=true;}
  }};
  return {setup(){vm.runInNewContext(source,context);},save:()=>window.__idleEliteBrowserSave,lost:()=>lost,listeners:()=>listeners,handlers};
}
test('account scene reload keeps save ownership and installs lifecycle handlers once',()=>{
  const channels=[]; const tab=environment(channels); tab.setup();tab.setup();
  assert.equal(tab.lost(),0);assert.equal(tab.listeners(),4);assert.equal(channels.filter(c=>!c.closed).length,1);
});
test('another browser tab still revokes the old writer',()=>{
  const channels=[];const first=environment(channels),second=environment(channels);
  first.setup();second.setup();assert.equal(first.lost(),1);assert.equal(second.lost(),0);
});
function memoryStorage() {
  const values=new Map();
  return {
    getItem:key=>values.get(key)??null,
    setItem:(key,value)=>values.set(key,value),
    removeItem:key=>values.delete(key)
  };
}
const checkpointKey='idle-elite:checkpoint:v1', recoveryKey='idle-elite:recovery:v1:';
test('a stale tab cannot replace or clear the new checkpoint even without BroadcastChannel',()=>{
  const storage=memoryStorage();
  const first=environment(null,()=>storage), second=environment(null,()=>storage);
  first.setup();
  assert.equal(first.save().write('prior'),true);
  second.setup();
  first.handlers.storage({key:'unrelated'});
  assert.equal(first.lost(),0);
  first.handlers.storage({key:'idle-elite:writer:v1'});
  assert.equal(first.lost(),1);
  assert.equal(second.save().read(),'prior');
  assert.equal(second.save().write('current'),true);
  assert.equal(first.save().owns(),false);
  assert.equal(first.save().write('older'),false);
  assert.equal(first.save().write(''),false);
  assert.equal(second.save().read(),'current');
  second.setup();
  second.handlers.storage({key:'idle-elite:writer:v1'});
  assert.equal(second.lost(),0);
  assert.equal(second.save().read(),'current');
  assert.equal(second.save().write(''),true);
  assert.equal(second.save().read(),'');
});
test('blocked Web Storage leaves normal saves and tab revocation working',()=>{
  const channels=[];
  const disallowed=()=>{throw new Error('security error');};
  const first=environment(channels,disallowed), second=environment(channels,disallowed);
  first.setup();
  assert.equal(first.save().owns(),true);
  assert.equal(first.save().read(),'');
  assert.equal(first.save().write('unavailable'),false);
  second.setup();
  assert.equal(first.lost(),1);
});
test('a failed storage write leaves the previous checkpoint intact',()=>{
  const storage=memoryStorage(), tab=environment(null,()=>storage);
  tab.setup();
  assert.equal(tab.save().write('intact'),true);
  storage.setItem=()=>{throw new Error('quota');};
  assert.equal(tab.save().write('larger'),false);
  assert.equal(tab.save().read(),'intact');
});
test('an unmatched checkpoint survives new saves, restarts and later archives',()=>{
  const storage=memoryStorage(), tab=environment(null,()=>storage);
  tab.setup();
  tab.save().write('named');
  assert.equal(tab.save().archive('a','named'),true);
  assert.equal(tab.save().read(),'named','archiving leaves the source in place');
  assert.equal(tab.save().write('tutorial'),true);
  tab.setup();
  assert.equal(tab.save().read(),'tutorial','an archive is never treated as the current checkpoint');
  assert.equal(tab.save().pendingRecovery(),'', 'no archive offered without a matching recovery ID');
  assert.equal(tab.save().pendingRecovery('other'),'');
  assert.equal(tab.save().pendingRecovery('a'),'named');
  assert.equal(tab.save().archive('b','tutorial'),true);
  assert.equal(tab.save().archive('b','tutorial'),true,'a retry accepts the identical copy');
  assert.equal(tab.save().archive('a','tutorial'),false,'an earlier archive is never replaced');
  assert.equal(tab.save().write(''),true);
  assert.equal(storage.getItem(recoveryKey+'a'),'named');
  assert.equal(storage.getItem(recoveryKey+'b'),'tutorial');
  assert.equal(tab.save().acknowledgeRecovery('a'),true);
  assert.equal(tab.save().pendingRecovery('a'),'');
  assert.equal(tab.save().pendingRecovery('b'),'tutorial');
  assert.equal(tab.save().acknowledgeRecovery('b'),true);
  tab.setup();
  assert.equal(tab.save().pendingRecovery('b'),'');
  assert.equal(storage.getItem(recoveryKey+'a'),'named','dismissing the notice keeps the archive');
});
test('an archive is reported only after an exact verified copy',()=>{
  const storage=memoryStorage(), tab=environment(null,()=>storage), setItem=storage.setItem;
  tab.setup();
  tab.save().write('named');
  assert.equal(tab.save().archive('a','something else'),false);
  assert.equal(tab.save().archive('','named'),false);
  storage.setItem=()=>{throw new Error('quota');};
  assert.equal(tab.save().archive('a','named'),false);
  storage.setItem=()=>{};
  assert.equal(tab.save().archive('a','named'),false,'a silently dropped write is a failure');
  assert.equal(storage.getItem(checkpointKey),'named');
  assert.equal(storage.getItem(recoveryKey+'a'),null);
  storage.setItem=setItem;
  assert.equal(tab.save().archive('a','named'),true,'a transient failure can be retried');
  storage.setItem(recoveryKey+'c','truncated');
  assert.equal(tab.save().archive('c','named'),false);
  assert.equal(storage.getItem(recoveryKey+'c'),'truncated');
});
test('a stale tab cannot archive, read or dismiss a recovery copy',()=>{
  const storage=memoryStorage();
  const first=environment(null,()=>storage), second=environment(null,()=>storage);
  first.setup();
  first.save().write('named');
  second.setup();
  assert.equal(first.save().archive('a','named'),false);
  assert.equal(storage.getItem(recoveryKey+'a'),null);
  assert.equal(second.save().archive('a','named'),true);
  assert.equal(first.save().pendingRecovery('a'),'');
  assert.equal(first.save().acknowledgeRecovery('a'),false);
  assert.equal(second.save().pendingRecovery('a'),'named');
});
test('losing ownership during the archive write is not reported as success',()=>{
  const storage=memoryStorage(), tab=environment(null,()=>storage), setItem=storage.setItem;
  tab.setup();
  tab.save().write('named');
  storage.setItem=(key,value)=>{setItem(key,value);setItem('idle-elite:writer:v1','another-tab');};
  assert.equal(tab.save().archive('a','named'),false);
  assert.equal(storage.getItem(checkpointKey),'named');
});
test('a failed read is distinguishable from a missing checkpoint',()=>{
  const storage=memoryStorage(), tab=environment(null,()=>storage), getItem=storage.getItem;
  tab.setup();
  assert.equal(tab.save().read(),'');
  assert.equal(tab.save().readFailed(),false);
  tab.save().write('named');
  storage.getItem=()=>{throw new Error('transient');};
  assert.equal(tab.save().read(),'');
  assert.equal(tab.save().readFailed(),true);
  assert.equal(tab.save().archive('a','named'),false);
  storage.getItem=getItem;
  assert.equal(tab.save().write('new guest'),false,'restored storage must be read before writing');
  assert.equal(tab.save().read(),'named');
  assert.equal(tab.save().readFailed(),false);
  const blocked=environment(null,()=>{throw new Error('security error');});
  blocked.setup();
  assert.equal(blocked.save().available(),false);
  assert.equal(blocked.save().read(),'');
  assert.equal(blocked.save().readFailed(),false,'fully blocked storage keeps its existing behavior');
  assert.equal(blocked.save().archive('a','named'),false);
  assert.equal(blocked.save().pendingRecovery('a'),'');
});
test('a tab that could not claim the checkpoint cannot replace it when writes resume',()=>{
  const storage=memoryStorage(), setItem=storage.setItem;
  const owner=environment(null,()=>storage);
  owner.setup();
  assert.equal(owner.save().write('named'),true);
  storage.setItem=()=>{throw new Error('quota');};
  const unclaimed=environment(null,()=>storage);
  unclaimed.setup();
  storage.setItem=setItem;
  assert.equal(unclaimed.save().archive('a','named'),false);
  assert.equal(unclaimed.save().write('guest'),false);
  assert.equal(owner.save().read(),'named');
});
