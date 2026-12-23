const router = require('express').Router();
const db = require('../db');
const { autenticar, exigirNivel, pode } = require('../auth');
const { erro, id, texto, data, pessoa, usuarioDaCidade, transacao } = require('../acompanhamento');
router.use(autenticar, exigirNivel(1, 2, 3, 4));

function escopo(u, alias = 'c') {
  return {
    sql: `${alias}.denominacao_id = $1 AND ($2::bigint IS NULL OR ${alias}.cidade_id = $2)
      AND ($3::bigint IS NULL OR ${alias}.criado_por = $3 OR ${alias}.responsavel_id = $3
        OR EXISTS (SELECT 1 FROM campanha_colaboradores cc WHERE cc.campanha_id = ${alias}.id AND cc.usuario_id = $3))`,
    valores: [u.denominacao_id, u.nivel === 1 ? null : u.cidade_id, u.nivel === 4 ? u.id : null]
  };
}
async function campanha(u, campanhaId, client = db) {
  const e = escopo(u);
  const r = (await client.query(`SELECT c.* FROM campanhas c WHERE ${e.sql} AND c.id = $4`,
    [...e.valores, id(campanhaId)])).rows[0];
  if (!r) throw erro(404, 'Campanha não encontrada.');
  return r;
}
function exigirGestao(u, c) {
  if (!pode(u, 'campanhas.gerenciar') || (u.nivel === 4 && c && String(c.criado_por) !== String(u.id)))
    throw erro(403, 'Você não tem permissão para gerenciar esta campanha.');
}
const RESULTADOS = `LEFT JOIN LATERAL (
  SELECT COUNT(*)::int AS alcancadas,
    COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM pessoa_acompanhamentos a WHERE a.pessoa_id = p.id AND a.tipo IN ('CONTATO','VISITA','AULA'))
      OR EXISTS (SELECT 1 FROM visitas v WHERE v.pessoa_id = p.id))::int AS contatadas,
    COUNT(*) FILTER (WHERE p.status IN ('DISCIPULADO','BATIZADO') OR p.etapa_antes_afastar IN ('DISCIPULADO','BATIZADO'))::int AS discipulados,
    COUNT(*) FILTER (WHERE p.status = 'BATIZADO' OR p.data_batismo IS NOT NULL)::int AS batizados,
    COUNT(*) FILTER (WHERE p.responsavel_id IS NULL)::int AS sem_responsavel
  FROM campanha_pessoas cp JOIN pessoas p ON p.id = cp.pessoa_id
  WHERE cp.campanha_id = c.id AND p.denominacao_id = c.denominacao_id AND p.cidade_id = c.cidade_id
    AND ($3::bigint IS NULL OR p.criado_por = $3 OR p.responsavel_id = $3)
) r ON TRUE`;

router.get('/', async (req, res) => {
  const e = escopo(req.usuario);
  const status = req.query.status || null;
  if (status && !['PLANEJADA','EM_ANDAMENTO','CONCLUIDA','CANCELADA'].includes(status)) throw erro(400, 'Situação inválida.');
  const q = texto(req.query.busca, 160, 'Busca');
  const rows = (await db.query(`SELECT c.*, ci.nome AS cidade, u.nome AS responsavel_nome, t.nome AS tipo_nome, r.*,
      (SELECT COUNT(*)::int FROM campanha_colaboradores cc WHERE cc.campanha_id = c.id) AS total_equipe
    FROM campanhas c JOIN cidades ci ON ci.id = c.cidade_id
    LEFT JOIN usuarios u ON u.id = c.responsavel_id LEFT JOIN config_itens t ON t.id = c.tipo_trabalho_id
    ${RESULTADOS} WHERE ${e.sql}
      AND ($4::text IS NULL OR c.status = $4) AND ($5::text IS NULL OR c.nome ILIKE $5)
    ORDER BY c.inicio DESC NULLS LAST, c.id DESC LIMIT 200`,
    [...e.valores, status, q ? '%' + q + '%' : null])).rows;
  res.json({ campanhas: rows, pode_criar: pode(req.usuario, 'campanhas.gerenciar') });
});

