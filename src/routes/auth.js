const router = require('express').Router();
const bcrypt = require('bcryptjs');
const db = require('../db');
const { gerarToken, autenticar } = require('../auth');
const { limparCpf, mascararCpf } = require('../cpf');
const { listarNovidades, confirmarNovidade } = require('../novidades');

// Limites específicos da autenticação, sem afetar relatórios ou migrações.
async function consultaLogin(sql, params) {
  return db.query({ text: sql, values: params, query_timeout: 12000 });
}


// Prontidão pública: nenhuma informação de usuário ou tentativa de senha.
// Reaproveita a consulta quando vários clientes estão iniciando a sessão.
let prontidaoEm=0,prontidaoEmCurso=null;
router.get('/pronto',async(req,res)=>{
  try{
    if(Date.now()-prontidaoEm>5000){
      if(!prontidaoEmCurso){
        prontidaoEmCurso=consultaLogin('SELECT 1',[]).then(()=>{prontidaoEm=Date.now();}).finally(()=>{prontidaoEmCurso=null;});
      }
      await prontidaoEmCurso;
    }
    res.set('Cache-Control','no-store').json({ok:true});
  }catch(_){
    res.status(503).json({ok:false,erro:'Servidor temporariamente indisponível.'});
  }
});

// Login: CPF (quem está no Brasil) ou e-mail (Pastor Presidente e quem mora fora do país)
router.post('/login', async (req, res) => {
  const ident = String(req.body.login || req.body.email || '').trim();
  const senha = String(req.body.senha || '');
  if (!ident || !senha) return res.status(400).json({ erro: 'Informe o CPF (ou e-mail) e a senha.' });
  const porEmail = ident.includes('@');
  const valor = porEmail ? ident.toLowerCase() : limparCpf(ident);
  const { rows } = await consultaLogin(
    `SELECT id,ativo,senha_hash,bloqueado_ate,tentativas_login,trocar_senha,sessao_versao FROM usuarios WHERE ${porEmail?'LOWER(email)':'cpf'} = $1`, [valor]);
  const u = rows[0];
  const errado = () => res.status(401).json({ erro: porEmail ? 'E-mail ou senha incorretos.' : 'CPF ou senha incorretos.' });
  if (!u || !u.ativo) return errado();

  if (u.bloqueado_ate && new Date(u.bloqueado_ate) > new Date()) {
    const min = Math.ceil((new Date(u.bloqueado_ate) - new Date()) / 60000);
    return res.status(429).json({ erro: `Muitas tentativas erradas. Tente de novo em ${min} minuto(s).` });
  }
  if (!(await bcrypt.compare(senha, u.senha_hash))) {
    const t = (u.tentativas_login || 0) + 1;
    await consultaLogin(
      `UPDATE usuarios SET tentativas_login = $1::smallint,
              bloqueado_ate = CASE WHEN $3::boolean THEN NOW() + INTERVAL '10 minutes' END WHERE id = $2`,
      [t >= 5 ? 0 : t, u.id, t >= 5]);
    if (t >= 5) return res.status(429).json({ erro: 'Muitas tentativas erradas. O acesso ficou bloqueado por 10 minutos.' });
    return errado();
  }
  if(u.tentativas_login || u.bloqueado_ate) await consultaLogin('UPDATE usuarios SET tentativas_login = 0, bloqueado_ate = NULL WHERE id = $1', [u.id]);
  res.json({ token: gerarToken(u), trocar_senha: u.trocar_senha });
});

