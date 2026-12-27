// Cadastro único de usuários (login e senha). Cada nível cadastra os níveis abaixo dele.
const router = require('express').Router();
const bcrypt = require('bcryptjs');
const db = require('../db');
const { autenticar, exigirNivel, pode, BASE_POR_NIVEL, JOIN_DO_CARGO, SQL_DO_CARGO } = require('../auth');
const { limparCpf, cpfValido, mascararCpf } = require('../cpf');
const exclusao = require('../usuario_exclusao');
const {escopoUsuarios:escopo}=require('../usuario_escopo');
const {pessoaDaConta,contaDaPessoa}=require('../pessoa_identidade');
const {transacao,erro:falha}=require('../acompanhamento');

router.use(autenticar, exigirNivel(1, 2, 3, 4));

const podeGerenciar = (u) => u.nivel === 1 || pode(u, 'usuarios.gerenciar');

router.get('/', async (req, res) => {
  if (!podeGerenciar(req.usuario)) return res.status(403).json({ erro: 'Sem permissão para gerenciar usuários.' });
  const eu = req.usuario;
  const e = escopo(eu);
  const where = e.sql;
  const { rows } = await db.query(
    `SELECT (${e.sql}) AS gerenciavel, u.id, u.nivel, u.nome, u.email, u.telefone, u.foto, u.cidade_id, u.cargo_id, u.ativo,
            u.cpf, u.fora_do_brasil, u.trocar_senha, u.criado_por, u.nascimento::text AS nascimento,
            COALESCE(NULLIF(trim(u.telefone),''),p.telefone) AS whatsapp,
            c.nome AS cidade, cg.nome AS cargo
       FROM usuarios u
       LEFT JOIN cidades c ON c.id = u.cidade_id
       LEFT JOIN cargos cg ON cg.id = u.cargo_id
       LEFT JOIN LATERAL (SELECT pe.telefone FROM pessoas pe WHERE pe.denominacao_id=u.denominacao_id AND pe.cidade_id IS NOT DISTINCT FROM u.cidade_id
         AND ((u.cpf IS NOT NULL AND regexp_replace(pe.cpf,'[^0-9]','','g')=u.cpf) OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=pe.id AND i.usuario_aluno_id=u.id))
         AND NULLIF(trim(pe.telefone),'') IS NOT NULL ORDER BY pe.id LIMIT 1) p ON TRUE
      WHERE ${where}
      ORDER BY u.nivel, u.nome`, e.params);
  res.json(rows.map(({ cpf, criado_por, ...u }) => u.gerenciavel ? ({
    ...u, tem_cpf: !!cpf, cpf_mascarado: mascararCpf(cpf),
    cpf: eu.nivel === 1 || String(criado_por) === String(eu.id) ? cpf : null
  }) : ({
    id:u.id,nome:u.nome,nivel:u.nivel,cidade_id:u.cidade_id,cidade:u.cidade,cargo:u.cargo,ativo:u.ativo,gerenciavel:false
  })));
});