// Opções mínimas, sem expor os cadastros e permissões completas dos usuários.
router.get('/opcoes', async (req, res) => {
  const u = req.usuario;
  const cidadeId = u.nivel === 1 ? id(req.query.cidade_id || u.cidade_id, 'Cidade', true) : u.cidade_id;
  const cidades = (await db.query(`SELECT id, nome, pais, estado, prazo_contato_dias FROM cidades
    WHERE denominacao_id = $1 AND ($2::bigint IS NULL OR id = $2) ORDER BY nome`,
    [u.denominacao_id, u.nivel === 1 ? null : u.cidade_id])).rows;
  if (cidadeId && !cidades.some(c => String(c.id) === String(cidadeId))) throw erro(400, 'Cidade inválida.');
  const [equipe, congregacoes, tipos] = await Promise.all([
    db.query(`SELECT id, nome, nivel FROM usuarios WHERE denominacao_id = $1 AND cidade_id = $2
      AND ativo AND nivel BETWEEN 1 AND 4 ORDER BY nome`, [u.denominacao_id, cidadeId]),
    db.query('SELECT id, nome FROM congregacoes WHERE denominacao_id = $1 AND cidade_id = $2 ORDER BY nome', [u.denominacao_id, cidadeId]),
    db.query(`SELECT i.id, i.nome FROM config_itens i WHERE i.denominacao_id = $1
      AND i.tipo = 'TIPO_TRABALHO' AND i.ativo AND (i.cidade_id IS NULL OR i.cidade_id = $2)
      AND NOT EXISTS (SELECT 1 FROM config_desativados d WHERE d.item_id = i.id AND d.cidade_id = $2) ORDER BY i.nome`,
      [u.denominacao_id, cidadeId])
  ]);
  res.json({ cidades, equipe: equipe.rows, congregacoes: congregacoes.rows, tipos: tipos.rows, cidade_id: cidadeId });
});

