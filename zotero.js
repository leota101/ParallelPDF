const PREF = "extensions.parallelpdf.config";
const engine = "engine.b64";
let baseURI, testing = null, panel = null, memory = null;
const menuIDs = [];

const paneID="parallelpdf-preferences", bindings=new Map();
function settings(win) {
  if(Zotero.PreferencePanes?.pluginPanes?.some(p=>p.id===paneID)) {
    Zotero.Utilities.Internal.openPreferences(paneID);
  } else openPanel(win,false);
}
function mountMenu(win) {
  const doc=win.document, menu=doc.getElementById("zotero-itemmenu");
  if(!menu || bindings.has(win)) return;
  const [before,entry,after]=["menuseparator","menuitem","menuseparator"].map(tag=>doc.createXULElement(tag));
  entry.id="parallelpdf-context";
  entry.setAttribute("class","menuitem-iconic");
  entry.setAttribute("label","双页译读 · 翻译全文");
  entry.setAttribute("image",baseURI+"translate.svg");
  entry.style.listStyleImage='url("'+baseURI+'translate.svg")';
  entry.addEventListener("command",()=>{
    try {launchSelection(win);} catch(e) {win.alert(e.message);}
  });
  // Built-in menu indices are positional. Always insert after the final core entry.
  function show(ev) {
    if(ev.target!==menu) return;
    const chosen=selection(win);
    const visible=chosen.length && chosen.every(x=>!x.deleted && (x.isPDFAttachment() || x.isRegularItem()));
    for(const n of [before,entry,after]) n.hidden=!visible;
    if(!visible) return;
    const anchor=menu.querySelector(".zotero-menuitem-reindex");
    if(entry.parentNode!==menu) {
      const next=anchor?.nextSibling || menu.querySelector(".zotero-custom-menu-item");
      for(const n of [before,entry,after]) menu.insertBefore(n,next || null);
    }
    const visibleNeighbor=(e,dir)=>{
      let n=e[dir];
      while(n && (n.hidden || n.collapsed)) n=n[dir];
      return n;
    };
    before.hidden=visibleNeighbor(before,"previousElementSibling")?.localName==="menuseparator";
    after.hidden=visibleNeighbor(after,"nextElementSibling")?.localName==="menuseparator";
  }
  menu.addEventListener("popupshowing",show);
  bindings.set(win,()=>{menu.removeEventListener("popupshowing",show);for(const n of [before,entry,after]) n.remove();});
}