const {randomInt,createHmac,timingSafeEqual}=require('node:crypto');
const mensagem='Se o e-mail estiver cadastrado como fornecedor, você receberá um código.';
const emailValido=v=>typeof v==='string'&&v.length<=254&&/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v.trim());
const digest=(id,codigo)=>createHmac('sha256',process.env.JWT_SECRET).update('fornecedor-reset:'+id+':'+codigo).digest('hex');
const habilitado=()=>!!(process.env.RESEND_API_KEY&&process.env.RECUPERACAO_EMAIL_DE&&process.env.JWT_SECRET);
async function enviar(email,codigo){
 const r=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+process.env.RESEND_API_KEY,'Content-Type':'application/json'},body:JSON.stringify({from:process.env.RECUPERACAO_EMAIL_DE,to:[email],subject:'IDE+ | Código de recuperação',text:'Seu código de recuperação do IDE+ é '+codigo+'. Válido por 15 minutos. Se não solicitou, ignore esta mensagem. Nunca compartilhe este código.'}),signal:AbortSignal.timeout(10000)});
 if(!r.ok)throw Error('Falha no serviço de e-mail');
}
router.post('/fornecedor/recuperar',async(req,res)=>{
 if(!habilitado())return res.status(503).json({erro:'Recuperação por e-mail ainda não configurada.'});
 if(!emailValido(req.body.email))return res.status(400).json({erro:'Informe um e-mail válido.'});
 const email=req.body.email.trim().toLowerCase();
 const codigo=String(randomInt(0,100000000)).padStart(8,'0');
 const result=await require('../acompanhamento').transacao(async c=>{
 const u=(await c.query('SELECT id FROM usuarios WHERE nivel=0 AND ativo AND LOWER(email)=$1 FOR UPDATE',[email])).rows[0];
 if(!u)return null;
 const r=await c.query(`INSERT INTO fornecedor_recuperacao(usuario_id,codigo_hash,expira_em)
 VALUES($1,$2,NOW()+INTERVAL '15 minutes') ON CONFLICT(usuario_id) DO UPDATE
 SET codigo_hash=EXCLUDED.codigo_hash,solicitado_em=NOW(),expira_em=EXCLUDED.expira_em,tentativas=0,usado=FALSE
 WHERE fornecedor_recuperacao.solicitado_em<NOW()-INTERVAL '5 minutes' RETURNING usuario_id`,[u.id,digest(u.id,codigo)]);
 return r.rowCount?u.id:null;
 });
 if(result){try{await enviar(email,codigo);}catch(_){console.error('[recuperacao] Falha no envio de e-mail');}}
 res.json({mensagem});
});
router.post('/fornecedor/redefinir',async(req,res)=>{
 if(!habilitado())return res.status(503).json({erro:'Recuperação por e-mail ainda não configurada.'});
 const {email,codigo,senha}=req.body;
 if(!emailValido(email)||typeof codigo!=='string'||!/^\d{8}$/.test(codigo)||typeof senha!=='string'||senha.length<12||Buffer.byteLength(senha)>72)return res.status(400).json({erro:'Confira o e-mail, código de 8 dígitos e senha de 12 a 72 bytes.'});
 const ok=await require('../acompanhamento').transacao(async c=>{
 const u=(await c.query('SELECT id FROM usuarios WHERE nivel=0 AND ativo AND LOWER(email)=$1 FOR UPDATE',[email.trim().toLowerCase()])).rows[0];
 if(!u)return false;
 const r=(await c.query('SELECT codigo_hash FROM fornecedor_recuperacao WHERE usuario_id=$1 AND NOT usado AND expira_em>NOW() AND tentativas<5 FOR UPDATE',[u.id])).rows[0];
 if(!r)return false;
 const valid=timingSafeEqual(Buffer.from(r.codigo_hash,'hex'),Buffer.from(digest(u.id,codigo),'hex'));
 if(!valid){await c.query('UPDATE fornecedor_recuperacao SET tentativas=tentativas+1 WHERE usuario_id=$1',[u.id]);return false;}
 await c.query('UPDATE usuarios SET senha_hash=$2,trocar_senha=FALSE,tentativas_login=0,bloqueado_ate=NULL,sessao_versao=sessao_versao+1 WHERE id=$1',[u.id,await bcrypt.hash(senha,12)]);
 await c.query('UPDATE fornecedor_recuperacao SET usado=TRUE WHERE usuario_id=$1',[u.id]);
 return true;
 });
 if(!ok)return res.status(400).json({erro:'Código inválido ou expirado. Solicite outro código.'});
 res.json({ok:true});
});

const jwtDelegacao=require('jsonwebtoken');
const {randomUUID}=require('node:crypto');
const niveisSQL=`SELECT g.id,g.nivel,g.nome,g.cidade_id,c.nome AS cidade,c.estado
  FROM usuarios g JOIN cidades c ON c.id=g.cidade_id AND c.denominacao_id=g.denominacao_id
  WHERE g.denominacao_id=$1 AND g.nivel BETWEEN 2 AND 5 AND g.ativo AND NOT g.trocar_senha
  AND (g.nivel<>2 OR g.criado_por=$2 OR c.responsavel_id=g.id)`;