// Diretório presidencial: gestão de todas as contas da própria denominação.
router.get('/cadastro-geral', exigirNivel(1,2), async (req,res) => {
  const eu=req.usuario;
  if (!podeGerenciar(eu)) return res.status(403).json({erro:'Sem permissão para consultar usuários.'});
  const e=escopo(eu);
  res.set('Cache-Control','no-store');
  const {rows}=await db.query(`
    SELECT u.id,u.nome,u.nivel,u.email,u.telefone,u.foto,u.ativo,u.criado_em,u.cidade_id,u.cargo_id,u.cpf,u.criado_por,
      u.fora_do_brasil,u.trocar_senha,COALESCE(NULLIF(trim(u.telefone),''),p.telefone) AS whatsapp,
      COALESCE(u.nascimento,p.nascimento)::text AS nascimento,
      EXTRACT(YEAR FROM age(CURRENT_DATE,COALESCE(u.nascimento,p.nascimento)))::int AS idade,
      c.nome AS cidade,c.estado,c.pais,cg.nome AS cargo,d.nome AS denominacao,
      p.bairro,p.endereco,p.numero,
      autor.nome AS cadastrado_por,
      (SELECT string_agg(DISTINCT co.nome, ', ' ORDER BY co.nome) FROM congregacoes co
       WHERE co.denominacao_id=u.denominacao_id AND (co.responsavel_id=u.id OR co.dirigente_id=u.id OR co.id=p.congregacao_id)) AS congregacoes
    FROM usuarios u JOIN denominacoes d ON d.id=u.denominacao_id
    LEFT JOIN cidades c ON c.id=u.cidade_id AND c.denominacao_id=u.denominacao_id
    LEFT JOIN cargos cg ON cg.id=u.cargo_id AND cg.denominacao_id=u.denominacao_id
    LEFT JOIN usuarios autor ON autor.id=u.criado_por AND autor.denominacao_id=u.denominacao_id
    LEFT JOIN LATERAL (SELECT pe.nascimento,pe.congregacao_id,pe.bairro,pe.endereco,pe.numero,pe.telefone FROM pessoas pe
      WHERE pe.denominacao_id=u.denominacao_id AND pe.cidade_id IS NOT DISTINCT FROM u.cidade_id
        AND ((u.cpf IS NOT NULL AND regexp_replace(pe.cpf,'[^0-9]','','g')=u.cpf) OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=pe.id AND i.usuario_aluno_id=u.id))
      ORDER BY pe.id LIMIT 1) p ON TRUE
    WHERE ${e.sql} ORDER BY u.nome,u.id`,e.params);
  res.json(rows.map(({cpf,criado_por,...u})=>({...u,gerenciavel:true,tem_cpf:!!cpf,cpf_mascarado:mascararCpf(cpf),cpf:eu.nivel===1||String(criado_por)===String(eu.id)?cpf:null})));
});

async function validar(req, dados, atual) {
  if(dados.nascimento != null && dados.nascimento !== ''){
    const s=String(dados.nascimento), d=new Date(s+'T00:00:00Z');
    if(!/^\d{4}-\d{2}-\d{2}$/.test(s)||!Number.isFinite(d.getTime())||d.toISOString().slice(0,10)!==s||s<'1900-01-01'||s>new Date().toISOString().slice(0,10))return 'Data de nascimento inválida.';
  }
  const u = req.usuario;
  const nivel = Number(dados.nivel);
  if (!Number.isInteger(nivel)||!(nivel >= 1 && nivel <= (atual ? 5 : 4))) return 'Escolha o nível do usuário.';
  // Toda edição mantém o nível existente; as permissões individuais são editadas separadamente.
  if (atual) {
    if(nivel!==atual.nivel&&(String(atual.id)===String(u.id)||u.nivel>1&&nivel<=u.nivel))return 'Você não pode mudar sua própria conta nem conceder um nível igual ou superior ao seu.';
    if(atual.nivel===5 && String(dados.cidade_id??'')!==String(atual.cidade_id??''))return 'A cidade do aluno está vinculada à matrícula.';
  } else if (u.nivel === 1 ? ![1,2].includes(nivel) : nivel !== u.nivel + 1) return 'Você só pode cadastrar usuários do seu nível de responsabilidade direta.';
  if (!dados.nome) return 'Informe o nome.';

  // Login: CPF para quem está no Brasil; e-mail para o Nível 1 e para quem mora fora do país
  dados.fora_do_brasil = !!dados.fora_do_brasil;
  dados.cpf = limparCpf(dados.cpf) || (atual ? atual.cpf : null);
  dados.email = String(dados.email || '').trim().toLowerCase() || null;
  if (dados.cpf && dados.cpf!==atual?.cpf && !cpfValido(dados.cpf)) return 'CPF inválido. Confira os números.';
  if (nivel >= 2 && nivel<=4 && !dados.fora_do_brasil && !dados.cpf && !(atual && atual.email && dados.email)) return 'Informe o CPF: é com ele que a pessoa entra no sistema.';
  if (!dados.email && !dados.cpf) return 'Mantenha um CPF válido ou e-mail para acessar o IDE+.';
  if (dados.email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(dados.email)) return 'E-mail inválido.';

  if (!atual && String(dados.senha || '').length < 6) return 'A senha provisória precisa ter ao menos 6 caracteres.';
  if (dados.senha && String(dados.senha).length < 6) return 'A senha precisa ter ao menos 6 caracteres.';
  if (u.nivel !== 1) dados.cidade_id = u.cidade_id; // 2 e 3 só cadastram na própria cidade
  if (dados.cidade_id) {
    const ok = (await db.query('SELECT 1 FROM cidades WHERE id = $1 AND denominacao_id = $2', [dados.cidade_id, u.denominacao_id])).rowCount;
    if (!ok) return 'Cidade inválida.';
  } else if (nivel >= 2) return 'Informe a cidade em que o usuário vai atuar.';
  if (dados.cargo_id) {
    const ok = (await db.query(`SELECT 1 FROM cargos c LEFT JOIN cargo_cidade_ajustes aj ON aj.cargo_id=c.id AND aj.cidade_id=$3
      WHERE c.id=$1 AND c.denominacao_id=$2 AND c.nivel=$4 AND (c.cidade_id IS NULL OR c.cidade_id=$3)
      AND ((c.ativo AND COALESCE(aj.ativo,TRUE)) OR c.id=$5)`,
      [dados.cargo_id,u.denominacao_id,dados.cidade_id||null,nivel,atual?.cargo_id||null])).rowCount;
    if (!ok) return 'Cargo inválido.';
  }
  return null;
}

