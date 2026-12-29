// Nível 0 — painel do fornecedor: clientes (denominações), planos e recebíveis
const router = require('express').Router();
const bcrypt = require('bcryptjs');
const db = require('../db');
const { autenticar, exigirNivel } = require('../auth');

router.use(autenticar, exigirNivel(0));
router.get('/organograma',async(req,res)=>{
 const fs=require('node:fs/promises'),path=require('node:path');
 const documento=await fs.readFile(path.join(__dirname,'../../docs/organograma-ide-plus.md'),'utf8');
 res.set('Cache-Control','no-store');
 const mapa=JSON.parse(await fs.readFile(path.join(__dirname,'../../docs/mapa-funcional.json'),'utf8'));
 res.json({documento,mapa,versao:process.env.RENDER_GIT_COMMIT||'local',consultado_em:new Date().toISOString()});
});
const {erro,id,texto,data}=require('../acompanhamento');

const {transacao}=require('../acompanhamento');
// Responde somente depois de confirmar a transação que inclui a auditoria.
function auditar(handler){
 return async(req,res)=>{
  let status=200,corpo,enviado=false;
  const resposta={status(n){status=n;return this;},json(v){corpo=v;enviado=true;return this;}};
  try{
   await transacao(async c=>{
    await c.query("SELECT set_config('ide.fornecedor_id',$1,true),set_config('ide.fornecedor_nome',$2,true)",[String(req.usuario.id),req.usuario.nome||'']);
    await handler(req,resposta,c);
    if(!enviado)throw Error('Operação sem resposta');
    if(status>=400)throw Object.assign(Error('Operação recusada'),{respostaAuditoria:true});
   });
  }catch(e){if(!e.respostaAuditoria)throw e;}
  return res.status(status).json(corpo);
 };
}
router.get('/auditoria',async(req,res)=>{
 const entidade=req.query.entidade||null;
 if(entidade&&!['denominacoes','planos','cobrancas'].includes(entidade))throw erro(400,'Entidade inválida.');
 const acao=req.query.acao||null;
 if(acao&&!['INSERT','UPDATE','DELETE','REDEFINIR_SENHA','ALTERAR_CONTATO','ALTERAR_OBSERVACAO'].includes(acao))throw erro(400,'Operação inválida.');
 const anterior=id(req.query.antes_id,'Cursor',true);
 const inicio=data(req.query.inicio,'Início'),fim=data(req.query.fim,'Fim');
 if(inicio&&fim&&inicio>fim)throw erro(400,'Período inválido.');
 const {rows}=await db.query(`SELECT id,criado_em,usuario_id,usuario_nome,entidade,entidade_id,acao,antes,depois
 FROM fornecedor_auditoria WHERE ($1::text IS NULL OR entidade=$1) AND ($2::bigint IS NULL OR id<$2)
 AND ($3::date IS NULL OR criado_em>=($3::date::timestamp AT TIME ZONE 'America/Recife'))
 AND ($4::date IS NULL OR criado_em<(($4::date+1)::timestamp AT TIME ZONE 'America/Recife'))
 AND ($5::text IS NULL OR acao=$5)
 ORDER BY id DESC LIMIT 101`,[entidade,anterior,inicio,fim,acao]);
 const itens=rows.slice(0,100);
 res.json({itens,proximo:rows.length>100?itens[itens.length-1].id:null});
});


 // Diagnóstico somente para nível 0; não retorna segredos nem dados de clientes.
 router.get('/diagnostico',async(req,res)=>{
   const inicio=process.hrtime.bigint();
   let banco={ok:false,tempo_ms:null,auditoria:false};
   try{
     const r=await db.query({text:"SELECT 1 AS ok, to_regclass('public.fornecedor_auditoria') IS NOT NULL AS auditoria",query_timeout:5000});
     banco={ok:r.rows[0]?.ok===1,tempo_ms:Math.round(Number(process.hrtime.bigint()-inicio)/1e6),auditoria:r.rows[0]?.auditoria===true};
   }catch(_){banco.tempo_ms=Math.round(Number(process.hrtime.bigint()-inicio)/1e6);}
   const emailConfigurado=Boolean(process.env.RESEND_API_KEY&&process.env.RECUPERACAO_EMAIL_DE&&process.env.JWT_SECRET);
   const mem=process.memoryUsage();
   res.json({
     verificado_em:new Date().toISOString(),
     servidor:{ok:true,versao:process.env.RENDER_GIT_COMMIT||'local',uptime_seg:Math.floor(process.uptime()),memoria_rss_mb:Math.round(mem.rss/1048576)},
     banco,
     conexoes:{total:db.totalCount,ociosas:db.idleCount,aguardando:db.waitingCount},
     recuperacao:{configurada:emailConfigurado,envio_testado:false},
     tempo_ms:Math.round(Number(process.hrtime.bigint()-inicio)/1e6)
   });
 });
 
