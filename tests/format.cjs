const cp=require('node:child_process'),assert=require('node:assert/strict'),vm=require('node:vm');
const cfg={kind:"deepseek",url:"https://api.deepseek.com/chat/completions",model:"deepseek-v4-pro",fast:true,key:"local-demo",parallel:2,document:true};
const items=["first passage","second passage","third passage","fourth passage"];
const good=t=>"译文"+t;
async function check(path,old=false){
 const code=cp.execFileSync('/usr/bin/unzip',['-p',path,'bootstrap.js'],{encoding:'utf8'});
 const env={URL,console,setTimeout,clearTimeout,AbortController};
 vm.runInNewContext(code+'\nthis.api={translate,makeJob,prepare,parseTranslations}',env);
 const {translate,makeJob,prepare,parseTranslations}=env.api;
 let calls=[];
 function feed(reply){
  calls=[];
  env.fetch=async(url,o)=>{
   const req=JSON.parse(o.body),source=JSON.parse(req.messages[1].content);
   calls.push(source);
   const [value,finish_reason="stop"]=reply(source,calls.length);
   return {ok:true,json:async()=>({choices:[{finish_reason,message:{content:typeof value==="string"?value:JSON.stringify(value)}}]})};
  };
 }
 const run=async(t=items,c=cfg)=>Array.from(await translate(c,t,makeJob({AbortController}),()=>{}));
 const obj=ts=>({translations:ts.map((t,i)=>({id:i+1,text:good(t)})).reverse()});
 feed(ts=>[obj(ts)]);
 if(old) {
  await assert.rejects(()=>run(),/译文数量或格式不符/);
  console.log('0.6.0 error reproduced with valid indexed object response');
  return;
 }
 assert.equal(prepare(cfg,items).body.response_format.type,'json_object');
 assert.equal(prepare({...cfg,url:'https://example.invalid'},items).body.response_format,undefined);
 assert.deepEqual(await run(),items.map(good));assert.equal(calls.length,1);
 for(const style of ['missing','blank','null','empty-string']){
  feed((ts,n)=>{
   const v=obj(ts);
   if(n===1){
    if(style==='missing')v.translations.splice(1,1);
    else v.translations[1].text=style==='null'?null:style==='blank'?'  ':'';
   }
   return [v];
  });
  assert.deepEqual(await run(),items.map(good));assert.deepEqual(calls.slice(1),[[items[2]]]);
 }
 for(const malformed of ['   ','{"translations":','[]','[1]','{"translations":[{"id":1,"text":"甲"},{"id":1,"text":"乙"}]}','["乙","丙","丁"]']) {
  feed((ts,n)=>[n===1?malformed:obj(ts)]);
  assert.deepEqual(await run(),items.map(good));assert.equal(calls.length,3);
 }
 feed((ts,n)=>[n===1?['最末项','不能','采用','截断']:obj(ts),n===1?'length':'stop']);
 assert.deepEqual(await run(),items.map(good));assert.equal(calls.length,3);
 feed((ts,n)=>[ts.map(t=>t===items[1]?null:good(t))]);
 assert.deepEqual(await run(),items.map((t,i)=>i===1?'':good(t)));assert.equal(calls.length,2);
 feed(()=>['  ']);assert.deepEqual(await run(['a']),['']);assert.equal(calls.length,2);
 feed(()=>['skipped']);await assert.rejects(()=>run(['test'],{...cfg,document:false}),/JSON/);
 feed(()=>['仅一条译文']);assert.deepEqual(await run(['test']),['仅一条译文']);
 assert.deepEqual(Array.from(parseTranslations('```json\n{"translations":["甲","乙"]}\n```',2,false)),['甲','乙']);
 feed(()=>['{"translations":[]}']);const fallback=await run(Array.from({length:8},(_,i)=>String(i)));assert.equal(fallback.filter(Boolean).length,0);assert(calls.length<=7);
 console.log('Numbered, partial, reordered, empty, truncated, duplicate IDs, index drift, retry bounds and plain-text checks passed');
}
(async()=>{if(process.argv[3]) await check(process.argv[3],true);await check(process.argv[2])})().catch(e=>{console.error(e);process.exitCode=1});
