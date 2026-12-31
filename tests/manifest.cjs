// Exercise the installed Zotero extension-specific checks against actual XPI manifests.
const fs=require('node:fs'), cp=require('node:child_process'),vm=require('node:vm'),assert=require('node:assert/strict');
const read=(zip,file)=>cp.execFileSync('/usr/bin/unzip',['-p',zip,file],{encoding:'utf8',maxBuffer:4e6});
const root='/Applications/Zotero.app/Contents/Resources';
const extension=read(root+'/omni.ja','modules/Extension.sys.mjs');
const i=extension.indexOf('if (!manifest.applications?.zotero?.id)');
const j=extension.indexOf('manifest.browser_specific_settings = undefined;',i);
assert(i>0 && j>i);
const check=extension.slice(i,j);
const version=fs.readFileSync(root+'/app/application.ini','utf8').match(/^Version=(.+)$/m)[1];
for (const file of process.argv.slice(2)){
 const manifest=JSON.parse(read(file,'manifest.json'));
 const errors=[];
 vm.runInNewContext('(function(){'+check+'}).call(validator)',{manifest,validator:{manifestError:e=>errors.push(e)}});
 console.log('Zotero',version,file,errors.length?errors:'required fields OK');
 if(manifest.version==='0.1.0') {
   assert.deepEqual(errors,['applications.zotero.update_url not provided']);
   continue;
 }
 assert.deepEqual(errors,[]);
 const bss=manifest.applications.zotero;
 assert.equal(bss.strict_max_version,version.split('.')[0]+'.*');
 assert.equal(new URL(bss.update_url).protocol,'https:');
 const js=read(file,'bootstrap.js');
 new vm.Script(js);
 assert(!js.includes('仅译首页'));
 assert(js.includes('zotero-tb-search'));
 assert(read(file,'locale/zh-CN/parallelpdf.ftl').includes('翻译全文'));
 assert(read(root+'/app/omni.ja','chrome/content/zotero/zoteroPane.xhtml').includes('id="zotero-tb-search-spinner"'));
}
