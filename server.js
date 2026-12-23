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

// Página principal sem cache e com ?v=versão nos arquivos: o celular sempre pega a versão nova
const fs = require('fs');
const paginaInicial = () => fs.readFileSync(path.join(__dirname, 'public', 'index.html'), 'utf8')
  .replace('/css/app.css', `/css/app.css?v=${VERSAO}`)
  .replace('/js/app.js', `/js/app.js?v=${VERSAO}`);
const enviarInicial = (req, res) => {
  res.set('Cache-Control', 'no-store, must-revalidate');
  res.type('html').send(paginaInicial());
};
// Flutter é a entrada padrão. A interface clássica continua disponível em /antigo.
const flutterIndex = path.join(__dirname,'public','flutter','index.html');
const buildIdFile = path.join(__dirname,'public','flutter','build-id.txt');
const buildId = fs.existsSync(buildIdFile) ? fs.readFileSync(buildIdFile,'utf8').trim() : null;
const versionedPath = buildId && /^[a-f0-9]{40}$/.test(buildId) ? `/ide-app/${buildId}/` : null;
const abrirFlutter = (req,res) => {
  res.set('Cache-Control','no-store, must-revalidate');
  if (!fs.existsSync(flutterIndex)) return res.status(503).type('text/plain').send('A versão nova do IDE+ ainda não foi compilada. Utilize /antigo temporariamente.');
  return res.redirect(302,versionedPath ? versionedPath+'index.html' : '/flutter/index.html');
};
app.get(['/', '/index.html', '/flutter', '/flutter/'], abrirFlutter);
app.get(['/antigo','/antigo/','/antigo/index.html'], enviarInicial);
if(versionedPath){
  // A nova URL fica fora do escopo do service worker antigo /flutter/.
  app.get('/flutter/index.html',abrirFlutter);
  app.get('/ide-app',abrirFlutter);
  app.use(versionedPath,express.static(path.join(__dirname,'public','flutter'),{
    index:'index.html',
    setHeaders:(res)=>res.set('Cache-Control','no-store, must-revalidate')
  }));
  app.get(/^\/ide-app\/[a-f0-9]{40}\/(?:index\.html)?$/,abrirFlutter);
  app.use('/ide-app',(req,res)=>res.status(404).type('text/plain').send('Versão antiga. Abra o endereço principal do IDE+.'));
}
app.use(express.static(path.join(__dirname, 'public'), {
  index: false,
  setHeaders: (res, f) => { if (/\.(html|js|css)$/.test(f)) res.set('Cache-Control', 'no-cache'); }
}));
// Um arquivo Flutter ausente não deve receber HTML da versão clássica.
app.use('/flutter',(req,res)=>res.status(404).type('text/plain').send('Arquivo da versão nova não encontrado.'));
app.use(enviarInicial);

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