// Indicadores das campanhas selecionadas, pessoas distintas e contatos posteriores ao vínculo.
router.get('/indicadores',async(req,res)=>{
 const u=req.usuario,e=escopo(u);
 const inicio=data(req.query.inicio,'Início',true),fim=data(req.query.fim,'Fim',true);
 if(fim<inicio||(Date.parse(fim)-Date.parse(inicio))/86400000>366)throw erro(400,'Escolha um período de até 367 dias.');
 const cidade=id(req.query.cidade_id,'Cidade',true),cong=id(req.query.congregacao_id,'Congregação',true);
 const {rows}=await db.query(`WITH selecionadas AS (
 SELECT c.id,c.nome,c.cidade_id,c.denominacao_id,ci.nome AS cidade,c.status,c.inicio,c.fim
 FROM campanhas c JOIN cidades ci ON ci.id=c.cidade_id WHERE ${e.sql}
 AND c.inicio<=$5 AND GREATEST(c.inicio,COALESCE(c.fim,c.inicio))>=$4 AND c.status<>'CANCELADA'
 AND ($6::bigint IS NULL OR c.cidade_id=$6)
 AND ($7::bigint IS NULL OR EXISTS(SELECT 1 FROM campanha_congregacoes g WHERE g.campanha_id=c.id AND g.congregacao_id=$7))
 ), vinculos AS (
 SELECT c.id AS campanha_id,p.id AS pessoa_id,p.cidade_id,p.status,p.etapa_antes_afastar,
 p.data_conversao,p.data_batismo,p.proxima_acao_data,COALESCE(r.ativo,FALSE) AS responsavel_ativo,
 COALESCE(NULLIF(TRIM(p.bairro),''),'Não informado') AS bairro,
 COALESCE(o.nome,'Não informado') AS origem,
 (EXISTS(SELECT 1 FROM visitas v WHERE v.pessoa_id=p.id AND v.data>=(cp.registrado_em AT TIME ZONE 'America/Recife')::date)
 OR EXISTS(SELECT 1 FROM pessoa_acompanhamentos a WHERE a.pessoa_id=p.id AND a.tipo IN ('CONTATO','VISITA','AULA') AND a.data>=(cp.registrado_em AT TIME ZONE 'America/Recife')::date)) AS acompanhado
 FROM selecionadas c JOIN campanha_pessoas cp ON cp.campanha_id=c.id JOIN pessoas p ON p.id=cp.pessoa_id
 LEFT JOIN usuarios r ON r.id=p.responsavel_id AND r.denominacao_id=p.denominacao_id AND r.cidade_id=p.cidade_id
 LEFT JOIN config_itens o ON o.id=p.como_chegou_id AND o.denominacao_id=p.denominacao_id
 WHERE p.denominacao_id=c.denominacao_id AND p.cidade_id=c.cidade_id
 AND ($3::bigint IS NULL OR p.criado_por=$3 OR p.responsavel_id=$3)
 ), unicas AS (
 SELECT pessoa_id,cidade_id,status,etapa_antes_afastar,data_conversao,data_batismo,proxima_acao_data,responsavel_ativo,bairro,origem,BOOL_OR(acompanhado) AS acompanhado
 FROM vinculos GROUP BY pessoa_id,cidade_id,status,etapa_antes_afastar,data_conversao,data_batismo,proxima_acao_data,responsavel_ativo,bairro,origem
 ), resumo AS (
 SELECT COUNT(*)::int AS pessoas_vinculadas,COUNT(*) FILTER(WHERE acompanhado)::int AS acompanhadas,
 COUNT(*) FILTER(WHERE NOT acompanhado)::int AS sem_acompanhamento,
 COUNT(*) FILTER(WHERE NOT responsavel_ativo)::int AS sem_responsavel,
 COUNT(*) FILTER(WHERE status IN ('DISCIPULADO','BATIZADO') OR etapa_antes_afastar IN ('DISCIPULADO','BATIZADO'))::int AS discipulados,
 COUNT(*) FILTER(WHERE data_batismo IS NOT NULL)::int AS batizados,
 COUNT(*) FILTER(WHERE data_conversao BETWEEN $4 AND $5)::int AS conversoes_periodo
 FROM unicas
 ), por_campanha AS (
 SELECT c.id,c.nome,c.cidade,c.status,COUNT(v.pessoa_id)::int AS vinculadas,
 COUNT(v.pessoa_id) FILTER(WHERE v.acompanhado)::int AS acompanhadas,
 COUNT(v.pessoa_id) FILTER(WHERE NOT v.acompanhado)::int AS sem_acompanhamento,
 COUNT(v.pessoa_id) FILTER(WHERE v.data_conversao BETWEEN $4 AND $5)::int AS conversoes_periodo
 FROM selecionadas c LEFT JOIN vinculos v ON v.campanha_id=c.id GROUP BY c.id,c.nome,c.cidade,c.status
 ), bairros AS (
 SELECT bairro,COUNT(*)::int AS pessoas FROM unicas GROUP BY bairro
 ), origens AS (
 SELECT origem,COUNT(*)::int AS pessoas FROM unicas GROUP BY origem
 ), equipe AS (
 SELECT COUNT(DISTINCT cc.usuario_id)::int AS colaboradores FROM selecionadas c JOIN campanha_colaboradores cc ON cc.campanha_id=c.id
 ) SELECT (SELECT row_to_json(r) FROM resumo r) AS resumo,
 (SELECT COUNT(*)::int FROM selecionadas) AS campanhas,
 (SELECT colaboradores FROM equipe) AS colaboradores,
 COALESCE((SELECT json_agg(q) FROM (SELECT * FROM por_campanha ORDER BY vinculadas DESC,nome,id LIMIT 200) q),'[]'::json) AS por_campanha,
 COALESCE((SELECT json_agg(q) FROM (SELECT * FROM bairros ORDER BY pessoas DESC,bairro LIMIT 100) q),'[]'::json) AS bairros,
 COALESCE((SELECT json_agg(q) FROM (SELECT * FROM origens ORDER BY pessoas DESC,origem LIMIT 100) q),'[]'::json) AS origens`,[...e.valores,inicio,fim,cidade,cong]);
 res.json({inicio,fim,...rows[0]});
});

