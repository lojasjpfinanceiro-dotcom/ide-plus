const router = require('express').Router();
const db = require('../db');
const { autenticar, exigirNivel, pode } = require('../auth');
const { erro, id, texto, data, escopoPessoa, pessoa, podeAcompanhar, usuarioDaCidade, transacao } = require('../acompanhamento');
router.use(autenticar, exigirNivel(1,2,3,4));
const {situacaoBatismo}=require('../batismo');
const {chaveAviso,leituras,registrarLeitura}=require('../avisos_leitura');
const TIPOS = ['CONTATO','VISITA','AULA','OBSERVACAO'];
// O nível é da pessoa acompanhada, independentemente do nível do responsável.
const PUBLICO_ACOMPANHAMENTO = `p.status IN ('CONVERTIDO','DISCIPULADO')
  AND (p.usuario_id IS NULL OR EXISTS (
    SELECT 1 FROM usuarios aluno
    WHERE aluno.id = p.usuario_id AND aluno.denominacao_id = p.denominacao_id AND aluno.nivel = 5
  ))`;
const CONTATO = `GREATEST(
  (SELECT MAX(a.data) FROM pessoa_acompanhamentos a WHERE a.pessoa_id = p.id AND a.tipo IN ('CONTATO','VISITA','AULA')),
  (SELECT MAX(v.data) FROM visitas v WHERE v.pessoa_id = p.id),
  (SELECT MAX(da.data) FROM discipulado_aulas da JOIN discipulados d ON d.id = da.discipulado_id WHERE d.pessoa_id = p.id AND da.presente),
  (SELECT MAX(am.data_aula) FROM presenca_aulas pa JOIN inscricoes_turma it ON it.id = pa.inscricao_id JOIN aulas_ministradas am ON am.id = pa.aula_id WHERE it.pessoa_id = p.id AND pa.presente)
)`;
router.get('/', async (req,res) => {
  const e = escopoPessoa(req.usuario);
  const filtro = req.query.filtro || 'PENDENTES';
  if (!['PENDENTES','TODOS','SEM_RESPONSAVEL','PRIMEIRO_CONTATO','ATRASADOS','HOJE','AGENDADOS'].includes(filtro)) throw erro(400, 'Filtro inválido.');
  const busca = texto(req.query.busca,160,'Busca');
  const cidade = id(req.query.cidade_id,'Cidade',true), congregacao = id(req.query.congregacao_id,'Congregação',true), responsavel = id(req.query.responsavel_id,'Responsável',true);
  const rows = (await db.query(`WITH base AS (
    SELECT p.id,p.nome,p.status,p.cidade_id,p.congregacao_id,p.responsavel_id,p.proxima_acao,p.proxima_acao_data,
      p.data_conversao,u.nome AS responsavel_nome,COALESCE(u.ativo,FALSE) AS responsavel_ativo,g.nome AS congregacao,c.nome AS cidade,
      c.prazo_contato_dias,${CONTATO} AS ultimo_contato
    FROM pessoas p JOIN cidades c ON c.id = p.cidade_id LEFT JOIN usuarios u ON u.id = p.responsavel_id
      LEFT JOIN congregacoes g ON g.id = p.congregacao_id WHERE ${e.sql} AND ${PUBLICO_ACOMPANHAMENTO}
      AND ($6::bigint IS NULL OR p.cidade_id=$6) AND ($7::bigint IS NULL OR p.congregacao_id=$7)
      AND ($8::bigint IS NULL OR p.responsavel_id=$8)
    ), marcadas AS (
    SELECT *, (responsavel_id IS NULL OR NOT responsavel_ativo) AS sem_responsavel,
      (status NOT IN ('AFASTADO','BATIZADO') AND ultimo_contato IS NULL) AS aguardando_contato,
      (status NOT IN ('AFASTADO','BATIZADO') AND ultimo_contato IS NULL AND (NOW() AT TIME ZONE 'America/Recife')::date > data_conversao + prazo_contato_dias) AS contato_atrasado,
      (status NOT IN ('AFASTADO','BATIZADO') AND COALESCE(proxima_acao_data < (NOW() AT TIME ZONE 'America/Recife')::date,FALSE)) AS acao_atrasada
    FROM base
    ), buscadas AS (SELECT * FROM marcadas WHERE ($4::text IS NULL OR nome ILIKE $4)), filtradas AS (
    SELECT * FROM buscadas WHERE TRUE
      AND ($5 = 'TODOS' OR ($5 = 'PENDENTES' AND status NOT IN ('AFASTADO','BATIZADO')
        AND (sem_responsavel OR aguardando_contato OR acao_atrasada OR proxima_acao_data IS NULL))
        OR ($5 = 'SEM_RESPONSAVEL' AND sem_responsavel AND status NOT IN ('AFASTADO','BATIZADO'))
        OR ($5 = 'PRIMEIRO_CONTATO' AND aguardando_contato)
        OR ($5 = 'ATRASADOS' AND (acao_atrasada OR contato_atrasado))
        OR ($5 = 'HOJE' AND status NOT IN ('AFASTADO','BATIZADO') AND proxima_acao_data=(NOW() AT TIME ZONE 'America/Recife')::date)
        OR ($5 = 'AGENDADOS' AND status NOT IN ('AFASTADO','BATIZADO') AND proxima_acao_data>=(NOW() AT TIME ZONE 'America/Recife')::date))
    ), resumo AS (SELECT COUNT(*)::int AS todos,
      COUNT(*) FILTER(WHERE status NOT IN ('AFASTADO','BATIZADO') AND (sem_responsavel OR aguardando_contato OR acao_atrasada OR proxima_acao_data IS NULL))::int AS pendentes,
      COUNT(*) FILTER(WHERE status NOT IN ('AFASTADO','BATIZADO') AND sem_responsavel)::int AS sem_responsavel,
      COUNT(*) FILTER(WHERE aguardando_contato)::int AS primeiro_contato,
      COUNT(*) FILTER(WHERE acao_atrasada OR contato_atrasado)::int AS atrasados,
      COUNT(*) FILTER(WHERE status NOT IN ('AFASTADO','BATIZADO') AND proxima_acao_data=(NOW() AT TIME ZONE 'America/Recife')::date)::int AS hoje,
      COUNT(*) FILTER(WHERE status NOT IN ('AFASTADO','BATIZADO') AND proxima_acao_data>=(NOW() AT TIME ZONE 'America/Recife')::date)::int AS agendados FROM buscadas)
    SELECT (SELECT row_to_json(r) FROM resumo r) AS resumo,
      (SELECT COUNT(*)::int FROM filtradas) AS total,
      COALESCE((SELECT json_agg(f) FROM (SELECT * FROM filtradas ORDER BY acao_atrasada DESC,contato_atrasado DESC,sem_responsavel DESC,proxima_acao_data NULLS FIRST,nome,id LIMIT 500) f),'[]'::json) AS pessoas`,
    [...e.valores,busca ? '%'+busca+'%' : null,filtro,cidade,congregacao,responsavel])).rows;
  res.json(rows[0]);
});
// Agenda unificada: compromissos já registrados, sem replicar dados nem gerar recorrências fictícias.
router.get('/agenda',async(req,res)=>{
  const u=req.usuario,e=escopoPessoa(u);
  const inicio=data(req.query.inicio,'Início',true),fim=data(req.query.fim,'Fim',true);
  const dias=(Date.parse(fim)-Date.parse(inicio))/86400000;
  if(dias<0||dias>62)throw erro(400,'Escolha um período de até 63 dias.');
  const cidade=id(req.query.cidade_id,'Cidade',true);
  const {rows}=await db.query(`WITH agenda AS (
    SELECT 'ACAO'::text AS tipo,p.id AS referencia,p.proxima_acao AS titulo,p.nome AS detalhe,
      p.proxima_acao_data AS inicio,p.proxima_acao_data AS fim,NULL::time AS hora_inicio,NULL::time AS hora_fim,
      p.cidade_id,ci.nome AS cidade,g.nome AS congregacao,r.nome AS responsavel,
      p.status::text AS situacao,NULL::text AS local
    FROM pessoas p JOIN cidades ci ON ci.id=p.cidade_id LEFT JOIN congregacoes g ON g.id=p.congregacao_id
      LEFT JOIN usuarios r ON r.id=p.responsavel_id
    WHERE ${e.sql} AND p.proxima_acao IS NOT NULL AND p.proxima_acao_data BETWEEN $4 AND $5
    UNION ALL
    SELECT 'CAMPANHA',c.id,c.nome,NULL::text,c.inicio,GREATEST(c.inicio,COALESCE(c.fim,c.inicio)),NULL::time,NULL::time,
      c.cidade_id,ci.nome,NULL::text,r.nome,c.status::text,c.local
    FROM campanhas c JOIN cidades ci ON ci.id=c.cidade_id LEFT JOIN usuarios r ON r.id=c.responsavel_id
    WHERE c.denominacao_id=$1 AND ($2::bigint IS NULL OR c.cidade_id=$2)
      AND ($3::bigint IS NULL OR c.criado_por=$3 OR c.responsavel_id=$3 OR EXISTS(SELECT 1 FROM campanha_colaboradores cc WHERE cc.campanha_id=c.id AND cc.usuario_id=$3))
      AND c.inicio<=$5 AND GREATEST(c.inicio,COALESCE(c.fim,c.inicio))>=$4
    UNION ALL
    SELECT 'AULA',t.id,l.titulo,t.nome,a.data_aula,a.data_aula,a.hora_inicio,a.hora_fim,
      t.cidade_id,ci.nome,g.nome,r.nome,
      CASE WHEN t.status='CANCELADA' THEN 'CANCELADA' WHEN a.professora_confirmou THEN 'REALIZADA' ELSE t.status END,a.local
    FROM aulas_ministradas a JOIN turmas t ON t.id=a.turma_id JOIN licoes l ON l.id=a.licao_id
      JOIN cidades ci ON ci.id=t.cidade_id LEFT JOIN congregacoes g ON g.id=t.congregacao_id
      LEFT JOIN usuarios r ON r.id=t.professor_id
    WHERE t.denominacao_id=$1 AND ($2::bigint IS NULL OR t.cidade_id=$2)
      AND ($3::bigint IS NULL OR t.professor_id=$3 OR t.co_professor_id=$3)
      AND $7::boolean AND a.data_aula BETWEEN $4 AND $5
    UNION ALL
    SELECT ev.categoria,ev.id,ev.titulo,ev.descricao,ev.inicio,ev.fim,ev.hora_inicio,ev.hora_fim,
      ev.cidade_id,ci.nome,g.nome,r.nome,ev.status,ev.local
    FROM agenda_eventos_administrativos ev JOIN cidades ci ON ci.id=ev.cidade_id
      LEFT JOIN congregacoes g ON g.id=ev.congregacao_id LEFT JOIN usuarios r ON r.id=ev.responsavel_id
    WHERE ev.denominacao_id=$1 AND ($2::bigint IS NULL OR ev.cidade_id=$2)
      AND ($3::bigint IS NULL OR ev.criado_por=$3 OR ev.responsavel_id=$3)
      AND ev.inicio<=$5 AND ev.fim>=$4
    UNION ALL
    SELECT 'TAREFA',ta.id,ta.titulo,NULL::text,ta.prazo,ta.prazo,NULL::time,NULL::time,
      ta.cidade_id,ci.nome,NULL::text,r.nome,ta.status,NULL::text
    FROM tarefas_equipes ta JOIN cidades ci ON ci.id=ta.cidade_id LEFT JOIN usuarios r ON r.id=ta.responsavel_id
    WHERE ta.denominacao_id=$1 AND ($2::bigint IS NULL OR ta.cidade_id=$2)
      AND ($3::bigint IS NULL OR ta.responsavel_id=$3 OR ta.criado_por=$3)
      AND ta.prazo BETWEEN $4 AND $5 AND ta.status NOT IN ('CONCLUIDA','CANCELADA')
  ) SELECT *,COUNT(*) OVER()::int AS total FROM agenda WHERE ($6::bigint IS NULL OR cidade_id=$6)
    ORDER BY inicio,hora_inicio NULLS FIRST,tipo,titulo,referencia LIMIT 1000`,
    [...e.valores,inicio,fim,cidade,u.nivel===4||pode(u,'discipulado.turmas')]);
  res.json({inicio,fim,total:rows[0]?.total??0,eventos:rows.map(({total,...r})=>r)});
});
const categoriasAgenda=['CULTO','REUNIAO','CONGRESSO','EVENTO','ADMINISTRATIVO'];
const situacoesAgenda=['PLANEJADO','CONFIRMADO','REALIZADO','CANCELADO'];
const gerenciaAgenda=u=>u.nivel<=3&&pode(u,'agenda.gerenciar');
async function eventoAgenda(u,k,client=db){
 const ev=(await client.query(`SELECT * FROM agenda_eventos_administrativos WHERE id=$1 AND denominacao_id=$2
 AND ($3::bigint IS NULL OR cidade_id=$3) AND ($4::bigint IS NULL OR criado_por=$4 OR responsavel_id=$4)
 ${client!==db?'FOR UPDATE':''}`,[id(k),u.denominacao_id,u.nivel===1?null:u.cidade_id,u.nivel===4?u.id:null])).rows[0];
 if(!ev)throw erro(404,'Evento não encontrado.');
 return ev;
}
router.get('/agenda/opcoes',async(req,res)=>{
 const u=req.usuario;
 if(!gerenciaAgenda(u))throw erro(403,'Sem permissão para gerenciar eventos.');
 const cidade=id(req.query.cidade_id,'Cidade');
 const c=(await db.query('SELECT id FROM cidades WHERE id=$1 AND denominacao_id=$2 AND ($3::bigint IS NULL OR id=$3)',[cidade,u.denominacao_id,u.nivel===1?null:u.cidade_id])).rows[0];
 if(!c)throw erro(404,'Cidade não encontrada.');
 const [g,r]=await Promise.all([
  db.query('SELECT id,nome FROM congregacoes WHERE cidade_id=$1 AND denominacao_id=$2 ORDER BY nome',[cidade,u.denominacao_id]),
  db.query('SELECT id,nome FROM usuarios WHERE cidade_id=$1 AND denominacao_id=$2 AND ativo AND nivel BETWEEN 1 AND 4 ORDER BY nome',[cidade,u.denominacao_id])
 ]);
 res.json({congregacoes:g.rows,responsaveis:r.rows});
});
router.get('/agenda/eventos/:id',async(req,res)=>res.json({evento:await eventoAgenda(req.usuario,req.params.id),pode_editar:gerenciaAgenda(req.usuario)}));
function horaAgenda(v){
 if(v==null||v==='')return null;
 if(!/^([01]\d|2[0-3]):[0-5]\d$/.test(String(v)))throw erro(400,'Horário inválido. Use HH:MM.');
 return v;
}
async function validarEvento(u,b,client){
 const cidade=id(b.cidade_id,'Cidade');
 if(!(await client.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2 AND ($3::bigint IS NULL OR id=$3)',[cidade,u.denominacao_id,u.nivel===1?null:u.cidade_id])).rowCount)throw erro(404,'Cidade não encontrada.');
 const g=id(b.congregacao_id,'Congregação',true);
 if(g&&!(await client.query('SELECT 1 FROM congregacoes WHERE id=$1 AND cidade_id=$2 AND denominacao_id=$3',[g,cidade,u.denominacao_id])).rowCount)throw erro(400,'Congregação inválida.');
 const r=await usuarioDaCidade(u,b.responsavel_id,cidade,client);
 const inicio=data(b.inicio,'Início',true),fim=data(b.fim||b.inicio,'Fim',true);
 const hi=horaAgenda(b.hora_inicio),hf=horaAgenda(b.hora_fim);
 if(fim<inicio||hf&&(!hi||fim===inicio&&hf<=hi))throw erro(400,'Período ou horário final inválido.');
 if(!categoriasAgenda.includes(b.categoria)||!situacoesAgenda.includes(b.status))throw erro(400,'Categoria ou situação inválida.');
 return [cidade,g,r,b.categoria,texto(b.titulo,160,'Título',true),texto(b.descricao,4000,'Descrição'),inicio,fim,hi,hf,texto(b.local,200,'Local'),b.status];
}
router.post('/agenda/eventos',async(req,res)=>{
 const u=req.usuario;if(!gerenciaAgenda(u))throw erro(403,'Sem permissão para gerenciar eventos.');
 const result=await transacao(async client=>{
 const values=await validarEvento(u,req.body,client);
 return (await client.query(`INSERT INTO agenda_eventos_administrativos(cidade_id,congregacao_id,responsavel_id,categoria,titulo,descricao,inicio,fim,hora_inicio,hora_fim,local,status,denominacao_id,criado_por)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14) RETURNING id`,[...values,u.denominacao_id,u.id])).rows[0];
 });
 res.status(201).json(result);
});
router.put('/agenda/eventos/:id',async(req,res)=>{
 const u=req.usuario;if(!gerenciaAgenda(u))throw erro(403,'Sem permissão para gerenciar eventos.');
 await transacao(async client=>{
 const ev=await eventoAgenda(u,req.params.id,client);
 const values=await validarEvento(u,req.body,client);
 await client.query(`UPDATE agenda_eventos_administrativos SET cidade_id=$1,congregacao_id=$2,responsavel_id=$3,categoria=$4,titulo=$5,descricao=$6,inicio=$7,fim=$8,hora_inicio=$9,hora_fim=$10,local=$11,status=$12 WHERE id=$13`,[...values,ev.id]);
 });
 res.json({ok:true});
});

// Tarefas: gestão autorizada e execução pelo responsável.
const gerenciaTarefas=u=>u.nivel<=3&&pode(u,'agenda.gerenciar');
function escopoTarefa(u){
 return [u.denominacao_id,u.nivel===1?null:u.cidade_id,u.nivel===4?u.id:null];
}
async function tarefa(u,k,client=db){
 const r=(await client.query(`SELECT * FROM tarefas_equipes WHERE id=$4 AND denominacao_id=$1
 AND ($2::bigint IS NULL OR cidade_id=$2) AND ($3::bigint IS NULL OR responsavel_id=$3 OR criado_por=$3)
 ${client!==db?'FOR UPDATE':''}`,[...escopoTarefa(u),id(k)])).rows[0];
 if(!r)throw erro(404,'Tarefa não encontrada.');
 return r;
}
router.get('/tarefas',async(req,res)=>{
 const u=req.usuario;
 const {rows}=await db.query(`WITH base AS (
 SELECT t.*,r.nome AS responsavel,c.nome AS cidade,
 (t.status IN ('PENDENTE','ANDAMENTO') AND t.prazo<(NOW() AT TIME ZONE 'America/Recife')::date) AS atrasada
 FROM tarefas_equipes t JOIN cidades c ON c.id=t.cidade_id LEFT JOIN usuarios r ON r.id=t.responsavel_id
 WHERE t.denominacao_id=$1 AND ($2::bigint IS NULL OR t.cidade_id=$2)
 AND ($3::bigint IS NULL OR t.responsavel_id=$3 OR t.criado_por=$3)
 ), resumo AS (SELECT COUNT(*) FILTER(WHERE status='PENDENTE' AND NOT atrasada)::int AS pendentes,
 COUNT(*) FILTER(WHERE status='ANDAMENTO' AND NOT atrasada)::int AS andamento,
 COUNT(*) FILTER(WHERE atrasada)::int AS atrasadas, COUNT(*) FILTER(WHERE status='CONCLUIDA')::int AS concluidas FROM base)
 SELECT (SELECT row_to_json(resumo) FROM resumo) AS resumo,
 COALESCE((SELECT json_agg(q) FROM (SELECT * FROM base ORDER BY atrasada DESC,prazo,id DESC LIMIT 500) q),'[]'::json) AS tarefas`,escopoTarefa(u));
 res.json({...rows[0],pode_gerenciar:gerenciaTarefas(u)});
});
router.post('/tarefas',async(req,res)=>{
 const u=req.usuario,b=req.body;
 if(!gerenciaTarefas(u))throw erro(403,'Sem permissão para delegar tarefas.');
 const result=await transacao(async client=>{
 const cidade=id(b.cidade_id,'Cidade');
 if(!(await client.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2 AND ($3::bigint IS NULL OR id=$3)',[cidade,u.denominacao_id,u.nivel===1?null:u.cidade_id])).rowCount)throw erro(404,'Cidade não encontrada.');
 const responsavel=await usuarioDaCidade(u,id(b.responsavel_id,'Responsável'),cidade,client);
 const prioridade=b.prioridade||'NORMAL';
 if(!['BAIXA','NORMAL','ALTA'].includes(prioridade))throw erro(400,'Prioridade inválida.');
 const t=(await client.query(`INSERT INTO tarefas_equipes(denominacao_id,cidade_id,responsavel_id,criado_por,titulo,descricao,prazo,prioridade)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id`,[u.denominacao_id,cidade,responsavel,u.id,texto(b.titulo,160,'Título',true),texto(b.descricao,4000,'Descrição'),data(b.prazo,'Prazo',true),prioridade])).rows[0];
 await client.query("INSERT INTO tarefas_historico(tarefa_id,usuario_id,status) VALUES($1,$2,'PENDENTE')",[t.id,u.id]);
 return t;
 });res.status(201).json(result);
});
// Desempenho por vencimento; situação atual, sem canceladas.
router.get('/tarefas/desempenho',async(req,res)=>{
 const u=req.usuario;
 if(!gerenciaTarefas(u)&&!(u.nivel<=3&&pode(u,'relatorios.ver')))throw erro(403,'Sem permissão para consultar desempenho.');
 const inicio=data(req.query.inicio,'Início',true),fim=data(req.query.fim,'Fim',true);
 if(fim<inicio||(Date.parse(fim)-Date.parse(inicio))/86400000>366)throw erro(400,'Escolha um período de até 367 dias.');
 const cidade=id(req.query.cidade_id,'Cidade',true),responsavel=id(req.query.responsavel_id,'Responsável',true);
 const {rows}=await db.query(`WITH base AS (
 SELECT t.*,c.nome AS cidade,COALESCE(r.nome,'Sem responsável') AS responsavel,
 t.status='CONCLUIDA' AS concluida,
 (t.status='CONCLUIDA' AND (t.concluido_em AT TIME ZONE 'America/Recife')::date<=t.prazo) AS no_prazo,
 (t.status IN ('PENDENTE','ANDAMENTO') AND t.prazo<(NOW() AT TIME ZONE 'America/Recife')::date) AS atrasada
 FROM tarefas_equipes t JOIN cidades c ON c.id=t.cidade_id LEFT JOIN usuarios r ON r.id=t.responsavel_id
 WHERE t.denominacao_id=$1 AND ($2::bigint IS NULL OR t.cidade_id=$2)
 AND t.prazo BETWEEN $3 AND $4 AND ($5::bigint IS NULL OR t.cidade_id=$5)
 AND ($6::bigint IS NULL OR t.responsavel_id=$6) AND t.status<>'CANCELADA'
 ), agrupado AS (
 SELECT CASE WHEN GROUPING(cidade_id)=1 THEN 'TOTAL' WHEN GROUPING(responsavel_id)=1 THEN 'CIDADE' ELSE 'RESPONSAVEL' END AS grupo,
 cidade_id,cidade,responsavel_id,responsavel,
 COUNT(*)::int AS total,COUNT(*) FILTER(WHERE concluida)::int AS concluidas,
 COUNT(*) FILTER(WHERE no_prazo)::int AS no_prazo,COUNT(*) FILTER(WHERE atrasada)::int AS atrasadas,
 COUNT(*) FILTER(WHERE status='PENDENTE' AND NOT atrasada)::int AS pendentes,
 COUNT(*) FILTER(WHERE status='ANDAMENTO' AND NOT atrasada)::int AS andamento,
 ROUND(100.0*COUNT(*) FILTER(WHERE concluida)/NULLIF(COUNT(*),0),1) AS taxa_conclusao,
 ROUND(100.0*COUNT(*) FILTER(WHERE no_prazo)/NULLIF(COUNT(*) FILTER(WHERE concluida),0),1) AS taxa_prazo
 FROM base GROUP BY GROUPING SETS ((),(cidade_id,cidade),(cidade_id,cidade,responsavel_id,responsavel))
 ) SELECT * FROM agrupado ORDER BY grupo,concluidas DESC,cidade,responsavel`,[u.denominacao_id,u.nivel===1?null:u.cidade_id,inicio,fim,cidade,responsavel]);
 res.json({inicio,fim,resumo:rows.find(r=>r.grupo==='TOTAL'),cidades:rows.filter(r=>r.grupo==='CIDADE'),responsaveis:rows.filter(r=>r.grupo==='RESPONSAVEL')});
});

router.get('/tarefas/:id',async(req,res)=>{
 const u=req.usuario,t=await tarefa(u,req.params.id);
 const {rows}=await db.query(`SELECT h.status,h.observacao,h.criado_em,a.nome AS autor FROM tarefas_historico h
 LEFT JOIN usuarios a ON a.id=h.usuario_id WHERE h.tarefa_id=$1 ORDER BY h.id DESC LIMIT 100`,[t.id]);
 res.json({tarefa:t,historico:rows,pode_gerenciar:gerenciaTarefas(u),pode_executar:String(t.responsavel_id)===String(u.id)});
});
router.put('/tarefas/:id/status',async(req,res)=>{
 const u=req.usuario,b=req.body;
 await transacao(async client=>{
 const t=await tarefa(u,req.params.id,client),gestor=gerenciaTarefas(u),responsavel=String(t.responsavel_id)===String(u.id);
 if(!gestor&&!responsavel)throw erro(403,'Sem permissão para alterar esta tarefa.');
 const allowed={PENDENTE:['ANDAMENTO','CANCELADA'],ANDAMENTO:['CONCLUIDA','CANCELADA'],CONCLUIDA:[],CANCELADA:[]};
 if(!allowed[t.status].includes(b.status))throw erro(409,'Transição de situação inválida.');
 if(b.status==='CANCELADA'&&!gestor)throw erro(403,'Somente a gestão pode cancelar.');
 await client.query(`UPDATE tarefas_equipes SET status=$2::varchar,
 iniciado_em=CASE WHEN $2::varchar='ANDAMENTO' THEN NOW() ELSE iniciado_em END,
 concluido_em=CASE WHEN $2::varchar='CONCLUIDA' THEN NOW() ELSE concluido_em END WHERE id=$1`,[t.id,b.status]);
 await client.query('INSERT INTO tarefas_historico(tarefa_id,usuario_id,status,observacao) VALUES($1,$2,$3,$4)',[t.id,u.id,b.status,texto(b.observacao,4000,'Observação')]);
 });res.json({ok:true});
});

// Avisos operacionais: contadores atuais, sem armazenar cópias de dados pessoais.
async function avisosOperacionais(u){
  const e=escopoPessoa(u);
  const {rows}=await db.query(`WITH hoje AS (SELECT (NOW() AT TIME ZONE 'America/Recife')::date AS dia),
    pessoas_base AS (
      SELECT p.id,p.responsavel_id,p.proxima_acao_data,p.data_conversao,c.prazo_contato_dias,
        COALESCE(r.ativo,FALSE) AS responsavel_ativo,${CONTATO} AS ultimo_contato
      FROM pessoas p JOIN cidades c ON c.id=p.cidade_id LEFT JOIN usuarios r ON r.id=p.responsavel_id
      WHERE ${e.sql} AND ${PUBLICO_ACOMPANHAMENTO}
    ), pessoas_contagem AS (
      SELECT COUNT(*) FILTER(WHERE p.proxima_acao_data=h.dia)::int AS acoes_hoje,
        md5(string_agg(p.id||':'||p.proxima_acao_data,',' ORDER BY p.id) FILTER(WHERE p.proxima_acao_data=h.dia)) AS chave_acoes_hoje,
        COUNT(*) FILTER(WHERE p.proxima_acao_data<h.dia OR (p.ultimo_contato IS NULL AND h.dia>p.data_conversao+p.prazo_contato_dias))::int AS atrasados,
        md5(string_agg(concat_ws(':',p.id,p.proxima_acao_data,p.data_conversao,p.prazo_contato_dias),',' ORDER BY p.id) FILTER(WHERE p.proxima_acao_data<h.dia OR (p.ultimo_contato IS NULL AND h.dia>p.data_conversao+p.prazo_contato_dias))) AS chave_atrasados,
        COUNT(*) FILTER(WHERE NOT p.responsavel_ativo)::int AS sem_responsavel,
        md5(string_agg(concat_ws(':',p.id,p.responsavel_id),',' ORDER BY p.id) FILTER(WHERE NOT p.responsavel_ativo)) AS chave_sem_responsavel,
        COUNT(*) FILTER(WHERE p.ultimo_contato IS NULL)::int AS primeiro_contato,
        md5(string_agg(p.id::text,',' ORDER BY p.id) FILTER(WHERE p.ultimo_contato IS NULL)) AS chave_primeiro_contato
      FROM pessoas_base p CROSS JOIN hoje h
    ), aulas_contagem AS (
      SELECT COUNT(*) FILTER(WHERE a.data_aula=h.dia)::int AS aulas_hoje,
        md5(string_agg(concat_ws(':',a.id,a.data_aula,a.hora_inicio,a.hora_fim,a.tipo_aula),',' ORDER BY a.id) FILTER(WHERE a.data_aula=h.dia)) AS chave_aulas_hoje,
        COUNT(*) FILTER(WHERE a.data_aula<h.dia)::int AS aulas_atrasadas,
        md5(string_agg(concat_ws(':',a.id,a.data_aula,a.hora_inicio,a.hora_fim,a.tipo_aula),',' ORDER BY a.id) FILTER(WHERE a.data_aula<h.dia)) AS chave_aulas_atrasadas,
        COUNT(*) FILTER(WHERE a.data_aula>h.dia AND a.data_aula<=h.dia+7)::int AS aulas_proximas,
        md5(string_agg(concat_ws(':',a.id,a.data_aula,a.hora_inicio,a.hora_fim,a.tipo_aula),',' ORDER BY a.id) FILTER(WHERE a.data_aula>h.dia AND a.data_aula<=h.dia+7)) AS chave_aulas_proximas
      FROM aulas_ministradas a JOIN turmas t ON t.id=a.turma_id CROSS JOIN hoje h
      WHERE t.denominacao_id=$1 AND ($2::bigint IS NULL OR t.cidade_id=$2)
        AND ($3::bigint IS NULL OR t.professor_id=$3 OR t.co_professor_id=$3)
        AND $4::boolean AND t.status IN ('ATIVA','PLANEJAMENTO') AND NOT a.professora_confirmou
    ), campanhas_contagem AS (
      SELECT COUNT(*)::int AS campanhas_hoje,
        md5(string_agg(concat_ws(':',c.id,c.inicio,c.fim,c.status),',' ORDER BY c.id)) AS chave_campanhas_hoje FROM campanhas c CROSS JOIN hoje h
      WHERE c.denominacao_id=$1 AND ($2::bigint IS NULL OR c.cidade_id=$2)
        AND ($3::bigint IS NULL OR c.criado_por=$3 OR c.responsavel_id=$3 OR EXISTS(SELECT 1 FROM campanha_colaboradores cc WHERE cc.campanha_id=c.id AND cc.usuario_id=$3))
        AND c.status IN ('PLANEJADA','EM_ANDAMENTO') AND c.inicio<=h.dia AND GREATEST(c.inicio,COALESCE(c.fim,c.inicio))>=h.dia
    ) SELECT h.dia, p.*, a.*, c.* FROM hoje h CROSS JOIN pessoas_contagem p CROSS JOIN aulas_contagem a CROSS JOIN campanhas_contagem c`,
    [...e.valores,u.nivel===4||pode(u,'discipulado.turmas')]);
  const dados=rows[0],avisos=[];
  const informativos=new Set(['campanhas_hoje','aulas_proximas']);
  for(const categoria of ['acoes_hoje','aulas_hoje','campanhas_hoje','atrasados','sem_responsavel','primeiro_contato','aulas_atrasadas','aulas_proximas']){
    if(dados[categoria]>0)avisos.push({categoria,total:dados[categoria],exige_acao:!informativos.has(categoria),chave:chaveAviso(['OPERACIONAL',u.denominacao_id,u.cidade_id,categoria,dados['chave_'+categoria]])});
    delete dados['chave_'+categoria];
  }
  // Leituras antigas nunca encerram pendências de trabalho: estas são recalculadas.
  const list=(await leituras(u,'OPERACIONAL',avisos)).map(a=>a.exige_acao?{...a,lido_em:null}:a);
  const pendencias=list.filter(a=>a.exige_acao).reduce((n,a)=>n+a.total,0);
  const nao_lidos=list.filter(a=>!a.exige_acao&&!a.lido_em).length;
  return {...dados,avisos:list,pendencias,nao_lidos,total_sino:pendencias+nao_lidos};
}
router.get('/avisos',async(req,res)=>res.json(await avisosOperacionais(req.usuario)));
router.put('/avisos/ler',async(req,res)=>{
  const u=req.usuario;
  await registrarLeitura(u,'OPERACIONAL',req.body.chave,(await avisosOperacionais(u)).avisos.filter(a=>!a.exige_acao));
  res.json({ok:true});
});
router.get('/responsaveis', async(req,res)=>{
  const e=escopoPessoa(req.usuario);
  const cidade=id(req.query.cidade_id,'Cidade',true),cong=id(req.query.congregacao_id,'Congregação',true);
  const {rows}=await db.query(`SELECT DISTINCT u.id,u.nome FROM pessoas p JOIN usuarios u ON u.id=p.responsavel_id
    WHERE ${e.sql} AND ${PUBLICO_ACOMPANHAMENTO}
      AND ($4::bigint IS NULL OR p.cidade_id=$4) AND ($5::bigint IS NULL OR p.congregacao_id=$5)
    ORDER BY u.nome,u.id`,[...e.valores,cidade,cong]);
  res.json({responsaveis:rows});
});
router.put('/pessoas/:id/responsavel',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel>3||!pode(u,'discipulado.gerenciar'))throw erro(403,'Somente a gestão pode encaminhar pessoas.');
  if(!Object.hasOwn(req.body,'responsavel_id'))throw erro(400,'Informe o responsável ou escolha sem responsável.');
  await transacao(async client=>{
    const p=await pessoa(u,req.params.id,client);
    const responsavel=await usuarioDaCidade(u,req.body.responsavel_id,p.cidade_id,client);
    if(String(responsavel||'')===String(p.responsavel_id||''))return;
    await client.query('UPDATE pessoas SET responsavel_id=$1 WHERE id=$2',[responsavel,p.id]);
    await client.query("INSERT INTO pessoa_acompanhamentos(pessoa_id,usuario_id,tipo,observacao) VALUES($1,$2,'ENCAMINHAMENTO',$3)",[p.id,u.id,responsavel?'Responsável atualizado.':'Responsável removido.']);
  });
  res.json({ok:true});
});
router.get('/pessoas/:id/responsaveis', async(req,res)=>{
  const u=req.usuario,p=await pessoa(u,req.params.id);
  if(u.nivel>3||!pode(u,'discipulado.gerenciar'))throw erro(403,'Somente a gestão pode encaminhar pessoas.');
  const {rows}=await db.query('SELECT id,nome,nivel FROM usuarios WHERE denominacao_id=$1 AND cidade_id=$2 AND ativo AND nivel BETWEEN 1 AND 4 ORDER BY nome',[u.denominacao_id,p.cidade_id]);
  res.json({responsaveis:rows});
});
router.put('/prazo', async (req,res) => {
  const u = req.usuario;
  if (u.nivel > 2 || !pode(u,'config.gerenciar')) throw erro(403,'Somente a administração ou gestão local pode ajustar o prazo.');
  const cidadeId = u.nivel === 1 ? id(req.body.cidade_id,'Cidade') : u.cidade_id;
  const prazo = Number(req.body.dias);
  if (!Number.isInteger(prazo) || prazo < 1 || prazo > 90) throw erro(400,'Informe um prazo entre 1 e 90 dias.');
  const r = await db.query('UPDATE cidades SET prazo_contato_dias = $1 WHERE id = $2 AND denominacao_id = $3 RETURNING id',
    [prazo,cidadeId,u.denominacao_id]);
  if (!r.rowCount) throw erro(404,'Cidade não encontrada.');
  res.json({ok:true});
});
// Cuidado pastoral: lista de pessoas afastadas dentro do mesmo escopo de acompanhamento.
router.get('/cuidado',async(req,res)=>{
 const u=req.usuario,e=escopoPessoa(u),cidade=id(req.query.cidade_id,'Cidade',true);
 const {rows}=await db.query(`WITH base AS (
 SELECT p.id,p.nome,p.data_afastamento,p.etapa_antes_afastar,p.proxima_acao,p.proxima_acao_data,
 p.cidade_id,ci.nome AS cidade,g.nome AS congregacao,r.nome AS responsavel,
 COALESCE(r.ativo,FALSE) AS responsavel_ativo,
 GREATEST((SELECT MAX(a.data) FROM pessoa_acompanhamentos a WHERE a.pessoa_id=p.id AND a.tipo IN ('CONTATO','VISITA','AULA') AND a.data>=p.data_afastamento),
 (SELECT MAX(v.data) FROM visitas v WHERE v.pessoa_id=p.id AND v.data>=p.data_afastamento)) AS ultimo_contato,
 (NOW() AT TIME ZONE 'America/Recife')::date AS hoje
 FROM pessoas p JOIN cidades ci ON ci.id=p.cidade_id LEFT JOIN congregacoes g ON g.id=p.congregacao_id
 LEFT JOIN usuarios r ON r.id=p.responsavel_id AND r.denominacao_id=p.denominacao_id AND r.cidade_id=p.cidade_id
 WHERE ${e.sql} AND p.status='AFASTADO' AND ($4::bigint IS NULL OR p.cidade_id=$4)
 ), resumo AS (
 SELECT COUNT(*)::int AS afastados,COUNT(*) FILTER(WHERE NOT responsavel_ativo)::int AS sem_responsavel,
 COUNT(*) FILTER(WHERE ultimo_contato IS NULL)::int AS sem_contato,
 COUNT(*) FILTER(WHERE proxima_acao_data<hoje)::int AS atrasados FROM base
 ) SELECT (SELECT row_to_json(resumo) FROM resumo) AS resumo,
 COALESCE((SELECT json_agg(q) FROM (SELECT *,hoje-COALESCE(ultimo_contato,data_afastamento) AS dias_sem_contato
 FROM base ORDER BY responsavel_ativo,ultimo_contato NULLS FIRST,data_afastamento NULLS LAST,id LIMIT 500) q),'[]'::json) AS pessoas`,[...e.valores,cidade]);
 res.json(rows[0]);
});

router.get('/pessoas/:id', async (req,res) => {
  const u = req.usuario, p = await pessoa(u,req.params.id);
  const [historico,campanhas,detalhe,resumo,formacao,aulas,afastamentos] = await Promise.all([
    db.query(`SELECT * FROM (
      SELECT a.id::text AS id,a.tipo,a.data,a.observacao,u.nome AS usuario_nome,a.criado_em FROM pessoa_acompanhamentos a
      LEFT JOIN usuarios u ON u.id = a.usuario_id WHERE a.pessoa_id = $1
      UNION ALL SELECT 'visita-' || v.id,'VISITA',v.data,COALESCE(v.observacao,'Visita registrada'),u.nome,v.data::timestamptz
      FROM visitas v LEFT JOIN usuarios u ON u.id = v.usuario_id WHERE v.pessoa_id = $1
    ) h ORDER BY data DESC,criado_em DESC LIMIT 100`,[p.id]),
    db.query(`SELECT c.id,c.nome,cp.registrado_em FROM campanha_pessoas cp JOIN campanhas c ON c.id = cp.campanha_id
      WHERE cp.pessoa_id = $1 AND c.denominacao_id = $2 AND c.cidade_id = $3 ORDER BY cp.registrado_em`,
      [p.id,u.denominacao_id,p.cidade_id]),
    db.query(`SELECT u.nome AS responsavel_nome,g.nome AS congregacao,c.nome AS cidade,${CONTATO} AS ultimo_contato
      FROM pessoas p JOIN cidades c ON c.id=p.cidade_id LEFT JOIN usuarios u ON u.id=p.responsavel_id
      LEFT JOIN congregacoes g ON g.id=p.congregacao_id WHERE p.id=$1`,[p.id]),
    db.query(`SELECT (SELECT COUNT(*) FROM visitas WHERE pessoa_id=$1)::int AS visitas,
      (SELECT COUNT(*) FROM pessoa_acompanhamentos WHERE pessoa_id=$1 AND tipo='CONTATO')::int AS contatos,
      (SELECT COUNT(*) FROM pessoa_acompanhamentos WHERE pessoa_id=$1 AND tipo='AULA')::int AS aulas_individuais`,[p.id]),
    db.query(`SELECT i.id,t.nome AS turma,i.status,i.data_inscricao,i.data_conclusao,
      COUNT(pa.id)::int AS frequencia_registrada,COUNT(pa.id) FILTER(WHERE pa.presente)::int AS presencas,
      COUNT(pa.id) FILTER(WHERE NOT pa.presente)::int AS faltas
      FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id
      LEFT JOIN presenca_aulas pa ON pa.inscricao_id=i.id
      LEFT JOIN aulas_ministradas am ON am.id=pa.aula_id
      WHERE i.pessoa_id=$1 AND t.denominacao_id=$2 AND t.cidade_id=$3
      AND (pa.id IS NULL OR am.turma_id=t.id)
      GROUP BY i.id,t.nome ORDER BY i.data_inscricao DESC,i.id DESC`,[p.id,u.denominacao_id,p.cidade_id]),
    db.query(`SELECT am.data_aula AS data,l.titulo,t.nome AS turma,pa.presente
      FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id JOIN presenca_aulas pa ON pa.inscricao_id=i.id
      JOIN aulas_ministradas am ON am.id=pa.aula_id AND am.turma_id=t.id JOIN licoes l ON l.id=am.licao_id
      WHERE i.pessoa_id=$1 AND t.denominacao_id=$2 AND t.cidade_id=$3
      ORDER BY am.data_aula DESC,am.id DESC LIMIT 100`,[p.id,u.denominacao_id,p.cidade_id]),
    db.query('SELECT etapa_anterior,data_afastamento,data_retorno FROM pessoa_afastamentos WHERE pessoa_id=$1 AND denominacao_id=$2 ORDER BY id DESC LIMIT 100',[p.id,u.denominacao_id])
  ]);
  const batismo=await situacaoBatismo(db,p);
  res.json({batismo,pessoa:{...p,...detalhe.rows[0]},historico:historico.rows,campanhas:campanhas.rows,resumo:resumo.rows[0],formacao:formacao.rows,aulas:aulas.rows,afastamentos:afastamentos.rows,
    pode_registrar:podeAcompanhar(u,p),pode_encaminhar:u.nivel<=3 && pode(u,'discipulado.gerenciar'),
    pode_excluir:pode(u,'pessoas.excluir'),pode_alterar_etapa:pode(u,'pessoas.editar'),pode_registrar_batismo:u.nivel<=2&&pode(u,'batismo.registrar')});
});
router.put('/pessoas/:id/plano', async (req,res) => {
  const u = req.usuario;
  await transacao(async client => {
    const p = await pessoa(u,req.params.id,client);
    if (!podeAcompanhar(u,p)) throw erro(403,'Você não tem permissão para acompanhar esta pessoa.');
    const acao = texto(req.body.proxima_acao,200,'Próxima ação'), quando = data(req.body.proxima_acao_data,'Data da próxima ação');
    if (!!acao !== !!quando) throw erro(400,'Informe a ação e a data juntas, ou deixe ambas vazias.');
    let responsavel = p.responsavel_id;
    if (Object.prototype.hasOwnProperty.call(req.body,'responsavel_id')) {
      if (u.nivel === 4 && String(req.body.responsavel_id || '') !== String(p.responsavel_id || ''))
        throw erro(403,'Somente a coordenação pode trocar o responsável.');
      responsavel = await usuarioDaCidade(u,req.body.responsavel_id,p.cidade_id,client);
    }
    await client.query('UPDATE pessoas SET responsavel_id=$1,proxima_acao=$2,proxima_acao_data=$3 WHERE id=$4',[responsavel,acao,quando,p.id]);
    await client.query(`INSERT INTO pessoa_acompanhamentos (pessoa_id,usuario_id,tipo,observacao)
      VALUES ($1,$2,'ENCAMINHAMENTO',$3)`,[p.id,u.id, 'Plano atualizado. ' + (acao ? 'Próxima ação: '+acao+' em '+quando+'.' : 'Sem próxima ação agendada.')]);
  });
  res.json({ok:true});
});
router.post('/pessoas/:id/registros', async (req,res) => {
  const u=req.usuario,b=req.body;
  if (!TIPOS.includes(b.tipo)) throw erro(400,'Tipo de registro inválido.');
  const quando=data(b.data,'Data do registro',true),observacao=texto(b.observacao,4000,'Descrição do acompanhamento',true);
  const hoje = new Date().toLocaleDateString('en-CA',{timeZone:'America/Recife'});
  if (quando>hoje) throw erro(400,'Registre atividades realizadas até hoje. Use o plano para agendar.');
  const resultado=await transacao(async client => {
    const p=await pessoa(u,req.params.id,client);
    if (!podeAcompanhar(u,p)) throw erro(403,'Você não tem permissão para acompanhar esta pessoa.');
    const acao=texto(b.proxima_acao,200,'Próxima ação'),proxima=data(b.proxima_acao_data,'Próxima data');
    if (!!acao !== !!proxima) throw erro(400,'Informe a próxima ação e sua data juntas.');
    if (proxima && proxima<quando) throw erro(400,'A próxima ação não pode anteceder o registro.');
    if (b.tipo==='VISITA') {
      await client.query('INSERT INTO visitas (pessoa_id,usuario_id,data,observacao) VALUES ($1,$2,$3,$4)',[p.id,u.id,quando,observacao]);
    } else {
      await client.query('INSERT INTO pessoa_acompanhamentos (pessoa_id,usuario_id,tipo,data,observacao) VALUES ($1,$2,$3,$4,$5)',[p.id,u.id,b.tipo,quando,observacao]);
    }
    if (acao || b.concluir_acao === true) {
      await client.query('UPDATE pessoas SET proxima_acao=$1,proxima_acao_data=$2 WHERE id=$3',[acao,proxima,p.id]);
    }
    return {ok:true};
  });
  res.status(201).json(resultado);
});
module.exports=router;
