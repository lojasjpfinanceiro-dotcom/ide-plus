// Configurações: o Nível 1 define o padrão; o Nível 2 herda, desativa itens do padrão
// na sua cidade e acrescenta os seus (que valem para os níveis 3 e 4, nunca sobem ao 1)
const router = require('express').Router();
const db = require('../db');
const { autenticar, exigirNivel, pode } = require('../auth');
const { id, erro, texto } = require('../acompanhamento');

router.use(autenticar, exigirNivel(1, 2, 3, 4));

const TIPOS = {
  COMO_CHEGOU: 'Como chegou',
  TIPO_TRABALHO: 'Tipos de trabalho (campanhas)',
  TIPO_EVENTO: 'Tipos de evento',
  TIPO_VISITA: 'Tipos de visita (discipulado)'
};

router.get('/tipos', (req, res) => res.json(TIPOS));
const limpeza=require('../limpeza');
router.get('/limpeza/tempo-real',exigirNivel(1,2),async(req,res)=>limpeza.acompanhar(req.usuario,String(req.query.cursor||''),res));
router.get('/limpeza/pendencias',exigirNivel(1,2),async(req,res)=>res.json(await limpeza.contarPendencias(req.usuario)));
router.get('/limpeza/solicitacoes',exigirNivel(1,2),async(req,res)=>res.json(await limpeza.listarSolicitacoes(req.usuario)));
router.post('/limpeza/solicitacoes',exigirNivel(2),async(req,res)=>res.json(await limpeza.solicitarCidade(req.usuario,req.body.motivo)));
router.post('/limpeza/solicitacoes/:id/acao',exigirNivel(1,2),async(req,res)=>res.json(await limpeza.marcarSolicitacao(req.usuario,req.params.id,req.body.acao)));
router.put('/limpeza/solicitacoes/:id',exigirNivel(1),async(req,res)=>res.json(await limpeza.decidirSolicitacao(req.usuario,req.params.id,req.body.decisao)));
router.post('/limpeza/autorizar-cidade',exigirNivel(1),(req,res)=>res.status(410).json({erro:'Autorização antecipada desativada. Responda à solicitação do pastor local na Central de avisos.'}));
router.post('/limpeza/previa',exigirNivel(1,2,3,4),async(req,res)=>res.json(await limpeza.previa(req.usuario,req.body.modalidade)));
router.post('/limpeza/executar',exigirNivel(1,2,3,4),async(req,res)=>res.json(await limpeza.executar(req.usuario,req.body)));