// Visão territorial interna: somente agregados, sem endereços ou coordenadas individuais.
router.get('/territorio',async(req,res)=>{
 const u=req.usuario,e=escopo(u);
 if(u.nivel>3)throw erro(403,'Visão territorial reservada à gestão.');
 const inicio=data(req.query.inicio,'Início',true),fim=data(req.query.fim,'Fim',true);
 if(fim<inicio||(Date.parse(fim)-Date.parse(inicio))/86400000>366)throw erro(400,'Escolha um período de até 367 dias.');
 const cidade=id(req.query.cidade_id,'Cidade',true);
 if(cidade&&u.nivel!==1&&String(cidade)!==String(u.cidade_id))throw erro(403,'Cidade fora da área de acesso.');
 const {rows}=await db.query(`WITH cidades_base AS (
 SELECT c.id,c.nome,c.estado,c.pais FROM cidades c WHERE c.denominacao_id=$1 AND ($2::bigint IS NULL OR c.id=$2) AND ($6::bigint IS NULL OR c.id=$6)
 ), pessoas_base AS (
 SELECT p.id,p.cidade_id,COALESCE(NULLIF(TRIM(p.bairro),''),'Não informado') AS bairro,p.status,p.data_conversao,
 p.proxima_acao_data,COALESCE(r.ativo,FALSE) AS responsavel_ativo
 FROM pessoas p JOIN cidades_base c ON c.id=p.cidade_id
 LEFT JOIN usuarios r ON r.id=p.responsavel_id AND r.denominacao_id=p.denominacao_id AND r.cidade_id=p.cidade_id
 WHERE p.denominacao_id=$1
 ), campanhas_base AS (
 SELECT c.id,c.cidade_id FROM campanhas c JOIN cidades_base b ON b.id=c.cidade_id
 WHERE ${e.sql} AND c.inicio<=$5 AND GREATEST(c.inicio,COALESCE(c.fim,c.inicio))>=$4 AND c.status<>'CANCELADA'
 ), pessoas_cidade AS (
 SELECT cidade_id,COUNT(*)::int AS pessoas,
 COUNT(*) FILTER(WHERE data_conversao BETWEEN $4 AND $5)::int AS conversoes,
 COUNT(*) FILTER(WHERE status NOT IN ('BATIZADO','AFASTADO') AND NOT responsavel_ativo)::int AS sem_responsavel,
 COUNT(*) FILTER(WHERE status NOT IN ('BATIZADO','AFASTADO') AND proxima_acao_data<(NOW() AT TIME ZONE 'America/Recife')::date)::int AS atrasadas
 FROM pessoas_base GROUP BY cidade_id
 ), bairros AS (
 SELECT cidade_id,bairro,COUNT(*)::int AS pessoas,COUNT(*) FILTER(WHERE data_conversao BETWEEN $4 AND $5)::int AS conversoes
 FROM pessoas_base GROUP BY cidade_id,bairro HAVING COUNT(*)>=5
 ), campanhas_cidade AS (SELECT cidade_id,COUNT(*)::int AS campanhas FROM campanhas_base GROUP BY cidade_id),
 congregacoes_cidade AS (SELECT g.cidade_id,COUNT(*)::int AS congregacoes FROM congregacoes g JOIN cidades_base c ON c.id=g.cidade_id WHERE g.denominacao_id=$1 GROUP BY g.cidade_id),
 consolidado AS (
 SELECT c.*,COALESCE(p.pessoas,0) AS pessoas,COALESCE(p.conversoes,0) AS conversoes,
 COALESCE(p.sem_responsavel,0) AS sem_responsavel,COALESCE(p.atrasadas,0) AS atrasadas,
 COALESCE(a.campanhas,0) AS campanhas,COALESCE(g.congregacoes,0) AS congregacoes
 FROM cidades_base c LEFT JOIN pessoas_cidade p ON p.cidade_id=c.id LEFT JOIN campanhas_cidade a ON a.cidade_id=c.id LEFT JOIN congregacoes_cidade g ON g.cidade_id=c.id
 ) SELECT COALESCE((SELECT json_agg(q) FROM (SELECT * FROM consolidado ORDER BY nome,id) q),'[]'::json) AS cidades,
 COALESCE((SELECT json_agg(q) FROM (SELECT b.*,c.nome AS cidade FROM bairros b JOIN cidades_base c ON c.id=b.cidade_id ORDER BY c.nome,b.pessoas DESC,b.bairro LIMIT 500) q),'[]'::json) AS bairros`,[...e.valores,inicio,fim,cidade]);
 res.json({inicio,fim,...rows[0],minimo_bairro:5});
});

