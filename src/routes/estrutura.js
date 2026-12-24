// Denominação, cidades e congregações — uma tela só no Nível 1
const router = require('express').Router();
const db = require('../db');
const { autenticar, exigirNivel, exigir } = require('../auth');

router.use(autenticar, exigirNivel(1, 2, 3, 4));

const d = (req) => req.usuario.denominacao_id;

// ---- Denominação
router.get('/denominacao', async (req, res) => {
  const { rows } = await db.query(
    `SELECT d.id, d.nome, d.logo, p.nome AS plano, p.max_congregacoes
       FROM denominacoes d LEFT JOIN planos p ON p.id = d.plano_id WHERE d.id = $1`, [d(req)]);
  res.json(rows[0]);
});

router.put('/denominacao', exigirNivel(1), async (req, res) => {
  const { nome, logo } = req.body;
  if (!nome) return res.status(400).json({ erro: 'Informe o nome da denominação.' });
  await db.query('UPDATE denominacoes SET nome = $1, logo = $2 WHERE id = $3', [nome, logo || null, d(req)]);
  res.json({ ok: true });
});

// ---- Árvore: cidades com suas congregações
router.get('/cidades', async (req, res) => {
  const u = req.usuario;
  const filtroCidade = u.nivel === 1 ? null : u.cidade_id;
  const cidades = (await db.query(
    `SELECT c.*, r.nome AS responsavel_nome, gc.estado_id AS geo_estado_id, ge.pais AS geo_pais
       FROM cidades c LEFT JOIN usuarios r ON r.id = c.responsavel_id
       LEFT JOIN geo_cidades gc ON gc.id = c.geo_cidade_id
       LEFT JOIN geo_estados ge ON ge.id = gc.estado_id
      WHERE c.denominacao_id = $1 AND ($2::bigint IS NULL OR c.id = $2)
      ORDER BY c.is_sede DESC, c.pais, c.estado, c.nome`, [d(req), filtroCidade])).rows;
  const congs = (await db.query(
    `SELECT g.*, r.nome AS responsavel_nome, di.nome AS dirigente_nome,
            (SELECT COUNT(*) FROM pessoas p WHERE p.congregacao_id = g.id)::int AS pessoas
       FROM congregacoes g
       LEFT JOIN usuarios r ON r.id = g.responsavel_id
       LEFT JOIN usuarios di ON di.id = g.dirigente_id
      WHERE g.denominacao_id = $1 AND ($2::bigint IS NULL OR g.cidade_id = $2)
      ORDER BY g.is_sede DESC, g.nome`, [d(req), filtroCidade])).rows;
  // O Pastor Presidente responde pela igreja sede
  const presidente = (await db.query(
    'SELECT nome FROM usuarios WHERE denominacao_id = $1 AND nivel = 1 ORDER BY id LIMIT 1', [d(req)])).rows[0];
  for (const c of cidades) {
    c.congregacoes = congs.filter(g => String(g.cidade_id) === String(c.id)).map(g => {
      const sedeCentral = c.is_sede && g.is_sede;
      const herdado = c.responsavel_todas && c.responsavel_id ? c.responsavel_nome : null;
      return {
        ...g,
        responsavel_efetivo: g.responsavel_nome || herdado || (sedeCentral ? presidente?.nome : null),
        // sem responsável próprio e a cidade não cobre todas → fica laranja (aguardando)
        aguardando: !g.responsavel_id && !herdado && !sedeCentral
      };
    });
  }
  res.json(cidades);
});

// Cidade escolhida na base geográfica → preenche cidade, estado e país sem digitação
async function resolverGeo(b) {
  if (!b.geo_cidade_id) return b;
  const g = (await db.query(
    `SELECT gc.id, gc.nome, ge.codigo AS uf, ge.nome AS estado, gp.codigo AS pais_cod, gp.nome AS pais
       FROM geo_cidades gc JOIN geo_estados ge ON ge.id = gc.estado_id JOIN geo_paises gp ON gp.codigo = ge.pais
      WHERE gc.id = $1`, [b.geo_cidade_id])).rows[0];
  if (!g) throw Object.assign(new Error('Cidade não encontrada na lista.'), { status: 400 });
  return { ...b, geo_cidade_id: g.id, nome: g.nome, estado: g.pais_cod === 'BR' ? g.uf : g.estado, pais: g.pais };
}

