const cp=require("node:child_process"),assert=require("node:assert/strict"),vm=require('node:vm');
const code=cp.execFileSync('/usr/bin/unzip',['-p',process.argv[2],'bootstrap.js'],{encoding:'utf8'});
const env={URL,AbortController,console,setTimeout,clearTimeout};
vm.runInNewContext(code+'\nthis.methods={translate,makeJob,prepare}',env);
const {translate,makeJob,prepare}=env.methods;
const job=()=>makeJob({AbortController});
const cfg={kind:"deepseek",key:"demo",model:"deepseek-v4-pro",url:"https://api.deepseek.com/chat/completions",fast:true,parallel:2};
async function run(){
  const input=Array.from({length:27},(_,i)=>'Source'+i);
  input.push(input[2],input[12]);
  let concurrent=0,peak=0,called=0;
  const sequence=[],progress=[];
  env.fetch=async(url,options)=>{
    const payload=JSON.parse(options.body);
    assert.equal(payload.thinking.type,"disabled");
    const texts=JSON.parse(payload.messages[1].content);
    assert(texts.length<=8);
    concurrent++;
    peak=Math.max(peak,concurrent);
    called+=texts.length;
    await new Promise(r=>setTimeout(r,texts[0]==='Source0'?50:4));
    sequence.push(texts[0]);concurrent--;
    return {ok:true,json:async()=>({choices:[{message:{content:JSON.stringify(texts.map(s=>"译"+s))}}]})};
  };
  const state=job();
  const out=await translate(cfg,input,state,(done,total,n)=>progress.push([done,total,n]));
  assert.deepEqual([...out],input.map(s=>"译"+s));
  assert.equal(peak,2); assert.equal(called,27);assert.equal(state.controllers.size,0);
  assert.equal(sequence[0],"Source8");
  assert.deepEqual(progress.at(-1),[27,27,0]);
  assert.equal(prepare({...cfg,fast:false},["abc"]).body.thinking,undefined);
  assert.equal(prepare({...cfg,url:"https://example.org/v1"},["abc"]).body.thinking,undefined);
  const withSymbols={...cfg,symbols:{"[[M1]]":"γ_{s}^{D}","[[M2]]":"cm^{-1}"}};
  const req=prepare(withSymbols,["where [[M1]] is an expression"]);
  assert(req.body.messages[0].content.includes("γ_{s}^{D}"));
  assert(!req.body.messages[0].content.includes("cm^{-1}"));
  env.fetch=async()=>({ok:true,json:async()=>({choices:[{message:{content:JSON.stringify(["其中［［ M1 ］］","丢失标记","多了[[M1]][[M1]]"])}}]})});
  assert.deepEqual([...(await translate(withSymbols,["where [[M1]]","another [[M1]]","last [[M1]]"],job(),()=>{}))],["其中[[M1]]","",""]);
  const anchors={...cfg,symbols:{"[[C1]]":"reference 7,8","[[C2]]":"reference 21"}};
  env.fetch=async()=>({ok:true,json:async()=>({choices:[{message:{content:JSON.stringify(["引文［［ c 1 ］］","位置[[C2]]错了[[C1]]","重复[[C1]][[C1]]","遗漏"])}}]})});
  const values=await translate(anchors,["citation[[C1]]","A[[C1]] and B[[C2]]","C[[C1]]","D[[C1]]"],job(),()=>{});
  assert.deepEqual([...values],["引文[[C1]]","","",""]);
  const figure={...cfg,symbols:{"[[M8]]":"figure panel a","[[M9]]":"figure panel b","[[M10]]":"72.3°"}};
  const original="Results. [[M8]] Measured angle [[M10]]. [[M9]] Structure of the films.";
  const correct="结果。 [[M8]]测得角度为[[M10]]。 [[M9]]薄膜结构。";
  for(const bad of ["结果。[[M8]]角度[[M10]]。","结果。[[M8]]角度[[M10]]。[[M9]]",
                    "结果。[[M9]]薄膜结构。[[M8]]角度[[M10]]。","结果。[[M8]]角度。[[M9]]薄膜结构[[M10]]。",
                    "结果。[[M8]]角度[[M10]]。[[M9]]Structure of the films.",correct]) {
    const calls=[];
    env.fetch=async(url,o)=>{
      const t=JSON.parse(JSON.parse(o.body).messages[1].content);
      calls.push(t);
      const out=t.length===1 ? [bad] : ["结果。","测得角度为[[M10]]。","薄膜结构。"];
      return {ok:true,json:async()=>({choices:[{message:{content:JSON.stringify(out)}}]})};
    };
    const result=await translate(figure,[original],job(),()=>{});
    assert.equal(result[0],correct);
    assert.equal(calls.length,bad===correct ? 1:2);
    if(calls.length===2) assert.deepEqual(calls[1],["Results.","Measured angle [[M10]].","Structure of the films."]);
  }
  console.log("Caption tests passed: lost, empty, reordered, shifted, untranslated and complete panels");
  let stopped=0;
  env.fetch=(url,opts)=>new Promise((resolve,reject)=>{opts.signal.addEventListener('abort',()=>{stopped++;reject(Error('aborted'))})});
  const cancelled=job();
  const pending=translate(cfg,input,cancelled,()=>{});
  cancelled.cancel();
  await assert.rejects(pending,/取消/);
  assert.equal(stopped,2);
  console.log("Out-of-order, progress, term reuse, DeepSeek selection, abort checks passed");
}
run().catch(e=>{console.error(e);process.exitCode=1});