router.get('/gestores-locais',autenticar,async(req,res)=>{
  if(req.usuario.nivel!==1||req.usuario.delegacao)return res.status(403).json({erro:'Exclusivo da presidência.'});
  res.json((await consultaLogin(niveisSQL+' AND g.nivel=2 ORDER BY c.nome,g.nome',[req.usuario.denominacao_id,req.usuario.id])).rows);
});
router.get('/niveis/usuarios',autenticar,async(req,res)=>{
  if(req.usuario.nivel!==1||req.usuario.delegacao||req.usuario.trocar_senha)return res.status(403).json({erro:'Exclusivo da presidência.'});
  // Mostra a conta exata e os vínculos existentes antes da alteração de nível.
  // O escopo de turmas replica /nivel4/turmas: cidade para 2/3, titular/auxiliar para 4.
  const {rows}=await consultaLogin(`WITH alvos AS (${niveisSQL})
    SELECT a.*,RIGHT(NULLIF(u.cpf,''),4) AS cpf_final,
      CASE WHEN u.email IS NULL THEN NULL ELSE LEFT(split_part(u.email,'@',1),3)||'…@'||split_part(u.email,'@',2) END AS email_identificacao,
      CASE WHEN a.nivel=5 THEN COALESCE(al.registros,0) ELSE COALESCE(tr.registros,0) END AS registros,
      CASE WHEN a.nivel=5 THEN COALESCE(al.registros,0) ELSE COALESCE(tr.matriculas,0) END AS matriculas_ativas,
      COALESCE(tr.aulas,0) AS aulas_agendadas,
      CASE WHEN a.nivel=5 THEN al.nomes ELSE tr.nomes END AS nomes_turmas
    FROM alvos a JOIN usuarios u ON u.id=a.id
    LEFT JOIN LATERAL (
      SELECT COUNT(*)::int registros,
        COALESCE(SUM((SELECT COUNT(*) FROM inscricoes_turma i WHERE i.turma_id=t.id AND i.status IN ('ATIVO','INSCRITO'))),0)::int matriculas,
        COALESCE(SUM((SELECT COUNT(*) FROM aulas_ministradas am WHERE am.turma_id=t.id)),0)::int aulas,
        (array_agg(t.nome ORDER BY t.nome,t.id))[1:3] nomes
      FROM turmas t
      WHERE t.denominacao_id=$1 AND t.cidade_id=a.cidade_id AND t.status NOT IN ('CONCLUIDA','CANCELADA')
        AND (a.nivel IN (2,3) OR a.nivel=4 AND (t.professor_id=a.id OR t.co_professor_id=a.id))
    ) tr ON a.nivel BETWEEN 2 AND 4
    LEFT JOIN LATERAL (
      SELECT COUNT(*)::int registros,(array_agg(t.nome ORDER BY t.nome,t.id))[1:3] nomes
      FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id JOIN pessoas p ON p.id=i.pessoa_id
      WHERE i.usuario_aluno_id=a.id AND t.denominacao_id=$1 AND t.cidade_id=a.cidade_id
        AND p.denominacao_id=$1 AND p.cidade_id=t.cidade_id AND i.status IN ('INSCRITO','ATIVO')
    ) al ON a.nivel=5
    ORDER BY a.nivel,a.cidade,a.nome,a.id`,[req.usuario.denominacao_id,req.usuario.id]);
  res.json(rows);
});
router.post('/delegar',autenticar,async(req,res)=>{
  const u=req.usuario;
  if(u.nivel!==1||u.delegacao||u.trocar_senha||!process.env.JWT_SECRET)return res.status(403).json({erro:'Delegação não autorizada.'});
  const target=req.body.usuario_id??req.body.gestor_id;
  if(!/^[1-9]\d*$/.test(String(target)))return res.status(400).json({erro:'Selecione o usuário.'});
  const anterior=req.body.delegacao_anterior;
  if(anterior!=null&&!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(String(anterior)))return res.status(400).json({erro:'Sessão anterior inválida.'});
  const {transacao,erro}=require('../acompanhamento');
  const id=randomUUID();
  await transacao(async client=>{
    const g=(await client.query(niveisSQL+' AND g.id=$3'+(req.body.usuario_id==null?' AND g.nivel=2':''),[u.denominacao_id,u.id,target])).rows[0];
    if(!g)throw erro(404,'Usuário indisponível neste nível.');
    // Encerra somente a sessão explicitamente substituída, da mesma presidência.
    if(anterior!=null){
      const ended=await client.query('UPDATE ide_delegacoes SET encerrado_em=COALESCE(encerrado_em,NOW()) WHERE id=$1 AND presidente_id=$2 AND denominacao_id=$3',[anterior,u.id,u.denominacao_id]);
      if(!ended.rowCount)throw erro(404,'Sessão anterior não encontrada.');
    }
    await client.query("INSERT INTO ide_delegacoes(id,presidente_id,gestor_id,denominacao_id,cidade_id,nivel_alvo,expira_em) VALUES($1,$2,$3,$4,$5,$6,NOW()+INTERVAL '1 hour')",[id,u.id,g.id,u.denominacao_id,g.cidade_id,g.nivel]);
  });
  res.json({token:jwtDelegacao.sign({id:u.id,sv:u.sessao_versao||0,delegacao:id},process.env.JWT_SECRET,{expiresIn:'1h'})});
});
router.post('/encerrar-delegacao',autenticar,async(req,res)=>{
  if(!req.usuario.delegacao)return res.status(403).json({erro:'Nenhuma delegação ativa.'});
  await consultaLogin('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE id=$1 AND presidente_id=$2',[req.usuario.delegacao.id,req.usuario.delegacao.presidente_id]);
  res.json({ok:true});
});
router.get('/novidades', autenticar, async (req,res)=>{
  if(req.usuario.delegacao)return res.status(403).json({erro:'Confirme novidades somente em seu próprio perfil.'});
  res.json(await listarNovidades(req.usuario));
});
router.put('/novidades/:id/ciencia', autenticar, async (req,res)=>{
  if(req.usuario.delegacao)return res.status(403).json({erro:'Confirme novidades somente em seu próprio perfil.'});
  const ok=await confirmarNovidade(req.usuario,req.params.id);
  if(!ok)return res.status(404).json({erro:'Novidade não encontrada para seu perfil.'});
  res.json({ok:true});
});
router.get('/me', autenticar, async (req, res) => {
  const u = req.usuario;
  const extra=(await consultaLogin(
    `SELECT u.cpf,u.foto,d.nome AS denominacao,d.logo,c.nome AS cidade,c.estado,c.is_sede,cg.nome AS cargo
       FROM usuarios u LEFT JOIN denominacoes d ON d.id=u.denominacao_id
       LEFT JOIN cidades c ON c.id=u.cidade_id
       LEFT JOIN cargos cg ON cg.id=u.cargo_id WHERE u.id=$1`,[u.id])).rows[0];
  if(!extra)return res.status(401).json({erro:'Usuário não encontrado.'});
  // Uma falha na central de novidades não deve impedir o acesso ao sistema.
  const novidades=u.delegacao||u.trocar_senha?[]:await listarNovidades(u).catch(()=>[]);
  res.json({...u,...extra,cpf:mascararCpf(extra.cpf),novidades});
});