function duplicado(e, res) {
  if (e.code !== '23505') throw e;
  return res.status(409).json({ erro: /cpf/.test(e.constraint || '') ? 'Este CPF já está cadastrado nesta denominação.' : 'Este e-mail já está em uso nesta denominação.' });
}

// Busca de pessoas para aproveitar cadastro, restrita à área do gestor.
router.get('/pessoas-existentes', exigirNivel(1,2,3), async (req, res) => {
  const u = req.usuario;
  if (!podeGerenciar(u)) return res.status(403).json({ erro: 'Sem permissão para cadastrar usuários.' });
  if (u.nivel !== 1 && !u.cidade_id) return res.status(403).json({ erro: 'Cidade não definida.' });
  const busca = String(req.query.busca || '').trim().slice(0, 100);
  const digitos = busca.replace(/\D/g, '');
  const { rows } = await db.query(
    `SELECT p.id, p.nome, p.cidade_id, c.nome AS cidade, p.telefone, p.status,
       EXISTS (SELECT 1 FROM usuarios x WHERE x.denominacao_id=p.denominacao_id AND (x.id=p.usuario_id OR x.cpf = NULLIF(regexp_replace(p.cpf, '[^0-9]', '', 'g'), ''))) AS tem_usuario
     FROM pessoas p LEFT JOIN cidades c ON c.id = p.cidade_id
     WHERE p.denominacao_id = $1 AND ($2::bigint IS NULL OR p.cidade_id = $2)
       AND ($3 = '' OR p.nome ILIKE '%' || $3 || '%' OR
         ($4 <> '' AND (regexp_replace(p.cpf, '[^0-9]', '', 'g') LIKE '%' || $4 || '%' OR
         regexp_replace(p.telefone, '[^0-9]', '', 'g') LIKE '%' || $4 || '%')))
     ORDER BY p.nome, p.id LIMIT 100`, [u.denominacao_id, u.nivel === 1 ? null : u.cidade_id, busca, digitos]);
  res.json(rows);
});

router.get('/pessoas-existentes/:id', exigirNivel(1,2,3), async (req, res) => {
  const u = req.usuario;
  if (!podeGerenciar(u) || (u.nivel !== 1 && !u.cidade_id)) return res.status(403).json({ erro: 'Sem permissão.' });
  if (!/^[1-9]\d*$/.test(req.params.id)) return res.status(400).json({ erro: 'Pessoa inválida.' });
  const p = (await db.query(`SELECT id, usuario_id, nome, cpf, telefone, foto, cidade_id, nascimento::text AS nascimento FROM pessoas
     WHERE id = $1 AND denominacao_id = $2 AND ($3::bigint IS NULL OR cidade_id = $3)`,
    [req.params.id, u.denominacao_id, u.nivel === 1 ? null : u.cidade_id])).rows[0];
  if (!p) return res.status(404).json({ erro: 'Pessoa não encontrada.' });
  const cpf = limparCpf(p.cpf);
  if (cpf || p.usuario_id) {
    const existente = (await db.query('SELECT id FROM usuarios WHERE denominacao_id=$2 AND (id=$3 OR (cpf=$1 AND $3::bigint IS NULL))', [cpf||null,u.denominacao_id,p.usuario_id||null])).rows[0];
    if (existente) {
      const alvo = await buscarNoEscopo(req, existente.id);
      return res.json({ tem_usuario: true, usuario_id: alvo ? alvo.id : null });
    }
  }
  res.json(p);
});

