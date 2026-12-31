let disabled=false, running=null, taskView=null;
const tasks=[];
function launchSelection(win) {
  const sources=getSources(win);
  if(!memory || (selection(win).length===1 && sources.length>1)) return openPanel(win,true);
  enqueue(win,sources,config());
}
function enqueue(win,sources,c) {
  prepare(c,["Test"]);
  for(const item of sources) {
    if(tasks.some(t=>!t.finished && t.item.id===item.id)) continue;
    const parent=Zotero.Items.get(item.parentID);
    tasks.push({item,c:{...c},title:parent?.getField("title")||item.attachmentFilename,
      file:item.attachmentFilename,model:c.model||providers[c.kind][0],images:c.images,
      status:"等待中",detail:"排队等待全文翻译",progress:0,finished:false});
  }
  showTasks(win);
  void consume(win);
}
async function consume(win) {
  if(running || disabled) return;
  let task;
  while(!disabled && (task=tasks.find(t=>!t.finished))) {
    running=task;
    const job=task.job=makeJob(Zotero.getMainWindow()||win);
    task.status="翻译中"; task.started=Date.now();
    const report=(text,fraction)=>{
      task.detail=text;
      if(Number.isFinite(fraction)) task.progress=Math.min(99,Math.floor(100*fraction));
      refreshTasks();
    };
    try {
      task.detail=await generate(win,task.item,task.c,job,report);
      task.savedID=job.savedID;
      task.progress=100;
      task.status="已完成";
    } catch(e) {
      task.status=job.cancelled?"已取消":"失败";
      task.detail=job.cancelled?"未导入附件":String(e.message||"任务失败").slice(0,300);
    } finally {
      task.ended=Date.now();task.finished=true;
      task.job=task.c=null;
      running=null;
      refreshTasks();
    }
  }
}
function stopTask(task) {
  if(task.finished || task.job?.importing) return;
  if(task.job) { task.job.cancel(); task.detail="正在停止…"; }
  else { task.finished=true;task.c=null;task.status="已取消";task.detail="已从队列移除"; }
  refreshTasks();
}
function refreshTasks() {
  if(disabled) return;
  const pending=tasks.filter(t=>!t.finished).length;
  const label=pending?"双页译读 · "+pending+" 项待完成 · "+(running?.progress||0)+"%":"双页译读 · 查看翻译任务";
  for(const w of Zotero.getMainWindows()) {
    const b=w.document.getElementById("parallelpdf-toolbar");
    if(!b) continue;
    b.setAttribute("tooltiptext",label);
    b.setAttribute("aria-label",label);
    b.style.boxShadow=pending?"inset 0 -2px #978ACA":"";
  }
  if(taskView?.box.open) taskView.draw();
}
function showTasks(win) {
  if(taskView?.box.ownerDocument===win.document) {
    if(!taskView.box.open) taskView.box.showModal();
    taskView.draw();
    return;
  }
  if(taskView?.timer) clearInterval(taskView.timer);
  taskView?.box.remove();
  const doc=win.document;
  function el(tag,parent,text="",style="") {
    const e=doc.createElementNS("http://www.w3.org/1999/xhtml",tag);
    if(text) e.textContent=text;
    if(style) e.style.cssText=style;
    parent.appendChild(e);
    return e;
  }
  function button(parent,label,press,primary=false) {
    const b=el("button",parent,label);
    b.type="button"; b.onclick=press;
    if(primary) b.className="go";
    return b;
  }
  const box=el("dialog",doc.documentElement);
  box.id="parallelpdf-tasks";
  box.setAttribute("aria-label","双页译读 · 翻译任务");
  el("style",box,`
  #parallelpdf-tasks{--accent:#D4D0F3;--strong:#342C59;--paper:#fff;--ink:#252337;--sub:#686579;--line:#E6E4EF;--tint:#F4F2FB;--fill:#7968C0;--warn:#9B4239;--warnbg:#FCECE8;--ok:#276250;--okbg:#E4F4ED;
    width:min(676px,94vw);max-height:88vh;overflow:auto;padding:0;color:var(--ink);background:var(--paper);border:1px solid #8A83AD44;border-radius:18px;box-shadow:0 18px 64px #1B15393B;margin:auto;font:13px/1.5 system-ui,-apple-system,"PingFang SC","Microsoft YaHei UI",sans-serif;color-scheme:light dark}
  @media(prefers-color-scheme:dark){#parallelpdf-tasks{--paper:#272631;--ink:#F4F3FA;--sub:#BBB8CF;--line:#464353;--tint:#38344B;--fill:#B7ACFA;--warn:#FFB2A4;--warnbg:#502F32;--ok:#A8E1C2;--okbg:#214A3F}}
  #parallelpdf-tasks::backdrop{background:#1D19364A}
  #parallelpdf-tasks *{box-sizing:border-box}
  #parallelpdf-tasks button{font:inherit;background:none;cursor:pointer;border:1px solid var(--line);color:var(--ink);border-radius:8px;padding:0 12px;margin:0;min-width:0}
  ${buttonLayout("#parallelpdf-tasks")}
  #parallelpdf-tasks button:hover{background:var(--tint)}
  #parallelpdf-tasks button:disabled{opacity:.5;cursor:default}
  #parallelpdf-tasks button.go{background:var(--accent);color:var(--strong);border:1px solid #ADA5DD88;font-weight:600;padding-inline:16px;min-height:36px}
  #parallelpdf-tasks button.go:hover{background:#C3BBEF}
  #parallelpdf-tasks button.flat{border-color:transparent;color:var(--sub);padding-inline:7px}
  #parallelpdf-tasks :focus-visible{outline:2px solid var(--fill);outline-offset:1px}
  #parallelpdf-tasks .pp-flex{display:flex;align-items:center;gap:10px}
  #parallelpdf-tasks .pp-tabs{padding:0 23px;gap:21px;border-bottom:1px solid var(--line);flex-wrap:wrap;row-gap:0}
  #parallelpdf-tasks .pp-tabs button{border:0;border-radius:0;min-height:40px;background:none;padding-inline:1px;color:var(--sub);font-variant-numeric:tabular-nums}
  #parallelpdf-tasks .pp-tabs button[aria-pressed="true"]{color:var(--ink);box-shadow:inset 0 -2px var(--fill);font-weight:650}
  #parallelpdf-tasks .pp-tabs button:hover{color:var(--ink)}
  #parallelpdf-tasks .pp-record{padding:17px 0}
  #parallelpdf-tasks .pp-record+.pp-record{border-top:1px solid var(--line)}
  #parallelpdf-tasks .pp-title{font-size:14px;line-height:1.48;font-weight:590;overflow-wrap:anywhere;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
  #parallelpdf-tasks .pp-status{background:var(--tint);color:var(--sub);padding:3px 9px;border-radius:12px;font-weight:550;font-size:12px;white-space:nowrap}
  #parallelpdf-tasks .pp-detail{font-size:12px;line-height:1.5;color:var(--sub);overflow-wrap:anywhere}
  #parallelpdf-tasks .pp-bar{flex:1;min-width:50px;height:6px;border-radius:8px;background:var(--line);overflow:hidden}
  #parallelpdf-tasks .pp-bar div{height:100%;border-radius:8px;background:var(--fill);transition:width .22s}
  #parallelpdf-tasks .pp-toggle{display:flex;align-items:center;gap:8px;cursor:pointer;white-space:nowrap}
  #parallelpdf-tasks .pp-toggle input{appearance:none;cursor:pointer;position:relative;display:inline-block;width:31px;height:18px;border-radius:11px;border:1px solid #79758D60;background:#88859A40;margin:0}
  #parallelpdf-tasks .pp-toggle input:checked{background:var(--accent)}
  #parallelpdf-tasks .pp-toggle input:before{content:"";position:absolute;top:2px;left:2px;width:12px;height:12px;border-radius:50%;background:white;box-shadow:0 1px 3px #16133433}
  #parallelpdf-tasks .pp-toggle input:checked:before{transform:translateX(13px);background:var(--strong)}
  #parallelpdf-tasks [hidden]{display:none!important}
  @media(max-width:560px){#parallelpdf-tasks .pp-tabs{gap:10px}#parallelpdf-tasks .pp-footer{flex-wrap:wrap}#parallelpdf-tasks .pp-header{flex-wrap:wrap}}
  `);
  const line=(parent,style="")=>{const x=el("div",parent,"",style);x.className="pp-flex";return x;};
  const header=line(box,"padding:21px 23px 12px;gap:12px");
  header.className+=" pp-header";
  const logo=el("img",header,"","width:36px;height:36px");
  logo.src=baseURI+"translate.svg";logo.alt="";
  const identity=el("div",header,"","flex:1;min-width:100px");
  el("strong",identity,"翻译任务","font-size:19px;line-height:1.3;letter-spacing:.2px");
  const summary=el("div",identity,"","margin-top:2px");summary.className="pp-detail";
  button(header,"设置",()=>{box.close();settings(win);});
  const close=button(header,"×",()=>box.close());
  close.className="flat";close.style.cssText="font-size:21px;line-height:1;width:32px;padding:0";
  close.setAttribute("aria-label","关闭翻译任务");
  const tabs=line(box);tabs.className+=" pp-tabs";
  const filters=[["全部",()=>true],["进行中",t=>!t.finished],["已完成",t=>t.status==="已完成"],["未完成",t=>t.finished && t.status!=="已完成"]];
  let filter=0,clocks=[];
  const tabButtons=filters.map((f,i)=>button(tabs,f[0],()=>{filter=i;list.scrollTop=0;draw();}));
  const list=el("div",box,"","padding:0 24px;min-height:170px;max-height:48vh;overflow:auto");
  const foot=line(box,"padding:15px 23px;border-top:1px solid var(--line);gap:12px");
  foot.className+=" pp-footer";
  const checkbox=el("label",foot);
  checkbox.className="pp-toggle";
  checkbox.title="仅影响新任务。关闭时保留原图，图注仍随正文翻译。";
  const images=el("input",checkbox);images.type="checkbox";
  checkbox.appendChild(doc.createTextNode("翻译图中文字"));
  images.onchange=()=>{
    if(memory) remember({...config(),images:images.checked});
    else {
      let prefs={};
      try {prefs=JSON.parse(Services.prefs.getStringPref(PREF,"{}"));} catch{}
      Services.prefs.setStringPref(PREF,JSON.stringify({...prefs,images:images.checked}));
    }
  };
  el("span",foot,"","flex:1");
  const clear=button(foot,"清除记录",()=>{
    for(let i=tasks.length-1;i>=0;i--) if(tasks[i].finished) tasks.splice(i,1);
    filter=0;refreshTasks();
  });
  clear.className="flat";clear.title="仅清除已结束的任务记录，保留 PDF 附件";
  button(foot,"翻译所选全文",()=>{
    try {box.close();filter=0;launchSelection(win);}
    catch(e){win.alert(e.message);showTasks(win);}
  },true);
  function ticks() {
    for(const [e,t] of clocks){
      const sec=Math.max(0,Math.floor(((t.ended||Date.now())-t.started)/1000));
      e.textContent=Math.floor(sec/60)+":"+String(sec%60).padStart(2,"0");
    }
  }
  function draw() {
    images.checked=config().images;
    const active=tasks.filter(t=>!t.finished),completed=tasks.filter(t=>t.status==="已完成").length;
    summary.textContent=active.length ? active.length+" 项处理中，关闭窗口后继续翻译" :
      tasks.length ? "本次会话已完成 "+completed+" 份 PDF" : "英文原文与中文译文左右对照";
    clear.hidden=!tasks.some(t=>t.finished);
    tabButtons.forEach((b,i)=>{
      b.textContent=filters[i][0]+"  "+tasks.filter(filters[i][1]).length;
      b.setAttribute("aria-pressed",String(i===filter));
    });
    const shown=[...active,...tasks.filter(t=>t.finished).reverse()].filter(filters[filter][1]);
    const scroll=list.scrollTop;clocks=[];
    list.replaceChildren();
    if(!shown.length) {
      const empty=el("div",list,"","text-align:center;padding:35px 12px 41px");
      const symbol=el("div",empty,"","width:54px;height:38px;border:1px solid #AAA4D5;border-radius:6px;margin:0 auto 14px;display:flex;align-items:center;justify-content:space-evenly;color:var(--strong);background:linear-gradient(90deg,#F5F4FD 49%,#A9A1D4 49%,#A9A1D4 51%,#D4D0F3 51%);box-shadow:0 4px 8px #42367C12");
      el("b",symbol,"A");el("b",symbol,"中");
      el("strong",empty,tasks.length?"当前分类暂无任务":"还没有翻译任务","font-size:15px");
      el("div",empty,tasks.length?"选择其他分类查看任务。":"选中 PDF 后右键选择「双页译读 · 翻译全文」，或点击下方按钮。","margin-top:6px").className="pp-detail";
    }
    for(const t of shown) {
      const row=el("div",list);row.className="pp-record";
      const head=line(row,"align-items:flex-start;gap:14px");
      const title=el("div",head,t.title,"flex:1");title.title=t.file;title.className="pp-title";
      const badge=el("span",head,t.status);badge.className="pp-status";
      if(t.status==="翻译中") badge.style.cssText="background:var(--accent);color:var(--strong)";
      if(t.status==="已完成") badge.style.cssText="background:var(--okbg);color:var(--ok)";
      if(t.status==="失败") badge.style.cssText="background:var(--warnbg);color:var(--warn)";
      const meta=line(row,"margin-top:5px;gap:7px;flex-wrap:wrap");
      meta.className+=" pp-detail";
      el("span",meta,t.model+"  ·  "+(t.images?"含图中文字":"保留原图"));
      if(t.started) clocks.push([el("span",meta,"","font-variant-numeric:tabular-nums;border-left:1px solid var(--line);padding-left:8px"),t]);
      const filename=el("div",row,t.file,"margin-top:2px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap");filename.className="pp-detail";filename.title=t.file;
      if(!t.finished) {
        const track=line(row,"margin:9px 0 2px");
        const bar=el("div",track);bar.className="pp-bar";
        bar.setAttribute("role","progressbar");bar.setAttribute("aria-valuenow",String(t.progress));
        el("div",bar,"","width:"+t.progress+"%");
        el("b",track,t.progress+"%","font-variant-numeric:tabular-nums;font-size:12px");
      }
      const detail=line(row,"margin-top:5px");
      const msg=el("div",detail,t.detail,"flex:1");msg.className="pp-detail";
      if(t.status==="失败") msg.style.color="var(--warn)";
      if(!t.finished) button(detail,"取消",()=>stopTask(t)).disabled=!!t.job?.importing;
      else if(t.savedID) button(detail,"打开译文",()=>{box.close();win.ZoteroPane.viewAttachment(t.savedID);});
      else if(t.status!=="已完成") button(detail,"重试",()=>{filter=0;enqueue(win,[t.item],config());});
    }
    ticks();list.scrollTop=scroll;
  }
  taskView={box,draw,timer:setInterval(()=>{if(box.open) ticks();},1000)};
  draw();
  box.showModal();
}