router.put('/me', autenticar, async (req, res) => {
  const { foto, telefone, senha_atual, senha_nova } = req.body;
  if (senha_nova) {
    if (req.usuario.nivel === 0 && (typeof senha_nova !== 'string' || senha_nova.length < 12 || Buffer.byteLength(senha_nova) > 72)) {
      return res.status(400).json({ erro: 'A senha do fornecedor precisa ter pelo menos 12 caracteres e no máximo 72 bytes.' });
    }
    if (String(senha_nova).length < 6) return res.status(400).json({ erro: 'A nova senha precisa ter ao menos 6 caracteres.' });
    const { rows } = await db.query('SELECT senha_hash FROM usuarios WHERE id = $1', [req.usuario.id]);
    if (req.usuario.trocar_senha) {
      // Troca obrigatória logo após entrar com a senha provisória
      if (await bcrypt.compare(String(senha_nova), rows[0].senha_hash)) {
        return res.status(400).json({ erro: 'A nova senha precisa ser diferente da senha provisória.' });
      }
    } else if (!(await bcrypt.compare(String(senha_atual || ''), rows[0].senha_hash))) {
      return res.status(400).json({ erro: 'A senha atual não confere.' });
    }
    if (req.usuario.nivel === 0) {
      const hash = await bcrypt.hash(senha_nova, 12);
      const ok = await require('../acompanhamento').transacao(async c => {
        const r = await c.query(
          'UPDATE usuarios SET senha_hash=$1,trocar_senha=FALSE,sessao_versao=sessao_versao+1,tentativas_login=0,bloqueado_ate=NULL WHERE id=$2 AND senha_hash=$3 AND sessao_versao=$4 RETURNING id',
          [hash, req.usuario.id, rows[0].senha_hash, req.usuario.sessao_versao]);
        if (!r.rowCount) return false;
        await c.query('UPDATE fornecedor_recuperacao SET usado=TRUE WHERE usuario_id=$1', [req.usuario.id]);
        return true;
      });
      if (!ok) return res.status(409).json({ erro: 'A senha ou sessão foi alterada. Entre novamente.' });
    } else {
      await db.query('UPDATE usuarios SET senha_hash = $1, trocar_senha = FALSE WHERE id = $2',
        [await bcrypt.hash(senha_nova, 10), req.usuario.id]);
    }
  } else if (req.usuario.trocar_senha) {
    return res.status(400).json({ erro: 'Crie a sua nova senha.' });
  }
  await db.query('UPDATE usuarios SET foto = COALESCE($1, foto), telefone = COALESCE($2, telefone) WHERE id = $3',
    [foto ?? null, telefone ?? null, req.usuario.id]);
  res.json({ ok: true });
});

