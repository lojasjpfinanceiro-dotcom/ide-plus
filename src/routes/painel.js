// Números do início: funil convertidos → discipulado → batizados
const router = require('express').Router();
const db = require('../db');
const { autenticar, exigirNivel } = require('../auth');
const { escopoPessoa } = require('../acompanhamento');

router.use(autenticar, exigirNivel(1, 2, 3, 4));

router.get('/resumo', async (req, res) => {
  const u = req.usuario;
  const geral = false; // Início operacional é sempre local; supervisão estratégica tem rota própria.
  const e = escopoPessoa(u);
  const params = e.valores;
  const filtro = e.sql;

  // Etapa alcançada: para o afastado, vale a etapa em que ele estava quando se afastou
  const ALC = `CASE WHEN p.status = 'AFASTADO' THEN COALESCE(p.etapa_antes_afastar, 'CONVERTIDO') ELSE p.status END`;
  const funil = (await db.query(
    `SELECT COUNT(*) FILTER (WHERE p.status='CONVERTIDO')::int AS convertidos,
            COUNT(*) FILTER (WHERE p.status='DISCIPULADO')::int AS discipulados,
            COUNT(*) FILTER (WHERE p.status='BATIZADO')::int AS batizados,
            COUNT(*) FILTER (WHERE p.status = 'AFASTADO')::int AS afastados,
            COUNT(*) FILTER (WHERE p.status = 'AFASTADO' AND ${ALC} = 'CONVERTIDO')::int AS afastados_convertidos,
            COUNT(*) FILTER (WHERE p.status = 'AFASTADO' AND ${ALC} = 'DISCIPULADO')::int AS afastados_discipulado,
            COUNT(*) FILTER (WHERE p.status = 'AFASTADO' AND ${ALC} = 'BATIZADO')::int AS afastados_batizados,
            COUNT(*) FILTER (WHERE p.data_conversao >= date_trunc('month', CURRENT_DATE))::int AS convertidos_mes,
            COUNT(*) FILTER (WHERE p.data_batismo >= date_trunc('month', CURRENT_DATE))::int AS batizados_mes,
            COUNT(*) FILTER (WHERE p.data_afastamento >= date_trunc('month', CURRENT_DATE))::int AS afastados_mes
       FROM pessoas p WHERE ${filtro}`, params)).rows[0];

  if(req.query.compacto==='1') return res.json({escopo:geral?'geral':'cidade',funil});

  const porCidade = geral ? (await db.query(
    `SELECT c.id, c.nome, c.estado, c.is_sede,
            (SELECT COUNT(*) FROM congregacoes g WHERE g.cidade_id = c.id)::int AS congregacoes,
            COUNT(p.id) FILTER (WHERE p.status='CONVERTIDO')::int AS convertidos,
            COUNT(p.id) FILTER (WHERE p.status='DISCIPULADO')::int AS discipulados,
            COUNT(p.id) FILTER (WHERE p.status='BATIZADO')::int AS batizados,
            COUNT(p.id) FILTER (WHERE p.status = 'AFASTADO')::int AS afastados
       FROM cidades c LEFT JOIN pessoas p ON p.cidade_id = c.id
      WHERE c.denominacao_id = $1
      GROUP BY c.id ORDER BY c.is_sede DESC, convertidos DESC, c.nome`, [u.denominacao_id])).rows : [];

  // Agregar uma vez os eventos do período em vez de 36 subconsultas correlacionadas.
  const mensal = (await db.query(
    `WITH limites AS (
       SELECT date_trunc('month',CURRENT_DATE)-INTERVAL '11 months' AS inicio,
              date_trunc('month',CURRENT_DATE)+INTERVAL '1 month' AS fim
     ), eventos AS (
       SELECT date_trunc('month',v.dia) AS mes,v.tipo,COUNT(*)::int AS total
       FROM pessoas p CROSS JOIN limites b
       CROSS JOIN LATERAL (VALUES(p.data_conversao,'convertidos'),(p.data_batismo,'batizados'),(p.data_afastamento,'afastados')) v(dia,tipo)
       WHERE ${filtro} AND v.dia>=b.inicio AND v.dia<b.fim GROUP BY 1,2
     )
     SELECT to_char(m,'YYYY-MM') AS mes,
       COALESCE(SUM(e.total) FILTER(WHERE e.tipo='convertidos'),0)::int AS convertidos,
       COALESCE(SUM(e.total) FILTER(WHERE e.tipo='batizados'),0)::int AS batizados,
       COALESCE(SUM(e.total) FILTER(WHERE e.tipo='afastados'),0)::int AS afastados
     FROM limites b CROSS JOIN LATERAL generate_series(b.inicio,b.fim-INTERVAL '1 month',INTERVAL '1 month') m
     LEFT JOIN eventos e ON e.mes=m GROUP BY m ORDER BY m`,params)).rows;

  const estrutura = (await db.query(
    `SELECT (SELECT COUNT(*) FROM cidades WHERE denominacao_id = $1 AND ($2::bigint IS NULL OR id = $2))::int AS cidades,
            (SELECT COUNT(*) FROM congregacoes WHERE denominacao_id = $1 AND ($2::bigint IS NULL OR cidade_id = $2))::int AS congregacoes,
            (SELECT COUNT(*) FROM congregacoes g JOIN cidades c ON c.id = g.cidade_id
              WHERE g.denominacao_id = $1 AND ($2::bigint IS NULL OR g.cidade_id = $2)
                AND g.responsavel_id IS NULL AND NOT (c.responsavel_todas AND c.responsavel_id IS NOT NULL)
                AND NOT (c.is_sede AND g.is_sede))::int AS aguardando_responsavel,
            (SELECT COUNT(*) FROM usuarios WHERE denominacao_id = $1 AND ($2::bigint IS NULL OR cidade_id = $2))::int AS usuarios`,
    params.slice(0,2))).rows[0];

  res.json({ escopo: geral ? 'geral' : 'cidade', funil, porCidade, mensal, estrutura });
});