// Itens efetivos para quem está logado
router.get('/', async (req, res) => {
  const u = req.usuario;
  const cidadeId = u.nivel === 1 ? (req.query.cidade_id ? id(req.query.cidade_id,'Cidade') : null) : u.cidade_id;
  if (u.nivel === 1 && req.query.cidade_id && !(await db.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2',[cidadeId,u.denominacao_id])).rowCount)
    throw erro(400,'Cidade inválida.');
  const tipo = TIPOS[req.query.tipo] ? req.query.tipo : null;
  const extra=req.query.completo==='1'?`, i.criado_por, (${"EXISTS (SELECT 1 FROM pessoas x WHERE x.como_chegou_id=i.id) OR EXISTS (SELECT 1 FROM campanhas x WHERE x.tipo_trabalho_id=i.id) OR EXISTS (SELECT 1 FROM agenda_eventos x WHERE x.tipo_evento_id=i.id) OR EXISTS (SELECT 1 FROM visitas x WHERE x.tipo_visita_id=i.id)"}) AS em_uso`:'';
  const { rows } = await db.query(
    `SELECT i.id, i.tipo, i.nome, i.ativo, (i.cidade_id IS NULL) AS padrao,
            (dz.item_id IS NOT NULL) AS desativado_na_cidade${extra}
       FROM config_itens i
       LEFT JOIN config_desativados dz ON dz.item_id = i.id AND dz.cidade_id = $2
      WHERE i.denominacao_id = $1
        AND ($3::text IS NULL OR i.tipo = $3)
        AND (i.cidade_id IS NULL OR ($4 > 1 AND i.cidade_id = $2))
      ORDER BY i.tipo, (i.cidade_id IS NULL) DESC, i.nome`,
    [u.denominacao_id, cidadeId, tipo, u.nivel === 1 && req.query.cidade_id ? 2 : u.nivel]);
  // Para os níveis 3 e 4 (e para uso em formulários) só vale o que está ativo
  const soAtivos = req.query.ativos === '1' || u.nivel >= 3;
  const itens=soAtivos ? rows.filter(r => r.ativo && !r.desativado_na_cidade) : rows;
  res.json(req.query.completo==='1'?{tipos:TIPOS,itens:itens.map(({criado_por, ...i})=>({...i,pode_excluir:!i.em_uso && String(criado_por)===String(u.id) && (u.nivel===1?i.padrao:u.nivel===2&&!i.padrao&&pode(u,'config.gerenciar'))}))}:itens);
});

function podeMexer(u, item) {
  if (u.nivel === 1) return item.cidade_id === null;
  return u.nivel === 2 && pode(u, 'config.gerenciar') && String(item.cidade_id) === String(u.cidade_id);
}

router.post('/', exigirNivel(1, 2), async (req, res) => {
  const u = req.usuario;
  if (!pode(u, 'config.gerenciar')) return res.status(403).json({ erro: 'Você não tem permissão para alterar configurações.' });
  const { tipo } = req.body;
  const nome = texto(req.body.nome, 120, 'Nome da opção', true);
  if (!Object.hasOwn(TIPOS,tipo) || !nome) return res.status(400).json({ erro: 'Informe o tipo e o nome.' });
  if (u.nivel === 2 && !u.cidade_id) return res.status(409).json({ erro: 'Seu usuário ainda não tem cidade definida.' });
  const { rows } = await db.query(
    'INSERT INTO config_itens (denominacao_id, cidade_id, tipo, nome, criado_por) VALUES ($1,$2,$3,$4,$5) RETURNING *',
    [u.denominacao_id, u.nivel === 1 ? null : u.cidade_id, tipo, nome, u.id]);
  res.status(201).json(rows[0]);
});

async function buscar(req) {
  return (await db.query('SELECT * FROM config_itens WHERE id = $1 AND denominacao_id = $2',
    [req.params.id, req.usuario.denominacao_id])).rows[0];
}

router.put('/:id', exigirNivel(1, 2), async (req, res) => {
  const item = await buscar(req);
  if (!item) return res.status(404).json({ erro: 'Item não encontrado.' });
  if (!podeMexer(req.usuario, item)) return res.status(403).json({ erro: 'Este item é do padrão. Você pode desativá-lo na sua cidade.' });
  await db.query('UPDATE config_itens SET nome = COALESCE($1, nome), ativo = COALESCE($2, ativo) WHERE id = $3',
    [req.body.nome === undefined ? null : texto(req.body.nome,120,'Nome da opção',true), typeof req.body.ativo === 'boolean' ? req.body.ativo : null, item.id]);
  res.json({ ok: true });
});

router.delete('/:id', exigirNivel(1, 2), async (req, res) => {
  const item = await buscar(req);
  if (!item) return res.status(404).json({ erro: 'Item não encontrado.' });
  if (!podeMexer(req.usuario, item) || String(item.criado_por)!==String(req.usuario.id)) return res.status(403).json({ erro: 'Você só exclui itens que você mesmo criou.' });
  try {
    const result=await db.query(`DELETE FROM config_itens i WHERE i.id=$1 AND i.denominacao_id=$2 AND i.criado_por=$3 AND NOT (EXISTS (SELECT 1 FROM pessoas x WHERE x.como_chegou_id=i.id) OR EXISTS (SELECT 1 FROM campanhas x WHERE x.tipo_trabalho_id=i.id) OR EXISTS (SELECT 1 FROM agenda_eventos x WHERE x.tipo_evento_id=i.id) OR EXISTS (SELECT 1 FROM visitas x WHERE x.tipo_visita_id=i.id))`,[item.id,req.usuario.denominacao_id,req.usuario.id]);
    if(!result.rowCount)return res.status(409).json({erro:'Opção vinculada a registros. Desative em vez de excluir.'});
  } catch(e){if(e.code==='23503')return res.status(409).json({erro:'Opção vinculada a registros. Desative em vez de excluir.'});throw e;}
  res.json({ ok: true });
});

// Nível 2: liga/desliga um item do padrão só na sua cidade
router.post('/:id/cidade', exigirNivel(2), async (req, res) => {
  const u = req.usuario;
  if (!pode(u, 'config.gerenciar')) return res.status(403).json({ erro: 'Você não tem permissão para alterar configurações.' });
  if (!u.cidade_id) throw erro(409,'Seu usuário ainda não tem cidade definida.');
  const item = await buscar(req);
  if (!item || item.cidade_id !== null) return res.status(404).json({ erro: 'Item do padrão não encontrado.' });
  if (req.body.ativo === false) {
    await db.query('INSERT INTO config_desativados (item_id, cidade_id) VALUES ($1,$2) ON CONFLICT DO NOTHING', [item.id, u.cidade_id]);
  } else {
    await db.query('DELETE FROM config_desativados WHERE item_id = $1 AND cidade_id = $2', [item.id, u.cidade_id]);
  }
  res.json({ ok: true });
});

module.exports = router;