function install() {}
function uninstall() {}
function onMainWindowLoad({window}) {
  const doc=window.document;
  try {
    if (window.MozXULElement?.insertFTLIfNeeded) window.MozXULElement.insertFTLIfNeeded("parallelpdf.ftl");
    else doc.l10n?.addResourceIds(["parallelpdf.ftl"]);
  } catch(e) { Zotero.logError(e); }
  const mount=()=>{
    if(disabled || window.closed) return;
    mountMenu(window);
    if(doc.getElementById("parallelpdf-toolbar")) return;
    const toolbar=doc.getElementById("zotero-items-toolbar");
    const anchor=toolbar?.querySelector(':scope > spacer[flex="1"]') ||
      doc.getElementById("zotero-tb-note-add")?.nextElementSibling || doc.getElementById("zotero-tb-search-spinner");
    if(!anchor) return;
    const b=doc.createXULElement("toolbarbutton");
    b.id="parallelpdf-toolbar";
    b.setAttribute("class","zotero-tb-button");
    b.setAttribute("tabindex","-1");
    b.setAttribute("aria-label","双页译读 · 查看翻译任务");
    b.setAttribute("tooltiptext","双页译读 · 查看翻译任务");
    b.setAttribute("image",baseURI+"translate.svg");
    b.style.cssText="position:relative; min-width:26px; padding:3px; margin-inline:2px; cursor:pointer";
    b.addEventListener("command",()=>showTasks(window));
    anchor.parentNode.insertBefore(b,anchor);
    refreshTasks();
  };
  mount();
  Zotero.uiReadyPromise?.then(mount).catch(e=>Zotero.logError(e));
}
function onMainWindowUnload({window}) {
  bindings.get(window)?.();
  bindings.delete(window);
  window.document.getElementById("parallelpdf-toolbar")?.remove();
  if(panel?.ownerDocument===window.document) panel=null;
  if(taskView?.box.ownerDocument===window.document) {
    clearInterval(taskView.timer);
    taskView=null;
  }
}
function selection(win) {
  return win.ZoteroPane.getSelectedItems().filter(x=>x.isRegularItem() || x.isPDFAttachment());
}
function startup({id,rootURI}) {
  disabled=false; baseURI=rootURI;
  for (const window of Zotero.getMainWindows()) { try {onMainWindowLoad({window});} catch(e){Zotero.logError(e);} }
  const token=Zotero.MenuManager.registerMenu({menuID:"parallelpdf-settings",pluginID:id,target:"main/menubar/tools",
    menus:[{menuType:"menuitem",l10nID:"parallelpdf-settings",icon:rootURI+"translate.svg",
      onCommand:ev=>settings(ev.target.ownerGlobal || Zotero.getMainWindow())}]});
  if(token) menuIDs.push(token);
  Zotero.ParallelPDFPreferences={mount:host=>openPanel(host.ownerDocument.defaultView,false,host)};
  if(Zotero.PreferencePanes) return Zotero.PreferencePanes.register({
    pluginID:id,id:paneID,label:"双页译读",image:"translate.svg",src:"preferences.xhtml",scripts:["preferences.js"]
  }).catch(e=>Zotero.logError(e));
}
function shutdown() {
  disabled=true;
  delete Zotero.ParallelPDFPreferences;
  if(taskView?.timer) clearInterval(taskView.timer);
  testing?.cancel();
  for(const task of tasks) if(!task.finished) stopTask(task);
  taskView?.box.remove(); taskView=null;
  for(const window of Zotero.getMainWindows()) onMainWindowUnload({window});
  panel?.remove();
  panel=memory=null;
  for (const token of menuIDs.splice(0)) Zotero.MenuManager.unregisterMenu(token);
}
function config() {
  if(memory) return {...memory};
  let saved={};
  try { saved=JSON.parse(Services.prefs.getStringPref(PREF,"{}")); } catch {}
  return {kind:"chat",url:providers.chat[1],model:"",region:"",images:false,parallel:2,fast:true,...saved,key:"",
    headers:'{"Authorization":"Bearer {{key}}"}',body:'{"q":"{{text}}","source":"en","target":"zh-CN"}',path:"data.translation"};
}
function remember(c) {
  memory={...c};
  const {kind,url,model,region,appid,images,parallel,fast}=c;
  Services.prefs.setStringPref(PREF,JSON.stringify({kind,url,model,region,appid,images,parallel,fast}));
}
function getSources(win) {
  const sel=selection(win);
  if(!sel.length) throw Error("请先选中 PDF 附件或文献条目");
  if(sel.length>1) {
    const result=new Map();
    for(const x of sel) {
      const chosen=getSources({ZoteroPane:{getSelectedItems:()=>[x]}});
      if(chosen.length!==1) throw Error("所选文献包含多个 PDF，请直接多选需要翻译的 PDF 附件");
      result.set(chosen[0].id,chosen[0]);
    }
    return [...result.values()];
  }
  const item=sel[0];
  if(item.isPDFAttachment() && !item.parentID) throw Error("独立 PDF 没有父条目，请先在 Zotero 中为它创建父条目");
  const candidates=item.isPDFAttachment() ? [item] : Zotero.Items.get(item.getAttachments()).filter(x=>x.isPDFAttachment());
  const choices=candidates.filter(x=>!/(?:_zh-CN_dual|_parallel_zh)(?:_preview)?\.pdf$/i.test(x.attachmentFilename||"") && !/^中英对照 · /.test(x.getField("title")));
  if(!choices.length) throw Error("没有找到英文原版 PDF，请选择原始附件，避免重复翻译双语版");
  return choices;
}
function makeJob(win) {
  return {cache:new Map(),cancelled:false,controllers:new Set(),proc:null,
    controller(){ const ctrl=new win.AbortController();this.controllers.add(ctrl);return ctrl; },
    abortAll(){for(const ctrl of this.controllers) ctrl.abort();this.controllers.clear();},
    cancel(){ if(this.importing) return; this.cancelled=true; this.abortAll(); this.proc?.kill(); },
    check(){ if(this.failure) throw this.failure; if(this.cancelled) throw Error("任务已取消"); }};
}
async function* readMessages(pipe) {
  let pending="";
  for (;;) {
    const data=await pipe.readString();
    if (!data) break;
    pending+=data;
    const lines=pending.split("\n");
    pending=lines.pop();
    for(const line of lines) if(line) yield JSON.parse(line);
  }
  if(pending.trim()) throw Error("PDF 引擎返回了不完整的数据");
}
// Extract only the bundled Windows runtime into the job's fresh directory.
// The plugin never starts a shell and never interpolates user paths into code.
async function windowsEngine(folder,job) {
  const Ci=Components.interfaces;
  const file=Services.io.newURI(baseURI).QueryInterface(Ci.nsIJARURI).JARFile.QueryInterface(Ci.nsIFileURL).file;
  const zip=Components.classes["@mozilla.org/libjar/zip-reader;1"].createInstance(Ci.nsIZipReader);
  zip.open(file);
  const dir=folder.clone();
  dir.append("win");
  dir.create(Ci.nsIFile.DIRECTORY_TYPE,0o700);
  try {
    const entries=zip.findEntries("win/*");
    let n=0;
    while(entries.hasMore()) {
      const name=entries.getNext();
      if(!name.startsWith("win/") || name.endsWith("/")) continue;
      const parts=name.slice(4).split("/");
      if(parts.some(s=>!/^[a-z0-9_!+.-]+$/i.test(s) || s.endsWith("."))) throw Error("安装包目录异常");
      const dest=dir.clone();
      for(const part of parts.slice(0,-1)) {
        dest.append(part);
        if(!dest.exists()) dest.create(Ci.nsIFile.DIRECTORY_TYPE,0o700);
      }
      dest.append(parts.at(-1));
      zip.extract(name,dest);
      if(++n%20===0) {
        await new Promise(resolve=>setTimeout(resolve,0));
        job.check();
      }
    }
  } finally {zip.close();}
  const local=name=>{const f=dir.clone();f.append(name);return f;};
  const exe=local("python.exe"),main=local("parallel.py");
  if(!exe.exists() || !main.exists()) throw Error("未找到 Windows 引擎，请安装通用版或 Windows x64 安装包");
  return {command:exe.path,prefix:["-I","-B","-u","-X","utf8",main.path]};
}