router.get('/:id', async (req, res) => {
  const u = req.usuario;
  const c = await campanha(u, req.params.id);
  const e = escopo(u);
  const [equipe, congregacoes, pessoas, resultados] = await Promise.all([
    db.query('SELECT cc.usuario_id AS id, u.nome FROM campanha_colaboradores cc JOIN usuarios u ON u.id = cc.usuario_id WHERE cc.campanha_id = $1 ORDER BY u.nome', [c.id]),
    db.query('SELECT cg.congregacao_id AS id, g.nome FROM campanha_congregacoes cg JOIN congregacoes g ON g.id = cg.congregacao_id WHERE cg.campanha_id = $1 ORDER BY g.nome', [c.id]),
    db.query(`SELECT p.id, p.nome, p.status, p.responsavel_id, u.nome AS responsavel_nome, p.proxima_acao, p.proxima_acao_data, g.nome AS congregacao
      FROM campanha_pessoas cp JOIN pessoas p ON p.id = cp.pessoa_id LEFT JOIN usuarios u ON u.id = p.responsavel_id
      LEFT JOIN congregacoes g ON g.id = p.congregacao_id WHERE cp.campanha_id = $1
      AND p.denominacao_id = $2 AND p.cidade_id = $3
      AND ($4::bigint IS NULL OR p.criado_por = $4 OR p.responsavel_id = $4) ORDER BY p.nome`,
      [c.id, u.denominacao_id, c.cidade_id, u.nivel === 4 ? u.id : null]),
    db.query(`SELECT r.* FROM campanhas c ${RESULTADOS} WHERE ${e.sql} AND c.id = $4`, [...e.valores, c.id])
  ]);
  res.json({ ...c, equipe: equipe.rows, congregacoes: congregacoes.rows, pessoas: pessoas.rows, resultados: resultados.rows[0],
    pode_editar: pode(u, 'campanhas.gerenciar') && (u.nivel !== 4 || String(c.criado_por) === String(u.id)),
    pode_vincular: pode(u, 'pessoas.cadastrar') });
});

