const vm=require('node:vm'),assert=require('node:assert/strict'),cp=require('node:child_process');
const src=cp.execFileSync('/usr/bin/unzip',['-p',process.argv[2],'bootstrap.js'],{encoding:'utf8'});
let elements=[],prefs='',menu={},called=[],resume;
class Element{
  constructor(tag){this.tag=this.localName=tag;this.dataset={};this.style={};this.ownerDocument=doc;this.options=[];this.listeners={};this.children=[];elements.push(this)}
  appendChild(e){e.parentNode=e.parentElement=this;this.children.push(e);return e}
  setAttribute(k,v){this[k]=v}
  removeAttribute(k){delete this[k]}
  insertBefore(e,a){e.parentNode=e.parentElement=this;this.children.splice(a ? this.children.indexOf(a) : this.children.length,0,e)}
  querySelector(q){return this.children.find(x=>x.localName==="spacer" && q.includes('spacer'))}
  removeEventListener(k){delete this.listeners[k]}
  remove(){elements=elements.filter(x=>x!==this)}
  replaceChildren(){this.children=[]}
  addEventListener(k,v){this.listeners[k]=v}
  close(){this.open=false}
  showModal(){this.open=true}
}
let doc={createXULElement:t=>new Element(t),createElementNS:(_,t)=>new Element(t),getElementById:k=>elements.find(x=>x.id===k),createTextNode:s=>({textContent:s})};
doc.documentElement=new Element('root');
const tools=doc.documentElement.appendChild(new Element("hbox"));
tools.id="zotero-items-toolbar";
tools.appendChild(new Element("toolbarbutton")).id="zotero-tb-note-add";
tools.appendChild(new Element("spacer"));
tools.appendChild(new Element("spinner")).id="zotero-tb-search-spinner";
const popup=doc.documentElement.appendChild(new Element("menupopup"));
popup.id="zotero-itemmenu";
const host=doc.documentElement.appendChild(new Element("div"));
host.id="parallelpdf-inline";
const files=[11,12].map(id=>({id,parentID:id+10,isRegularItem:()=>false,isPDFAttachment:()=>true,attachmentFilename:'paper'+id+'.pdf',getField:()=>''}));
const win={document:doc,ZoteroPane:{getSelectedItems:()=>files},AbortController,alert:s=>{throw Error(s)}};
doc.defaultView=win;
let pane;
const env={console,URL,AbortController,setInterval,clearInterval,Zotero:{PreferencePanes:{register:async o=>(pane=o,o.id)},MenuManager:{registerMenu:o=>{menu[o.target]=o.menus[0];return o.menuID},unregisterMenu:()=>{}},
  getMainWindows:()=>[win],getMainWindow:()=>win,logError:e=>{throw e},Items:{get:id=>({getField:()=>'parent'+id})}},
  Services:{prefs:{setStringPref:(k,v)=>{prefs=v},getStringPref:()=>prefs||'{}'}},
  stub:async(w,item,c,job,report)=>{called.push(item.id);report("第 1 / 2 页 · 正在翻译",0.5);await new Promise(r=>{resume=r});job.check();job.savedID=77;return "OK"}};
vm.runInNewContext(src+'\ngenerate=stub;this.api={startup,shutdown,remember,tasks,stopTask,config}',env);
const a=env.api;
const event={target:{ownerGlobal:win}};
a.startup({id:'parallelpdf@local.invalid',rootURI:'jar:mock/'});
assert.equal(pane.id,"parallelpdf-preferences");
assert.equal(pane.src,"preferences.xhtml");
vm.runInNewContext(cp.execFileSync('/usr/bin/unzip',['-p',process.argv[2],'preferences.js'],{encoding:'utf8'}),{document:doc,window:win,Zotero:env.Zotero});
assert.equal(host.dataset.ready,"true");
assert.ok(host.children.length>3);
assert.equal(tools.children[1].id,"parallelpdf-toolbar");
let button=doc.getElementById('parallelpdf-toolbar');assert.ok(button);
button.listeners.command();assert.ok(doc.getElementById('parallelpdf-tasks').open);
const styles=elements.filter(el=>el.localName==="style").map(el=>el.textContent).join("\n");
for(const prefix of ["#parallelpdf-tasks", ".pp-configuration"]) {
 const parts=styles.split(prefix+" button{").slice(1).map(s=>s.split("}")[0].replace(/\s/g,"")).join(";");
 for(const item of ["max-height:none","display:inline-flex","align-items:center","justify-content:center","padding-block:0","height:auto"]) {
   assert.ok(parts.includes(item),prefix+" lacks "+item);
 }
}
for(const selector of ["#parallelpdf-tasks button.go", "#parallelpdf-tasks .pp-tabs button"]) {
 const rule=styles.split(selector+"{")[1].split("}")[0];
 assert(!/padding(-top|-bottom)?:[1-9]/.test(rule));
 assert(/min-height:(36|40)px/.test(rule));
}
console.log("Centered button rules for settings, tasks, tabs and action buttons OK");
doc.getElementById('parallelpdf-tasks').close();
popup.listeners.popupshowing({target:popup});
assert.deepEqual(popup.children.map(x=>x.localName),["menuseparator","menuitem","menuseparator"]);
const item=popup.children[1];
assert.ok(item.label.includes("翻译全文"));
item.listeners.command(event);
assert.ok(doc.getElementById('parallelpdf-panel').open);
assert.equal(elements.filter(e=>e.textContent==="仅译首页").length,0);
doc.getElementById('parallelpdf-panel').close();
a.remember({...a.config(),kind:'chat',key:'secretmock',model:'model'});
assert.ok(!prefs.includes("secretmock"));
item.listeners.command(event);
assert.equal(a.tasks.length,2);assert.equal(a.tasks[0].progress,50);assert.equal(a.tasks[1].status,"等待中");
doc.getElementById('parallelpdf-tasks').close();button.listeners.command();
assert.ok(doc.getElementById('parallelpdf-tasks').open);
item.listeners.command(event);assert.equal(a.tasks.length,2);
assert.ok(button.tooltiptext.includes("50%"));
a.stopTask(a.tasks[1]);assert.equal(a.tasks[1].status,"已取消");
resume();
setImmediate(()=>{
 assert.equal(a.tasks[0].status,"已完成");assert.equal(a.tasks[0].progress,100);assert.equal(a.tasks[0].savedID,77);
 assert.deepEqual(called,[11]);a.shutdown();
 assert.equal(doc.getElementById("parallelpdf-toolbar"),undefined);
 console.log("OK: simulated toolbar, menu, configuration, queue, progress, duplicate prevention, cancellation and unload");
});