// Localiza conta existente sem divulgar dados fora do escopo de gestão.
router.post('/localizar-cpf', exigirNivel(1,2,3), async (req, res) => {
  if (!podeGerenciar(req.usuario)) return res.status(403).json({ erro: 'Sem permissão.' });
  const cpf = limparCpf(req.body.cpf);
  if (!cpf || !cpfValido(cpf)) return res.status(400).json({ erro: 'Informe um CPF válido.' });
  const e = escopo(req.usuario);
  const { rows } = await db.query(
    `SELECT u.id, u.nome, u.email, u.telefone, u.foto, u.nivel, u.cargo_id, u.cidade_id,
            u.ativo, u.fora_do_brasil, u.cpf, u.criado_por, u.nascimento::text AS nascimento
       FROM usuarios u WHERE ${e.sql} AND u.cpf = $${e.params.length + 1}`, [...e.params, cpf]);
  const alvo = rows[0];
  if (!alvo) {
    const existe = (await db.query('SELECT 1 FROM usuarios WHERE cpf = $1 AND denominacao_id=$2', [cpf,req.usuario.denominacao_id])).rowCount;
    return res.json({ encontrado: false, indisponivel: !!existe });
  }
  const { cpf: documento, criado_por, ...dados } = alvo;
  res.json({ encontrado: true, usuario: { ...dados, tem_cpf: true, cpf_mascarado: mascararCpf(documento),
    cpf: req.usuario.nivel === 1 || String(criado_por) === String(req.usuario.id) ? documento : null } });
});

router.post('/', exigirNivel(1,2,3), async (req, res) => {
  if (!podeGerenciar(req.usuario)) return res.status(403).json({ erro: 'Você não tem permissão para cadastrar usuários.' });
  const b = { ...req.body };
  const erro = await validar(req, b);
  if (erro) return res.status(400).json({ erro });
  try {
    const { rows } = await transacao(async c=>{
    const result=await c.query(
      `INSERT INTO usuarios (denominacao_id, nivel, nome, email, cpf, fora_do_brasil, senha_hash, trocar_senha,
                             telefone, foto, cidade_id, cargo_id, criado_por, nascimento)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14) RETURNING id`,
      [req.usuario.denominacao_id, Number(b.nivel), b.nome, b.email, b.cpf, b.fora_do_brasil,
       await bcrypt.hash(String(b.senha), 10), Number(b.nivel) >= 2,
       b.telefone || null, b.foto || null, b.cidade_id || null, b.cargo_id || null, req.usuario.id, b.nascimento || null]);
    if(b.pessoa_id!=null){
      const p=(await c.query('SELECT id,cpf,usuario_id FROM pessoas WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 FOR UPDATE',[b.pessoa_id,req.usuario.denominacao_id,b.cidade_id])).rows[0];
      if(!p||p.usuario_id||limparCpf(p.cpf)&&limparCpf(p.cpf)!==b.cpf)throw falha(409,'Cadastro de pessoa indisponível para vincular.');
      await c.query('UPDATE pessoas SET usuario_id=$1 WHERE id=$2',[result.rows[0].id,p.id]);
    }
    if(b.cidade_id)await pessoaDaConta(c,result.rows[0].id,req.usuario.denominacao_id,b.cidade_id,req.usuario.id,true);
    return result;
    });
    res.status(201).json(rows[0]);
  } catch (e) { return duplicado(e, res); }
});

async function buscarNoEscopo(req, id) {
  const u=req.usuario;
  const e = escopo(u);
  const { rows } = await db.query(`SELECT * FROM usuarios u WHERE ${e.sql} AND u.id = $${e.params.length + 1}`, [...e.params, id]);
  return rows[0];
}