// Na cidade sede, o Pastor Presidente é o pastor local quando ninguém mais foi escolhido
async function responsavelDaCidade(req, responsavelId, isSede) {
  const resp = await validarResponsavel(req, responsavelId);
  if (resp || !isSede) return resp;
  if (req.usuario.nivel === 1) return req.usuario.id;
  return (await db.query('SELECT id FROM usuarios WHERE denominacao_id = $1 AND nivel = 1 ORDER BY id LIMIT 1', [d(req)])).rows[0]?.id || null;
}

// Diretório mínimo de nomes para vincular responsáveis, separado da gestão de contas.
// Não retorna CPF, e-mail, telefone, senha ou permissões.
router.get('/responsaveis',exigirNivel(1,2),async(req,res)=>{
  const u=req.usuario;
  const {rows}=await db.query(
    'SELECT id,nome,nivel,cidade_id,ativo FROM usuarios WHERE denominacao_id=$1 AND ativo AND nivel BETWEEN 1 AND 4 AND ($2::bigint IS NULL OR cidade_id=$2) ORDER BY nome',
    [u.denominacao_id,u.nivel===1?null:u.cidade_id]);
  res.json(rows);
});

async function validarResponsavel(req, usuarioId) {
  if (!usuarioId) return null;
  const { rowCount } = await db.query('SELECT 1 FROM usuarios WHERE id = $1 AND denominacao_id = $2 AND ativo AND nivel BETWEEN 1 AND 4 AND ($3::bigint IS NULL OR cidade_id=$3)', [usuarioId, d(req), req.usuario.nivel===1?null:req.usuario.cidade_id]);
  if (!rowCount) throw Object.assign(new Error('Responsável inválido.'), { status: 400 });
  return usuarioId;
}

router.post('/cidades', exigirNivel(1), async (req, res) => {
  const { pais, estado, nome, is_sede, responsavel_id, responsavel_todas, geo_cidade_id } = await resolverGeo(req.body);
  if (!estado || !nome) return res.status(400).json({ erro: 'Escolha o estado e a cidade.' });
  const resp = await responsavelDaCidade(req, responsavel_id, is_sede);
  const c = await db.connect();
  try {
    await c.query('BEGIN');
    if (is_sede) await c.query('UPDATE cidades SET is_sede = FALSE WHERE denominacao_id = $1', [d(req)]);
    const { rows } = await c.query(
      `INSERT INTO cidades (denominacao_id, pais, estado, nome, is_sede, responsavel_id, responsavel_todas, geo_cidade_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING *`,
      [d(req), pais || 'Brasil', estado, nome, !!is_sede, resp, !!responsavel_todas, geo_cidade_id || null]);
    // o Pastor Local passa a atuar nesta cidade
    if (resp) await c.query('UPDATE usuarios SET cidade_id = $1 WHERE id = $2 AND nivel = 2', [rows[0].id, resp]);
    // a cidade sede é a cidade do Nível 1
    if (is_sede) await c.query('UPDATE usuarios SET cidade_id = $1 WHERE denominacao_id = $2 AND nivel = 1 AND cidade_id IS NULL', [rows[0].id, d(req)]);
    await c.query('COMMIT');
    res.status(201).json(rows[0]);
  } catch (e) { await c.query('ROLLBACK'); throw e; } finally { c.release(); }
});

router.put('/cidades/:id', exigirNivel(1), async (req, res) => {
  const { pais, estado, nome, is_sede, responsavel_id, responsavel_todas, geo_cidade_id } = await resolverGeo(req.body);
  if (!estado || !nome) return res.status(400).json({ erro: 'Escolha o estado e a cidade.' });
  const resp = await responsavelDaCidade(req, responsavel_id, is_sede);
  const c = await db.connect();
  try {
    await c.query('BEGIN');
    if (is_sede) await c.query('UPDATE cidades SET is_sede = FALSE WHERE denominacao_id = $1 AND id <> $2', [d(req), req.params.id]);
    const { rows } = await c.query(
      `UPDATE cidades SET pais = $1, estado = $2, nome = $3, is_sede = $4, responsavel_id = $5, responsavel_todas = $6,
              geo_cidade_id = $9
        WHERE id = $7 AND denominacao_id = $8 RETURNING *`,
      [pais || 'Brasil', estado, nome, !!is_sede, resp, !!responsavel_todas, req.params.id, d(req), geo_cidade_id || null]);
    if (!rows[0]) { await c.query('ROLLBACK'); return res.status(404).json({ erro: 'Cidade não encontrada.' }); }
    if (resp) await c.query('UPDATE usuarios SET cidade_id = $1 WHERE id = $2 AND nivel = 2', [rows[0].id, resp]);
    await c.query('COMMIT');
    res.json(rows[0]);
  } catch (e) { await c.query('ROLLBACK'); throw e; } finally { c.release(); }
});