function dinheiro(v,gratuito=false){
  if(!/^\d{1,8}(\.\d{1,2})?$/.test(String(v??''))||(!gratuito&&Number(v)<=0))throw erro(400,'Informe um valor válido.');
  return Number(v);
}
function limite(v){
  if(v===null||v===undefined||v==='')return null;
  if(!Number.isInteger(Number(v))||Number(v)<1||Number(v)>2147483647)throw erro(400,'Limite de congregações inválido.');
  return Number(v);
}
async function planoValido(v,atual=null,client=db){
  const p=id(v,'Plano',true);
  if(p&&!(await client.query('SELECT 1 FROM planos WHERE id=$1 AND (ativo OR id=$2)',[p,atual])).rowCount)throw erro(400,'Selecione um plano ativo.');
  return p;
}
const situacao=(v,options)=>{if(v!=null&&!options.includes(v))throw erro(400,'Situação inválida.');return v??null;};

router.get('/resumo', async (req, res) => {
  const { rows } = await db.query(`
    SELECT (SELECT COUNT(*) FROM denominacoes WHERE status = 'ATIVO')::int AS clientes_ativos,
           (SELECT COUNT(*) FROM denominacoes)::int AS clientes,
           (SELECT COALESCE(SUM(valor),0) FROM cobrancas WHERE status = 'ABERTA') AS a_receber,
           (SELECT COALESCE(SUM(valor),0) FROM cobrancas WHERE status = 'ABERTA' AND vencimento < CURRENT_DATE) AS vencido,
           (SELECT COALESCE(SUM(valor),0) FROM cobrancas WHERE status = 'PAGA'
                AND date_trunc('month', pago_em) = date_trunc('month', CURRENT_DATE)) AS recebido_mes`);
  res.json(rows[0]);
});

// ---- Planos
router.get('/planos', async (req, res) => {
  const { rows } = await db.query(`SELECT p.*, (SELECT COUNT(*) FROM denominacoes d WHERE d.plano_id = p.id)::int AS clientes
                                     FROM planos p ORDER BY preco_mensal, nome`);
  res.json(rows);
});
router.post('/planos', auditar(async (req, res, db) => {
  const { nome, preco_mensal, max_congregacoes } = req.body;
  if (!nome) return res.status(400).json({ erro: 'Informe o nome do plano.' });
  const { rows } = await db.query(
    'INSERT INTO planos (nome, preco_mensal, max_congregacoes) VALUES ($1,$2,$3) RETURNING *',
    [texto(nome,80,'Nome do plano',true), dinheiro(preco_mensal??0,true), limite(max_congregacoes)]);
  res.status(201).json(rows[0]);
}));
router.put('/planos/:id', auditar(async (req, res, db) => {
  const { nome, preco_mensal, max_congregacoes, ativo } = req.body;
  const { rows } = await db.query(
    `UPDATE planos SET nome = $1, preco_mensal = $2, max_congregacoes = $3, ativo = COALESCE($4, ativo)
      WHERE id = $5 RETURNING *`,
    [texto(nome,80,'Nome do plano',true), dinheiro(preco_mensal??0,true), limite(max_congregacoes), typeof ativo==='boolean'?ativo:null, id(req.params.id)]);
  if (!rows[0]) return res.status(404).json({ erro: 'Plano não encontrado.' });
  res.json(rows[0]);
}));
router.delete('/planos/:id', auditar(async (req, res, db) => {
  const uso = (await db.query('SELECT 1 FROM denominacoes WHERE plano_id = $1 LIMIT 1', [req.params.id])).rowCount;
  if (uso) return res.status(409).json({ erro: 'Há clientes neste plano. Mude o plano deles ou desative este plano.' });
  await db.query('DELETE FROM planos WHERE id = $1', [req.params.id]);
  res.json({ ok: true });
}));