router.use((err, req, res, next) => {
  if (res.headersSent) return next(err);
  if (['57014', '55P03', '53300', '57P01', '57P03', '08000', '08003', '08006', 'ECONNREFUSED', 'ECONNRESET', 'ETIMEDOUT'].includes(err.code) || /timeout|connection terminated|connection closed/i.test(err.message || '')) {
    console.error('[AUTH] Banco indisponível ou lento:', err.code || err.name);
    return res.status(503).json({ erro: 'O banco de dados está temporariamente indisponível ou demorou para responder. Tente novamente.' });
  }
  next(err);
});


 // Aceite de convite por código secreto de uso único, enviado ao e-mail cadastrado.
 router.post('/convites/aceitar',async(req,res)=>{
   const codigo=String(req.body.codigo||'').trim();
   const senha=req.body.senha;
   if(!/^[a-f0-9]{64}$/.test(codigo)||typeof senha!=='string'||senha.length<8||Buffer.byteLength(senha)>72)return res.status(400).json({erro:'Confira o código e a senha de 8 a 72 bytes.'});
   const hash=require('node:crypto').createHash('sha256').update(codigo).digest('hex');
   const ok=await require('../acompanhamento').transacao(async c=>{
     const r=(await c.query('SELECT * FROM convites_acesso WHERE codigo_hash=$1 AND aceito_em IS NULL AND cancelado_em IS NULL AND expira_em>NOW() FOR UPDATE',[hash])).rows[0];
     if(!r)return false;
     const u=(await c.query('SELECT id,sessao_versao FROM usuarios WHERE id=$1 AND nivel=5 AND NOT ativo AND LOWER(email)=$2 FOR UPDATE',[r.usuario_id,r.email])).rows[0];
     if(!u)return false;
     await c.query('UPDATE usuarios SET senha_hash=$2,ativo=TRUE,trocar_senha=FALSE WHERE id=$1',[u.id,await bcrypt.hash(senha,12)]);
     await c.query('UPDATE convites_acesso SET aceito_em=NOW() WHERE id=$1',[r.id]);
     return u;
   });
   if(!ok)return res.status(400).json({erro:'Convite inválido ou expirado.'});
   res.set('Cache-Control','no-store').json({ok:true,token:gerarToken(ok),trocar_senha:false});
 });

module.exports = router;