async function ajustarNivel(c,eu,alvo,novo,cargo){
 if(novo===alvo.nivel)return;
 if(String(alvo.id)===String(eu.id)||eu.nivel>1&&(alvo.nivel<=eu.nivel||novo<=eu.nivel)||novo<1||novo>5)throw falha(403,'Mudança de nível fora da sua área de gestão.');
 if(novo===5&&(await c.query("SELECT 1 FROM turmas WHERE (professor_id=$1 OR co_professor_id=$1) AND status NOT IN ('CONCLUIDA','CANCELADA') LIMIT 1",[alvo.id])).rowCount)throw falha(409,'Transfira as turmas abertas antes de mudar para aluno.');
 if(alvo.nivel===4||novo===4)await c.query('INSERT INTO professores_cadastro(usuario_id) VALUES($1) ON CONFLICT DO NOTHING',[alvo.id]);
 await c.query('DELETE FROM usuario_permissoes WHERE usuario_id=$1',[alvo.id]);
 await c.query('UPDATE usuarios SET sessao_versao=sessao_versao+1 WHERE id=$1',[alvo.id]);
 await c.query('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE gestor_id=$1 AND encerrado_em IS NULL',[alvo.id]);
 await c.query('INSERT INTO ide_usuario_nivel_auditoria(denominacao_id,ator_id,usuario_id,nivel_anterior,nivel_novo,cargo_id) VALUES($1,$2,$3,$4,$5,$6)',[eu.denominacao_id,eu.delegacao?.presidente_id||eu.id,alvo.id,alvo.nivel,novo,cargo||null]);
}
// Cadastro unificado: pessoa sem nível continua sem login até o gestor atribuir o acesso.
function escopoPessoaAcesso(u){
 if(u.nivel===1)return {sql:'p.denominacao_id=$1',params:[u.denominacao_id]};
 if(u.nivel<=3)return {sql:'p.denominacao_id=$1 AND p.cidade_id=$2',params:[u.denominacao_id,u.cidade_id]};
 return {sql:`p.denominacao_id=$1 AND p.cidade_id=$2 AND (p.criado_por=$3 OR p.responsavel_id=$3 OR EXISTS(SELECT 1 FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.pessoa_id=p.id AND t.denominacao_id=$1 AND t.cidade_id=$2 AND (t.professor_id=$3 OR t.co_professor_id=$3)))`,params:[u.denominacao_id,u.cidade_id,u.id]};
}
router.get('/pessoas-sem-nivel',async(req,res)=>{
 const eu=req.usuario;if(!podeGerenciar(eu))throw falha(403,'Sem permissão.');
 const e=escopoPessoaAcesso(eu);
 res.json((await db.query(`SELECT p.id,p.nome,p.status,p.telefone,p.email,p.foto,p.cpf,p.nascimento::text AS nascimento,p.bairro,p.endereco,p.numero,c.nome AS cidade,c.estado,c.pais
 FROM pessoas p JOIN cidades c ON c.id=p.cidade_id WHERE ${e.sql} AND p.usuario_id IS NULL
 AND NOT EXISTS(SELECT 1 FROM usuarios x WHERE x.denominacao_id=p.denominacao_id AND (x.cpf IS NOT NULL AND x.cpf=regexp_replace(p.cpf,'[^0-9]','','g') OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=p.id AND i.usuario_aluno_id=x.id)))
 ORDER BY p.nome,p.id`,e.params)).rows);
});
router.get('/pessoas/:id/acesso',async(req,res)=>{
 const eu=req.usuario;if(!podeGerenciar(eu))throw falha(403,'Sem permissão.');
 const e=escopoPessoaAcesso(eu),a=escopo(eu,'x');
 const p=(await db.query(`SELECT p.id,p.nome,p.status,p.telefone,p.email,COALESCE(p.usuario_id,(SELECT x.id FROM usuarios x WHERE x.denominacao_id=p.denominacao_id AND x.cpf=NULLIF(regexp_replace(p.cpf,'[^0-9]','','g'),'') LIMIT 1)) AS usuario_id,c.nome AS cidade,p.cidade_id
 FROM pessoas p JOIN cidades c ON c.id=p.cidade_id WHERE ${e.sql} AND p.id=$${e.params.length+1}`,[...e.params,req.params.id])).rows[0];
 if(!p)throw falha(404,'Pessoa indisponível.');
 const row=(await db.query(`SELECT x.id,x.nivel,x.cargo_id,x.ativo FROM usuarios x WHERE ${a.sql} AND x.id=$${a.params.length+1}`,[...a.params,p.usuario_id])).rows[0];
 if(p.usuario_id&&!row)return res.json({...p,usuario_id:null,tem_usuario:true,gerenciavel:false});
 res.json({...p,tem_usuario:!!row,gerenciavel:true,...(row?{usuario_id:row.id,nivel:row.nivel,cargo_id:row.cargo_id,ativo:row.ativo}:{})});
});
router.post('/pessoas/:id/acesso',async(req,res)=>{
 const eu=req.usuario,novo=Number(req.body.nivel),cargo=req.body.cargo_id||null;
 if(!podeGerenciar(eu)||!Number.isInteger(novo)||novo<1||novo>5||eu.nivel>1&&novo<=eu.nivel||novo===5&&cargo)throw falha(403,'Escolha um nível permitido à sua gestão.');
 try{
 const result=await transacao(async c=>{
   await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[eu.denominacao_id]);
   const e=escopoPessoaAcesso(eu);
   const p=(await c.query(`SELECT p.* FROM pessoas p WHERE ${e.sql} AND p.id=$${e.params.length+1} FOR UPDATE OF p`,[...e.params,req.params.id])).rows[0];
   if(!p)throw falha(404,'Pessoa indisponível.');
   if(cargo&&!(await c.query('SELECT 1 FROM cargos WHERE id=$1 AND denominacao_id=$2 AND nivel=$3 AND ativo AND (cidade_id IS NULL OR cidade_id=$4)',[cargo,eu.denominacao_id,novo,p.cidade_id])).rowCount)throw falha(400,'Cargo incompatível.');
   const atual=await contaDaPessoa(c,p,eu.id);
   if(atual){
     const a=escopo(eu,'x');
     if(!(await c.query(`SELECT 1 FROM usuarios x WHERE ${a.sql} AND x.id=$${a.params.length+1}`,[...a.params,atual.id])).rowCount)throw falha(403,'A conta existente está fora da sua gestão.');
     await ajustarNivel(c,eu,atual,novo,cargo);
     await c.query('UPDATE usuarios SET nivel=$2,cargo_id=$3 WHERE id=$1',[atual.id,novo,cargo]);
     return {ok:true,usuario_id:atual.id,nivel:novo,novo_acesso:false,ativo:atual.ativo};
   }
   const cpf=limparCpf(p.cpf)||null,email=String(p.email||'').trim().toLowerCase()||null,senha=req.body.senha;
   if(cpf&&!cpfValido(cpf))throw falha(400,'Corrija o CPF da pessoa antes de liberar acesso.');
   if(!cpf&&!email)throw falha(400,'Informe CPF válido ou e-mail no cadastro da pessoa.');
   if(email&&!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email))throw falha(400,'Corrija o e-mail da pessoa.');
   if(typeof senha!=='string'||senha.length<6||Buffer.byteLength(senha)>72)throw falha(400,'Informe uma senha provisória de 6 a 72 bytes.');
   const u=(await c.query(`INSERT INTO usuarios(denominacao_id,cidade_id,nivel,nome,cpf,email,telefone,foto,nascimento,senha_hash,trocar_senha,ativo,cargo_id,criado_por)
   VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,TRUE,TRUE,$11,$12) RETURNING id`,[eu.denominacao_id,p.cidade_id,novo,p.nome,cpf,email,p.telefone,p.foto,p.nascimento,await bcrypt.hash(senha,10),cargo,eu.id])).rows[0];
   await c.query('UPDATE pessoas SET usuario_id=$1 WHERE id=$2',[u.id,p.id]);
   await c.query('UPDATE inscricoes_turma SET usuario_aluno_id=$1 WHERE pessoa_id=$2 AND usuario_aluno_id IS NULL',[u.id,p.id]);
   if(novo===4)await c.query('INSERT INTO professores_cadastro(usuario_id) VALUES($1) ON CONFLICT DO NOTHING',[u.id]);
   return {ok:true,usuario_id:u.id,nivel:novo,novo_acesso:true,ativo:true};
 });
 res.status(result.novo_acesso?201:200).json(result);
 }catch(e){return duplicado(e,res);}
});
router.put('/:id', async (req, res) => {
  if (!podeGerenciar(req.usuario)) return res.status(403).json({ erro: 'Você não tem permissão para alterar usuários.' });
  const alvo = await buscarNoEscopo(req, req.params.id);
  if (!alvo) return res.status(404).json({ erro: 'Usuário não encontrado.' });
  const b = { ...req.body };
  if(Number(b.nivel)===5&&b.cargo_id!=null)return res.status(400).json({erro:'Aluno não possui cargo administrativo.'});
  const erro = await validar(req, b, alvo);
  if (erro) return res.status(400).json({ erro });
  if (String(alvo.id) === String(req.usuario.id) && (Number(b.nivel) !== alvo.nivel || b.ativo===false)) {
    return res.status(400).json({ erro: 'Você não pode mudar seu nível nem desativar sua própria conta.' });
  }
  try {
    await transacao(async c=>{
    const current=(await c.query('SELECT * FROM usuarios WHERE id=$1 AND denominacao_id=$2 FOR UPDATE',[alvo.id,req.usuario.denominacao_id])).rows[0];
    if(!current||current.nivel!==alvo.nivel||String(current.cidade_id)!==String(alvo.cidade_id))throw falha(409,'A conta foi alterada. Atualize a tela.');
    await ajustarNivel(c,req.usuario,alvo,Number(b.nivel),b.cargo_id);
    await c.query(
      `UPDATE usuarios SET nivel = $1, nome = $2, email = $3, cpf = $4, fora_do_brasil = $5, telefone = $6, foto = $7,
              cidade_id = $8, cargo_id = $9, ativo = $10, nascimento = CASE WHEN $12::boolean THEN $13::date ELSE nascimento END WHERE id = $11`,
      [Number(b.nivel), b.nome, b.email, b.cpf, b.fora_do_brasil, b.telefone || null, b.foto || null,
       b.cidade_id || null, b.cargo_id || null, b.ativo !== false, alvo.id, b.nascimento !== undefined, b.nascimento || null]);
    if (b.senha) {
      // Nova senha dada por outra pessoa é provisória: no próximo acesso, troca obrigatória (níveis 2 a 4)
      const provisoria = String(alvo.id) !== String(req.usuario.id) && Number(b.nivel) >= 2;
      await c.query('UPDATE usuarios SET senha_hash = $1, trocar_senha = $2, tentativas_login = 0, bloqueado_ate = NULL WHERE id = $3',
        [await bcrypt.hash(String(b.senha), 10), provisoria, alvo.id]);
    }
    if(b.cidade_id){
      const v=await pessoaDaConta(c,alvo.id,req.usuario.denominacao_id,b.cidade_id,req.usuario.id,false);
      if(v.p){
        const campos=['nome','email','telefone','cpf','foto','nascimento'].filter(k=>b[k]!==undefined&&String(b[k]??'')!==String(alvo[k]??''));
        if(campos.length)await c.query('UPDATE pessoas SET '+campos.map((k,i)=>k+'=$'+(i+2)).join(',')+' WHERE id=$1',[v.p.id,...campos.map(k=>b[k]||null)]);
      }
    }
    });
    res.json({ ok: true });
  } catch (e) { return duplicado(e, res); }
});

