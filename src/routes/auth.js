const router = require('express').Router();
const bcrypt = require('bcryptjs');
const db = require('../db');
const { gerarToken, autenticar } = require('../auth');
const { limparCpf, mascararCpf, cpfValido } = require('../cpf');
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
  const codigo=String(req.body.denominacao_id??'').trim();
  if(codigo&&!/^(0|[1-9][0-9]{0,17})$/.test(codigo))return res.status(400).json({erro:'Informe o código numérico da denominação.'});
  const { rows } = await consultaLogin(
    `SELECT id,denominacao_id,ativo,senha_hash,bloqueado_ate,tentativas_login,trocar_senha,sessao_versao
      FROM usuarios WHERE ${porEmail?'LOWER(email)':'cpf'} = $1
      ${codigo?'AND COALESCE(denominacao_id,0)=$2::bigint':''} ORDER BY id LIMIT 2`,codigo?[valor,codigo]:[valor]);
  const errado=()=>res.status(401).json({erro:'Não foi possível entrar. Confira CPF ou e-mail, senha e, quando necessário, o código da denominação.'});
  // Nunca escolhemos automaticamente entre contas com o mesmo login, nem
  // revelamos quais são as denominações. O código delimita a identidade antes da senha.
  if(rows.length!==1||!rows[0].ativo)return errado();
  const u=rows[0];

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
// O vínculo de aluno é explícito; nos demais casos use apenas CPF já cadastrado,
// dentro da própria denominação/cidade. Nunca vincule alguém pelo novo CPF informado.
async function pessoaDoPerfil(c,u){
  if(!u.denominacao_id)return [];
  return (await c.query(`SELECT p.id,p.endereco,p.numero,p.bairro,p.cpf,p.nascimento::text AS nascimento
    FROM pessoas p WHERE p.denominacao_id=$1 AND (p.cidade_id IS NOT DISTINCT FROM $2 OR ($2::bigint IS NULL AND p.usuario_id=$3))
    AND (p.usuario_id=$3 OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=p.id AND i.usuario_aluno_id=$3)
      OR ($4::text IS NOT NULL AND regexp_replace(p.cpf,'[^0-9]','','g')=$4))
    ORDER BY p.id LIMIT 2`,[u.denominacao_id,u.cidade_id,u.id,u.cpf])).rows;
}
router.get('/me', autenticar, async (req, res) => {
  const u = req.usuario;
  const extra=(await consultaLogin(
    `SELECT u.cpf,u.foto,u.nascimento::text AS nascimento,u.fora_do_brasil,d.nome AS denominacao,d.logo,c.nome AS cidade,c.estado,c.is_sede,cg.nome AS cargo,
       CASE WHEN u.nivel BETWEEN 2 AND 5 THEN (SELECT p.nome FROM usuarios p WHERE p.denominacao_id=u.denominacao_id AND p.nivel=1 AND p.ativo ORDER BY p.id LIMIT 1) END AS pastor_presidente_nome,
       CASE WHEN u.nivel BETWEEN 2 AND 5 THEN (SELECT g.nome FROM usuarios g WHERE g.denominacao_id=u.denominacao_id AND g.nivel=2 AND g.ativo AND (g.id=c.responsavel_id OR g.cidade_id=u.cidade_id) ORDER BY (g.id=c.responsavel_id) DESC NULLS LAST,g.id LIMIT 1) END AS pastor_local_nome
       FROM usuarios u LEFT JOIN denominacoes d ON d.id=u.denominacao_id
       LEFT JOIN cidades c ON c.id=u.cidade_id
       LEFT JOIN cargos cg ON cg.id=u.cargo_id WHERE u.id=$1`,[u.id])).rows[0];
  if(!extra)return res.status(401).json({erro:'Usuário não encontrado.'});
  const pessoas=u.delegacao?[]:await pessoaDoPerfil(db,{...u,cpf:extra.cpf});
  const p=pessoas.length===1?pessoas[0]:null;
  const novidades=u.delegacao||u.trocar_senha?[]:await listarNovidades(u).catch(()=>[]);
  res.json({...u,...extra,cpf:mascararCpf(extra.cpf),...(u.delegacao?{}:{
    cpf_proprio:extra.cpf, nascimento:extra.nascimento||p?.nascimento||null,
    pessoa_perfil:p?{endereco:p.endereco,numero:p.numero,bairro:p.bairro}:null
  }),novidades});
});
router.put('/me', autenticar, async (req, res) => {
  const u=req.usuario,b=req.body||{}, has=k=>Object.prototype.hasOwnProperty.call(b,k);
  const permitidos=['nome','email','cpf','telefone','foto','nascimento','fora_do_brasil','endereco','numero','bairro','senha_atual','senha_nova'];
  if(u.delegacao||Object.keys(b).some(k=>!permitidos.includes(k)))return res.status(403).json({erro:'Altere apenas seus dados pessoais. Nível, cidade, cargo e permissões pertencem à gestão.'});
  const {senha_atual,senha_nova}=b;
  if(has('senha_nova')&&(typeof senha_nova!=='string'||senha_nova.length<(u.nivel===0?12:6)||Buffer.byteLength(senha_nova)>72))return res.status(400).json({erro:'A nova senha deve ter ao menos '+(u.nivel===0?12:6)+' caracteres e no máximo 72 bytes.'});
  const erro=(status,message)=>Object.assign(new Error(message),{status});
  const trim=(k,max)=>{if(b[k]==null)return null;if(typeof b[k]!=='string'||b[k].trim().length>max)throw erro(400,'Campo '+k+' inválido.');return b[k].trim()||null;};
  const c=await db.connect();
  try{
    await c.query('BEGIN');
    const atual=(await c.query('SELECT * FROM usuarios WHERE id=$1 AND ativo FOR UPDATE',[u.id])).rows[0];
    if(!atual)throw erro(401,'Usuário indisponível.');
    const dados={};
    for(const [k,max] of [['nome',160],['email',180],['telefone',30],['endereco',200],['numero',20],['bairro',100]]){
      if(has(k))dados[k]=trim(k,max);
    }
    if(has('nome')&&!dados.nome)throw erro(400,'Informe o nome completo.');
    if(has('email')){
      if(dados.email&&!emailValido(dados.email))throw erro(400,'E-mail inválido.');
      dados.email=dados.email?.toLowerCase()||null;
    }
    if(has('cpf')){
      if(b.cpf!=null&&typeof b.cpf!=='string')throw erro(400,'CPF inválido.');
      dados.cpf=limparCpf(b.cpf)||null;
      if(b.cpf&&(!dados.cpf||dados.cpf!==atual.cpf&&!cpfValido(dados.cpf)))throw erro(400,'CPF inválido.');
    }
    if(has('fora_do_brasil')){
      if(typeof b.fora_do_brasil!=='boolean')throw erro(400,'Informe a situação de residência.');
      dados.fora_do_brasil=b.fora_do_brasil;
    }
    if(has('nascimento')){
      const v=b.nascimento;
      if(v==null||v==='')dados.nascimento=null;
      else{
        const d=new Date(v+'T00:00:00Z');
        if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||!Number.isFinite(d.getTime())||d.toISOString().slice(0,10)!==v||v<'1900-01-01'||v>new Date().toISOString().slice(0,10))throw erro(400,'Data de nascimento inválida.');
        dados.nascimento=v;
      }
    }
    if(has('foto')){
      if(b.foto!==null&&(typeof b.foto!=='string'||b.foto.length>2000000))throw erro(400,'Foto inválida ou muito grande.');
      dados.foto=b.foto||null;
    }
    const novo={...atual,...dados};
    const loginMudou=['email','cpf','fora_do_brasil'].some(k=>has(k)&&novo[k]!==atual[k]);
    if(loginMudou&&((u.nivel===0&&!novo.email)||(!novo.email&&!cpfValido(novo.cpf))))throw erro(400,'Para retirar o e-mail, informe primeiro um CPF válido para entrar. O fornecedor precisa manter o e-mail.');
    if(atual.trocar_senha&&!senha_nova)throw erro(400,'Crie a sua nova senha.');
    if(atual.trocar_senha&&loginMudou)throw erro(400,'Primeiro crie sua senha pessoal.');
    if(senha_nova||loginMudou){
      if(atual.bloqueado_ate&&new Date(atual.bloqueado_ate)>new Date())throw erro(429,'Conta temporariamente bloqueada.');
      if(atual.trocar_senha){
        if(await bcrypt.compare(senha_nova,atual.senha_hash))throw erro(400,'A nova senha precisa ser diferente da senha provisória.');
      }else if(typeof senha_atual!=='string'||!await bcrypt.compare(senha_atual,atual.senha_hash)){
        const n=(atual.tentativas_login||0)+1;
        await c.query("UPDATE usuarios SET tentativas_login=$2,bloqueado_ate=CASE WHEN $3 THEN NOW()+INTERVAL '10 minutes' ELSE bloqueado_ate END WHERE id=$1",[u.id,n>=5?0:n,n>=5]);
        await c.query('COMMIT');throw erro(400,'A senha atual não confere.');
      }
    }
    const pessoas=await pessoaDoPerfil(c,atual),p=pessoas.length===1?pessoas[0]:null;
    const endereco=['endereco','numero','bairro'];
    if(endereco.some(has)&&!p)throw erro(409,'Não há um cadastro de pessoa único vinculado à sua conta. Procure o responsável para corrigir o vínculo.');
    if(has('cpf')&&dados.cpf!==atual.cpf){
      if(pessoas.length>1)throw erro(409,'Há mais de um cadastro de pessoa ligado a esta conta. Procure o responsável.');
      if(dados.cpf&&u.denominacao_id&&(await c.query("SELECT 1 FROM pessoas WHERE denominacao_id=$1 AND regexp_replace(cpf,'[^0-9]','','g')=$2 AND id IS DISTINCT FROM $3 LIMIT 1",[u.denominacao_id,dados.cpf,p?.id||null])).rowCount)throw erro(409,'Este CPF está vinculado a outro cadastro de pessoa.');
    }
    const update=async(t,id,campos)=>{
      const entries=Object.entries(campos);
      if(!entries.length)return;
      await c.query('UPDATE '+t+' SET '+entries.map(([k],i)=>k+'=$'+(i+2)).join(',')+' WHERE id=$1',[id,...entries.map(([,v])=>v)]);
    };
    const userFields=Object.fromEntries(Object.entries(dados).filter(([k])=>!endereco.includes(k)));
    if(senha_nova){userFields.senha_hash=await bcrypt.hash(senha_nova,u.nivel===0?12:10);userFields.trocar_senha=false;if(u.nivel===0)userFields.sessao_versao=atual.sessao_versao+1;}
    if(senha_nova||loginMudou){userFields.tentativas_login=0;userFields.bloqueado_ate=null;}
    await update('usuarios',u.id,userFields);
    if(p){
      const personFields=Object.fromEntries(Object.entries(dados).filter(([k])=>['nome','email','cpf','telefone','foto','nascimento',...endereco].includes(k)));
      await update('pessoas',p.id,personFields);
    }
    if(u.nivel===0&&(senha_nova||loginMudou))await c.query('UPDATE fornecedor_recuperacao SET usado=TRUE WHERE usuario_id=$1',[u.id]);
    await c.query('COMMIT');res.json({ok:true});
  }catch(e){await c.query('ROLLBACK');if(e.code==='23505')return res.status(409).json({erro:'CPF ou e-mail já cadastrado nesta denominação.'});if(e.status)return res.status(e.status).json({erro:e.message});throw e;}
  finally{c.release();}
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
