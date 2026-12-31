// Zotero on macOS caps button height at 25px. Keep the reset scoped to our controls.
function buttonLayout(root) {
  return `${root} button{
    appearance:none;display:inline-flex;align-items:center;justify-content:center;box-sizing:border-box;
    height:auto;min-height:32px;max-height:none;padding-block:0;line-height:1.25;text-align:center;
    white-space:nowrap;vertical-align:middle;flex:0 0 auto;letter-spacing:normal;text-indent:0
  }`;
}
function openPanel(win,fromItem,host=null) {
  if (!host && panel && testing) { if (!panel.open) panel.showModal(); return; }
  if(!host) panel?.remove();
  let sources=[];
  if (fromItem) {
    try { sources=getSources(win); }
    catch(e) { win.alert(e.message); return; }
  }
  const d=win.document, prefs=config();
  const html=(tag,parent,text,style)=>{
    const el=d.createElementNS("http://www.w3.org/1999/xhtml",tag);
    if (text!==undefined) el.textContent=text;
    if (style) el.style.cssText=style;
    parent.appendChild(el);
    return el;
  };
  if(host) host.replaceChildren();
  const box=host || html("dialog",d.documentElement);
  if(!host){ panel=box; box.id="parallelpdf-panel"; }
  box.className="pp-configuration";
  html("style",box,`
  .pp-configuration{--lav:#D4D0F3;--ink:#332D56;--edge:#857DA840;color-scheme:light dark;font:13px/1.55 system-ui,-apple-system,"Microsoft YaHei UI",sans-serif;color:CanvasText;box-sizing:border-box}
  #parallelpdf-panel{width:min(554px,92vw);max-height:87vh;overflow:auto;padding:24px 27px;background:Canvas;border:1px solid var(--edge);border-radius:17px;box-shadow:0 18px 65px #20193933;margin:auto}
  #parallelpdf-inline{max-width:640px;margin:0 0 24px;padding:0 4px 16px}
  #parallelpdf-panel::backdrop{background:#19152F52}
  .pp-configuration *{box-sizing:border-box;font-family:inherit}
  .pp-configuration fieldset label{display:block;margin:13px 0 0;font-size:13px;font-weight:550;color:inherit}
  .pp-configuration :is(input:not([type=checkbox]),select,textarea){display:block;min-height:34px;min-width:0;max-width:none;width:100%;font-size:13px;font-weight:400;border:1px solid #8781a066;border-radius:8px;padding:6px 10px;margin:5px 0 0;background:Field;color:FieldText}
  .pp-configuration textarea{font:12px/1.45 ui-monospace,monospace;resize:vertical}
  .pp-configuration input[type=checkbox]{vertical-align:middle;margin:0 8px 2px 0;accent-color:#6F60B4}
  .pp-configuration button{border:1px solid var(--edge);border-radius:8px;background:transparent;color:inherit;cursor:pointer;padding:0 13px;margin:0;font-size:13px}
  ${buttonLayout(".pp-configuration")}
  .pp-configuration button:hover{background-color:#9891c122}
  .pp-configuration button.primary{background:var(--lav);color:var(--ink);border-color:#bab4e0;font-weight:600}
  .pp-configuration :disabled{opacity:.55;cursor:default}
  .pp-configuration [hidden]{display:none!important}
  .pp-configuration progress{width:100%;accent-color:#796AC5}
  .pp-configuration .pp-choices{padding:1px 14px 14px;border-radius:11px;background:#A69DDB19;margin-top:18px;border:1px solid #A69DDB3D}
  .pp-configuration .pp-hint{font-size:12px;opacity:.78;line-height:1.6;margin-top:4px}
  .pp-configuration :focus-visible{outline:2px solid #9385D3;outline-offset:2px}
  `);
  if(!host) html("div",box,fromItem?"翻译全文":"双页译读设置","font-size:20px;font-weight:650");
  html("div",box,fromItem?"左侧为英文原文，右侧为中文译文。生成的 PDF 将添加到原文献条目。":"设置用于新任务的翻译服务和排版选项。","opacity:.75;margin:5px 0 9px");
  const form=html("fieldset",box,undefined,"padding:0;margin:0;border:0;min-width:0");
  function field(label,tag,value="",parent=form) {
    const wrap=html("label",parent,label);
    const el=html(tag,wrap);
    el.value=value;
    el.autocomplete="off";
    el.spellcheck=false;
    return el;
  }
  function option(el,value,text) {
    const opt=html("option",el,text);
    opt.value=value;
  }
  let source;
  const batch=fromItem && selection(win).length>1;
  if(batch) html("div",form,"所选 "+sources.length+" 份 PDF 将按顺序翻译全文。");
  if(fromItem && !batch) {
    source=field("原始附件","select");
    sources.forEach((x,i)=>option(source,String(i),x.attachmentFilename||x.getField("title")));
    source.value="0";
  }
  const kind=field("翻译服务","select");
  for(const [id,[label]] of Object.entries(providers)) option(kind,id,label);
  kind.value=prefs.kind;
  const url=field("API 地址","input",prefs.url);
  url.placeholder="https://…  完整请求地址";
  const model=field("模型 / 部署名称","input",prefs.model);
  model.placeholder="按服务商提供的模型 ID 填写";
  const region=field("资源区域（如需要）","input",prefs.region);
  const appid=field("应用 ID（APP ID）","input",prefs.appid||"");
  const key=field("API Key · 仅在当前 Zotero 会话内保留","input");
  key.type="password";
  key.value=prefs.key;
  key.placeholder="本地无鉴权服务可留空";
  const custom=html("div",form);
  const headers=field("请求头 JSON","textarea",prefs.headers,custom);
  const body=field("请求体 JSON","textarea",prefs.body,custom);
  body.rows=3;
  const path=field("返回路径 · 例如 data.translation","input",prefs.path,custom);
  html("div",custom,"可用变量 {{key}}、{{model}}、{{text}}、{{texts}}、{{source}}、{{target}}、{{prompt}}。模板仅本次会话有效。","font-size:12px;opacity:.7");
  const area=html("div",form);
  area.className="pp-choices";
  const parallel=field("同时请求数","select","",area);
  option(parallel,"1","1   ·   顺序请求，适合限流接口");
  option(parallel,"2","2   ·   均衡");
  option(parallel,"3","3   ·   适合高配额接口");
  parallel.value=String(prefs.parallel||2);
  const speed=html("label",area);
  const fast=html("input",speed);
  fast.type="checkbox";fast.checked=prefs.fast!==false;
  speed.appendChild(d.createTextNode("DeepSeek V4 快速翻译"));
  const note=html("div",area,"对官方 V4 Pro / Flash 关闭深度思考。");
  note.className="pp-hint";
  function refresh() {
    const id=kind.value;
    model.parentElement.hidden=direct.has(id) && id!=="custom";
    appid.parentElement.hidden=!signed.has(id);
    region.parentElement.hidden=id!=="microsoft";
    custom.hidden=id!=="custom";
    parallel.parentElement.hidden=signed.has(id)||["custom","ollama","local"].includes(id);
    speed.hidden=note.hidden=!(id==="deepseek" || (id==="chat" && /^https:\/\/api\.deepseek\.com(\/|$)/i.test(url.value)));
  }
  refresh();
  kind.onchange=()=>{
    url.value=providers[kind.value][1];
    appid.value=model.value=key.value="";
    refresh();
  };
  url.oninput=()=>{key.value="";refresh();};

  const row=html("label",area);
  const images=html("input",row);
  images.type="checkbox"; images.checked=prefs.images;
  row.appendChild(d.createTextNode("翻译图片中的文字"));
  html("div",area,"关闭时保留插图原貌。开启后在本机识别插图、图例和坐标轴中的文字并翻译。图下说明随正文翻译。仅发送文字，调用可能计费。","font-size:12px;opacity:.79");
  const preservation=html("div",area,"参考文献自动保留原文，正文和图注照常翻译。");
  preservation.className="pp-hint";
  const info=html("div",box,"","font-size:13px;min-height:21px;margin:12px 0 5px;overflow-wrap:anywhere");
  info.setAttribute("role","status");
  const progress=html("progress",box);
  progress.hidden=true;
  function status(text,fraction) {
    info.textContent=text;
    progress.hidden=!testing;
    if (fraction===undefined) progress.removeAttribute("value");
    else progress.value=fraction;
  }
  const actions=html("div",box,undefined,"display:flex;align-items:center;gap:7px;margin-top:10px;flex-wrap:wrap");
  const button=(label,fn,primary=false)=>{
    const b=html("button",actions,label);
    b.type="button";
    b.onclick=fn;
    if(primary) b.className="primary";
    return b;
  };
  const test=button("测试连接",()=>run("test"));
  html("span",actions,"","flex:1");
  const close=host?null:button("关闭",()=>box.close());
  const stop=button("停止",()=>{if(!testing?.importing) {testing?.cancel();status("正在停止…");}});
  stop.hidden=true;

  const start=button(fromItem?"翻译全文":"保存设置",()=>run(fromItem?"full":"save"),true);
  function busy(value) {
    test.disabled=form.disabled=start.disabled=value;

    stop.hidden=!value;
    if(close) close.textContent=value?"转入后台":"关闭";
    progress.hidden=!value;
  }
  async function run(mode) {
    if(testing){status("已有连接测试正在进行。");return;}
    const c={kind:kind.value,url:url.value.trim(),model:model.value.trim(),region:region.value.trim(),
      parallel:Number(parallel.value),fast:fast.checked,appid:appid.value.trim(),key:key.value.trim(),images:images.checked,headers:headers.value,body:body.value,path:path.value.trim()};
    let job;
    try {
      prepare(c,["Test"]);
      if(mode!=="test") remember(c);
      if(mode==="save"){
        if(host) status("设置已保存，将用于新任务。");
        else {box.close();showTasks(win);}
        return;
      }
      if(mode==="full") {
        const chosen=batch?sources:[sources[Number(source.value)]];
        box.close();
        enqueue(win,chosen,c);
        return;
      }
      job=testing=makeJob(win);
      busy(true);
      if(mode==="test"){
        status("正在翻译测试句…");
        const [value]=await translate(c,["Solar cells convert light into electricity."],job,()=>{});
        if(!/[\u3400-\u9fff]/.test(value)) throw Error("接口已响应，但测试句未返回中文，请检查配置");
        status("连接成功 · "+value.slice(0,150));
      }
    } catch(e) {
      const reason=job?.cancelled?"任务已取消，未导入附件":String(e.message||"操作失败").slice(0,240);
      status(reason);
      if(!host && !box.open) win.alert(reason);
    } finally {
      testing=null;
      busy(false);
    }
  }
  if(!host) box.showModal();
}
