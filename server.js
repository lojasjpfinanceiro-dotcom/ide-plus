require('dotenv').config();

const express = require('express');
const path = require('path');
const migrate = require('./src/migrate');

const app = express();

// Versão publicada: o app compara e se atualiza sozinho quando há deploy novo
const VERSAO = process.env.RENDER_GIT_COMMIT || String(Date.now());
const port = process.env.PORT || 3000;

// Medir apenas grupos de rotas, sem URL completa, credenciais ou corpo.
const gruposApi=new Set(['auth','fornecedor','estrutura','usuarios','cargos','pessoas','campanhas','acompanhamento','config','painel','discipulado','nivel4','geo','versao','health']);
app.use('/api',(req,res,next)=>{
  const inicio=process.hrtime.bigint();
  const nome=req.path.split('/')[1];
  const grupo=gruposApi.has(nome)?nome:'outros';
  res.set('Cache-Control','no-store');
  res.once('finish',()=>{
    const ms=Number(process.hrtime.bigint()-inicio)/1e6;
    if(ms>=1000||res.statusCode>=500) console.log('[api-tempo]',JSON.stringify({grupo,metodo:req.method,status:res.statusCode,ms:Math.round(ms)}));
  });
  next();
});
app.use(express.json({ limit: '3mb' }));
const avisados = new Set();
app.use('/api', (req, res, next) => {
  res.set('X-IDE-Versao', VERSAO);
  // Registra (uma vez por versão de cliente) quem ainda está com a tela antiga aberta
  const cli = req.get('X-IDE-Cliente') || 'antiga (sem controle de versão)';
  if (cli !== VERSAO && avisados.size < 100 && !avisados.has(cli)) { avisados.add(cli); console.log(`[versao] cliente em versão desatualizada: ${cli.slice(0, 12)} → atual ${VERSAO.slice(0, 12)}`); }
  next();
}); // fotos e logotipo reduzidos no navegador

app.use('/api/auth', require('./src/routes/auth'));
app.use('/api/fornecedor', require('./src/routes/fornecedor'));
app.use('/api/estrutura', require('./src/routes/estrutura'));
app.use('/api/usuarios', require('./src/routes/usuarios'));
app.use('/api/cargos', require('./src/routes/cargos'));
app.use('/api/pessoas', require('./src/routes/pessoas'));
app.use('/api/campanhas', require('./src/routes/campanhas'));
app.use('/api/acompanhamento', require('./src/routes/acompanhamento'));
app.use('/api/config', require('./src/routes/config'));
app.use('/api/painel', require('./src/routes/painel'));
app.use('/api/discipulado', require('./src/routes/discipulado'));
app.use('/api/nivel4', require('./src/routes/nivel4'));
app.use('/api/geo', require('./src/routes/geo'));
app.get('/api/versao', (req, res) => { res.set('Cache-Control', 'no-store'); res.json({ versao: VERSAO }); });
app.get('/api/health', (req, res) => res.json({ ok: true, app: 'IDE+', versao: 2 }));
app.use('/api', (req, res) => res.status(404).json({ erro: 'Rota não encontrada.' }));