router.delete('/cidades/:id', exigirNivel(1), async (req,res)=>{
  const cidade=(await db.query('SELECT id,is_sede FROM cidades WHERE id=$1 AND denominacao_id=$2',[req.params.id,d(req)])).rows[0];
  if(!cidade)return res.status(404).json({erro:'Cidade não encontrada.'});
  if(cidade.is_sede)return res.status(409).json({erro:'Defina outra cidade sede antes de excluir esta.'});
  const usado=(await db.query(`SELECT EXISTS(SELECT 1 FROM pessoas WHERE cidade_id=$1)
    OR EXISTS(SELECT 1 FROM congregacoes WHERE cidade_id=$1)
    OR EXISTS(SELECT 1 FROM usuarios WHERE cidade_id=$1)
    OR EXISTS(SELECT 1 FROM campanhas WHERE cidade_id=$1)
    OR EXISTS(SELECT 1 FROM turmas WHERE cidade_id=$1)
    OR EXISTS(SELECT 1 FROM curriculos WHERE cidade_id=$1) AS usado`,[cidade.id])).rows[0].usado;
  if(usado)return res.status(409).json({erro:'Cidade com cadastros vinculados. Preserve os registros e revise os vínculos antes de excluir.'});
  await db.query('DELETE FROM cidades WHERE id=$1 AND denominacao_id=$2',[cidade.id,d(req)]);
  res.json({ok:true});
});