async function localEngine(folder,job) {
  if(Zotero.isWin) return windowsEngine(folder,job);
  const exe=folder.clone();
  exe.append("ParallelPDF");
  const b64=await Zotero.File.getResourceAsync(baseURI+engine);
  if(!b64) throw Error("请安装通用版或 Mac 版安装包");
  const raw=atob(b64.trim());
  const bytes=new Uint8Array(raw.length);
  for(let i=0;i<raw.length;i++) bytes[i]=raw.charCodeAt(i);
  await IOUtils.write(exe.path,bytes,{mode:"create"});
  exe.permissions=0o700;
  return {command:exe.path,prefix:[]};
}
async function generate(win,item,c,job,status) {
  if (!Zotero.isMac && !Zotero.isWin) throw Error("支持 Windows x64 或 Apple 芯片 Mac");
  const parent=Zotero.Items.get(item.parentID);
  const library=Zotero.Libraries.get(item.libraryID);
  if(!parent || parent.deleted || !library.editable || !library.filesEditable) throw Error("父条目不存在或当前文库无附件写入权限");
  status("正在读取 PDF 附件");
  const path=await item.getFilePathAsync();
  if(!path) throw Error("原 PDF 尚未下载到本机，请在 Zotero 中打开一次原文");
  const folder=Zotero.getTempDirectory().clone();
  folder.append("parallelpdf");
  folder.createUnique(Components.interfaces.nsIFile.DIRECTORY_TYPE,0o700);
  try {
    status("正在启动排版引擎",0.005);
    const {command,prefix}=await localEngine(folder,job);
    const file=folder.clone();
    const basename=(item.attachmentFilename||"article.pdf").replace(/\.pdf$/i,"").slice(0,60);
    const safeName=Zotero.isWin?Array.from(basename.replace(/[<>:"/\\|?*\x00-\x1F]/g,"_")).slice(0,44).join("").replace(/[. ]+$/,""):basename;
    file.append((safeName||"article")+"_zh-CN_dual"+".pdf");
    const {Subprocess}=ChromeUtils.importESModule("resource://gre/modules/Subprocess.sys.mjs");
    job.check();
    let proc;
    try { proc=job.proc=await Subprocess.call({command,arguments:[...prefix,path,file.path,c.images?"1":"0"]}); }
    catch { throw Error(Zotero.isWin?"无法启动 Windows x64 引擎，请检查系统架构、临时目录及应用执行权限":"无法启动本机引擎，请确认使用 Apple 芯片 Mac 和 macOS 13 或更高版本"); }
    let done,goodPages=0,emptyPages=0;
    const partial=[];
    status(c.images?"正在提取文字并在本机识别图片…":"正在读取原文…");
    for await(const msg of readMessages(proc.stdout)) {
      job.check();
      if(msg.error) throw Error(partial.length && !goodPages && job.lastFormat ? "第 "+partial[0]+" 页 · "+job.lastFormat : msg.error);
      if(msg.done){done=msg;continue;}
      const {page,total,texts}=msg;
      const phase="第 "+page+" / "+total+" 页";
      const portion=frac=>0.01+0.97*(page-1+frac)/total;
      status(phase+(msg.references?" · 已跳过参考文献":" · 正在分段"),portion(0));
      const values=await translate({...c,document:true,symbols:msg.symbols},texts,job,(done,n,waiting,action)=>{
        const detail=(action ? action+" · " : msg.joined ? "合并跨页或跨栏内容 · " : "")+done+" / "+n+" 段"+(waiting?" · 等待 "+waiting+" 个请求":"");
        status(phase+" · "+detail,portion(0.92*done/n));
      }).catch(e=>{if(job.cancelled) job.check();throw Error(phase+" · "+e.message);});
      job.check();
      if(texts.length) {
        const valid=values.filter(Boolean).length;
        // Keep failed responses out of the document-wide cache. The same
        // phrase on a later page may have a usable response.
        texts.forEach((t,i)=>{if(!values[i])job.cache.delete(t);});
        if(valid<texts.length) partial.push(page);
        const prose=texts.map((s,i)=>s.length>=42?i:-1).filter(i=>i>=0);
        const success=prose.length ? prose.some(i=>values[i]) : valid>0;
        if(success) {goodPages++;emptyPages=0;} else emptyPages++;
        if(emptyPages>=2 || (!goodPages && page===total)) {
          throw Error(phase+" · "+(job.lastFormat||"未收到可用的译文，请检查返回路径及模型格式")+"。已停止后续请求");
        }
      }
      await proc.stdin.write(JSON.stringify(values)+"\n");
      status(phase+" · "+(msg.references && !texts.length ? "保留参考文献原页" : "正在排版"),portion(0.95));
    }
    const result=await proc.wait();
    job.proc=null;
    job.check();
    if(partial.length && !goodPages) throw Error(job.lastFormat||"未收到可用的译文，请检查接口返回格式");
    if(result.exitCode!==0 || !done || !file.exists() || file.fileSize<500) throw Error(Zotero.isWin && !done ? "Windows 引擎未能完成处理，请检查安装包完整性、可用内存及 PDF 文件" : "本机引擎未生成完整 PDF，未导入附件");
    if(item.parentID!==parent.id || item.deleted || parent.deleted) throw Error("原条目已变更，已停止导入");
    status("正在添加至原文献条目…",1);
    job.importing=true;
    const title="中英对照 · "+basename;
    const saved=await Zotero.Attachments.importFromFile({file:file.path,parentItemID:parent.id,title,contentType:"application/pdf"});
    job.savedID=saved?.id;
    let notice="已作为新附件保存到原条目 · "+done.total+" 页，替换 "+done.done+" 段";
    if(job.formatRetries) notice+="。接口格式异常，已补发 "+job.formatRetries+" 次请求";
    if(partial.length) notice+="。第 "+partial.slice(0,10).join("、")+(partial.length>10?" 等":"")+" 页部分译文缺失，保留对应原文";
    if(c.images) notice+="，含 "+done.labels+" 处图文候选";
    if(done.citations) notice+="。已重排 "+done.citations+" 组引用上标";
    if(done.joined) notice+="。已合并 "+done.joined+" 处跨页或跨栏内容";
    if(done.protected) notice+="。"+done.protected+" 处引用、图注或公式校验未通过，或续句无法排入，已保留原文";
    if(done.terms) notice+="。保留 "+done.terms+" 页出版条款原文";
    if(done.refPages) notice+="。已保留 "+done.refPages+" 页中的参考文献";
    if(done.dateFallback) notice+="。"+done.dateFallback+" 处在线发表日期保留原页印刷内容";
    if(done.tight) notice+="。"+done.tight+" 处空间过窄，保留原文";
    if(done.rotated) notice+="。"+done.rotated+" 页旋转页面保留原版";
    if(done.blank) notice+="。"+done.blank+" 页无可译文字，保留原页";
    if(done.ocrErrors) notice+="。注意，"+done.ocrErrors+" 页本机 OCR 不可用，仅处理了文字层";
    return notice;
  } finally {
    if(job.proc) {
      try { job.proc.kill(); await job.proc.wait(); } catch {}
      job.proc=null;
    }
    try { folder.remove(true); } catch { Zotero.debug("Parallel PDF: temporary directory cleanup failed"); }
  }
}