// A inativação reversível permanece separada da exclusão definitiva.
router.post('/:id/exclusao/previa', async (req,res)=>{
  if(!podeGerenciar(req.usuario))return res.status(403).json({erro:'Sem permissão para excluir usuários.'});
  res.json(await exclusao.previa(req.usuario,req.params.id));
});
router.post('/:id/exclusao/executar', async (req,res)=>{
  if(!podeGerenciar(req.usuario))return res.status(403).json({erro:'Sem permissão para excluir usuários.'});
  res.json(await exclusao.executar(req.usuario,req.params.id,req.body));
});

router.delete('/:id', async (req, res) => {
  if (!podeGerenciar(req.usuario)) return res.status(403).json({ erro: 'Você não tem permissão para excluir usuários.' });
  if (String(req.params.id) === String(req.usuario.id)) return res.status(400).json({ erro: 'Você não pode excluir o seu próprio usuário.' });
  const alvo = await buscarNoEscopo(req, req.params.id);
  if (!alvo) return res.status(404).json({ erro: 'Usuário não encontrado.' });
  if(req.usuario.nivel===4&&(await db.query('SELECT 1 FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.usuario_aluno_id=$1 AND t.professor_id<>$2 AND t.co_professor_id IS DISTINCT FROM $2 LIMIT 1',[alvo.id,req.usuario.id])).rowCount)return res.status(409).json({erro:'Este aluno também está vinculado a outro professor. Solicite ao coordenador.'});
  // Inativar em vez de apagar vínculos de aulas, autoria e acompanhamento.
  await db.query('UPDATE usuarios SET ativo=FALSE WHERE id = $1', [alvo.id]);
  res.json({ ok: true });
});

