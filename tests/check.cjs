const assert=require("node:assert/strict");
const fs=require("node:fs"),vm=require("node:vm"),path=require("node:path");
const cp=require("node:child_process");
const root=path.resolve(__dirname,"..");
const xpi=path.resolve(process.argv[3]||path.join(root,"build",`ParallelPDF-${require("../plugin/manifest.json").version}.xpi`));
const entry=name=>cp.execFileSync("/usr/bin/unzip",["-p",xpi,name],{encoding:"utf8"});
const scratch=fs.mkdtempSync(path.join(root,"build/test-"));
class File {
  constructor(p){this.path=p}
  append(s){this.path=path.join(this.path,s)}
  clone(){return new File(this.path)}
  exists(){return fs.existsSync(this.path)}
  createUnique(type,mode){this.path=fs.mkdtempSync(this.path);fs.chmodSync(this.path,mode)}
  set permissions(n){fs.chmodSync(this.path,n)}
  get fileSize(){return fs.statSync(this.path).size}
  remove(){fs.rmSync(this.path,{recursive:true})}
}
const proc={call:async({command,arguments:args})=>{
  const p=cp.spawn(command,args,{stdio:["pipe","pipe","ignore"]});
  const result=new Promise((resolve,reject)=>{p.on("exit",exitCode=>resolve({exitCode}));p.on("error",reject)});
  const reader=p.stdout.setEncoding("utf8")[Symbol.asyncIterator]();
  return {stdout:{readString:async()=> (await reader.next()).value||""},stdin:{write:s=>p.stdin.write(s)},kill:()=>p.kill(),wait:()=>result};
}};
const menu=[],imports=[];
const env={crypto:require("node:crypto").webcrypto,TextEncoder,URLSearchParams,URL,console,setTimeout,clearTimeout,atob,Uint8Array,Components:{interfaces:{nsIFile:{DIRECTORY_TYPE:1}}},
  Zotero:{Utilities:{Internal:{md5:s=>require("node:crypto").createHash("md5").update(s).digest("hex")}},isMac:true,MenuManager:{registerMenu:o=>(menu.push(o),o.menuID),unregisterMenu:()=>menu.pop()},getMainWindows:()=>[],
    getTempDirectory:()=>new File(scratch),File:{getResourceAsync:()=>entry("engine.b64")},Items:{get:id=>({id})},
    Libraries:{get:()=>({editable:true,filesEditable:true})},
    Attachments:{importFromFile:async options=>{assert.equal(options.parentItemID,18);assert.equal(options.contentType,"application/pdf");
      assert.ok(fs.readFileSync(options.file).subarray(0,5).equals(Buffer.from("%PDF-")));imports.push(options.title)}}},
  IOUtils:{write:async(p,b)=>fs.writeFileSync(p,b)},ChromeUtils:{importESModule:()=>({Subprocess:proc})}};