// Painel pastoral: escopo da denominação/cidade e métricas explícitas do mês atual.
router.get('/estrategico',async(req,res)=>{
 const u=req.usuario;
 if(u.nivel>2)return res.status(403).json({erro:'Painel reservado aos pastores.'});
 const {id,erro}=require('../acompanhamento');
 const cidade=id(req.query.cidade_id,'Cidade',true);
 if(cidade&&u.nivel!==1&&String(cidade)!==String(u.cidade_id))throw erro(403,'Cidade fora da área de acesso.');
 if(cidade&&!(await db.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2',[cidade,u.denominacao_id])).rowCount)throw erro(404,'Cidade não encontrada.');
 const params=[u.denominacao_id,u.nivel===1?null:u.cidade_id,cidade];
 const {rows}=await db.query(`WITH limites AS (
 SELECT (NOW() AT TIME ZONE 'America/Recife')::date AS hoje,date_trunc('month',NOW() AT TIME ZONE 'America/Recife')::date AS inicio
 ), base AS (
 SELECT p.*,COALESCE(r.ativo,FALSE) AS responsavel_ativo FROM pessoas p LEFT JOIN usuarios r
 ON r.id=p.responsavel_id AND r.denominacao_id=p.denominacao_id AND r.cidade_id=p.cidade_id
 WHERE p.denominacao_id=$1 AND ($2::bigint IS NULL OR p.cidade_id=$2) AND ($3::bigint IS NULL OR p.cidade_id=$3)
 ), pessoas AS (
 SELECT COUNT(*) FILTER(WHERE p.status='CONVERTIDO')::int AS convertidos,
 COUNT(*) FILTER(WHERE p.status='DISCIPULADO')::int AS discipulados_ativos,
 COUNT(*) FILTER(WHERE p.status='BATIZADO')::int AS batizados_ativos,
 COUNT(*) FILTER(WHERE p.status='AFASTADO')::int AS afastados,
 COUNT(*) FILTER(WHERE p.data_conversao BETWEEN l.inicio AND l.hoje)::int AS conversoes_mes,
 COUNT(*) FILTER(WHERE p.data_batismo BETWEEN l.inicio AND l.hoje)::int AS batismos_mes,
 COUNT(*) FILTER(WHERE p.data_afastamento BETWEEN l.inicio AND l.hoje)::int AS afastamentos_mes,
 COUNT(*) FILTER(WHERE p.status NOT IN ('AFASTADO','BATIZADO') AND NOT p.responsavel_ativo)::int AS sem_responsavel,
 COUNT(*) FILTER(WHERE p.status NOT IN ('AFASTADO','BATIZADO') AND p.proxima_acao_data<l.hoje)::int AS acoes_atrasadas,
 COUNT(*) FILTER(WHERE p.status NOT IN ('AFASTADO','BATIZADO') AND p.proxima_acao_data IS NULL)::int AS sem_agendamento
 FROM base p CROSS JOIN limites l
 ), tarefas AS (
 SELECT COUNT(*) FILTER(WHERE t.status IN ('PENDENTE','ANDAMENTO') AND t.prazo<l.hoje)::int AS atrasadas,
 COUNT(*) FILTER(WHERE t.status IN ('PENDENTE','ANDAMENTO') AND t.prazo=l.hoje)::int AS hoje,
 COUNT(*) FILTER(WHERE t.status='CONCLUIDA' AND (t.concluido_em AT TIME ZONE 'America/Recife')::date BETWEEN l.inicio AND l.hoje)::int AS concluidas_mes,
 COUNT(*) FILTER(WHERE t.status='CONCLUIDA' AND (t.concluido_em AT TIME ZONE 'America/Recife')::date BETWEEN l.inicio AND l.hoje
 AND (t.concluido_em AT TIME ZONE 'America/Recife')::date<=t.prazo)::int AS concluidas_no_prazo
 FROM tarefas_equipes t CROSS JOIN limites l WHERE t.denominacao_id=$1 AND ($2::bigint IS NULL OR t.cidade_id=$2) AND ($3::bigint IS NULL OR t.cidade_id=$3)
 ), formacao AS (
 SELECT COUNT(DISTINCT t.id) FILTER(WHERE t.status='ATIVA')::int AS turmas_ativas,
 COUNT(DISTINCT i.pessoa_id) FILTER(WHERE t.status='ATIVA' AND i.status IN ('ATIVO','INSCRITO'))::int AS alunos_ativos,
 COUNT(*) FILTER(WHERE i.status='CONCLUIDO' AND i.data_conclusao BETWEEN l.inicio AND l.hoje)::int AS matriculas_concluidas_mes
 FROM turmas t CROSS JOIN limites l LEFT JOIN inscricoes_turma i ON i.turma_id=t.id
 WHERE t.denominacao_id=$1 AND ($2::bigint IS NULL OR t.cidade_id=$2) AND ($3::bigint IS NULL OR t.cidade_id=$3)
 ), visitas_mes AS (
 SELECT COUNT(*)::int AS visitas FROM visitas v JOIN base p ON p.id=v.pessoa_id CROSS JOIN limites l WHERE v.data BETWEEN l.inicio AND l.hoje
 ), contatos AS (
 SELECT COUNT(*) FILTER(WHERE a.tipo='CONTATO')::int AS contatos,COUNT(*) FILTER(WHERE a.tipo='AULA')::int AS aulas
 FROM pessoa_acompanhamentos a JOIN base p ON p.id=a.pessoa_id CROSS JOIN limites l WHERE a.data BETWEEN l.inicio AND l.hoje
 ) SELECT l.hoje,l.inicio,(SELECT row_to_json(p) FROM pessoas p) AS pessoas,
 (SELECT row_to_json(t) FROM tarefas t) AS tarefas,(SELECT row_to_json(f) FROM formacao f) AS formacao,
 (SELECT row_to_json(a) FROM visitas_mes a) AS atividades,(SELECT row_to_json(c) FROM contatos c) AS contatos FROM limites l`,params);
 res.json(rows[0]);
});

// Metas: resultados calculados dos registros, não digitados manualmente.
const indicadoresMeta=['CONVERSOES','BATISMOS','DISCIPULADO_CONCLUIDO','VISITAS','CONTATOS','TAREFAS_CONCLUIDAS','REINTEGRACOES'];
async function escopoMeta(u,raw){
 const {id,erro}=require('../acompanhamento');
 if(u.nivel>2)throw erro(403,'Acesso reservado aos pastores.');
 const cidade=id(raw,'Cidade',true)||(u.nivel===2?String(u.cidade_id):null);
 if(u.nivel===2&&cidade!==String(u.cidade_id))throw erro(403,'Cidade fora da área de acesso.');
 if(cidade&&!(await db.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2',[cidade,u.denominacao_id])).rowCount)throw erro(404,'Cidade não encontrada.');
 return cidade;
}
router.get('/metas',async(req,res)=>{
 const u=req.usuario,cidade=await escopoMeta(u,req.query.cidade_id);
 const {rows}=await db.query(`SELECT m.*,
 CASE m.indicador
 WHEN 'CONVERSOES' THEN (SELECT COUNT(*) FROM pessoas p WHERE p.denominacao_id=m.denominacao_id AND (m.cidade_id IS NULL OR p.cidade_id=m.cidade_id) AND p.data_conversao BETWEEN m.inicio AND LEAST(m.fim,(NOW() AT TIME ZONE 'America/Recife')::date))
 WHEN 'BATISMOS' THEN (SELECT COUNT(*) FROM pessoas p WHERE p.denominacao_id=m.denominacao_id AND (m.cidade_id IS NULL OR p.cidade_id=m.cidade_id) AND p.data_batismo BETWEEN m.inicio AND LEAST(m.fim,(NOW() AT TIME ZONE 'America/Recife')::date))
 WHEN 'DISCIPULADO_CONCLUIDO' THEN (SELECT COUNT(DISTINCT i.pessoa_id) FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id JOIN pessoas p ON p.id=i.pessoa_id WHERE t.denominacao_id=m.denominacao_id AND p.denominacao_id=t.denominacao_id AND p.cidade_id=t.cidade_id AND (m.cidade_id IS NULL OR t.cidade_id=m.cidade_id) AND i.status='CONCLUIDO' AND i.data_conclusao BETWEEN m.inicio AND LEAST(m.fim,(NOW() AT TIME ZONE 'America/Recife')::date))
 WHEN 'VISITAS' THEN (SELECT COUNT(*) FROM visitas v JOIN pessoas p ON p.id=v.pessoa_id WHERE p.denominacao_id=m.denominacao_id AND (m.cidade_id IS NULL OR p.cidade_id=m.cidade_id) AND v.data BETWEEN m.inicio AND LEAST(m.fim,(NOW() AT TIME ZONE 'America/Recife')::date))
 WHEN 'CONTATOS' THEN (SELECT COUNT(*) FROM pessoa_acompanhamentos a JOIN pessoas p ON p.id=a.pessoa_id WHERE p.denominacao_id=m.denominacao_id AND (m.cidade_id IS NULL OR p.cidade_id=m.cidade_id) AND a.tipo='CONTATO' AND a.data BETWEEN m.inicio AND LEAST(m.fim,(NOW() AT TIME ZONE 'America/Recife')::date))
 WHEN 'REINTEGRACOES' THEN (SELECT COUNT(DISTINCT a.pessoa_id) FROM pessoa_afastamentos a WHERE a.denominacao_id=m.denominacao_id AND (m.cidade_id IS NULL OR a.cidade_id=m.cidade_id) AND a.data_retorno BETWEEN m.inicio AND LEAST(m.fim,(NOW() AT TIME ZONE 'America/Recife')::date))
 WHEN 'TAREFAS_CONCLUIDAS' THEN (SELECT COUNT(*) FROM tarefas_equipes t WHERE t.denominacao_id=m.denominacao_id AND (m.cidade_id IS NULL OR t.cidade_id=m.cidade_id) AND t.status='CONCLUIDA' AND (t.concluido_em AT TIME ZONE 'America/Recife')::date BETWEEN m.inicio AND LEAST(m.fim,(NOW() AT TIME ZONE 'America/Recife')::date))
 END::int AS realizado FROM metas_estrategicas m WHERE m.denominacao_id=$1 AND m.cidade_id IS NOT DISTINCT FROM $2::bigint
 ORDER BY m.inicio DESC,m.fim DESC,m.indicador LIMIT 200`,[u.denominacao_id,cidade]);
 res.json({metas:rows});
});
router.put('/metas',async(req,res)=>{
 const u=req.usuario,b=req.body,cidade=await escopoMeta(u,b.cidade_id);
 const {data,erro}=require('../acompanhamento');
 const inicio=data(b.inicio,'Início',true),fim=data(b.fim,'Fim',true),meta=Number(b.meta);
 if(fim<inicio||(Date.parse(fim)-Date.parse(inicio))/86400000>365||!indicadoresMeta.includes(b.indicador)||!Number.isInteger(meta)||meta<1||meta>1000000)throw erro(400,'Meta ou período inválido.');
 const r=await db.query(`INSERT INTO metas_estrategicas(denominacao_id,cidade_id,indicador,inicio,fim,meta,criado_por)
 VALUES($1,$2,$3,$4,$5,$6,$7)
 ON CONFLICT(denominacao_id,(COALESCE(cidade_id,0)),indicador,inicio,fim)
 DO UPDATE SET meta=EXCLUDED.meta,atualizado_em=NOW() RETURNING id`,[u.denominacao_id,cidade,b.indicador,inicio,fim,meta,u.id]);
 res.json({id:r.rows[0].id});
});

// Supervisão presidencial: níveis da própria denominação, sem trocar identidade.
router.get('/niveis',exigirNivel(1),async(req,res)=>{
 const u=req.usuario;
 const {rows}=await db.query(`SELECT n.nivel,COUNT(a.id)::int AS usuarios,
 COUNT(a.id) FILTER(WHERE a.ativo)::int AS ativos
 FROM generate_series(1,5) n(nivel) LEFT JOIN usuarios a ON a.nivel=n.nivel AND a.denominacao_id=$1
 GROUP BY n.nivel ORDER BY n.nivel`,[u.denominacao_id]);
 res.json({niveis:rows});
});
router.get('/alunos-supervisao',exigirNivel(1),async(req,res)=>{
 const u=req.usuario;
 const {id,texto}=require('../acompanhamento');
 const cidade=id(req.query.cidade_id,'Cidade',true),busca=texto(req.query.busca,160,'Busca');
 const {rows}=await db.query(`SELECT i.id,p.nome AS aluno,t.nome AS turma,c.nome AS cidade,cu.nome AS curriculo,
 i.status,i.nota_prova,i.prova_concluida,i.data_conclusao,
 (a.id IS NOT NULL AND a.ativo) AS acesso_ativo,
 (SELECT COUNT(*) FROM aulas_ministradas l WHERE l.turma_id=t.id AND l.professora_confirmou)::int AS aulas,
 (SELECT COUNT(*) FROM presenca_aulas pa JOIN aulas_ministradas l ON l.id=pa.aula_id
 WHERE pa.inscricao_id=i.id AND pa.presente AND l.turma_id=t.id AND l.professora_confirmou)::int AS presencas,
 EXISTS(SELECT 1 FROM diplomas d WHERE d.inscricao_id=i.id AND d.pessoa_id=p.id AND d.turma_id=t.id) AS certificado
 FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id JOIN pessoas p ON p.id=i.pessoa_id
 JOIN cidades c ON c.id=t.cidade_id JOIN curriculos cu ON cu.id=t.curriculo_id
 LEFT JOIN usuarios a ON a.id=i.usuario_aluno_id AND a.nivel=5 AND a.denominacao_id=t.denominacao_id AND a.cidade_id=t.cidade_id
 WHERE t.denominacao_id=$1 AND p.denominacao_id=$1 AND p.cidade_id=t.cidade_id
 AND ($2::bigint IS NULL OR t.cidade_id=$2) AND ($3::text IS NULL OR p.nome ILIKE $3 OR t.nome ILIKE $3)
 ORDER BY p.nome,i.id DESC LIMIT 500`,[u.denominacao_id,cidade,busca?'%'+busca+'%':null]);
 res.json({alunos:rows});
});

// Relatório filtrado: eventos do período e situação atual são métricas distintas.
router.get('/relatorio', async (req,res) => {
  const u=req.usuario;
  if(u.nivel!==1 && !u.cidade_id) return res.status(403).json({erro:'Cidade de atuação não definida.'});
  const {id,data,erro}=require('../acompanhamento');
  const inicio=data(req.query.inicio,'Data inicial',true), fim=data(req.query.fim,'Data final',true);
  if(fim<inicio || (Date.parse(fim)-Date.parse(inicio))/86400000>730) throw erro(400,'Selecione um período de até 731 dias.');
  const cidade=id(req.query.cidade_id,'Cidade',true), cong=id(req.query.congregacao_id,'Congregação',true);
  const e=escopoPessoa(u);
  if(cidade && u.nivel!==1 && String(cidade)!==String(u.cidade_id)) throw erro(403,'Cidade fora da área de acesso.');
  if(cidade && !(await db.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2',[cidade,u.denominacao_id])).rowCount) throw erro(400,'Cidade inválida.');
  if(cong && !(await db.query(`SELECT 1 FROM congregacoes WHERE id=$1 AND denominacao_id=$2
    AND ($3::bigint IS NULL OR cidade_id=$3) AND ($4::bigint IS NULL OR cidade_id=$4)`,
    [cong,u.denominacao_id,e.valores[1],cidade])).rowCount) throw erro(400,'Congregação inválida.');
  const pastor=id(req.query.pastor_id,'Pastor',true), responsavel=id(req.query.responsavel_id,'Responsável',true);
  const params=[...e.valores,cidade,cong,inicio,fim,pastor,responsavel];
  const where=`${e.sql} AND ($4::bigint IS NULL OR p.cidade_id=$4)
    AND ($5::bigint IS NULL OR p.congregacao_id=$5)
    AND ($8::bigint IS NULL OR EXISTS (SELECT 1 FROM cidades pc WHERE pc.id=p.cidade_id AND pc.denominacao_id=p.denominacao_id AND pc.responsavel_id=$8))
    AND ($9::bigint IS NULL OR p.responsavel_id=$9)`;
  const alc=`CASE WHEN p.status='AFASTADO' THEN COALESCE(p.etapa_antes_afastar,'CONVERTIDO') ELSE p.status END`;
  const counts=`COUNT(*)::int AS convertidos,
    COUNT(*) FILTER (WHERE ${alc} IN ('DISCIPULADO','BATIZADO'))::int AS discipulados,
    COUNT(*) FILTER (WHERE ${alc}='BATIZADO')::int AS batizados,
    COUNT(*) FILTER (WHERE p.status='AFASTADO')::int AS afastados,
    COUNT(*) FILTER (WHERE p.data_conversao BETWEEN $6::date AND $7::date)::int AS conversoes_periodo,
    COUNT(*) FILTER (WHERE p.data_batismo BETWEEN $6::date AND $7::date)::int AS batismos_periodo,
    COUNT(*) FILTER (WHERE p.data_afastamento BETWEEN $6::date AND $7::date)::int AS afastamentos_periodo`;
  const atividades=`WITH pessoas_filtradas AS (SELECT p.id,p.denominacao_id FROM pessoas p WHERE ${where}),
    registros AS (
      SELECT a.pessoa_id,a.usuario_id,a.tipo,p.denominacao_id,a.data FROM pessoa_acompanhamentos a JOIN pessoas_filtradas p ON p.id=a.pessoa_id
      WHERE a.data BETWEEN $6::date AND $7::date AND a.tipo IN ('CONTATO','VISITA','AULA')
      UNION ALL
      SELECT v.pessoa_id,v.usuario_id,'VISITA',p.denominacao_id,v.data FROM visitas v JOIN pessoas_filtradas p ON p.id=v.pessoa_id
      WHERE v.data BETWEEN $6::date AND $7::date
    )`;
  const metricas=`COUNT(*) FILTER(WHERE tipo='VISITA')::int AS visitas,
    COUNT(*) FILTER(WHERE tipo='CONTATO')::int AS contatos,
    COUNT(*) FILTER(WHERE tipo='AULA')::int AS aulas,
    COUNT(DISTINCT pessoa_id)::int AS pessoas_acompanhadas,
    COUNT(*)::int AS atividades`;
  const [totais,mensal,grupos,equipe,opcoes,produtividade,porAutor,pendencias,prodMensal]=await Promise.all([
    db.query(`SELECT ${counts} FROM pessoas p WHERE ${where}`,params),
    db.query(`WITH eventos AS (
      SELECT date_trunc('month',v.dia)::date AS mes,v.tipo,COUNT(*)::int AS total
      FROM pessoas p CROSS JOIN LATERAL (VALUES (p.data_conversao,'convertidos'),(p.data_batismo,'batizados'),(p.data_afastamento,'afastados')) v(dia,tipo)
      WHERE ${where} AND v.dia BETWEEN $6::date AND $7::date GROUP BY 1,2
    ) SELECT to_char(m,'YYYY-MM') AS mes,
      COALESCE(SUM(e.total) FILTER (WHERE e.tipo='convertidos'),0)::int AS convertidos,
      COALESCE(SUM(e.total) FILTER (WHERE e.tipo='batizados'),0)::int AS batizados,
      COALESCE(SUM(e.total) FILTER (WHERE e.tipo='afastados'),0)::int AS afastados
    FROM generate_series(date_trunc('month',$6::date),date_trunc('month',$7::date),INTERVAL '1 month') m
    LEFT JOIN eventos e ON e.mes=m::date GROUP BY m ORDER BY m`,params),
    db.query(`SELECT p.cidade_id,p.congregacao_id,c.nome AS cidade,COALESCE(g.nome,'Sem congregação') AS congregacao,${counts}
      FROM pessoas p JOIN cidades c ON c.id=p.cidade_id LEFT JOIN congregacoes g ON g.id=p.congregacao_id
      WHERE ${where} GROUP BY p.cidade_id,p.congregacao_id,c.nome,g.nome ORDER BY c.nome,g.nome`,params),
    db.query(`SELECT p.responsavel_id AS id,COALESCE(r.nome,'Sem responsável') AS nome,${counts}
      FROM pessoas p LEFT JOIN usuarios r ON r.id=p.responsavel_id AND r.denominacao_id=p.denominacao_id
      WHERE ${where} GROUP BY p.responsavel_id,r.nome ORDER BY convertidos DESC,nome`,params),
    db.query(`SELECT DISTINCT c.responsavel_id AS pastor_id,pa.nome AS pastor,p.responsavel_id AS responsavel_id,r.nome AS responsavel
      FROM pessoas p JOIN cidades c ON c.id=p.cidade_id AND c.denominacao_id=p.denominacao_id
      LEFT JOIN usuarios pa ON pa.id=c.responsavel_id AND pa.denominacao_id=p.denominacao_id
      LEFT JOIN usuarios r ON r.id=p.responsavel_id AND r.denominacao_id=p.denominacao_id
      WHERE ${e.sql} AND ($4::bigint IS NULL OR p.cidade_id=$4) AND ($5::bigint IS NULL OR p.congregacao_id=$5)`,params.slice(0,5)),
    db.query(`${atividades} SELECT ${metricas} FROM registros`,params),
    db.query(`${atividades} SELECT a.usuario_id AS id,COALESCE(r.nome,'Sem autor identificado') AS nome,${metricas}
      FROM registros a LEFT JOIN usuarios r ON r.id=a.usuario_id AND r.denominacao_id=a.denominacao_id
      GROUP BY a.usuario_id,r.nome ORDER BY atividades DESC,nome`,params),
    db.query(`SELECT COUNT(*) FILTER(WHERE p.proxima_acao_data < (NOW() AT TIME ZONE 'America/Recife')::date)::int AS atrasadas,
      COUNT(*) FILTER(WHERE p.proxima_acao_data = (NOW() AT TIME ZONE 'America/Recife')::date)::int AS hoje,
      COUNT(*) FILTER(WHERE p.proxima_acao_data IS NULL)::int AS sem_agendamento,
      COUNT(*) FILTER(WHERE p.responsavel_id IS NULL)::int AS sem_responsavel
      FROM pessoas p WHERE ${where} AND p.status NOT IN ('AFASTADO','BATIZADO')
      AND $6::date <= $7::date`,params),
    db.query(`${atividades}, agregado AS (SELECT date_trunc('month',data)::date AS mes,${metricas} FROM registros GROUP BY 1)
      SELECT to_char(m,'YYYY-MM') AS mes,COALESCE(a.visitas,0)::int AS visitas,COALESCE(a.contatos,0)::int AS contatos,
      COALESCE(a.aulas,0)::int AS aulas,COALESCE(a.pessoas_acompanhadas,0)::int AS pessoas_acompanhadas,COALESCE(a.atividades,0)::int AS atividades
      FROM generate_series(date_trunc('month',$6::date),date_trunc('month',$7::date),INTERVAL '1 month') m
      LEFT JOIN agregado a ON a.mes=m::date ORDER BY m`,params)
  ]);
  res.json({inicio,fim,totais:totais.rows[0],mensal:mensal.rows,grupos:grupos.rows,equipe:equipe.rows,opcoes:opcoes.rows,produtividade:produtividade.rows[0],produtividade_equipe:porAutor.rows,pendencias:pendencias.rows[0],produtividade_mensal:prodMensal.rows});
});

// Primeiros passos: a ordem certa de configuração, conforme o que já foi feito
router.get('/passos', async (req, res) => {
  const u = req.usuario;
  const q = async (sql, params) => (await db.query(sql, params)).rows[0].n;
  const D = u.denominacao_id, C = u.cidade_id;
  let passos = [];

  if (u.nivel === 1) {
    const den = (await db.query('SELECT logo FROM denominacoes WHERE id = $1', [D])).rows[0];
    const sede = await q('SELECT COUNT(*)::int n FROM cidades WHERE denominacao_id = $1 AND is_sede', [D]);
    const congs = await q('SELECT COUNT(*)::int n FROM congregacoes WHERE denominacao_id = $1', [D]);
    const chegou = await q(`SELECT COUNT(*)::int n FROM config_itens WHERE denominacao_id = $1 AND cidade_id IS NULL AND tipo = 'COMO_CHEGOU' AND ativo`, [D]);
    const cargos = await q('SELECT COUNT(*)::int n FROM cargos WHERE denominacao_id = $1', [D]);
    const cidadesOutras = await q('SELECT COUNT(*)::int n FROM cidades WHERE denominacao_id = $1 AND NOT is_sede', [D]);
    const pastores = await q('SELECT COUNT(*)::int n FROM usuarios WHERE denominacao_id = $1 AND nivel = 2', [D]);
    const semPastor = await q('SELECT COUNT(*)::int n FROM cidades WHERE denominacao_id = $1 AND NOT is_sede AND responsavel_id IS NULL', [D]);
    const pessoas = await q('SELECT COUNT(*)::int n FROM pessoas WHERE denominacao_id = $1', [D]);
    passos = [
      { id: 'denominacao', titulo: 'Personalize a denominação', texto: 'Confira o nome e envie o logotipo. Ele aparece no topo do app para todos.', rota: 'estrutura', feito: !!den?.logo, opcional: true },
      { id: 'sede', titulo: 'Cadastre a cidade da igreja sede', texto: 'É a sua cidade. Sem ela não dá para cadastrar pessoas nem congregações.', rota: 'estrutura', feito: sede > 0 },
      { id: 'congregacoes', titulo: 'Cadastre as congregações', texto: 'Comece pela sede e depois as demais, cada uma na sua cidade. Cada convertido é ligado a uma congregação.', rota: 'estrutura', feito: congs > 0, depende: 'sede' },
      { id: 'como_chegou', titulo: 'Defina as opções de “Como chegou”', texto: 'Ex.: culto evangelístico, convite de amigo, campanha. Aparecem no cadastro de cada convertido.', rota: 'configuracoes', feito: chegou > 0 },
      { id: 'cargos', titulo: 'Crie os cargos', texto: 'Com os nomes que a sua igreja usa (ex.: Superintendente, Professor). Os cargos definem o que cada pessoa pode fazer.', rota: 'cargos', feito: cargos > 0 },
      { id: 'pastores', titulo: 'Cadastre os pastores locais (Nível 2)', texto: 'Em Usuários, com login e senha. Só depois é possível vinculá-los às cidades.', rota: 'usuarios', feito: pastores > 0, opcional: cidadesOutras === 0, depende: 'sede' },
      { id: 'vincular', titulo: 'Vincule cada cidade ao seu pastor local', texto: 'Em Estrutura → Alterar cidade. Congregações sem responsável aparecem em laranja.', rota: 'estrutura', feito: cidadesOutras > 0 && semPastor === 0, opcional: cidadesOutras === 0, depende: 'pastores' },
      { id: 'pessoas', titulo: 'Cadastre o primeiro convertido', texto: 'Pronto: a partir daqui o funil do Início começa a mostrar os números.', rota: 'pessoas', feito: pessoas > 0, depende: 'congregacoes' }
    ];
  } else if (u.nivel === 2) {
    const congs = await q('SELECT COUNT(*)::int n FROM congregacoes WHERE cidade_id = $1', [C]);
    const semDir = await q('SELECT COUNT(*)::int n FROM congregacoes WHERE cidade_id = $1 AND dirigente_id IS NULL', [C]);
    const cfg = await q('SELECT COUNT(*)::int n FROM config_itens WHERE cidade_id = $1', [C]);
    const cargos = await q('SELECT COUNT(*)::int n FROM cargos WHERE cidade_id = $1', [C]);
    const equipe = await q('SELECT COUNT(*)::int n FROM usuarios WHERE cidade_id = $1 AND nivel > 2', [C]);
    const pessoas = await q('SELECT COUNT(*)::int n FROM pessoas WHERE cidade_id = $1', [C]);
    passos = [
      { id: 'configuracoes', titulo: 'Revise as configurações da cidade', texto: 'Você recebe o padrão da denominação. Desative o que não usa e acrescente as suas opções.', rota: 'configuracoes', feito: cfg > 0, opcional: true },
      { id: 'cargos', titulo: 'Crie os cargos da sua equipe', texto: 'Se os cargos padrão não bastarem, crie os seus para os níveis 3 e 4.', rota: 'cargos', feito: cargos > 0, opcional: true },
      { id: 'equipe', titulo: 'Cadastre os coordenadores e a equipe', texto: 'Em Usuários. Eles precisam estar cadastrados antes de virarem dirigentes.', rota: 'usuarios', feito: equipe > 0 },
      { id: 'dirigentes', titulo: 'Defina os dirigentes das congregações', texto: congs ? 'Em Congregações → Dirigente.' : 'O Nível 1 ainda não cadastrou congregações na sua cidade.', rota: 'estrutura', feito: congs > 0 && semDir === 0, depende: 'equipe' },
      { id: 'pessoas', titulo: 'Cadastre os convertidos', texto: 'Cada convertido fica ligado a uma congregação da sua cidade.', rota: 'pessoas', feito: pessoas > 0 }
    ];
  } else if (u.nivel === 3) {
    const equipe = await q('SELECT COUNT(*)::int n FROM usuarios WHERE cidade_id = $1 AND nivel = 4', [C]);
    const pessoas = await q('SELECT COUNT(*)::int n FROM pessoas WHERE cidade_id = $1 AND criado_por = $2', [C, u.id]);
    passos = [
      { id: 'equipe', titulo: 'Cadastre a sua equipe (Nível 4)', texto: 'Em Minha equipe. Use “Acessos” para marcar o que cada um pode fazer.', rota: 'usuarios', feito: equipe > 0 },
      { id: 'pessoas', titulo: 'Cadastre os convertidos', texto: 'Cada convertido fica ligado a uma congregação da sua cidade.', rota: 'pessoas', feito: pessoas > 0 }
    ];
  }

  const feitos = passos.filter(p => p.feito).length;
  const proximo = passos.find(p => !p.feito && !p.opcional) || passos.find(p => !p.feito);
  res.json({ passos, feitos, total: passos.length, proximo: proximo?.id || null,
    concluido: passos.every(p => p.feito || p.opcional) });
});

module.exports = router;