// ---- Permissões individuais (marcar quem tem acesso ou não)
router.get('/:id/permissoes', async (req, res) => {
  if (!podeGerenciar(req.usuario)) return res.status(403).json({ erro: 'Sem permissão.' });
  const alvo = await buscarNoEscopo(req, req.params.id);
  if (!alvo) return res.status(404).json({ erro: 'Usuário não encontrado.' });
  if(alvo.nivel===5)return res.status(400).json({erro:'Aluno não possui permissões administrativas.'});
  const { rows } = await db.query(
    `SELECT p.codigo, p.modulo, p.descricao,
            (${SQL_DO_CARGO} OR p.codigo = ANY($3::text[])) AS padrao, up.permitido AS individual,
            COALESCE(up.permitido, ${SQL_DO_CARGO} OR p.codigo = ANY($3::text[])) AS efetivo
       FROM permissoes p ${JOIN_DO_CARGO}
       LEFT JOIN usuario_permissoes up ON up.codigo = p.codigo AND up.usuario_id = $1
      ORDER BY p.ordem`, [alvo.id, alvo.cargo_id, BASE_POR_NIVEL[alvo.nivel] || [], alvo.cidade_id]);
  res.json({ nivel: alvo.nivel, acesso_total: alvo.nivel === 1, permissoes: rows });
});