// Somente a interface Flutter publicada. A interface antiga não é servida.
const fs = require('fs');
const flutterDir = path.join(__dirname,'public','flutter');
const flutterIndex = path.join(flutterDir,'index.html');
const buildIdFile = path.join(flutterDir,'build-id.txt');
const buildId = fs.existsSync(buildIdFile) ? fs.readFileSync(buildIdFile,'utf8').trim() : null;
const versionedPath = buildId && /^[a-f0-9]{40}$/.test(buildId) ? '/ide-app/'+buildId+'/' : null;
const abrirFlutter = (req,res) => {
  res.set('Cache-Control','no-store, must-revalidate');
  if (!versionedPath || !fs.existsSync(flutterIndex)) return res.status(503).type('text/plain').send('IDE+ ainda não compilado. Abra novamente após a publicação.');
  return res.redirect(302,'/');
};
app.get('/',(req,res)=>{
  res.set('Cache-Control','no-store, must-revalidate');
  if(!versionedPath||!fs.existsSync(flutterIndex))return res.status(503).type('text/plain').send('IDE+ ainda não compilado.');
  const setup = `<script>
(function(){
  if(!('serviceWorker' in navigator))return;
  const status=document.createElement('div');
  status.setAttribute('role','status');
  status.style.cssText='position:fixed;bottom:0;left:0;right:0;z-index:2147483647;background:#fff4df;color:#743b00;padding:8px;text-align:center;font:13px system-ui;pointer-events:none';
  status.textContent='Preparando abertura offline…';
  document.body.appendChild(status);
  navigator.serviceWorker.register('/ide-offline-worker.js?v=${buildId}',{scope:'/',updateViaCache:'none'}).then(reg=>{
    function check(){
      if(reg.active && navigator.serviceWorker.controller){
        const channel=new MessageChannel();
        channel.port1.onmessage=e=>{if(e.data&&e.data.error){status.textContent='Falha offline: '+e.data.error;return;}if(e.data&&e.data.progress){status.textContent='Preparando abertura offline: '+e.data.progress;return;}if(e.data==='ready'){status.textContent='Abertura offline preparada';status.style.background='#dcfce7';setTimeout(()=>status.remove(),6000);}};
        reg.active.postMessage('check-shell',[channel.port2]);
      }
    }
    navigator.serviceWorker.addEventListener('controllerchange',check);
    navigator.serviceWorker.addEventListener('message',e=>{if(e.data&&e.data.offlineError){status.textContent='Falha na preparação: '+e.data.offlineError;status.style.background='#fee2e2';}});
    navigator.serviceWorker.ready.then(check);
    const poll=setInterval(()=>{if(!status.isConnected){clearInterval(poll);return;}check();},2000);
    setTimeout(()=>{if(status.isConnected&&status.textContent==='Preparando abertura offline…')status.textContent='Abertura offline ainda não preparada. Mantenha a conexão.';},30000);
  }).catch(()=>{status.textContent='Não foi possível preparar abertura offline neste navegador.';});
})();
</script>`;
  const html=fs.readFileSync(flutterIndex,'utf8').replace('</body>',setup+'</body>');
  res.type('html').send(html);
});
app.get(['/index.html','/flutter','/flutter/','/flutter/index.html','/antigo','/antigo/','/antigo/index.html','/index-old.html','/nivel4.html','/proto-completo.html','/ide-app'],abrirFlutter);
app.get('/ide-offline-worker.js',(req,res)=>{
  res.set('Cache-Control','no-store');
  if(!versionedPath)return res.sendStatus(503);
  const walk=(dir)=>fs.readdirSync(dir,{withFileTypes:true}).flatMap(x=>x.isDirectory()?walk(path.join(dir,x.name)):[path.join(dir,x.name)]);
  const urls=walk(flutterDir).map(x=>path.relative(flutterDir,x).split(path.sep).join('/')).filter(x=>!x.split('/').some(part=>part.startsWith('.'))&&!x.endsWith('.map')&&!x.endsWith('index.html')&&!x.endsWith('flutter_service_worker.js')).map(x=>versionedPath+x.split('/').map(encodeURIComponent).join('/'));
  res.type('application/javascript').send(`const CACHE='ide-shell-${buildId}', URLS=${JSON.stringify(urls)};
self.addEventListener('install',e=>e.waitUntil((async()=>{
 const c=await caches.open(CACHE);
 const shell=await fetch('/',{cache:'reload'});
 if(!shell.ok)throw Error('shell');
 await c.put('/',shell);
 const essential=URLS.filter(u=>!u.includes('/canvaskit/chromium/')&&!u.includes('/skwasm')&&!u.endsWith('.txt'));
 for(let i=0;i<essential.length;i+=4){await Promise.all(essential.slice(i,i+4).map(async u=>{if(await c.match(u))return;const r=await fetch(u,{cache:'reload'});if(!r.ok)throw Error(u+' HTTP '+r.status);await c.put(u,r);}));}
 await c.put('/__ide_shell_ready__',new Response('ready'));
 await self.skipWaiting();
})().catch(async err=>{const clients=await self.clients.matchAll({includeUncontrolled:true});for(const client of clients)client.postMessage({offlineError:String(err.message||err)});throw err;})));
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('message',e=>{if(e.data==='check-shell'&&e.ports[0])e.waitUntil(caches.open(CACHE).then(async c=>{if(await c.match('/__ide_shell_ready__'))e.ports[0].postMessage('ready');}));});
self.addEventListener('fetch',e=>{const u=new URL(e.request.url);if(e.request.method!=='GET'||u.origin!==location.origin||u.pathname.startsWith('/api/'))return;
if(e.request.mode==='navigate'){e.respondWith(fetch(e.request).catch(async()=>await caches.open(CACHE).then(c=>c.match('/'))||Response.error()));return;}
if(u.pathname.startsWith('/ide-app/'))e.respondWith(caches.open(CACHE).then(async c=>{const cached=await c.match(e.request);if(cached)return cached;const r=await fetch(e.request);if(r.ok)await c.put(e.request,r.clone());return r;}));});
`);
});
// Um service worker legado já instalado deve abandonar seu cache e seu registro.
app.get(['/flutter_service_worker.js','/flutter/flutter_service_worker.js'],(req,res)=>{
  res.set('Cache-Control','no-store, must-revalidate');
  res.type('application/javascript').send("self.addEventListener('install',()=>self.skipWaiting());self.addEventListener('activate',event=>event.waitUntil((async()=>{for(const key of await caches.keys()){if(['flutter-app-cache','flutter-temp-cache','flutter-app-manifest'].includes(key))await caches.delete(key);}await self.registration.unregister();await self.clients.claim();for(const client of await self.clients.matchAll({type:'window'})){const url=new URL(client.url);if(url.pathname.startsWith('/flutter/')||url.pathname==='/')await client.navigate('/');}})()));");
});
app.get(/^\/ide-app\/[a-f0-9]{40}\/(?:index\.html)?$/,abrirFlutter);
if(versionedPath){
  app.use(versionedPath,express.static(flutterDir,{
    index:'index.html',
    setHeaders:res=>res.set('Cache-Control','no-store, must-revalidate')
  }));
}

app.use((req,res)=>{res.set('Cache-Control','no-store');res.status(404).type('text/plain').send('Arquivo indisponível. Abra o endereço principal do IDE+.');});

// Erros (Express 5 repassa erros de funções async)
app.use((err, req, res, next) => {
  if (res.headersSent) return next(err);
  if (err.status && err.status < 500) return res.status(err.status).json({ erro: err.message });
  if (['57014','55P03','53300','57P01','57P03','08000','08003','08006','ECONNREFUSED','ECONNRESET','ETIMEDOUT'].includes(err.code)||/timeout|connection terminated|connection closed/i.test(err.message||'')) {
    return res.status(503).json({erro:'Servidor temporariamente indisponível ou lento. Tente novamente.'});
  }
  console.error('[ERRO]', req.method, req.path, err);
  res.status(500).json({ erro: 'Erro interno. Tente novamente.' });
});

migrate()
  .then(() => app.listen(port, () => { console.log(`IDE+ v2 rodando na porta ${port}`); require('./src/push').start(); }))
  .catch((e) => { console.error('[migrate] falhou:', e); process.exit(1); });