vm.runInNewContext(entry("bootstrap.js")+"\nthis.api={providers,prepare,translate,makeJob,generate,parseTranslations,startup,shutdown,getSources,endpoint}",env);
const {providers,prepare,translate,makeJob,generate,parseTranslations,startup,shutdown,getSources,endpoint}=env.api;
const job=()=>makeJob({AbortController});
async function main(){
  startup({id:"parallelpdf@local.invalid",rootURI:"jar:mock/"});
  assert.equal(menu.length,1);
  assert.throws(()=>getSources({ZoteroPane:{getSelectedItems:()=>[{isRegularItem:()=>false,isPDFAttachment:()=>true,parentID:null}]}}),/父条目/);
  const basic={kind:"chat",model:"demo",key:"SKtest",appid:"testid",url:"https://example.org/v1",region:"test"};
  assert.equal(endpoint(basic),"https://example.org/v1/chat/completions");
  assert.throws(()=>endpoint({...basic,url:"http://host.example/v1"}),/HTTPS/);
  assert.throws(()=>endpoint({...basic,url:"https://example.org/?key=1"}),/凭据/);
  assert.throws(()=>parseTranslations(["错位"],2,true),/译文数量/);
  for (const [kind,[name,url]] of Object.entries(providers)){
    const c={...basic,kind,url:url||"https://example.org/translate",headers:'{"X-Key":"{{key}}"}',body:'{"input":"{{texts}}"}',path:"result.0.data"};
    const texts=['A "test"\n','another test'],ok=["测试","另一测试"],value=JSON.stringify(ok);
    const req=prepare(c,texts);
    assert.ok(!req.url.includes(c.key));
    if (["baidu","youdao"].includes(kind)) {
      env.fetch=async(u,o)=>{
        const form=new URLSearchParams(o.body);
        assert.equal(form.get("q"),texts[0]);
        const material=c.appid+texts[0]+form.get("salt")+(form.get("curtime")||"")+c.key;
        assert.equal(form.get("sign"),require("node:crypto").createHash(kind==="baidu"?"md5":"sha256").update(material).digest("hex"));
        return {ok:true,json:async()=>kind==="baidu"?{trans_result:[{dst:"测试"}]}:{errorCode:"0",translation:["测试"]}};
      };
      assert.equal((await translate(c,texts.slice(0,1),job(),()=>{}))[0],"测试");
      continue;
    }
    assert.ok(JSON.stringify([req.body,req.headers]).includes(c.key));
    let data={choices:[{message:{content:value}}]};
    if(kind==="claude")data={content:[{type:"text",text:value}]};
    if(kind==="ollama")data={message:{content:value}};
    if(kind==="gemini")data={candidates:[{content:{parts:[{text:value}]}}]};
    if(kind==="responses")data={output:[{content:[{type:"output_text",text:value}]}]};
    if(["deepl","pro"].includes(kind))data={translations:ok.map(text=>({text}))};
    if(kind==="google")data={data:{translations:ok.map(translatedText=>({translatedText}))}};
    if(kind==="microsoft")data=ok.map(text=>({translations:[{text}]}));
    if(kind==="libre")data={translatedText:ok};
    if(kind==="custom")data={result:[{data:ok}]};
    let n=0;
    env.fetch=async(u,o)=>{assert.equal(o.redirect,"error");assert.equal(o.method,"POST");n++;return {ok:true,json:async()=>data}};
    const state=job();
    for(let i=0;i<2;i++)assert.equal(JSON.stringify(await translate(c,texts,state,()=>{})),value,name);
    assert.equal(n,1);
  }
  env.fetch=async()=>({ok:false,status:401});
  await assert.rejects(()=>translate(basic,["test"],job(),()=>{}),/401/);
  const stopped=job(); stopped.cancel();
  await assert.rejects(()=>translate(basic,["test"],stopped,()=>{}),/取消/);
  console.log(Object.keys(providers).length+" offline API adapters and failure checks passed");
  if(process.argv[2]){
    const src=path.resolve(process.argv[2]);
    const item={parentID:18,attachmentFilename:"test.pdf",getFilePathAsync:async()=>src};
    await assert.rejects(()=>generate({},item,basic,job(),()=>{}),/401/);
    assert.equal(imports.length,0);
    env.fetch=async(_,o)=>{
      const src=JSON.parse(JSON.parse(o.body).messages[1].content);
      const content=JSON.stringify(src.map(s=>"测试译文。".repeat(Math.max(1,Math.floor(s.length/15)))+(s.match(/\[\[M\d+\]\]/g)||[]).join("")));
      return {ok:true,json:async()=>({choices:[{message:{content}}]})};
    };
    console.log(await generate({},item,basic,job(),()=>{}));
    console.log(await generate({},item,{...basic,images:true},job(),()=>{}));
    assert.equal(imports.length,2);
    assert.equal(imports[0],"中英对照 · test");
  }
  assert.deepEqual(fs.readdirSync(scratch),[]);
  shutdown();assert.equal(menu.length,0);
}
main().finally(()=>fs.rmSync(scratch,{recursive:true})).catch(e=>{console.error(e);process.exitCode=1});