async function salvar(req, existente) {
  const u = req.usuario;
  exigirGestao(u, existente);
  const b = req.body;
  const cidadeId = existente ? existente.cidade_id : (u.nivel === 1 ? id(b.cidade_id || u.cidade_id, 'Cidade') : id(u.cidade_id, 'Cidade'));
  const cidade = (await db.query('SELECT id FROM cidades WHERE id = $1 AND denominacao_id = $2', [cidadeId, u.denominacao_id])).rows[0];
  if (!cidade) throw erro(400, 'Cidade inválida.');
  const v = {
    nome: texto(b.nome, 160, 'Nome da campanha', true), local: texto(b.local, 200, 'Local', true),
    descricao: texto(b.descricao, 4000, 'Descrição'), inicio: data(b.inicio, 'Data de início', true), fim: data(b.fim, 'Data final'),
    status: b.status || 'PLANEJADA', recorrencia: b.recorrencia || 'UNICA',
    tipo: id(b.tipo_trabalho_id, 'Tipo de campanha', true)
  };
  if (v.fim && v.fim < v.inicio) throw erro(400, 'A data final deve ser igual ou posterior ao início.');
  if (!['PLANEJADA','EM_ANDAMENTO','CONCLUIDA','CANCELADA'].includes(v.status)) throw erro(400, 'Situação inválida.');
  if (!['UNICA','SEMANAL','QUINZENAL','MENSAL'].includes(v.recorrencia)) throw erro(400, 'Recorrência inválida.');
  const lista = (valor, nome) => {
    if (!Array.isArray(valor) || valor.length > 200) throw erro(400, nome + ' inválida.');
    return [...new Set(valor.map(k => id(k, nome)))];
  };
  const equipe = lista(b.equipe_ids || [], 'Equipe'), congregacoes = lista(b.congregacao_ids || [], 'Congregações');
  return transacao(async client => {
    const responsavel = await usuarioDaCidade(u, b.responsavel_id || u.id, cidadeId, client);
    if (u.nivel === 4 && responsavel !== String(u.id)) throw erro(403, 'Crie campanhas sob sua responsabilidade.');
    if (!equipe.includes(responsavel)) equipe.push(responsavel);
    const er = await client.query(`SELECT id FROM usuarios WHERE id = ANY($1::bigint[]) AND denominacao_id = $2
      AND cidade_id = $3 AND ativo AND nivel BETWEEN 1 AND 4`, [equipe, u.denominacao_id, cidadeId]);
    const gr = await client.query('SELECT id FROM congregacoes WHERE id = ANY($1::bigint[]) AND denominacao_id = $2 AND cidade_id = $3', [congregacoes, u.denominacao_id, cidadeId]);
    if (er.rowCount !== equipe.length || gr.rowCount !== congregacoes.length) throw erro(400, 'Equipe ou congregação de outra cidade.');
    if (v.tipo && !(await client.query(`SELECT 1 FROM config_itens i WHERE id = $1 AND denominacao_id = $2
      AND tipo = 'TIPO_TRABALHO' AND ativo AND (cidade_id IS NULL OR cidade_id = $3)
      AND NOT EXISTS (SELECT 1 FROM config_desativados d WHERE d.item_id = i.id AND d.cidade_id = $3)`,
      [v.tipo, u.denominacao_id, cidadeId])).rowCount) throw erro(400, 'Tipo de campanha inválido.');
    const valores = [v.nome,v.local,v.descricao,v.inicio,v.fim,v.status,v.recorrencia,v.tipo,responsavel];
    let campanhaId = existente?.id;
    if (existente) {
      // Serializa edições da mesma campanha antes de substituir a equipe.
      await client.query('SELECT id FROM campanhas WHERE id = $1 FOR UPDATE', [campanhaId]);
      await client.query(`UPDATE campanhas SET nome=$1, local=$2, descricao=$3, inicio=$4, fim=$5, status=$6,
        recorrencia=$7, tipo_trabalho_id=$8, responsavel_id=$9 WHERE id=$10`, [...valores, campanhaId]);
    } else {
      campanhaId = (await client.query(`INSERT INTO campanhas (nome,local,descricao,inicio,fim,status,recorrencia,tipo_trabalho_id,responsavel_id,denominacao_id,cidade_id,criado_por)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) RETURNING id`, [...valores,u.denominacao_id,cidadeId,u.id])).rows[0].id;
    }
    await client.query('DELETE FROM campanha_colaboradores WHERE campanha_id = $1', [campanhaId]);
    await client.query('DELETE FROM campanha_congregacoes WHERE campanha_id = $1', [campanhaId]);
    await client.query(`INSERT INTO campanha_colaboradores (campanha_id,usuario_id) SELECT $1, unnest($2::bigint[])`, [campanhaId,equipe]);
    await client.query(`INSERT INTO campanha_congregacoes (campanha_id,congregacao_id) SELECT $1, unnest($2::bigint[])`, [campanhaId,congregacoes]);
    return { id: campanhaId };
  });
}
router.post('/', async (req, res) => res.status(201).json(await salvar(req)));
router.put('/:id', async (req, res) => res.json(await salvar(req, await campanha(req.usuario, req.params.id))));

router.post('/:id/pessoas', async (req, res) => {
  const u = req.usuario;
  if (!pode(u, 'pessoas.cadastrar')) throw erro(403, 'Você não tem permissão para registrar pessoas.');
  const c = await campanha(u, req.params.id);
  const p = await pessoa(u, req.body.pessoa_id);
  if (String(p.cidade_id) !== String(c.cidade_id)) throw erro(400, 'A pessoa e a campanha devem ser da mesma cidade.');
  const r = await db.query(`INSERT INTO campanha_pessoas (campanha_id,pessoa_id,registrado_por) VALUES ($1,$2,$3)
    ON CONFLICT DO NOTHING RETURNING pessoa_id`, [c.id,p.id,u.id]);
  res.status(r.rowCount ? 201 : 200).json({ ok: true, ja_vinculada: !r.rowCount });
});
module.exports = router;