// ---- Clientes (cada um recebe o sistema vazio + o primeiro usuário Nível 1)
router.get('/clientes', async (req, res) => {
  const { rows } = await db.query(`
    SELECT d.id, d.nome, d.status, d.plano_id, d.contato_nome, d.contato_telefone, d.criado_em,
           p.nome AS plano, p.preco_mensal,
           (SELECT COUNT(*) FROM congregacoes c WHERE c.denominacao_id = d.id)::int AS congregacoes,
           (SELECT COUNT(*) FROM usuarios u WHERE u.denominacao_id = d.id)::int AS usuarios,
           (SELECT u.email FROM usuarios u WHERE u.denominacao_id = d.id AND u.nivel = 1 ORDER BY u.id LIMIT 1) AS email_admin
      FROM denominacoes d LEFT JOIN planos p ON p.id = d.plano_id
     ORDER BY d.criado_em DESC`);
  res.json(rows);
});

router.post('/clientes', auditar(async (req, res, db) => {
  const { nome, plano_id, contato_nome, contato_telefone, admin_nome, admin_email, admin_senha } = req.body;
  if (!nome || !admin_nome || !admin_email || !admin_senha) {
    return res.status(400).json({ erro: 'Preencha a denominação e os dados do Pastor Presidente.' });
  }
  if (String(admin_senha).length < 6) return res.status(400).json({ erro: 'A senha inicial precisa ter ao menos 6 caracteres.' });
  const plano=await planoValido(plano_id,null,db);
  const email=String(admin_email).trim().toLowerCase();
  if(!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email))throw erro(400,'E-mail inválido.');
  const c = db;
  try {
    const d = (await c.query(
      `INSERT INTO denominacoes (nome, plano_id, contato_nome, contato_telefone) VALUES ($1,$2,$3,$4) RETURNING *`,
      [texto(nome,160,'Denominação',true), plano, texto(contato_nome||admin_nome,160,'Contato'), texto(contato_telefone,30,'Telefone')])).rows[0];
    await c.query(
      `INSERT INTO usuarios (denominacao_id, nivel, nome, email, senha_hash,trocar_senha) VALUES ($1, 1, $2, $3, $4,TRUE)`,
      [d.id, texto(admin_nome,160,'Pastor Presidente',true), email, await bcrypt.hash(String(admin_senha), 10)]);
    res.status(201).json(d);
  } catch (e) {
    if (e.code === '23505') throw erro(409,'Este e-mail já está em uso.');
    throw e;
  }
}));

router.put('/clientes/:id', auditar(async (req, res, db) => {
  const { nome, plano_id, status, contato_nome, contato_telefone } = req.body;
  const atual=(await db.query('SELECT plano_id, contato_nome, contato_telefone FROM denominacoes WHERE id=$1 FOR UPDATE',[id(req.params.id)])).rows[0];
  if(!atual)throw erro(404,'Cliente não encontrado.');
  const plano=plano_id===undefined?atual.plano_id:await planoValido(plano_id,atual.plano_id,db);
  const { rows } = await db.query(
    `UPDATE denominacoes SET nome = COALESCE($1, nome), plano_id = $2, status = COALESCE($3, status),
            contato_nome = $4, contato_telefone = $5 WHERE id = $6 RETURNING *`,
    [texto(nome,160,'Denominação'), plano, situacao(status,['ATIVO','SUSPENSO','CANCELADO']), contato_nome===undefined?atual.contato_nome:texto(contato_nome,160,'Contato'), contato_telefone===undefined?atual.contato_telefone:texto(contato_telefone,30,'Telefone'), req.params.id]);
  if (!rows[0]) return res.status(404).json({ erro: 'Cliente não encontrado.' });
  res.json(rows[0]);
}));

// Redefine a senha do Pastor Presidente (Nível 1) de um cliente
router.post('/clientes/:id/senha', auditar(async (req, res, db) => {
  const senha = String(req.body.senha || '');
  if (senha.length < 6) return res.status(400).json({ erro: 'A nova senha precisa ter ao menos 6 caracteres.' });
  const { rowCount } = await db.query(
    `UPDATE usuarios SET senha_hash = $1, trocar_senha=TRUE,tentativas_login=0,bloqueado_ate=NULL
      WHERE id = (SELECT id FROM usuarios WHERE denominacao_id = $2 AND nivel = 1 ORDER BY id LIMIT 1)`,
    [await bcrypt.hash(senha, 10), req.params.id]);
  if (!rowCount) return res.status(404).json({ erro: 'Este cliente não tem Pastor Presidente cadastrado.' });
  res.json({ ok: true });
}));