router.put('/:id/permissoes', async (req, res) => {
  if (!podeGerenciar(req.usuario)) return res.status(403).json({ erro: 'Você não tem permissão para alterar acessos.' });
  if (String(req.params.id) === String(req.usuario.id)) return res.status(400).json({ erro: 'Você não pode alterar seus próprios acessos.' });
  if (!Array.isArray(req.body.permissoes)) return res.status(400).json({ erro: 'Informe a lista de permissões.' });
  const alvo = await buscarNoEscopo(req, req.params.id);
  if (!alvo) return res.status(404).json({ erro: 'Usuário não encontrado.' });
  if(alvo.nivel===5)return res.status(400).json({erro:'Aluno não possui permissões administrativas.'});
  if (alvo.nivel === 1) return res.status(400).json({ erro: 'O Nível 1 tem acesso total.' });
  const lista = req.body.permissoes;
  const codigos=new Set((await db.query('SELECT codigo FROM permissoes')).rows.map(p=>p.codigo));
  if(lista.length>codigos.size||lista.some(p=>!p||!codigos.has(p.codigo)||![true,false,null].includes(p.individual))||new Set(lista.map(p=>p.codigo)).size!==lista.length)return res.status(400).json({erro:'Lista de permissões inválida.'});
  const c = await db.connect();
  try {
    await c.query('BEGIN');
    await c.query('DELETE FROM usuario_permissoes WHERE usuario_id = $1', [alvo.id]);
    for (const p of lista) {
      if (p.individual === true || p.individual === false) {
        await c.query('INSERT INTO usuario_permissoes (usuario_id, codigo, permitido) VALUES ($1,$2,$3)', [alvo.id, p.codigo, p.individual]);
      }
    }
    await c.query('COMMIT');
  } catch (e) { await c.query('ROLLBACK'); throw e; } finally { c.release(); }
  res.json({ ok: true });
});

module.exports = router;
