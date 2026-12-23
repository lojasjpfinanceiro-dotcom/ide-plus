// Read-only smoke test for the public IDE+ deployment. Never submits login or writes data.
const assert=require('node:assert/strict');
const base='https://ide-plus.onrender.com';
async function read(path,type){
  const start=performance.now();
  const r=await fetch(base+path,{signal:AbortSignal.timeout(45000),redirect:'error',headers:{'Cache-Control':'no-cache',Accept:type}});
  assert.equal(r.status,200,path+' HTTP '+r.status);
  assert.ok((r.headers.get('content-type')||'').includes(type),path+' content-type inesperado');
  const content=await r.text();
  console.log(JSON.stringify({path,status:r.status,ms:Math.round(performance.now()-start),bytes:Buffer.byteLength(content)}));
  return content;
}
async function main(){
  const health=JSON.parse(await read('/api/health','application/json'));
  assert.equal(health.ok,true);
  assert.equal(health.app,'IDE+');
  const version=JSON.parse(await read('/api/versao','application/json')).versao;
  assert.ok(typeof version==='string'&&version.length>0,'Versão ausente');
  console.log('Versão publicada: '+version.replace(/[^a-zA-Z0-9_-]/g,'').slice(0,80));
  const entrada=await fetch(base+'/',{redirect:'manual',signal:AbortSignal.timeout(45000),headers:{'Cache-Control':'no-cache'}});
  assert.equal(entrada.status,200,'O endereço principal deve permanecer fixo.');
  assert.ok((entrada.headers.get('cache-control')||'').includes('no-store'));
  const page=await entrada.text();
  const match=page.match(/<base\s+href=["'](\/ide-app\/[a-f0-9]{40}\/)["']/);
  assert.ok(match,'Base Flutter versionada ausente');
  const prefix=match[1];
  for(const antiga of ['/antigo','/flutter/index.html','/index-old.html','/nivel4.html','/proto-completo.html',prefix+'index.html']){
    const old=await fetch(base+antiga,{redirect:'manual',signal:AbortSignal.timeout(45000)});
    assert.equal(old.status,302,antiga+' deve redirecionar');
    assert.equal(old.headers.get('location'),'/');
  }
  const oldJs=await fetch(base+'/js/app.js',{redirect:'manual',signal:AbortSignal.timeout(45000)});
  assert.equal(oldJs.status,404,'JavaScript legado não pode ser servido');
  assert.ok(page.includes('flutter_bootstrap.js'),'Bootstrap ausente');
  const boot=await read(prefix+'flutter_bootstrap.js','javascript');
  assert.ok(boot.length>100,'Bootstrap vazio');
  const manifest=JSON.parse(await read(prefix+'manifest.json','application/json'));
  assert.equal(manifest.short_name,'IDE+');
  assert.equal(manifest.start_url,'/');
  assert.equal(manifest.scope,'/');
  assert.equal(manifest.id,'/');
  await read(prefix+'main.dart.js','javascript');
  const expected=process.env.EXPECTED_COMMIT;
  if(expected&&expected!==version){
    console.log('::warning::Render ainda não informa o commit desta execução. Confira o histórico de deploy.');
    if(process.env.REQUIRE_CURRENT==='true')throw Error('Versão publicada diferente da esperada.');
  }
  console.log('Verificação pública concluída; não valida login nem banco de dados.');
}
main().catch(e=>{console.error('Falha da verificação pública:',e.message);process.exitCode=1;});