// ---- Congregações
function erroCong(status,message){return Object.assign(new Error(message),{status});}
function dadosCong(b){
  const nome=String(b.nome||'').trim(),endereco=String(b.endereco||'').trim(),bairro=String(b.bairro||'').trim();
  if(!nome||nome.length>160||endereco.length>200||bairro.length>100)throw erroCong(400,'Informe o nome (até 160 caracteres) e revise o endereço e bairro.');
  if(!/^[1-9][0-9]*$/.test(String(b.cidade_id||'')))throw erroCong(400,'Informe uma cidade válida.');
  return {cidade_id:b.cidade_id,nome,endereco:endereco||null,bairro:bairro||null,is_sede:b.is_sede===true,responsavel_id:b.responsavel_id||null};
}
async function transacaoCong(req,fn){
  const c=await db.connect();
  try{
    await c.query('BEGIN');
    await c.query('SELECT id FROM denominacoes WHERE id=$1 FOR UPDATE',[d(req)]);
    const result=await fn(c);await c.query('COMMIT');return result;
  }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
async function validarCong(c,req,b,local){
  const cid=(await c.query('SELECT id FROM cidades WHERE id=$1 AND denominacao_id=$2',[b.cidade_id,d(req)])).rows[0];
  if(!cid)throw erroCong(400,'Cidade inválida.');
  if(b.responsavel_id){
    const ok=await c.query('SELECT 1 FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND ativo AND nivel BETWEEN 1 AND 4 AND ($3::bigint IS NULL OR cidade_id=$3)',[b.responsavel_id,d(req),local?b.cidade_id:null]);
    if(!ok.rowCount)throw erroCong(400,'Responsável inválido ou fora da cidade.');
  }
  const duplicada=await c.query('SELECT 1 FROM congregacoes WHERE denominacao_id=$1 AND cidade_id=$2 AND lower(btrim(nome))=lower(btrim($3))',[d(req),b.cidade_id,b.nome]);
  if(duplicada.rowCount)throw erroCong(409,'Já existe uma congregação com este nome nesta cidade.');
}
async function inserirCong(c,req,b){
  const lim=(await c.query(`SELECT p.max_congregacoes,(SELECT COUNT(*) FROM congregacoes WHERE denominacao_id=$1)::int AS total FROM denominacoes d LEFT JOIN planos p ON p.id=d.plano_id WHERE d.id=$1`,[d(req)])).rows[0];
  if(lim.max_congregacoes && lim.total>=lim.max_congregacoes)throw erroCong(402,`Seu plano permite até ${lim.max_congregacoes} congregações. Fale com o suporte para mudar de plano.`);
  return (await c.query(`INSERT INTO congregacoes(denominacao_id,cidade_id,nome,endereco,bairro,is_sede,responsavel_id) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING *`,[d(req),b.cidade_id,b.nome,b.endereco,b.bairro,b.is_sede,b.responsavel_id])).rows[0];
}
router.post('/congregacoes',exigirNivel(1,2),async(req,res)=>{
  const u=req.usuario,b=dadosCong(req.body);
  if(u.nivel===2&&(String(b.cidade_id)!==String(u.cidade_id)||b.is_sede||u.delegacao))throw erroCong(403,'Solicite somente congregações comuns da sua cidade no seu próprio acesso.');
  const row=await transacaoCong(req,async c=>{
    await validarCong(c,req,b,u.nivel===2);
    if(u.nivel===1)return inserirCong(c,req,b);
    const existe=await c.query("SELECT 1 FROM ide_congregacao_solicitacoes WHERE denominacao_id=$1 AND cidade_id=$2 AND lower(btrim(nome))=lower(btrim($3)) AND estado='PENDENTE'",[d(req),b.cidade_id,b.nome]);
    if(existe.rowCount)throw erroCong(409,'Já existe uma solicitação pendente para esta congregação.');
    return (await c.query(`INSERT INTO ide_congregacao_solicitacoes(denominacao_id,cidade_id,pastor_id,nome,endereco,bairro,responsavel_id) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING *`,[d(req),b.cidade_id,u.id,b.nome,b.endereco,b.bairro,b.responsavel_id])).rows[0];
  });
  res.status(u.nivel===1?201:202).json(row);
});
router.get('/solicitacoes-congregacoes',exigirNivel(1,2),async(req,res)=>{
  const u=req.usuario;
  const {rows}=await db.query(`SELECT s.*,c.nome AS cidade,p.nome AS pastor,r.nome AS responsavel_nome
    FROM ide_congregacao_solicitacoes s JOIN cidades c ON c.id=s.cidade_id AND c.denominacao_id=s.denominacao_id
    JOIN usuarios p ON p.id=s.pastor_id LEFT JOIN usuarios r ON r.id=s.responsavel_id
    WHERE s.denominacao_id=$1 AND ($2=1 OR (s.cidade_id=$3 AND s.pastor_id=$4))
    ORDER BY (s.estado='PENDENTE') DESC,s.criado_em DESC`,[d(req),u.nivel,u.cidade_id,u.id]);
  res.json(rows);
});
router.get('/solicitacoes-congregacoes/pendencias',exigirNivel(1,2),async(req,res)=>{
  const u=req.usuario;
  const {rows}=await db.query(`SELECT count(*)::int AS pendentes FROM ide_congregacao_solicitacoes
    WHERE denominacao_id=$1 AND (($2=1 AND estado='PENDENTE') OR ($2=2 AND cidade_id=$3 AND pastor_id=$4 AND estado IN ('APROVADA','RECUSADA') AND ciente_em IS NULL))`,[d(req),u.nivel,u.cidade_id,u.id]);
  res.json(rows[0]);
});
router.put('/solicitacoes-congregacoes/:id',exigirNivel(1,2),async(req,res)=>{
  const u=req.usuario,acao=req.body.acao;
  if(u.delegacao)throw erroCong(403,'Use seu próprio acesso para esta decisão.');
  if(!/^[1-9][0-9]*$/.test(req.params.id))throw erroCong(400,'Solicitação inválida.');
  const row=await transacaoCong(req,async c=>{
    const s=(await c.query('SELECT * FROM ide_congregacao_solicitacoes WHERE id=$1 AND denominacao_id=$2 FOR UPDATE',[req.params.id,d(req)])).rows[0];
    if(!s||(u.nivel===2&&(String(s.cidade_id)!==String(u.cidade_id)||String(s.pastor_id)!==String(u.id))))throw erroCong(404,'Solicitação não encontrada.');
    if(u.nivel===2&&acao==='CIENTE'&&['APROVADA','RECUSADA'].includes(s.estado)){
      return (await c.query('UPDATE ide_congregacao_solicitacoes SET ciente_em=COALESCE(ciente_em,NOW()) WHERE id=$1 RETURNING *',[s.id])).rows[0];
    }
    if(s.estado!=='PENDENTE')throw erroCong(409,'Solicitação já encerrada.');
    if(u.nivel===2&&acao==='CANCELAR')return (await c.query("UPDATE ide_congregacao_solicitacoes SET estado='CANCELADA',decidido_em=NOW() WHERE id=$1 RETURNING *",[s.id])).rows[0];
    if(u.nivel!==1||!['APROVAR','RECUSAR'].includes(acao))throw erroCong(403,'Ação não autorizada.');
    let congregacao=null,motivo=String(req.body.motivo||'').trim().slice(0,500)||null;
    if(acao==='APROVAR'){
      const pastor=await c.query('SELECT 1 FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 AND nivel=2 AND ativo',[s.pastor_id,d(req),s.cidade_id]);
      if(!pastor.rowCount)throw erroCong(409,'O solicitante não está mais ativo nesta cidade.');
      const b={...s,is_sede:false};await validarCong(c,req,b,true);congregacao=await inserirCong(c,req,b);
    }
    return (await c.query('UPDATE ide_congregacao_solicitacoes SET estado=$2,presidente_id=$3,congregacao_id=$4,motivo=$5,decidido_em=NOW() WHERE id=$1 RETURNING *',[s.id,acao==='APROVAR'?'APROVADA':'RECUSADA',u.id,congregacao?.id||null,motivo])).rows[0];
  });
  res.json(row);
});

router.put('/congregacoes/:id', exigirNivel(1, 2), async (req, res) => {
  const u = req.usuario;
  const atual = (await db.query('SELECT * FROM congregacoes WHERE id = $1 AND denominacao_id = $2', [req.params.id, d(req)])).rows[0];
  if (!atual) return res.status(404).json({ erro: 'Congregação não encontrada.' });

  if (u.nivel === 2) {
    // Nível 2 só define o dirigente das congregações da sua cidade
    if (String(atual.cidade_id) !== String(u.cidade_id)) return res.status(403).json({ erro: 'Congregação de outra cidade.' });
    const dir = await validarResponsavel(req, req.body.dirigente_id);
    await db.query('UPDATE congregacoes SET dirigente_id = $1 WHERE id = $2', [dir, atual.id]);
    return res.json({ ok: true });
  }

  const { cidade_id, nome, endereco, bairro, is_sede, responsavel_id, dirigente_id } = req.body;
  const resp = await validarResponsavel(req, responsavel_id);
  const dir = await validarResponsavel(req, dirigente_id);
  const { rows } = await db.query(
    `UPDATE congregacoes SET cidade_id = $1, nome = $2, endereco = $3, bairro = $4, is_sede = $5,
            responsavel_id = $6, dirigente_id = $7 WHERE id = $8 RETURNING *`,
    [cidade_id || atual.cidade_id, nome || atual.nome, endereco || null, bairro || null, !!is_sede, resp, dir, atual.id]);
  res.json(rows[0]);
});

router.delete('/congregacoes/:id', exigirNivel(1), async (req, res) => {
  const g=(await db.query('SELECT id,is_sede FROM congregacoes WHERE id=$1 AND denominacao_id=$2',[req.params.id,d(req)])).rows[0];
  if(!g)return res.status(404).json({erro:'Congregação não encontrada.'});
  if(g.is_sede)return res.status(409).json({erro:'Defina outra congregação sede antes de excluir esta.'});
  const usado=(await db.query(`SELECT EXISTS(SELECT 1 FROM pessoas WHERE congregacao_id=$1)
    OR EXISTS(SELECT 1 FROM turmas WHERE congregacao_id=$1)
    OR EXISTS(SELECT 1 FROM campanha_congregacoes WHERE congregacao_id=$1) AS usado`,[g.id])).rows[0].usado;
  if(usado)return res.status(409).json({erro:'Congregação com pessoas, turmas ou campanhas vinculadas.'});
  await db.query('DELETE FROM congregacoes WHERE id=$1 AND denominacao_id=$2',[g.id,d(req)]);
  res.json({ ok: true });
});

module.exports = router;
