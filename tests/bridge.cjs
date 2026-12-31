// Simulate the Zotero XPI reader and verify the actual command, arguments and isolation.
const cp=require("node:child_process"),fs=require("node:fs"),path=require("node:path");
const os=require("node:os"),vm=require("node:vm"),assert=require("node:assert/strict");
const xpi=path.resolve(process.argv[2]), scratch=fs.mkdtempSync(path.join(os.tmpdir(),"parallel-"));
class File {
  constructor(file){this.path=file;}
  clone(){return new File(this.path);}
  append(name){this.path=path.join(this.path,name);}
  exists(){return fs.existsSync(this.path);}
  create(){fs.mkdirSync(this.path);}
}
const temp=path.join(scratch,"src");
cp.execFileSync("/usr/bin/unzip",["-qq",xpi,"win/*","-d",temp]);
const list=cp.execFileSync("/usr/bin/unzip",["-Z1",xpi],{encoding:"utf8"}).trim().split("\n").filter(n=>n.startsWith("win/"));
let closed=0;
const reader={
  open(file){assert.equal(file,xpi);},
  findEntries(p){assert.equal(p,"win/*");let i=0;return {hasMore:()=>i<list.length,getNext:()=>list[i++]};},
  extract(name,file){assert.equal(file.path,path.join(scratch,"用户 项目",name));fs.copyFileSync(path.join(temp,name),file.path);},
  close(){closed++;}
};
const env={Zotero:{isWin:true},setTimeout,Components:{interfaces:{nsIFile:{DIRECTORY_TYPE:1}},classes:{
  "@mozilla.org/libjar/zip-reader;1":{createInstance:()=>reader}
}},Services:{io:{newURI(){return {QueryInterface(){return {JARFile:{QueryInterface:()=>({file:xpi})}};}};}}}};
const js=cp.execFileSync("/usr/bin/unzip",["-p",xpi,"bootstrap.js"],{encoding:"utf8"});
vm.runInNewContext(js+"\nthis.load=localEngine;",env);
async function test(){
  const folder=new File(path.join(scratch,"用户 项目"));folder.create();
  const r=await env.load(folder,{check(){}});
  assert.equal(r.command,path.join(folder.path,"win/python.exe"));
  assert.deepEqual([...r.prefix],["-I","-B","-u","-X","utf8",path.join(folder.path,"win/parallel.py")]);
  for(const file of list)assert(fs.existsSync(path.join(folder.path,file)));
  list.splice(0,list.length,"win/../bad.py");
  const bad=new File(path.join(scratch,"bad"));bad.create();
  await assert.rejects(env.load(bad,{check(){}}),/目录异常/);
  assert.equal(closed,2);
  console.log("Windows XPI extraction, Unicode paths and isolated interpreter arguments OK");
}
test().finally(()=>fs.rmSync(scratch,{force:true,recursive:true})).catch(e=>{console.error(e);process.exitCode=1;});