router.delete('/clientes/:id', auditar(async (req, res, db) => {
  if (req.body?.confirmar !== 'EXCLUIR') {
    return res.status(400).json({ erro: 'Para excluir definitivamente, confirme digitando EXCLUIR.' });
  }
  await db.query('DELETE FROM denominacoes WHERE id = $1', [req.params.id]);
  res.json({ ok: true });
}));

// ---- Recebíveis
router.get('/cobrancas', async (req, res) => {
  const { rows } = await db.query(`
    SELECT c.*, d.nome AS cliente,
           (c.status = 'ABERTA' AND c.vencimento < CURRENT_DATE) AS atrasada
      FROM cobrancas c JOIN denominacoes d ON d.id = c.denominacao_id
     ORDER BY c.competencia DESC, d.nome`);
  res.json(rows);
});

// Gera as cobranças do mês para todos os clientes ativos em planos pagos
router.post('/cobrancas/gerar', auditar(async (req, res, db) => {
  const dia=Number(req.body.dia_vencimento??10);
  if(!Number.isInteger(dia)||dia<1||dia>28)throw erro(400,'Dia de vencimento deve estar entre 1 e 28.');
  const { rowCount } = await db.query(`
    INSERT INTO cobrancas (denominacao_id, competencia, valor, vencimento)
    SELECT d.id, date_trunc('month', CURRENT_DATE)::date, p.preco_mensal,
           (date_trunc('month', CURRENT_DATE) + ($1 - 1) * INTERVAL '1 day')::date
      FROM denominacoes d JOIN planos p ON p.id = d.plano_id
     WHERE d.status = 'ATIVO' AND p.preco_mensal > 0
    ON CONFLICT (denominacao_id, competencia) DO NOTHING`, [dia]);
  res.json({ geradas: rowCount });
}));

router.post('/cobrancas', auditar(async (req, res, db) => {
  const { denominacao_id, competencia, valor, vencimento, observacao } = req.body;
  if (!denominacao_id || !competencia || !valor || !vencimento) return res.status(400).json({ erro: 'Preencha cliente, mês, valor e vencimento.' });
  try {
    const { rows } = await db.query(
      `INSERT INTO cobrancas (denominacao_id, competencia, valor, vencimento, observacao)
       VALUES ($1, date_trunc('month', $2::date)::date, $3, $4, $5) RETURNING *`,
      [id(denominacao_id,'Cliente'), data(competencia,'Competência',true), dinheiro(valor), data(vencimento,'Vencimento',true), texto(observacao,1000,'Observação')]);
    res.status(201).json(rows[0]);
  } catch (e) {
    if (e.code === '23505') return res.status(409).json({ erro: 'Já existe cobrança deste cliente neste mês.' });
    throw e;
  }
}));

router.put('/cobrancas/:id', auditar(async (req, res, db) => {
  const { status, valor, vencimento, observacao } = req.body;
  const { rows } = await db.query(
    `UPDATE cobrancas SET status = COALESCE($1, status), valor = COALESCE($2, valor),
            vencimento = COALESCE($3, vencimento), observacao = COALESCE($4, observacao),
            pago_em = CASE WHEN COALESCE($1, status) = 'PAGA' THEN COALESCE(pago_em, CURRENT_DATE) ELSE NULL END
      WHERE id = $5 RETURNING *`,
    [situacao(status,['ABERTA','PAGA','CANCELADA']), valor==null?null:dinheiro(valor), data(vencimento,'Vencimento'), observacao==null?null:String(observacao).trim().slice(0,1000), id(req.params.id)]);
  if (!rows[0]) return res.status(404).json({ erro: 'Cobrança não encontrada.' });
  res.json(rows[0]);
}));

router.delete('/cobrancas/:id', auditar(async (req, res, db) => {
  await db.query('DELETE FROM cobrancas WHERE id = $1', [req.params.id]);
  res.json({ ok: true });
}));

module.exports = router;
