// Nível 4: Professor/Líder — Turmas, Alunos, Aulas e Acompanhamento
// Recursos completos para gerenciar aulas, presença, provas e diplomas.
const express = require('express');
const jwt = require('jsonwebtoken');
const router = express.Router();
const db = require('../db');
const { autenticar, pode, exigirNivel } = require('../auth');
const { erro, id, transacao, data, texto } = require('../acompanhamento');
const {pessoaDaConta,contaDaPessoa}=require('../pessoa_identidade');
const {chaveAviso,leituras,registrarLeitura}=require('../avisos_leitura');

const SEGREDO = () => process.env.JWT_SECRET || 'dev-inseguro';

// ======================== Autenticação e Acesso ========================
router.use(autenticar, (req,res,next)=>req.usuario.nivel===5?next():exigirNivel(1,2,3,4)(req,res,next));

// Habilitação docente vinculada à identidade autenticada, nunca a outro login.
router.get('/professor/cadastro',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel<1||u.nivel>4)throw erro(403,'Acesso restrito.');
  const {rowCount}=await db.query('SELECT 1 FROM professores_cadastro WHERE usuario_id=$1',[u.id]);
  res.json({cadastrado:u.nivel===4||rowCount>0});
});
router.post('/professor/cadastro',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel<1||u.nivel>4)throw erro(403,'Acesso restrito.');
  await db.query('INSERT INTO professores_cadastro(usuario_id) SELECT id FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND ativo ON CONFLICT(usuario_id) DO NOTHING',[u.id,u.denominacao_id]);
  res.json({cadastrado:true});
});
async function exigirDocente(u,turma){
  if(u.nivel<1||u.nivel>4||![turma.professor_id,turma.co_professor_id].some(p=>p!=null&&String(p)===String(u.id)))throw erro(403,'Apenas o professor ou auxiliar da turma pode ministrar aulas.');
  if(u.nivel!==4&&!(await db.query('SELECT 1 FROM professores_cadastro WHERE usuario_id=$1',[u.id])).rowCount)throw erro(403,'Cadastre-se como professor no Discipulado antes de ministrar aulas.');
}
// Carrega turma com verificação de acesso (professor ou coordenador)
async function carregarTurma(u, turmaId, client=db) {
  const turma = (await client.query(
    `SELECT t.*, cur.nome AS curriculo_nome, c.nome AS congregacao_nome
       FROM turmas t
       LEFT JOIN congregacoes c ON c.id = t.congregacao_id
       LEFT JOIN curriculos cur ON cur.id = t.curriculo_id
      WHERE t.id = $1 AND t.denominacao_id = $2 AND ($3::bigint IS NULL OR t.cidade_id = $3)`,
    [id(turmaId), u.denominacao_id, u.nivel===1?null:u.cidade_id]
  )).rows[0];
  
  if (!turma) return null;
  
  // Professor da turma ou Coordenador (nível 3) podem acessar
  const ehProfessor = String(turma.professor_id) === String(u.id) || String(turma.co_professor_id) === String(u.id);
  const ehCoordenador = u.nivel <= 3 && pode(u, 'discipulado.turmas');
  
  return ehProfessor || ehCoordenador ? turma : null;
}

// A própria conta de nível 4 já é docente. Níveis superiores aderem sem novo login.
async function docentes(u,city){
  return (await db.query(`SELECT x.id,x.nome,x.nivel,x.cidade_id FROM usuarios x
    WHERE x.denominacao_id=$1 AND ($2::bigint IS NULL OR x.cidade_id=$2) AND x.ativo
    AND (x.nivel=4 OR (x.nivel BETWEEN 1 AND 3 AND EXISTS(SELECT 1 FROM professores_cadastro p WHERE p.usuario_id=x.id)))
    ORDER BY x.nome,x.id`,[u.denominacao_id,city])).rows;
}
router.get('/professores',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel>3||!pode(u,'discipulado.turmas'))throw erro(403,'Sem permissão para selecionar professores.');
  if(u.nivel!==1&&!u.cidade_id)throw erro(409,'Defina a cidade de atuação.');
  const city=u.nivel===1?u.cidade_id||null:u.cidade_id;
  res.json({professores:await docentes(u,city)});
});

// ======================== TURMAS ========================

router.get('/progresso',async(req,res)=>{
  const u=req.usuario;
  if(![1,2,3,4].includes(u.nivel)||u.nivel!==1&&!u.cidade_id)throw erro(403,'Acesso restrito.');
  const geral=u.nivel<=3&&pode(u,'discipulado.turmas');
  const {rows}=await db.query(`SELECT i.id,i.status,i.data_diplomacao,p.nome,t.id AS turma_id,t.nome AS turma,
    t.modelo,c.nome AS cidade,cur.nome AS programa,ide_progresso(i.id) AS progresso,
    EXISTS(SELECT 1 FROM diplomas d WHERE d.inscricao_id=i.id) AS diplomado
    FROM inscricoes_turma i JOIN pessoas p ON p.id=i.pessoa_id JOIN turmas t ON t.id=i.turma_id
    JOIN cidades c ON c.id=t.cidade_id JOIN curriculos cur ON cur.id=t.curriculo_id
    WHERE t.denominacao_id=$1 AND p.denominacao_id=$1 AND p.cidade_id=t.cidade_id
      AND ($2::bigint IS NULL OR t.cidade_id=$2)
      AND ($3::bigint IS NULL OR t.professor_id=$3 OR t.co_professor_id=$3)
      AND i.status IN ('ATIVO','INSCRITO','CONCLUIDO') AND t.status<>'CANCELADA'
    ORDER BY c.nome,t.nome,p.nome,i.id`,[u.denominacao_id,u.nivel===1?null:u.cidade_id,geral?null:u.id]);
  res.json({alunos:rows,gestao:u.nivel<=2&&pode(u,'discipulado.turmas')});
});

// Listar turmas do professor
router.get('/turmas', async (req, res) => {
  const u = req.usuario;
  if (u.nivel > 4) return res.status(403).json({ erro: 'Acesso restrito.' });
  if(u.nivel!==1&&!u.cidade_id)throw erro(409,'Defina a cidade de atuação.');
  
  const query = u.nivel === 4
    ? `SELECT t.*, u.nome AS professor_nome, cu.nome AS curriculo_nome, COUNT(it.id)::int AS total_alunos,
         (SELECT COUNT(*) FROM aulas_ministradas a WHERE a.turma_id=t.id)::int AS aulas_total,
         (SELECT COUNT(*) FROM aulas_ministradas a WHERE a.turma_id=t.id AND a.professora_confirmou)::int AS aulas_confirmadas,
         (SELECT COUNT(*) FROM inscricoes_turma i WHERE i.turma_id=t.id AND i.status='CONCLUIDO')::int AS concluidos,
         (SELECT COUNT(*) FROM aulas_ministradas a WHERE a.turma_id=t.id AND NOT a.professora_confirmou AND a.data_aula<(NOW() AT TIME ZONE 'America/Recife')::date)::int AS aulas_atrasadas,
         (SELECT json_build_object('id',a.id,'titulo',concat(l.titulo, CASE WHEN a.parte>1 THEN concat(' · Parte ',a.parte,' — ',a.subtitulo) END),'data',a.data_aula) FROM aulas_ministradas a JOIN licoes l ON l.id=a.licao_id WHERE a.turma_id=t.id AND NOT a.professora_confirmou ORDER BY a.data_aula,a.id LIMIT 1) AS proxima_aula
         FROM turmas t
         JOIN usuarios u ON u.id = t.professor_id
         JOIN curriculos cu ON cu.id = t.curriculo_id
         LEFT JOIN inscricoes_turma it ON it.turma_id = t.id AND it.status IN ('ATIVO','INSCRITO')
        WHERE t.denominacao_id = $1 AND t.cidade_id = $2 AND (t.professor_id = $3 OR t.co_professor_id = $3)
        GROUP BY t.id, u.nome, cu.nome
        ORDER BY t.data_inicio DESC`
    : `SELECT t.*, u.nome AS professor_nome, cu.nome AS curriculo_nome, COUNT(it.id)::int AS total_alunos,
         (SELECT COUNT(*) FROM aulas_ministradas a WHERE a.turma_id=t.id)::int AS aulas_total,
         (SELECT COUNT(*) FROM aulas_ministradas a WHERE a.turma_id=t.id AND a.professora_confirmou)::int AS aulas_confirmadas,
         (SELECT COUNT(*) FROM inscricoes_turma i WHERE i.turma_id=t.id AND i.status='CONCLUIDO')::int AS concluidos,
         (SELECT COUNT(*) FROM aulas_ministradas a WHERE a.turma_id=t.id AND NOT a.professora_confirmou AND a.data_aula<(NOW() AT TIME ZONE 'America/Recife')::date)::int AS aulas_atrasadas,
         (SELECT json_build_object('id',a.id,'titulo',concat(l.titulo, CASE WHEN a.parte>1 THEN concat(' · Parte ',a.parte,' — ',a.subtitulo) END),'data',a.data_aula) FROM aulas_ministradas a JOIN licoes l ON l.id=a.licao_id WHERE a.turma_id=t.id AND NOT a.professora_confirmou ORDER BY a.data_aula,a.id LIMIT 1) AS proxima_aula
         FROM turmas t
         JOIN usuarios u ON u.id = t.professor_id
         JOIN curriculos cu ON cu.id = t.curriculo_id
         LEFT JOIN inscricoes_turma it ON it.turma_id = t.id AND it.status IN ('ATIVO','INSCRITO')
        WHERE t.denominacao_id = $1 AND ($2::bigint IS NULL OR t.cidade_id = $2)
        GROUP BY t.id, u.nome, cu.nome
        ORDER BY t.data_inicio DESC`;
  
  const { rows } = await db.query(query, u.nivel === 4 ? [u.denominacao_id, u.cidade_id, u.id] : [u.denominacao_id, u.nivel===1?null:u.cidade_id]);
  res.json({ turmas: rows, ...(u.nivel<=3?{professores:await docentes(u,u.nivel===1?null:u.cidade_id)}:{}) });
});

// Painel do docente: somente turmas nas quais o usuário é professor ou auxiliar.
router.get('/professor/painel',async(req,res)=>{
  const u=req.usuario;
  const params=[u.denominacao_id,u.nivel===1?null:u.cidade_id,u.id];
  if(u.nivel!==1&&!u.cidade_id)throw erro(403,'Cidade de atuação não definida.');
  const scope=`t.denominacao_id=$1 AND ($2::bigint IS NULL OR t.cidade_id=$2) AND (t.professor_id=$3 OR t.co_professor_id=$3)`;
  const [turmas,aulas]=await Promise.all([
    db.query(`SELECT t.id,t.nome,t.status,t.curriculo_id,
      (SELECT COUNT(*) FROM inscricoes_turma i WHERE i.turma_id=t.id AND i.status IN ('INSCRITO','ATIVO'))::int AS alunos,
      (SELECT COUNT(*) FROM inscricoes_turma i WHERE i.turma_id=t.id AND i.status IN ('INSCRITO','ATIVO') AND NOT i.prova_concluida)::int AS avaliacoes_pendentes,
      (SELECT COUNT(*) FROM inscricoes_turma i WHERE i.turma_id=t.id AND i.status='CONCLUIDO')::int AS concluidos
      FROM turmas t WHERE ${scope} ORDER BY t.nome,t.id`,params),
    db.query(`SELECT a.id,a.turma_id,t.nome AS turma,concat(l.titulo, CASE WHEN a.parte>1 THEN concat(' · Parte ',a.parte,' — ',a.subtitulo) END) AS licao_titulo,a.data_aula,a.hora_inicio,a.hora_fim,a.local,
      CASE WHEN a.data_aula<(NOW() AT TIME ZONE 'America/Recife')::date THEN 'ATRASADA'
      WHEN a.data_aula=(NOW() AT TIME ZONE 'America/Recife')::date THEN 'HOJE' ELSE 'PROXIMA' END AS situacao
      FROM aulas_ministradas a JOIN turmas t ON t.id=a.turma_id JOIN licoes l ON l.id=a.licao_id
      WHERE ${scope} AND t.status IN ('ATIVA','PLANEJAMENTO') AND NOT a.professora_confirmou
      AND a.data_aula<=(NOW() AT TIME ZONE 'America/Recife')::date+7
      ORDER BY a.data_aula,a.hora_inicio NULLS FIRST,a.id`,params)
  ]);
  const ativos=turmas.rows.filter(t=>['ATIVA','PLANEJAMENTO'].includes(t.status));
  res.json({turmas:turmas.rows,aulas:aulas.rows,resumo:{
    turmas_ativas:ativos.length,alunos:ativos.reduce((n,t)=>n+t.alunos,0),
    avaliacoes_pendentes:ativos.reduce((n,t)=>n+t.avaliacoes_pendentes,0),
    aulas_hoje:aulas.rows.filter(a=>a.situacao==='HOJE').length,
    aulas_atrasadas:aulas.rows.filter(a=>a.situacao==='ATRASADA').length,
    aulas_proximas:aulas.rows.filter(a=>a.situacao==='PROXIMA').length
  }});
});

// Área pessoal: nunca aceita um identificador de aluno informado pelo cliente.
router.post('/aluno/me/aulas/:aulaId/participar',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel<1||u.nivel>5)throw erro(403,'Acesso restrito.');
  const aulaId=id(req.params.aulaId), matriculaId=id(req.body.matricula_id);
  await transacao(async client=>{
    const aula=(await client.query(`SELECT a.id,i.id AS inscricao_id FROM aulas_ministradas a
      JOIN turmas t ON t.id=a.turma_id JOIN inscricoes_turma i ON i.turma_id=t.id
      JOIN pessoas p ON p.id=i.pessoa_id
      WHERE a.id=$1 AND i.id=$2 AND i.usuario_aluno_id=$3 AND t.denominacao_id=$4
      AND p.denominacao_id=$4 AND ($5::bigint IS NULL OR t.cidade_id=$5) AND p.cidade_id=t.cidade_id
      AND i.status IN ('INSCRITO','ATIVO') AND t.status='ATIVA'
      AND a.tipo_aula='HIBRIDA' AND NOT a.professora_confirmou
      AND a.data_aula=(NOW() AT TIME ZONE 'America/Recife')::date
      AND NULLIF(TRIM(a.link_live),'') IS NOT NULL
      AND (a.hora_inicio IS NULL OR a.hora_inicio <= (NOW() AT TIME ZONE 'America/Recife')::time)
      AND (a.hora_fim IS NULL OR a.hora_fim >= (NOW() AT TIME ZONE 'America/Recife')::time)
      FOR UPDATE OF i,a`,[aulaId,matriculaId,u.id,u.denominacao_id,u.nivel===1?null:u.cidade_id])).rows[0];
    if(!aula)throw erro(409,'Aula híbrida indisponível neste horário.');
    await client.query(`INSERT INTO presenca_aulas(aula_id,inscricao_id,presente,presenca_automatica)
      VALUES ($1,$2,TRUE,TRUE) ON CONFLICT(aula_id,inscricao_id) DO UPDATE SET presente=TRUE,presenca_automatica=TRUE`,[aula.id,aula.inscricao_id]);
  });
  res.json({ok:true});
});
router.post('/aluno/me/aulas/:aulaId/entrega',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel<1||u.nivel>5)throw erro(403,'Acesso restrito.');
  const resposta=String(req.body.resposta??'').trim();
  if(!resposta||resposta.length>10000)throw erro(400,'Informe uma resposta de até 10000 caracteres.');
  const result=await db.query(`INSERT INTO entregas_aula(aula_id,inscricao_id,resposta)
    SELECT a.id,i.id,$6 FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id
    JOIN pessoas p ON p.id=i.pessoa_id JOIN aulas_ministradas a ON a.turma_id=t.id
    WHERE a.id=$1 AND i.id=$2 AND i.usuario_aluno_id=$3 AND t.denominacao_id=$4
    AND p.denominacao_id=$4 AND ($5::bigint IS NULL OR t.cidade_id=$5) AND p.cidade_id=t.cidade_id
    AND i.status IN ('INSCRITO','ATIVO') AND t.status='ATIVA'
    AND ((a.tipo_aula IN ('ONLINE','HIBRIDA') AND NOT a.professora_confirmou) OR
      EXISTS(SELECT 1 FROM presenca_aulas pa JOIN licoes l ON l.id=a.licao_id
        WHERE pa.inscricao_id=i.id AND pa.aula_id=a.id AND pa.presente AND a.professora_confirmou
        AND NOT pa.tarefa_concluida AND NULLIF(btrim(l.tarefa),'') IS NOT NULL))
    AND a.data_aula <= (NOW() AT TIME ZONE 'America/Recife')::date
    ON CONFLICT(aula_id,inscricao_id) DO UPDATE SET resposta=EXCLUDED.resposta,entregue_em=NOW()
    RETURNING entregue_em`,[id(req.params.aulaId),id(req.body.matricula_id),u.id,u.denominacao_id,u.nivel===1?null:u.cidade_id,resposta]);
  if(!result.rowCount)throw erro(409,'Aula indisponível para entrega.');
  res.json({ok:true,entregue_em:result.rows[0].entregue_em});
});
router.get('/aluno/me',async(req,res)=>{
  const u=req.usuario;
  const params=[u.id,u.denominacao_id,u.nivel===1?null:u.cidade_id];
  const scope=`i.usuario_aluno_id=$1 AND t.denominacao_id=$2 AND p.denominacao_id=$2
    AND ($3::bigint IS NULL OR t.cidade_id=$3) AND p.cidade_id=t.cidade_id`;
  const [matriculas,aulas,materiais]=await Promise.all([
    db.query(`SELECT i.id,ide_progresso(i.id) AS progresso,t.modelo,i.data_diplomacao,t.nome AS turma,cu.nome AS curriculo,i.status,i.data_inscricao,i.data_conclusao,
      i.nota_prova,i.prova_concluida,pr.nome AS professor,
      (SELECT COUNT(*) FROM aulas_ministradas a WHERE a.turma_id=t.id AND a.professora_confirmou)::int AS aulas_confirmadas,
      (SELECT COUNT(*) FROM presenca_aulas pa JOIN aulas_ministradas a ON a.id=pa.aula_id
        WHERE pa.inscricao_id=i.id AND pa.presente AND a.turma_id=t.id AND a.professora_confirmou)::int AS presencas,
      (SELECT d.numero_diploma FROM diplomas d WHERE d.inscricao_id=i.id AND d.pessoa_id=i.pessoa_id AND d.turma_id=t.id ORDER BY d.id LIMIT 1) AS certificado
      FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id JOIN pessoas p ON p.id=i.pessoa_id
      JOIN curriculos cu ON cu.id=t.curriculo_id JOIN usuarios pr ON pr.id=t.professor_id
      WHERE ${scope} ORDER BY i.data_inscricao DESC,i.id DESC`,params),
    db.query(`SELECT i.id AS matricula_id,a.id,a.data_aula,a.hora_inicio,a.local,concat(l.titulo, CASE WHEN a.parte>1 THEN concat(' · Parte ',a.parte,' — ',a.subtitulo) END) AS titulo,
      a.professora_confirmou,pa.presente,l.tarefa,a.licao_id,a.fonte_conteudo,a.conteudo_aula,a.tipo_aula,a.link_live,a.hora_fim, CASE WHEN a.professora_confirmou OR a.data_aula < (NOW() AT TIME ZONE 'America/Recife')::date OR (a.data_aula = (NOW() AT TIME ZONE 'America/Recife')::date AND a.hora_fim IS NOT NULL AND a.hora_fim < (NOW() AT TIME ZONE 'America/Recife')::time) THEN 'ENCERRADA' WHEN a.data_aula > (NOW() AT TIME ZONE 'America/Recife')::date OR (a.hora_inicio IS NOT NULL AND a.hora_inicio > (NOW() AT TIME ZONE 'America/Recife')::time) THEN 'AGENDADA' WHEN t.status <> 'ATIVA' THEN 'INDISPONIVEL' ELSE 'EM_ANDAMENTO' END AS status_live,e.resposta AS entrega_resposta,e.entregue_em,COALESCE(pa.tarefa_concluida,FALSE) AS tarefa_concluida FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id
      JOIN pessoas p ON p.id=i.pessoa_id JOIN aulas_ministradas a ON a.turma_id=t.id
      JOIN licoes l ON l.id=a.licao_id LEFT JOIN presenca_aulas pa ON pa.aula_id=a.id AND pa.inscricao_id=i.id
      LEFT JOIN entregas_aula e ON e.aula_id=a.id AND e.inscricao_id=i.id
      WHERE ${scope} AND (t.modelo='CICLO' OR a.data_aula>=i.data_inscricao OR pa.id IS NOT NULL)
      ORDER BY a.data_aula DESC,a.id DESC LIMIT 200`,params),
    db.query(`SELECT i.id AS matricula_id,l.id,l.titulo,l.resumo,l.objetivo,l.versiculos,l.tarefa,l.slides_url,l.video_url,l.slides_arquivo_id
      FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id JOIN pessoas p ON p.id=i.pessoa_id
      JOIN modulos m ON m.curriculo_id=t.curriculo_id JOIN licoes l ON l.modulo_id=m.id
      WHERE ${scope} AND i.status IN ('INSCRITO','ATIVO','CONCLUIDO') AND l.ativo AND l.denominacao_id=t.denominacao_id
      ORDER BY i.id,m.ordem,l.ordem,l.id`,params)
  ]);
  res.json({matriculas:matriculas.rows,aulas:aulas.rows,materiais:materiais.rows});
});

// Avisos pessoais derivados dos registros atuais, sem duplicar dados.
async function avisosAluno(u){
  const params=[u.id,u.denominacao_id,u.nivel===1?null:u.cidade_id];
  const {rows}=await db.query(`WITH matriculas AS (
    SELECT i.*,t.nome AS turma,t.status AS turma_status,cu.tentativas_prova AS tentativas_prova_max
    FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id
    JOIN pessoas p ON p.id=i.pessoa_id JOIN curriculos cu ON cu.id=t.curriculo_id
    WHERE i.usuario_aluno_id=$1 AND t.denominacao_id=$2 AND p.denominacao_id=$2
      AND p.cidade_id=t.cidade_id AND ($3::bigint IS NULL OR t.cidade_id=$3)
  ), avisos AS (
    SELECT i.id AS matricula_id,'AULA'::text AS tipo,concat(l.titulo, CASE WHEN a.parte>1 THEN concat(' · Parte ',a.parte,' — ',a.subtitulo) END) AS titulo,i.turma,a.data_aula::text AS data,
      CASE WHEN a.data_aula=(NOW() AT TIME ZONE 'America/Recife')::date THEN 'Aula hoje' ELSE 'Próxima aula' END AS detalhe,
      concat_ws(':',a.id,a.data_aula,a.hora_inicio,a.hora_fim,a.tipo_aula) AS evento
    FROM matriculas i JOIN aulas_ministradas a ON a.turma_id=i.turma_id JOIN licoes l ON l.id=a.licao_id
    WHERE i.status IN ('INSCRITO','ATIVO') AND i.turma_status IN ('ATIVA','PLANEJAMENTO')
      AND NOT a.professora_confirmou AND a.data_aula BETWEEN (NOW() AT TIME ZONE 'America/Recife')::date AND (NOW() AT TIME ZONE 'America/Recife')::date+7
    UNION ALL
    SELECT i.id,'AVALIACAO','Avaliação liberada',i.turma,NULL::text,'Confira os requisitos para iniciar a prova.',concat_ws(':',i.id,i.tentativas_prova)
    FROM matriculas i WHERE i.status IN ('INSCRITO','ATIVO') AND i.turma_status IN ('ATIVA','PLANEJAMENTO')
      AND i.avaliacao_digital_liberada AND NOT i.prova_concluida AND i.tentativas_prova<i.tentativas_prova_max
    UNION ALL
    SELECT i.id,'RESULTADO','Resultado da avaliação',i.turma,r.respondida_em::date::text,
      'Nota: '||r.percentual::text||'% · '||CASE WHEN r.aprovado THEN 'Aprovado' ELSE 'Não aprovado' END,r.id::text
    FROM matriculas i JOIN LATERAL (SELECT rp.id,rp.percentual,rp.aprovado,rp.respondida_em
      FROM respostas_prova rp JOIN provas pr ON pr.id=rp.prova_id WHERE rp.inscricao_id=i.id AND pr.turma_id=i.turma_id
      ORDER BY rp.respondida_em DESC,rp.id DESC LIMIT 1) r ON TRUE
    UNION ALL
    SELECT i.id,'CERTIFICADO','Certificado disponível',i.turma,d.data_emissao::text,'Seu certificado já foi emitido.',d.id::text
    FROM matriculas i JOIN LATERAL (SELECT id,data_emissao FROM diplomas WHERE inscricao_id=i.id AND pessoa_id=i.pessoa_id AND turma_id=i.turma_id AND dados_emissao IS NOT NULL ORDER BY id LIMIT 1) d ON TRUE
  ) SELECT * FROM avisos ORDER BY CASE tipo WHEN 'AULA' THEN 0 WHEN 'AVALIACAO' THEN 1 WHEN 'RESULTADO' THEN 2 ELSE 3 END,data NULLS LAST,matricula_id LIMIT 200`,params);
  const list=await leituras(u,'ALUNO',rows.map(({evento,...a})=>{
    const base=['ALUNO',a.matricula_id,a.tipo,evento,a.titulo,a.data];
    // Uma aula já lida não vira nova informação só porque chegou o dia.
    // Mantém compatibilidade com recibos de ambas as descrições antigas.
    return a.tipo==='AULA'?{...a,chave:chaveAviso([...base,'Próxima aula']),chaves_anteriores:[chaveAviso([...base,'Aula hoje'])]}:{...a,chave:chaveAviso([...base,a.detalhe])};
  }));
  return {avisos:list,nao_lidos:list.filter(a=>!a.lido_em).length};
}
router.get('/aluno/me/avisos',async(req,res)=>res.json(await avisosAluno(req.usuario)));
router.put('/aluno/me/avisos/ler',async(req,res)=>{
  const u=req.usuario;
  await registrarLeitura(u,'ALUNO',req.body.chave,(await avisosAluno(u)).avisos);
  res.json({ok:true});
});

// Convite exclusivo de aluno, limitado à turma sob responsabilidade do usuário.
router.post('/alunos/:alunoId/acesso',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel!==4 && !(u.nivel<=3 && pode(u,'usuarios.gerenciar') && pode(u,'discipulado.turmas')))throw erro(403,'Sem permissão para convidar alunos.');
  const {limparCpf,cpfValido}=require('../cpf');
  const bcrypt=require('bcryptjs'), crypto=require('node:crypto');
  const result=await transacao(async client=>{
    const i=(await client.query('SELECT * FROM inscricoes_turma WHERE id=$1 FOR UPDATE',[id(req.params.alunoId)])).rows[0];
    if(!i)throw erro(404,'Matrícula não encontrada.');
    const t=await carregarTurma(u,i.turma_id,client);
    if(!t)throw erro(404,'Matrícula não encontrada.');
    const p=(await client.query('SELECT id,nome,cpf,telefone,email FROM pessoas WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 FOR UPDATE',[i.pessoa_id,u.denominacao_id,t.cidade_id])).rows[0];
    if(!p)throw erro(404,'Pessoa não encontrada.');
    const cpf=limparCpf(p.cpf), email=String(p.email||'').trim().toLowerCase();
    if(!cpf||!cpfValido(cpf))throw erro(400,'Informe CPF válido no cadastro do aluno.');
    const emailValido=email.length<=180&&/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)&&!email.endsWith('.invalid');
    const telefone=String(p.telefone||'').replace(/\D/g,'').replace(/^55(?=\d{11}$)/,'');
    const celularValido=/^[1-9][1-9]9\d{8}$/.test(telefone);
    if(!emailValido&&!celularValido)throw erro(400,'Informe celular válido com DDD ou e-mail válido no cadastro do aluno.');
    const emailConta=emailValido?email:`aluno-${cpf}@acesso.ide.invalid`;
    const contas=(await client.query(`SELECT id,nivel,denominacao_id,cidade_id,ativo,email,cpf FROM usuarios WHERE denominacao_id=$3 AND (regexp_replace(COALESCE(cpf,''),'[^0-9]','','g')=$1 OR lower(trim(email))=$2) ORDER BY id FOR UPDATE`,[cpf,emailConta,u.denominacao_id])).rows;
    if(contas.length>1)throw erro(409,'CPF e e-mail pertencem a contas diferentes. Procure a administração.');
    let conta=contas[0];
    if(conta&&limparCpf(conta.cpf)!==cpf)throw erro(409,'E-mail vinculado a outro CPF. Corrija o cadastro do aluno.');
    if(conta){
      if(conta.nivel<1||conta.nivel>5||String(conta.denominacao_id)!==String(u.denominacao_id)||(String(conta.cidade_id)!==String(t.cidade_id)&&!(conta.nivel===1&&!conta.cidade_id))||(emailValido&&String(conta.email).trim().toLowerCase()!==email&&String(conta.email)!==`aluno-${cpf}@acesso.ide.invalid`))throw erro(409,'Conta incompatível. Procure a administração.');
      if((await client.query('SELECT 1 FROM inscricoes_turma WHERE usuario_aluno_id=$1 AND pessoa_id<>$2 LIMIT 1',[conta.id,p.id])).rowCount)throw erro(409,'Conta vinculada a outra pessoa.');
      if(emailValido&&!conta.ativo&&String(conta.email)===`aluno-${cpf}@acesso.ide.invalid`){await client.query('UPDATE usuarios SET email=$2 WHERE id=$1',[conta.id,email]);conta.email=email;}
    }else{
      conta=(await client.query(`INSERT INTO usuarios(denominacao_id,nivel,nome,cpf,email,senha_hash,trocar_senha,cidade_id,telefone,criado_por,ativo)
        VALUES($1,5,$2,$3,$4,$5,TRUE,$6,$7,$8,FALSE) RETURNING id,ativo,email`,[u.denominacao_id,p.nome,cpf,emailConta,await bcrypt.hash(crypto.randomBytes(32).toString('hex'),12),t.cidade_id,p.telefone,u.id])).rows[0];
    }
    if(i.usuario_aluno_id&&String(i.usuario_aluno_id)!==String(conta.id))throw erro(409,'Matrícula vinculada a outra conta.');
    if(conta.nivel!==undefined&&conta.nivel!==5&&!conta.ativo)throw erro(409,'Solicite ao gestor a reativação da conta existente.');
    const vinculo=await pessoaDaConta(client,conta.id,u.denominacao_id,t.cidade_id,u.id,false);
    if(!vinculo.p||String(vinculo.p.id)!==String(p.id))throw erro(409,'A conta pertence a outro cadastro de pessoa.');
    await client.query('UPDATE inscricoes_turma SET usuario_aluno_id=$1 WHERE id=$2',[conta.id,i.id]);
    if(conta.ativo)return {ok:true,ativo:true};
    const codigo=crypto.randomBytes(32).toString('hex');
    await client.query('UPDATE convites_acesso SET cancelado_em=NOW() WHERE usuario_id=$1 AND aceito_em IS NULL AND cancelado_em IS NULL',[conta.id]);
    await client.query("INSERT INTO convites_acesso(usuario_id,criado_por,email,codigo_hash,expira_em) VALUES($1,$2,$3,$4,NOW()+INTERVAL '48 hours')",[conta.id,u.id,String(conta.email).trim().toLowerCase(),crypto.createHash('sha256').update(codigo).digest('hex')]);
    return {ok:true,codigo,email:emailValido?email:null,telefone:celularValido?'55'+telefone:null};
  }).catch(e=>{if(e.code==='23505')throw erro(409,'CPF ou e-mail já cadastrado.');throw e;});
  res.set('Cache-Control','no-store').status(201).json(result);
});
router.get('/aluno/me/certificado/:id',async(req,res)=>{
  const u=req.usuario;
  const d=(await db.query(`SELECT d.numero_diploma,d.dados_emissao FROM diplomas d
    JOIN inscricoes_turma i ON i.id=d.inscricao_id AND i.pessoa_id=d.pessoa_id AND i.turma_id=d.turma_id
    JOIN turmas t ON t.id=i.turma_id JOIN pessoas p ON p.id=i.pessoa_id
    WHERE i.id=$1 AND i.usuario_aluno_id=$2 AND t.denominacao_id=$3 AND p.denominacao_id=$3
      AND ($4::bigint IS NULL OR t.cidade_id=$4) AND p.cidade_id=t.cidade_id
    ORDER BY d.id LIMIT 1`,[id(req.params.id),u.id,u.denominacao_id,u.nivel===1?null:u.cidade_id])).rows[0];
  if(!d)throw erro(404,'Certificado não encontrado.');
  if(!d.dados_emissao)throw erro(409,'Solicite a reemissão ao professor.');
  res.json({...d.dados_emissao,numero:d.numero_diploma});
});

// Registro explícito da instalação autenticada; nunca recebe usuário pelo corpo.
router.put('/push/dispositivo',async(req,res)=>{
  const u=req.usuario,token=String(req.body.token||'').trim(),plataforma=req.body.plataforma;
  if(!['ios','android','web'].includes(plataforma)||token.length<20||token.length>4096||/\s/.test(token))throw erro(400,'Dispositivo inválido.');
  await db.query(`INSERT INTO push_dispositivos(usuario_id,token,plataforma) VALUES($1,$2,$3)
    ON CONFLICT(token) DO UPDATE SET usuario_id=EXCLUDED.usuario_id,plataforma=EXCLUDED.plataforma,atualizado_em=NOW()`,[u.id,token,plataforma]);
  res.json({ok:true});
});
router.delete('/push/dispositivo',async(req,res)=>{
  await db.query('DELETE FROM push_dispositivos WHERE usuario_id=$1 AND token=$2',[req.usuario.id,String(req.body.token||'')]);
  res.json({ok:true});
});
// Caixa de entrada pessoal. O destinatário vem da sessão, nunca do cliente.
router.get('/comunicados',async(req,res)=>{
  const u=req.usuario;
  if(req.query.resumo==='1'){
    const params=[u.id,u.denominacao_id];
    const result=await db.query(`SELECT
      (SELECT COUNT(*)::int FROM comunicado_destinatarios d JOIN comunicados c ON c.id=d.comunicado_id
        WHERE d.usuario_id=$1 AND c.denominacao_id=$2 AND d.lido_em IS NULL) AS nao_lidos,
      (SELECT COUNT(*)::int ${acessoAtivo} AND (a.situacao='PENDENTE' OR (a.situacao='ANTERIOR' AND a.visto_em IS NULL))) AS convites`,params);
    return res.json(result.rows[0]);
  }
  const {rows}=await db.query(`SELECT c.id,c.titulo,c.mensagem,c.criado_em,d.lido_em,COALESCE(a.nome,'Autor indisponível') AS autor
    FROM comunicado_destinatarios d JOIN comunicados c ON c.id=d.comunicado_id
    LEFT JOIN usuarios a ON a.id=c.autor_id
    WHERE d.usuario_id=$1 AND c.denominacao_id=$2 ORDER BY (d.lido_em IS NULL) DESC,c.id DESC LIMIT 200`,[u.id,u.denominacao_id]);
  const count=(await db.query(`SELECT COUNT(*)::int AS nao_lidos FROM comunicado_destinatarios d JOIN comunicados c ON c.id=d.comunicado_id
    WHERE d.usuario_id=$1 AND c.denominacao_id=$2 AND d.lido_em IS NULL`,[u.id,u.denominacao_id])).rows[0];
  res.json({comunicados:rows,nao_lidos:count.nao_lidos});
});
// Histórico restrito ao autor original; dados de leitura não são públicos.
router.get('/comunicados/enviados',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel<1||u.nivel>4)throw erro(403,'Acesso restrito.');
  const antes=id(req.query.antes,'Comunicado',true);
  const {rows}=await db.query(`SELECT c.id,c.titulo,c.mensagem,c.criado_em,
    COUNT(d.usuario_id)::int AS destinatarios,COUNT(d.lido_em)::int AS lidos,
    COUNT(d.usuario_id) FILTER(WHERE d.lido_em IS NULL)::int AS nao_lidos
    FROM comunicados c LEFT JOIN comunicado_destinatarios d ON d.comunicado_id=c.id
    WHERE c.autor_id=$1 AND c.denominacao_id=$2 AND ($3::bigint IS NULL OR c.id<$3)
    GROUP BY c.id ORDER BY c.id DESC LIMIT 51`,[u.id,u.denominacao_id,antes]);
  const page=rows.slice(0,50);
  res.json({comunicados:page,proximo:rows.length>50?page[page.length-1].id:null});
});
router.get('/comunicados/enviados/:id',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel<1||u.nivel>4)throw erro(403,'Acesso restrito.');
  const c=(await db.query('SELECT id,titulo,mensagem,criado_em FROM comunicados WHERE id=$1 AND autor_id=$2 AND denominacao_id=$3',[id(req.params.id),u.id,u.denominacao_id])).rows[0];
  if(!c)throw erro(404,'Comunicado não encontrado.');
  const {rows}=await db.query(`SELECT a.nome,d.lido_em FROM comunicado_destinatarios d JOIN usuarios a ON a.id=d.usuario_id
    WHERE d.comunicado_id=$1 AND a.denominacao_id=$2 AND ($3::bigint IS NULL OR a.cidade_id=$3)
    ORDER BY d.lido_em NULLS FIRST,a.nome,a.id`,[c.id,u.denominacao_id,u.nivel===1?null:u.cidade_id]);
  res.json({comunicado:c,destinatarios:rows});
});

router.put('/comunicados/:id/ler',async(req,res)=>{
  const u=req.usuario;
  const r=await db.query(`UPDATE comunicado_destinatarios d SET lido_em=COALESCE(d.lido_em,NOW())
    FROM comunicados c WHERE c.id=d.comunicado_id AND c.id=$1 AND d.usuario_id=$2 AND c.denominacao_id=$3`,
    [id(req.params.id),u.id,u.denominacao_id]);
  if(!r.rowCount)throw erro(404,'Comunicado não encontrado.');
  res.json({ok:true});
});
router.post('/comunicados',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel===4&&!pode(u,'acompanhamento.registrar')||u.nivel<=3&&!pode(u,'discipulado.turmas')||u.nivel===5)throw erro(403,'Sem permissão para enviar comunicados.');
  const tipo=req.body.tipo;
  if(!['ALUNO','TURMA','CONGREGACAO'].includes(tipo))throw erro(400,'Destino inválido.');
  const destino=id(req.body.destino_id),titulo=texto(req.body.titulo,160,'Título',true),mensagem=texto(req.body.mensagem,4000,'Mensagem',true);
  const result=await transacao(async client=>{
    let ids=[];
    if(tipo==='CONGREGACAO'){
      if(u.nivel>3)throw erro(403,'Somente a gestão pode enviar para congregações.');
      const g=(await client.query('SELECT id FROM congregacoes WHERE id=$1 AND denominacao_id=$2 AND ($3::bigint IS NULL OR cidade_id=$3)',[destino,u.denominacao_id,u.nivel===1?null:u.cidade_id])).rows[0];
      if(!g)throw erro(404,'Congregação não encontrada.');
      ids=(await client.query(`SELECT DISTINCT a.id FROM inscricoes_turma i JOIN pessoas p ON p.id=i.pessoa_id
        JOIN turmas t ON t.id=i.turma_id JOIN usuarios a ON a.id=i.usuario_aluno_id
        WHERE p.congregacao_id=$1 AND p.denominacao_id=$2 AND t.denominacao_id=$2 AND a.denominacao_id=$2
        AND p.cidade_id=t.cidade_id AND a.cidade_id=p.cidade_id AND a.ativo AND i.status IN ('INSCRITO','ATIVO')`,[destino,u.denominacao_id])).rows;
    }else{
      const i=tipo==='ALUNO'?(await client.query('SELECT id,turma_id FROM inscricoes_turma WHERE id=$1',[destino])).rows[0]:null;
      if(tipo==='ALUNO'&&!i)throw erro(404,'Matrícula não encontrada.');
      const t=await carregarTurma(u,i?i.turma_id:destino,client);
      if(!t)throw erro(404,'Turma não encontrada.');
      ids=(await client.query(`SELECT DISTINCT a.id FROM inscricoes_turma i JOIN pessoas p ON p.id=i.pessoa_id JOIN usuarios a ON a.id=i.usuario_aluno_id
        WHERE i.turma_id=$1 AND ($2::bigint IS NULL OR i.id=$2) AND p.denominacao_id=$3 AND a.denominacao_id=$3
        AND a.cidade_id=$4 AND p.cidade_id=$4 AND a.ativo AND i.status IN ('INSCRITO','ATIVO')`,[t.id,i?i.id:null,u.denominacao_id,t.cidade_id])).rows;
    }
    if(!ids.length)throw erro(409,'Nenhum aluno ativo com acesso vinculado neste destino.');
    const c=(await client.query('INSERT INTO comunicados(denominacao_id,autor_id,titulo,mensagem) VALUES($1,$2,$3,$4) RETURNING id',[u.denominacao_id,u.id,titulo,mensagem])).rows[0];
    await client.query('INSERT INTO comunicado_destinatarios(comunicado_id,usuario_id) SELECT $1,unnest($2::bigint[])',[c.id,ids.map(a=>a.id)]);
    await client.query(`INSERT INTO push_fila(comunicado_id,dispositivo_id,usuario_id)
      SELECT $1,p.id,p.usuario_id FROM push_dispositivos p WHERE p.usuario_id=ANY($2::bigint[]) ON CONFLICT DO NOTHING`,[c.id,ids.map(a=>a.id)]);
    return {id:c.id,destinatarios:ids.length};
  });
  res.status(201).json(result);
});

// Opções de docentes restritas à cidade e à autorização de gestão.
router.get('/turmas/:id/professores',async(req,res)=>{
  const u=req.usuario,t=await carregarTurma(u,req.params.id);
  if(!t)throw erro(404,'Turma não encontrada.');
  if(u.nivel>3||!pode(u,'discipulado.turmas'))throw erro(403,'Sem permissão para substituir professores.');
  res.json({professores:await docentes(u,t.cidade_id)});
});
function minimoTurma(v){
  const n=Number(v);
  if(!Number.isInteger(n)||n<1||n>500)throw erro(400,'Informe entre 1 e 500 alunos.');
  return n;
}
async function professorValido(u,city,v){
  const p=id(v,'Professor');
  if(!(await db.query('SELECT 1 FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 AND ativo AND nivel BETWEEN 1 AND 4',[p,u.denominacao_id,city])).rowCount)throw erro(400,'Professor inválido para esta cidade.');
  return p;
}
// Criar turma
router.post('/turmas', async (req, res) => {
  const u = req.usuario;
  if (u.nivel > 4) return res.status(403).json({ erro: 'Acesso restrito.' });
  if (!pode(u,'discipulado.turmas')) throw erro(403,'Você não tem permissão para criar turmas.');
  
  const { curriculo_id, congregacao_id, nome, professor_id, co_professor_id, data_inicio, data_fim, minimo_alunos } = req.body;
  
  if (!curriculo_id || !nome) return res.status(400).json({ erro: 'Informe currículo e nome da turma.' });
  
  // Nível 4: cria turma própria. Nível 3: pode criar para qualquer professor
  const prof_id = u.nivel === 4 ? u.id : (professor_id || u.id);
  if(co_professor_id&&String(co_professor_id)===String(prof_id))throw erro(400,'Escolha outro professor auxiliar.');
  const inicio=data(data_inicio,'Início')||new Date().toLocaleDateString('en-CA',{timeZone:'America/Recife'}), fim=data(data_fim,'Fim');
  if(fim&&fim<inicio)throw erro(400,'O término não pode anteceder o início.');
  const valido = await db.query(`SELECT * FROM curriculos c WHERE id=$1 AND denominacao_id=$2 AND ativo
    AND (cidade_id IS NULL OR cidade_id=$3) AND NOT EXISTS(SELECT 1 FROM curriculo_desativados z WHERE z.curriculo_id=c.id AND z.cidade_id=$3)`,[curriculo_id,u.denominacao_id,u.cidade_id]);
  if (!valido.rowCount) throw erro(400,'Currículo de outra cidade ou denominação.');
  if(!u.cidade_id)throw erro(400,'Defina a cidade de atuação antes de criar turma.');
  const professor = await db.query(`SELECT 1 FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 AND ativo AND nivel BETWEEN 1 AND 4`,
    [prof_id,u.denominacao_id,u.cidade_id]);
  if (!professor.rowCount) throw erro(400,'Professor inválido.');
  if (co_professor_id && !(await db.query('SELECT 1 FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 AND ativo AND nivel BETWEEN 1 AND 4',
    [co_professor_id,u.denominacao_id,u.cidade_id])).rowCount) throw erro(400,'Professor auxiliar inválido.');
  if (congregacao_id && !(await db.query('SELECT 1 FROM congregacoes WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3',
    [congregacao_id,u.denominacao_id,u.cidade_id])).rowCount) throw erro(400,'Congregação de outra cidade.');
  
  try {
    const { rows } = await db.query(
      `INSERT INTO turmas (denominacao_id, cidade_id, congregacao_id, curriculo_id, nome, professor_id, co_professor_id, 
                           data_inicio, data_fim, minimo_alunos, criado_por,minimo_presenca,nota_minima_prova,modelo)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11,$12,$13,$14) RETURNING *`,
      [u.denominacao_id, u.cidade_id, congregacao_id || null, curriculo_id, texto(nome,160,'Turma',true), prof_id, co_professor_id || null,
       inicio,fim,minimoTurma(minimo_alunos??2), u.id,valido.rows[0].frequencia_minima,valido.rows[0].nota_minima,req.body.modelo==='CICLO'?'CICLO':'CONTINUO']
    );
    res.status(201).json(rows[0]);
  } catch (e) {
    if (e.code === '23505') return res.status(409).json({ erro: 'Turma com esse nome já existe.' });
    throw e;
  }
});

// Atualizar turma
router.put('/turmas/:id', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  if (u.nivel === 4 && String(turma.professor_id) !== String(u.id)) 
    return res.status(403).json({ erro: 'Apenas o professor pode alterar.' });
  
  if(!pode(u,'discipulado.turmas'))throw erro(403,'Sem permissão para alterar turma.');
  const body=req.body;
  const mudanca=Object.hasOwn(body,'professor_id')||Object.hasOwn(body,'co_professor_id');
  if(mudanca&&u.nivel>3)throw erro(403,'Somente a gestão pode substituir professores.');
  const prof=Object.hasOwn(body,'professor_id')?await professorValido(u,turma.cidade_id,body.professor_id):turma.professor_id;
  const aux=Object.hasOwn(body,'co_professor_id')?(body.co_professor_id?await professorValido(u,turma.cidade_id,body.co_professor_id):null):turma.co_professor_id;
  if(aux&&String(aux)===String(prof))throw erro(400,'Escolha outro professor auxiliar.');
  const fim=Object.hasOwn(body,'data_fim')?data(body.data_fim,'Fim'):turma.data_fim;
  if(fim&&String(fim)<String(turma.data_inicio))throw erro(400,'O término não pode anteceder o início.');
  const status=body.status??turma.status;
  if(!['PLANEJAMENTO','ATIVA','CONCLUIDA','PAUSADA','CANCELADA'].includes(status))throw erro(400,'Situação inválida.');
  if(status==='CONCLUIDA'&&turma.status!==status&&(await db.query("SELECT 1 FROM inscricoes_turma WHERE turma_id=$1 AND status IN ('INSCRITO','ATIVO') LIMIT 1",[turma.id])).rowCount)throw erro(409,'Finalize ou transfira as matrículas abertas antes de concluir a turma.');
  await db.query(`UPDATE turmas SET nome=$1,data_fim=$2,status=$3,minimo_alunos=$4,professor_id=$5,co_professor_id=$6,modelo=$8 WHERE id=$7`,
    [Object.hasOwn(body,'nome')?texto(body.nome,160,'Turma',true):turma.nome,fim,status,body.minimo_alunos==null?turma.minimo_alunos:minimoTurma(body.minimo_alunos),prof,aux,turma.id,['CICLO','CONTINUO'].includes(body.modelo)?body.modelo:turma.modelo]);
  res.json({ ok: true });
});

// Deletar turma (apenas se em planejamento)
router.delete('/turmas/:id', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  if (turma.status !== 'PLANEJAMENTO') return res.status(400).json({ erro: 'Só turmas em planejamento podem ser deletadas.' });
  
  if(!pode(u,'discipulado.turmas')||u.nivel===4&&String(turma.professor_id)!==String(u.id))throw erro(403,'Sem permissão para excluir turma.');
  if((await db.query('SELECT 1 FROM inscricoes_turma WHERE turma_id=$1 UNION ALL SELECT 1 FROM aulas_ministradas WHERE turma_id=$1 LIMIT 1',[turma.id])).rowCount)throw erro(409,'Turma com histórico. Cancele ou pause a turma em vez de excluir.');
  await db.query('DELETE FROM turmas WHERE id = $1', [turma.id]);
  res.json({ ok: true });
});

// ======================== INSCRIÇÕES E ALUNOS ========================

// Listar alunos da turma
router.get('/turmas/:id/alunos', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { rows } = await db.query(
    `SELECT it.id,ide_progresso(it.id) AS progresso,it.data_diplomacao,EXISTS(SELECT 1 FROM diplomas d WHERE d.inscricao_id=it.id) AS diplomado, p.id AS pessoa_id, p.email, p.nome, p.cpf, p.telefone, p.foto, it.status, EXISTS(SELECT 1 FROM usuarios ua WHERE ua.id=it.usuario_aluno_id AND ua.ativo) AS acesso_vinculado, it.presenca_total_aulas, it.nota_prova,
            it.tentativas_prova, it.prova_concluida, it.data_conclusao,
            (SELECT COUNT(*) FROM presenca_aulas pa 
             JOIN aulas_ministradas am ON am.id = pa.aula_id 
             WHERE pa.inscricao_id = it.id AND pa.presente AND am.professora_confirmou AND am.turma_id=it.turma_id) AS presencas_confirmadas,
            (SELECT COUNT(*) FROM aulas_ministradas WHERE turma_id = $1 AND professora_confirmou) AS total_aulas_ministradas
       FROM inscricoes_turma it
       JOIN pessoas p ON p.id = it.pessoa_id
      WHERE it.turma_id = $1
      ORDER BY p.nome`,
    [turma.id]
  );
  
  res.json({ alunos: rows, turma: { id: turma.id, nome: turma.nome, status: turma.status } });
});

// Lista unificada por identidade. Não replica cadastros nem usa login de outra denominação.
router.get('/turmas/:id/candidatos',async(req,res)=>{
 const u=req.usuario,t=await carregarTurma(u,req.params.id);
 if(!t)throw erro(404,'Turma não encontrada.');
 if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para matricular.');
 const busca='%'+String(req.query.busca||'').trim().slice(0,100)+'%',somente=req.query.filtro==='CONVERTIDOS';
 const rows=(await db.query(`WITH contas AS (
 SELECT id,nome,nivel,cpf,telefone,ativo FROM usuarios WHERE denominacao_id=$1 AND nivel BETWEEN 1 AND 5
 AND (cidade_id=$2 OR nivel=1 AND cidade_id IS NULL)
 ), lig AS (
 SELECT DISTINCT x.id AS usuario_id,p.id AS pessoa_id,p.cidade_id FROM contas x JOIN pessoas p ON p.denominacao_id=$1
 AND (p.usuario_id=x.id OR (x.cpf IS NOT NULL AND regexp_replace(p.cpf,'[^0-9]','','g')=x.cpf)
 OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=p.id AND i.usuario_aluno_id=x.id))
 ), totais AS (SELECT usuario_id,count(*)::int AS n FROM lig GROUP BY usuario_id),
 pessoas_lista AS (
 SELECT p.id AS pessoa_id,x.id AS usuario_id,COALESCE(x.nome,p.nome) AS nome,p.status,x.nivel,x.ativo,
 g.nome AS congregacao,COALESCE(m.n,0)>1 OR COALESCE(m.max_lig,0)>1 AS ambigua,
 p.cpf,p.telefone
 FROM pessoas p LEFT JOIN congregacoes g ON g.id=p.congregacao_id
 LEFT JOIN LATERAL (SELECT min(l.usuario_id) AS usuario_id,count(*) AS n,max(t.n) AS max_lig FROM lig l JOIN totais t ON t.usuario_id=l.usuario_id WHERE l.pessoa_id=p.id) m ON TRUE
 LEFT JOIN contas x ON x.id=m.usuario_id
 WHERE p.denominacao_id=$1 AND p.cidade_id=$2
 ), uniao AS (
 SELECT * FROM pessoas_lista
 UNION ALL SELECT NULL::bigint,x.id,x.nome,'CADASTRO',x.nivel,x.ativo,NULL,COALESCE(t.n,0)>0,x.cpf,x.telefone
 FROM contas x LEFT JOIN totais t ON t.usuario_id=x.id
 WHERE NOT EXISTS(SELECT 1 FROM lig l WHERE l.usuario_id=x.id AND l.cidade_id=$2)
 )
 SELECT r.pessoa_id,r.usuario_id,r.nome,r.status,r.nivel,r.ativo,r.congregacao,r.ambigua,
 COALESCE((SELECT json_agg(json_build_object('turma_id',t.id::text,'turma',t.nome,'status',i.status,'turma_status',t.status) ORDER BY t.nome,i.id)
 FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE t.denominacao_id=$1 AND t.cidade_id=$2 AND (i.pessoa_id=r.pessoa_id OR i.usuario_aluno_id=r.usuario_id)),'[]'::json) AS matriculas
 FROM uniao r WHERE (NOT $4::boolean OR r.status='CONVERTIDO') AND (r.nome ILIKE $3 OR r.cpf ILIKE $3 OR r.telefone ILIKE $3)
 ORDER BY r.nome,r.pessoa_id NULLS LAST,r.usuario_id`,[u.denominacao_id,t.cidade_id,busca,somente])).rows;
 res.json({candidatos:rows});
});

// Matricular pessoa ou conta existente, vinculando o login sem criar outro usuário.
router.post('/turmas/:id/alunos', async (req, res) => {
 const u=req.usuario,turma=await carregarTurma(u,req.params.id);
 if(!turma)throw erro(404,'Turma não encontrada.');
 if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para matricular.');
 if(!['PLANEJAMENTO','ATIVA'].includes(turma.status))throw erro(409,'Turma não está aberta para novas matrículas.');
 const pessoaId=id(req.body.pessoa_id,'Pessoa',true),usuarioId=id(req.body.usuario_id,'Usuário',true);
 if(!pessoaId&&!usuarioId)throw erro(400,'Selecione a pessoa ou o usuário.');
 try{
  const result=await transacao(async c=>{
   await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[u.denominacao_id]);
   let p,conta;
   if(usuarioId){
    const vinculo=await pessoaDaConta(c,usuarioId,u.denominacao_id,turma.cidade_id,u.id);
    p=vinculo.p;conta=vinculo.u;
    if(pessoaId&&String(p.id)!==String(pessoaId))throw erro(409,'Conta vinculada a outra pessoa.');
   }else{
    p=(await c.query('SELECT * FROM pessoas WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 FOR UPDATE',[pessoaId,u.denominacao_id,turma.cidade_id])).rows[0];
    if(!p)throw erro(404,'Pessoa indisponível nesta cidade.');
    conta=await contaDaPessoa(c,p,u.id);
   }
   if(p.status==='AFASTADO')throw erro(409,'Registre o retorno da pessoa antes de matricular.');
   if(conta&&(await c.query('SELECT 1 FROM inscricoes_turma WHERE turma_id=$1 AND usuario_aluno_id=$2',[turma.id,conta.id])).rowCount)throw erro(409,'Usuário já inscrito nesta turma.');
   const inscricao=(await c.query(`INSERT INTO inscricoes_turma(turma_id,pessoa_id,usuario_aluno_id,data_inscricao,status)
   VALUES($1,$2,$3,CURRENT_DATE,'INSCRITO') RETURNING id`,[turma.id,p.id,conta?.id||null])).rows[0];
   if(p.status==='CONVERTIDO'){
    await c.query("UPDATE pessoas SET status='DISCIPULADO' WHERE id=$1",[p.id]);
    await c.query("INSERT INTO pessoa_acompanhamentos(pessoa_id,usuario_id,tipo,observacao) VALUES($1,$2,'ETAPA',$3)",[p.id,u.id,'Etapa atualizada automaticamente: CONVERTIDO → DISCIPULADO (matrícula na turma '+turma.nome+').']);
   }
   return {id:inscricao.id,status:'INSCRITO',pessoa_id:p.id,usuario_aluno_id:conta?.id||null};
  });
  res.status(201).json(result);
 }catch(e){if(e.code==='23505')throw erro(409,'Aluno já inscrito nesta turma.');throw e;}
});

// Atualizar status do aluno
router.put('/turmas/:turmaId/alunos/:alunoId', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.turmaId);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { status } = req.body;
  if (!['INSCRITO','ATIVO','DESISTENTE','TRANSFERIDO'].includes(status)) throw erro(400,'Use a avaliação para concluir a matrícula.');
  if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para alterar matrícula.');
  const r=await db.query(`UPDATE inscricoes_turma SET status=$1 WHERE id=$2 AND turma_id=$3 AND status<>'CONCLUIDO'`,[status,id(req.params.alunoId),turma.id]);
  if(!r.rowCount)throw erro(409,'Matrícula indisponível ou já concluída.');
  res.json({ ok: true });
});

// ======================== AULAS MINISTRADAS ========================

// Listar aulas da turma
router.get('/turmas/:id/aulas', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { rows } = await db.query(
    `SELECT am.id, am.data_aula, am.hora_inicio, am.hora_fim, am.tipo_aula, am.local, am.link_live,
            am.parte, am.subtitulo, am.confirmada, am.professora_confirmou, am.licao_id, am.fonte_conteudo, am.conteudo_aula, concat(l.titulo, CASE WHEN am.parte>1 THEN concat(' · Parte ',am.parte,' — ',am.subtitulo) END) AS licao_titulo, l.objetivo, NULLIF(btrim(l.tarefa),'') IS NOT NULL AS tem_tarefa,
            m.nome AS modulo_nome, m.ordem AS modulo_ordem, l.ordem AS licao_ordem,
            COUNT(pa.id)::int AS presencas, COUNT(CASE WHEN pa.presente THEN 1 END)::int AS presentes
       FROM aulas_ministradas am
       JOIN licoes l ON l.id = am.licao_id
       JOIN modulos m ON m.id = am.modulo_id
       LEFT JOIN presenca_aulas pa ON pa.aula_id = am.id
      WHERE am.turma_id = $1
      GROUP BY am.id, l.titulo, l.objetivo,l.tarefa, m.nome, m.ordem, l.ordem
      ORDER BY am.data_aula DESC`,
    [turma.id]
  );
  
  res.json({ aulas: rows });
});

// Conteúdo próprio da aula, sem modificar a lição compartilhada.
function dadosConteudoAula(body) {
  const fonte = body.fonte_conteudo ?? 'BIBLIOTECA';
  if (!['BIBLIOTECA','LIVRO','TEXTO'].includes(fonte)) throw erro(400,'Escolha a fonte do conteúdo.');
  if (fonte==='BIBLIOTECA') return [fonte,null];
  if (typeof body.conteudo_aula!=='string' || !body.conteudo_aula.trim() || body.conteudo_aula.trim().length>10000) throw erro(400,'Informe o conteúdo ou referência do livro (até 10.000 caracteres).');
  return [fonte,body.conteudo_aula.trim()];
}
function dadosEncontro(turma,{data_aula,hora_inicio,hora_fim,tipo_aula,local,link_live},anterior){
  if(!['PLANEJAMENTO','ATIVA'].includes(turma.status))throw erro(409,'Turma não está aberta para agendamentos.');
  const dia=data(data_aula,'Data da aula',true);
  if(dia<turma.data_inicio||turma.data_fim&&dia>turma.data_fim)throw erro(400,'Data fora do período da turma.');
  const hora=v=>{if(!v)return null;if(!/^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$/.test(String(v)))throw erro(400,'Horário inválido.');return String(v).slice(0,5);};
  const hi=hora(hora_inicio),hf=hora(hora_fim);
  if(!hi||!hf||hf<=hi)throw erro(400,'Informe início e término em ordem.');
  const link=texto(link_live,1000,'Link');
  if(link){try{const url=new URL(link);if(url.protocol!=='https:'||url.username||url.password)throw Error();}catch{throw erro(400,'Informe um link HTTPS válido.');}}
  if(!['PRESENCIAL','HIBRIDA'].includes(tipo_aula)&&!(tipo_aula==='ONLINE'&&anterior==='ONLINE'))throw erro(400,'Tipo de aula inválido.');
  const lugar=texto(local,200,'Local');
  if(tipo_aula!=='ONLINE'&&!lugar)throw erro(400,'Informe o local da aula.');
  if(tipo_aula!=='PRESENCIAL'&&!link)throw erro(400,'Informe o link da aula.');
  return {dia,hi,hf,lugar,link:tipo_aula==='PRESENCIAL'?null:link};
}

router.put('/aulas/:id/agendamento',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel>4||u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para agendar aulas.');
  await transacao(async client=>{
    const aula=(await client.query('SELECT turma_id,id,tipo_aula FROM aulas_ministradas WHERE id=$1 FOR UPDATE',[id(req.params.id)])).rows[0];
    const turma=aula&&await carregarTurma(u,aula.turma_id,client);
    if(!turma)throw erro(404,'Aula não encontrada.');
    await exigirDocente(u,turma);
    const {dia,hi,hf,lugar,link}=dadosEncontro(turma,req.body||{},aula.tipo_aula);
    await client.query(`UPDATE aulas_ministradas SET data_aula=$1,hora_inicio=$2,hora_fim=$3,
      tipo_aula=$4,local=$5,link_live=$6 WHERE id=$7`,[dia,hi,hf,req.body.tipo_aula,lugar,link,aula.id]);
  });
  res.json({ok:true});
});

// Serializa criação e reabertura mesmo quando ainda não há aulas para bloquear.
async function proximaParte(client,turma,licao,ignorar=null){
  await client.query('SELECT id FROM turmas WHERE id=$1 FOR UPDATE',[turma]);
  const {rows}=await client.query(`SELECT bool_or(professora_confirmou IS NOT TRUE) AS pendente,
    COALESCE((array_agg(parte ORDER BY id DESC))[1],0)+1 AS proxima FROM aulas_ministradas
    WHERE turma_id=$1 AND licao_id=$2 AND id IS DISTINCT FROM $3::bigint`,[turma,licao,ignorar]);
  if(rows[0].pendente)throw erro(409,'Esta lição já tem uma aula ativa na turma. Altere o agendamento existente ou registre a chamada antes de continuar.');
  return rows[0].proxima;
}

// Criar aula
router.post('/turmas/:id/aulas', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  await exigirDocente(u,turma);
  if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para agendar aulas.');
  const { licao_id, modulo_id, data_aula, tipo_aula } = req.body;
  const [fonte,conteudo]=dadosConteudoAula(req.body);
  
  if (!licao_id || !modulo_id || !data_aula) 
    return res.status(400).json({ erro: 'Informe lição, módulo e data.' });
  
  const {dia,hi,hf,link,lugar}=dadosEncontro(turma,req.body);
  if(!(await db.query('SELECT 1 FROM licoes l JOIN modulos m ON m.id=l.modulo_id WHERE l.id=$1 AND m.id=$2 AND m.curriculo_id=$3',[id(licao_id),id(modulo_id),turma.curriculo_id])).rowCount)throw erro(400,'Lição não pertence ao currículo da turma.');
  const criada=await transacao(async client=>{
    const proxima=await proximaParte(client,turma.id,id(licao_id));
    const parte=turma.modelo==='CONTINUO'&&req.body.nova_rodada===true?1:proxima;
    const subtitulo=parte>1?texto(req.body.subtitulo,140,'Subtítulo da continuação',true):null;
  const { rows } = await client.query(
    `INSERT INTO aulas_ministradas (turma_id, licao_id, modulo_id, data_aula, hora_inicio, hora_fim, 
                                    tipo_aula, local, link_live, criado_por, fonte_conteudo, conteudo_aula, parte, subtitulo)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14) RETURNING *`,
    [turma.id, licao_id, modulo_id, dia,hi,hf,
     tipo_aula,lugar,link,u.id,fonte,conteudo,parte,subtitulo]
  );
  
    return rows[0];
  });
  res.status(201).json(criada);

});

// Alterar somente o planejamento da aula, preservando frequência e biblioteca.
router.put('/aulas/:id/conteudo', async (req,res)=>{
  const u=req.usuario;
  if(u.nivel>4||u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para preparar aulas.');
  const [fonte,conteudo]=dadosConteudoAula(req.body);
  await transacao(async client=>{
    const aula=(await client.query('SELECT * FROM aulas_ministradas WHERE id=$1 FOR UPDATE',[id(req.params.id)])).rows[0];
    const turma=aula&&await carregarTurma(u,aula.turma_id,client);
    if(!turma)throw erro(404,'Aula não encontrada.');
    await exigirDocente(u,turma);
    if(!['ATIVA','PLANEJAMENTO'].includes(turma.status))throw erro(409,'Turma encerrada.');
    await client.query('UPDATE aulas_ministradas SET fonte_conteudo=$1,conteudo_aula=$2 WHERE id=$3',[fonte,conteudo,aula.id]);
  });
  res.json({ok:true});
});
// Confirmar aula (professor marca como concluída)
router.post('/aulas/:id/confirmar', async (req, res) => {
  const u = req.usuario;
  
  const aula = (await db.query('SELECT * FROM aulas_ministradas WHERE id = $1', [req.params.id])).rows[0];
  if (!aula) return res.status(404).json({ erro: 'Aula não encontrada.' });
  
  const turma = await carregarTurma(u, aula.turma_id);
  if (!turma) return res.status(403).json({ erro: 'Acesso negado.' });
  
  await exigirDocente(u,turma);
  if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para confirmar aula.');
  const confirmada=await db.query(
    `UPDATE aulas_ministradas SET professora_confirmou = TRUE, data_confirmacao = NOW() WHERE id = $1 AND data_aula <= (NOW() AT TIME ZONE 'America/Recife')::date RETURNING id`,
    [aula.id]
  );
  if(!confirmada.rowCount)throw erro(400,'Aula futura não pode ser confirmada.');
  
  res.json({ ok: true });
});

// Registrar presença do aluno na aula
router.post('/aulas/:id/presenca', async (req, res) => {
  const u = req.usuario;
  const { inscricao_id, presente } = req.body;
  
  if (!inscricao_id) return res.status(400).json({ erro: 'Informe o aluno.' });
  
  const aula = (await db.query('SELECT * FROM aulas_ministradas WHERE id = $1', [req.params.id])).rows[0];
  if (!aula) return res.status(404).json({ erro: 'Aula não encontrada.' });
  
  const turma = await carregarTurma(u, aula.turma_id);
  if (!turma) return res.status(403).json({ erro: 'Acesso negado.' });

  await exigirDocente(u,turma);
  if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para registrar presença.');
  if(!(await db.query("SELECT 1 FROM aulas_ministradas WHERE id=$1 AND data_aula <= (NOW() AT TIME ZONE 'America/Recife')::date",[aula.id])).rowCount)throw erro(400,'Aula futura não pode receber chamada.');
  if(typeof presente!=='boolean')throw erro(400,'Informe a presença.');
  if (!(await db.query("SELECT 1 FROM inscricoes_turma WHERE id=$1 AND turma_id=$2 AND status IN ('INSCRITO','ATIVO') AND ($3='CICLO' OR data_inscricao<=$4)", [inscricao_id,turma.id,turma.modelo,aula.data_aula])).rowCount)
    return res.status(400).json({ erro: 'Aluno de outra turma.' });
  try {
    await db.query(
      `INSERT INTO presenca_aulas (aula_id, inscricao_id, presente)
       VALUES ($1, $2, $3)
       ON CONFLICT (aula_id, inscricao_id) DO UPDATE
       SET presente = $3,tarefa_concluida=CASE WHEN $3 THEN presenca_aulas.tarefa_concluida ELSE FALSE END`,
      [aula.id, inscricao_id, presente === true]
    );
    res.json({ ok: true });
  } catch (e) {
    if (e.code === '23503') return res.status(400).json({ erro: 'Aluno ou aula inválido.' });
    throw e;
  }
});

// ======================== PROVAS E RESULTADOS ========================

// Avaliação mediada pelo professor: o gabarito não sai nesta rota.
const {questoesValidas,versao,corrigir}=require('../avaliacoes');
async function contextoAvaliacao(u,inscricaoId,client=db,lock=false,individual=false){
  const r=(await client.query(`SELECT it.*,p.nome AS aluno_nome,EXISTS(SELECT 1 FROM diplomas d WHERE d.inscricao_id=it.id) AS diplomado FROM inscricoes_turma it
    JOIN pessoas p ON p.id=it.pessoa_id WHERE it.id=$1${lock?' FOR UPDATE OF it':''}`,[id(inscricaoId)])).rows[0];
  if(!r)throw erro(404,'Aluno não encontrado.');
  const turma=individual?(await client.query(`SELECT t.* FROM turmas t JOIN pessoas p ON p.id=$2
    WHERE t.id=$1 AND t.denominacao_id=$3 AND p.denominacao_id=$3 AND p.cidade_id=t.cidade_id
    AND ($4::bigint IS NULL OR t.cidade_id=$4) AND $5::bigint=$6::bigint`,
    [r.turma_id,r.pessoa_id,u.denominacao_id,u.nivel===1?null:u.cidade_id,r.usuario_aluno_id,u.id])).rows[0]:await carregarTurma(u,r.turma_id,client);
  if(!turma)throw erro(404,'Aluno não encontrado.');
  if(!individual&&u.nivel===4 && !pode(u,'acompanhamento.registrar'))throw erro(403,'Você não tem permissão para aplicar avaliações.');
  const cur=(await client.query('SELECT * FROM curriculos WHERE id=$1 AND denominacao_id=$2',[turma.curriculo_id,u.denominacao_id])).rows[0];
  if(!cur)throw erro(404,'Currículo não encontrado.');
  const historico=(await client.query(`SELECT rp.id,rp.percentual,rp.aprovado,rp.respondida_em,p.numero_tentativa
    FROM respostas_prova rp JOIN provas p ON p.id=rp.prova_id
    WHERE rp.inscricao_id=$1 AND p.turma_id=$2 ORDER BY rp.respondida_em DESC,rp.id DESC`,[r.id,turma.id])).rows;
  const tentativas=Math.max(Number(r.tentativas_prova||0),historico.length);
  const aprovado=historico.some(h=>h.aprovado===true)||r.prova_concluida===true;
  const aulas=(await client.query(`SELECT COUNT(*)::int AS total,
    COUNT(*) FILTER(WHERE EXISTS(SELECT 1 FROM presenca_aulas pa WHERE pa.aula_id=a.id AND pa.inscricao_id=$2 AND pa.presente))::int AS presentes,
    COUNT(DISTINCT a.licao_id)::int AS licoes_ministradas
    FROM aulas_ministradas a JOIN licoes l ON l.id=a.licao_id JOIN modulos m ON m.id=l.modulo_id
    WHERE a.turma_id=$1 AND m.curriculo_id=$3 AND a.professora_confirmou AND a.data_aula<=CURRENT_DATE`,
    [turma.id,r.id,cur.id])).rows[0];
  const pendencias=(await client.query(`SELECT COUNT(*) FILTER (WHERE NOT a.professora_confirmou OR a.data_aula > (NOW() AT TIME ZONE 'America/Recife')::date)::int AS aulas_pendentes,
    COUNT(*) FILTER (WHERE a.professora_confirmou AND NOT EXISTS (SELECT 1 FROM presenca_aulas pa WHERE pa.aula_id=a.id AND pa.inscricao_id=$2 AND pa.presente IS NOT NULL))::int AS chamadas_pendentes
    FROM aulas_ministradas a WHERE a.turma_id=$1`,[turma.id,r.id])).rows[0];
  const rows=(await client.query(`SELECT l.id,l.perguntas FROM licoes l JOIN modulos m ON m.id=l.modulo_id
    WHERE m.curriculo_id=$1 AND l.ativo ORDER BY m.ordem,m.id,l.ordem,l.id`,[cur.id])).rows;
  const questions=questoesValidas(rows);
  const progresso=(await client.query('SELECT ide_progresso($1) AS itens',[r.id])).rows[0].itens;
  const continuo=turma.modelo==='CONTINUO';
  const completo=progresso.length>0&&progresso.every(l=>l.concluida);
  if(continuo){
    aulas.total=progresso.length;
    aulas.presentes=progresso.filter(l=>l.presente).length;
    pendencias.aulas_pendentes=0;
    pendencias.chamadas_pendentes=0;
  }
  const freq=aulas.total?Math.round(aulas.presentes/aulas.total*10000)/100:0;
  const ativo=['INSCRITO','ATIVO'].includes(r.status);
  return {r,turma,cur,continuo,completo,progresso,historico,tentativas,aprovado,aulas,questions,freq,ativo,totalLicoes:rows.length,pendencias};
}
router.get('/alunos/:alunoId/avaliacao',async(req,res)=>{
  const x=await contextoAvaliacao(req.usuario,req.params.alunoId);
  const {r,cur,tentativas,aprovado,aulas,questions,freq,ativo,totalLicoes,historico}=x;
  res.json({diplomado:r.diplomado,data_diplomacao:r.data_diplomacao,continuo:x.continuo,completo:x.completo,progresso:x.progresso,aluno:r.aluno_nome,status:r.status,nota:r.nota_prova,tentativas,limite:cur.tentativas_prova,
    nota_minima:cur.nota_minima,frequencia_minima:cur.frequencia_minima,frequencia:freq,
    aulas_confirmadas:aulas.total,presencas:aulas.presentes,licoes_ministradas:aulas.licoes_ministradas,total_licoes:totalLicoes,
    aprovado,historico,avaliacao_digital_liberada:r.avaliacao_digital_liberada===true,pode_aplicar:ativo&&!aprovado&&tentativas<cur.tentativas_prova&&questions.length>0&&questions.length<=200,
    aulas_pendentes:x.pendencias.aulas_pendentes,chamadas_pendentes:x.pendencias.chamadas_pendentes,
    pode_concluir:ativo&&x.completo&&(x.continuo||(aprovado&&freq>=cur.frequencia_minima&&!x.pendencias.aulas_pendentes&&!x.pendencias.chamadas_pendentes)),
    versao:versao(questions),perguntas:questions.length<=200?questions.map(({pergunta,opcoes})=>({pergunta,opcoes})):[]});
});
function aptoDigital(x){
  return x.r.avaliacao_digital_liberada===true && x.ativo && !x.aprovado &&
    x.tentativas<x.cur.tentativas_prova && x.questions.length>0 && x.questions.length<=200 &&
    ['ATIVA','PLANEJAMENTO'].includes(x.turma.status) && x.totalLicoes>0 &&
    x.aulas.licoes_ministradas>=x.totalLicoes && x.aulas.total>0 && x.freq>=x.cur.frequencia_minima;
}
async function registrarAvaliacao(client,x,body){
    if(body.versao!==versao(x.questions))throw erro(409,'As perguntas foram alteradas. Abra a avaliação novamente.');
    const grade=corrigir(x.questions,body.respostas,x.cur.nota_minima);
    const n=x.tentativas+1;
    const prova=(await client.query(`INSERT INTO provas(turma_id,curriculo_id,numero_tentativa,perguntas)
      VALUES($1,$2,$3,$4::jsonb) RETURNING id`,[x.turma.id,x.cur.id,n,JSON.stringify(x.questions)])).rows[0];
    await client.query(`INSERT INTO respostas_prova(prova_id,inscricao_id,respostas,pontuacao,percentual,aprovado)
      VALUES($1,$2,$3::jsonb,$4,$5,$6)`,[prova.id,x.r.id,JSON.stringify(body.respostas),grade.pontos,grade.nota,grade.aprovado]);
    await client.query(`UPDATE inscricoes_turma SET nota_prova=GREATEST(COALESCE(nota_prova,0),$2),
      tentativas_prova=$3,prova_concluida=$4 WHERE id=$1`,[x.r.id,grade.nota,n,grade.aprovado]);
    return {...grade,tentativa:n};
}
router.post('/alunos/:alunoId/avaliacao',async(req,res)=>{
  const resultado=await transacao(async client=>{
    const x=await contextoAvaliacao(req.usuario,req.params.alunoId,client,true);
    if(!x.ativo||x.aprovado||x.tentativas>=x.cur.tentativas_prova)throw erro(409,'Não há tentativa disponível para este aluno.');
    return registrarAvaliacao(client,x,req.body);
  });
  res.status(201).json(resultado);
});
router.put('/alunos/:alunoId/avaliacao-digital',async(req,res)=>{
  if(typeof req.body.liberada!=='boolean')throw erro(400,'Informe a liberação da avaliação.');
  await transacao(async client=>{
    const x=await contextoAvaliacao(req.usuario,req.params.alunoId,client,true);
    if(req.body.liberada&&!x.ativo)throw erro(409,'Matrícula não está ativa.');
    await client.query('UPDATE inscricoes_turma SET avaliacao_digital_liberada=$2 WHERE id=$1',[x.r.id,req.body.liberada]);
  });
  res.json({ok:true});
});
// O identificador da matrícula não basta: exige vínculo com o login e a área de atuação.
router.get('/aluno/me/avaliacao/:id',async(req,res)=>{
  const x=await contextoAvaliacao(req.usuario,req.params.id,db,false,true);
  const apto=aptoDigital(x);
  res.json({pode_aplicar:apto,liberada:x.r.avaliacao_digital_liberada===true,aprovado:x.aprovado,
    nota:x.r.nota_prova,tentativas:x.tentativas,limite:x.cur.tentativas_prova,
    frequencia:x.freq,frequencia_minima:x.cur.frequencia_minima,nota_minima:x.cur.nota_minima,
    licoes_ministradas:x.aulas.licoes_ministradas,total_licoes:x.totalLicoes,
    historico:x.historico,versao:apto?versao(x.questions):null,
    perguntas:apto?x.questions.map(({pergunta,opcoes})=>({pergunta,opcoes})):[]});
});
router.post('/aluno/me/avaliacao/:id',async(req,res)=>{
  const resultado=await transacao(async client=>{
    const x=await contextoAvaliacao(req.usuario,req.params.id,client,true,true);
    if(!aptoDigital(x))throw erro(409,'Avaliação não disponível. Confira a liberação, frequência, lições e tentativas.');
    return registrarAvaliacao(client,x,req.body);
  });
  res.status(201).json(resultado);
});
router.post('/alunos/:alunoId/concluir',async(req,res)=>{
  await transacao(async client=>{
    const x=await contextoAvaliacao(req.usuario,req.params.alunoId,client,true);
    if(!x.ativo||!x.completo)throw erro(400,'Conclua todas as lições e valide as tarefas antes de finalizar.');
    if(!x.continuo&&(!x.aprovado||x.freq<x.cur.frequencia_minima))
      throw erro(400,'É necessário aprovar a prova, cumprir a frequência mínima e ministrar todas as lições.');
    if(x.pendencias.aulas_pendentes)throw erro(400,'Ainda existem aulas futuras ou sem confirmação.');
    if(x.pendencias.chamadas_pendentes)throw erro(400,'Registre presença ou falta em todas as aulas ministradas.');
    await client.query("UPDATE inscricoes_turma SET status='CONCLUIDO',data_conclusao=CURRENT_DATE,progresso_final=$2::jsonb WHERE id=$1",[x.r.id,JSON.stringify(x.progresso)]);
  });
  res.json({ok:true});
});

// Listar tentativas de prova do aluno
router.get('/alunos/:alunoId/provas', async (req, res) => {
  const u = req.usuario;
  
  const inscricao = (await db.query(
    `SELECT it.*, t.id AS turma_id FROM inscricoes_turma it
     JOIN turmas t ON t.id = it.turma_id
     WHERE it.id = $1 AND t.denominacao_id = $2`,
    [req.params.alunoId, u.denominacao_id]
  )).rows[0];
  
  if (!inscricao) return res.status(404).json({ erro: 'Aluno não encontrado.' });
  
  const turma = await carregarTurma(u, inscricao.turma_id);
  if (!turma) return res.status(403).json({ erro: 'Acesso negado.' });
  
  const { rows } = await db.query(
    `SELECT rp.id, rp.prova_id, rp.pontuacao, rp.percentual, rp.aprovado, rp.tempo_decorrido_minutos,
            rp.respondida_em, p.numero_tentativa
       FROM respostas_prova rp
       JOIN provas p ON p.id = rp.prova_id
      WHERE rp.inscricao_id = $1
      ORDER BY rp.respondida_em DESC`,
    [inscricao.id]
  );
  
  res.json({ provas: rows, aluno_nome: inscricao.pessoa_id });
});

// Emissão idempotente: o bloqueio da matrícula serializa pedidos simultâneos.
router.post('/diplomacao',async(req,res)=>{
  const u=req.usuario;
  if(![1,2].includes(u.nivel)||!pode(u,'discipulado.turmas')||u.nivel===2&&!u.cidade_id)throw erro(403,'Acesso restrito à liderança.');
  const {ids,emitir}=req.body||{};
  if(!Array.isArray(ids)||!ids.length||ids.length>100||typeof emitir!=='boolean')throw erro(400,'Selecione de 1 a 100 matrículas.');
  const lista=[...new Set(ids.map(v=>id(v)))].sort();
  const dia=emitir?null:data(req.body.data,'Data da cerimônia',true);
  const diplomas=await transacao(async client=>{
    const result=[];
    if(dia&&!(await client.query("SELECT 1 WHERE $1::date >= (NOW() AT TIME ZONE 'America/Recife')::date",[dia])).rowCount)throw erro(400,'Escolha hoje ou uma data futura.');
    for(const aluno of lista){
      const r=(await client.query(`SELECT i.usuario_aluno_id,t.nome,i.data_diplomacao
        FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id JOIN pessoas p ON p.id=i.pessoa_id
        WHERE i.id=$1 AND i.status='CONCLUIDO' AND t.denominacao_id=$2 AND p.denominacao_id=$2 AND p.cidade_id=t.cidade_id
          AND ($3::bigint IS NULL OR t.cidade_id=$3) FOR UPDATE OF i`,[aluno,u.denominacao_id,u.nivel===1?null:u.cidade_id])).rows[0];
      if(!r)throw erro(409,'Confira a área de acesso e a conclusão de cada matrícula.');
      if(emitir){result.push(await emitirDiploma(client,u,aluno));continue;}
      if((await client.query('SELECT 1 FROM diplomas WHERE inscricao_id=$1',[aluno])).rowCount)throw erro(409,'Há um diploma já emitido na seleção.');
      if(r.data_diplomacao===dia)continue;
      await client.query('UPDATE inscricoes_turma SET data_diplomacao=$1 WHERE id=$2',[dia,aluno]);
      if(r.usuario_aluno_id)await client.query(`WITH aviso AS (
        INSERT INTO comunicados(denominacao_id,autor_id,titulo,mensagem)
        VALUES($1,$2,'Diplomação agendada',$3) RETURNING id)
        INSERT INTO comunicado_destinatarios(comunicado_id,usuario_id) SELECT id,$4 FROM aviso`,
        [u.denominacao_id,u.id,'Sua diplomação da turma '+r.nome+' está marcada para '+dia.split('-').reverse().join('/')+'.',r.usuario_aluno_id]);
    }
    return result;
  });
  res.json({diplomas});
});

async function emitirDiploma(client,u,aluno){
    const x=await contextoAvaliacao(u,aluno,client,true);
    const anterior=(await client.query(`SELECT id,numero_diploma,data_emissao,data_conclusao,presenca_percentual,nota_final,carga_horaria_minutos,dados_emissao
      FROM diplomas WHERE inscricao_id=$1 ORDER BY id LIMIT 1`,[x.r.id])).rows[0];
    if(anterior?.dados_emissao)return {...anterior.dados_emissao,diploma_id:anterior.id,numero:anterior.numero_diploma,reemissao:true};
    if(x.r.status!=='CONCLUIDO')throw erro(400,'Aluno ainda não concluiu o discipulado.');
    if(!anterior&&!x.r.progresso_final&&(!x.aprovado||!x.totalLicoes||!x.aulas.total||x.aulas.licoes_ministradas<x.totalLicoes||x.freq<x.cur.frequencia_minima))
      throw erro(400,'A matrícula não atende aos critérios de conclusão do currículo.');
    const nomes=(await client.query(`SELECT d.nome AS denominacao,u.nome AS professor,c.nome AS cidade,
      g.nome AS congregacao FROM turmas t JOIN denominacoes d ON d.id=t.denominacao_id
      JOIN usuarios u ON u.id=t.professor_id JOIN cidades c ON c.id=t.cidade_id
      LEFT JOIN congregacoes g ON g.id=t.congregacao_id WHERE t.id=$1`,[x.turma.id])).rows[0];
    const datas=(await client.query("SELECT to_char(CURRENT_DATE,'YYYY-MM-DD') AS hoje,to_char($1::date,'YYYY-MM-DD') AS conclusao",[x.r.data_conclusao])).rows[0];
    const snapshot={aluno:x.r.aluno_nome,curriculo:x.cur.nome,turma:x.turma.nome,...nomes,
      data_conclusao:anterior?.data_conclusao||datas.conclusao||datas.hoje,
      data_emissao:anterior?.data_emissao||datas.hoje,
      frequencia:anterior?anterior.presenca_percentual:x.freq,
      nota:anterior?anterior.nota_final:x.r.nota_prova};
    if(anterior){
      await client.query('UPDATE diplomas SET dados_emissao=$2::jsonb WHERE id=$1',[anterior.id,JSON.stringify(snapshot)]);
      return {...snapshot,diploma_id:anterior.id,numero:anterior.numero_diploma,reemissao:true};
    }
    const numero='DIP-'+datas.hoje.slice(0,4)+'-'+require('node:crypto').randomBytes(10).toString('hex').toUpperCase();
    const novo=(await client.query(`INSERT INTO diplomas(inscricao_id,turma_id,pessoa_id,curriculo_id,numero_diploma,
      data_emissao,data_conclusao,presenca_percentual,nota_final,dados_emissao)
      VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10::jsonb) RETURNING id`,
      [x.r.id,x.turma.id,x.r.pessoa_id,x.cur.id,numero,snapshot.data_emissao,snapshot.data_conclusao,snapshot.frequencia,snapshot.nota,JSON.stringify(snapshot)])).rows[0];
    return {...snapshot,diploma_id:novo.id,numero,reemissao:false};
}
router.post('/alunos/:alunoId/diploma',async(req,res)=>{
  const diploma=await transacao(client=>emitirDiploma(client,req.usuario,req.params.alunoId));
  res.status(diploma.reemissao?200:201).json(diploma);
});

// ======================== RELATÓRIOS ========================

// Resumo da turma (dashboard do professor)
router.get('/turmas/:id/resumo', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const resumo = (await db.query(
    `SELECT 
      (SELECT COUNT(*) FROM inscricoes_turma WHERE turma_id = $1 AND status IN ('ATIVO','INSCRITO'))::int AS total_alunos,
      (SELECT COUNT(*) FROM inscricoes_turma WHERE turma_id = $1 AND status = 'CONCLUIDO')::int AS alunos_concluidos,
      (SELECT COUNT(*) FROM inscricoes_turma WHERE turma_id = $1 AND status = 'DESISTENTE')::int AS alunos_desistentes,
      (SELECT COUNT(*) FROM aulas_ministradas WHERE turma_id = $1)::int AS total_aulas_planejadas,
      (SELECT COUNT(*) FROM aulas_ministradas WHERE turma_id = $1 AND professora_confirmou)::int AS aulas_ministradas,
      (SELECT ROUND(AVG(nota_prova::numeric), 2) FROM inscricoes_turma WHERE turma_id = $1) AS media_notas,
      (SELECT COUNT(*) FROM inscricoes_turma WHERE turma_id = $1 AND prova_concluida)::int AS alunos_com_prova`,
    [turma.id]
  )).rows[0];
  
  res.json({ resumo, turma: { nome: turma.nome, status: turma.status, data_inicio: turma.data_inicio } });
});

// Diário de classe: somente turmas autorizadas, sem alterar chamadas.
router.get('/turmas/:id/diario', async (req,res)=>{
  const turma=await carregarTurma(req.usuario,req.params.id);
  if(!turma)throw erro(404,'Turma não encontrada.');
  const [alunos,aulas,chamadas]=await Promise.all([
    db.query('SELECT i.id,p.nome,i.status FROM inscricoes_turma i JOIN pessoas p ON p.id=i.pessoa_id WHERE i.turma_id=$1 ORDER BY p.nome,i.id',[turma.id]),
    db.query(`SELECT a.id,a.data_aula,a.professora_confirmou,concat(l.titulo, CASE WHEN a.parte>1 THEN concat(' · Parte ',a.parte,' — ',a.subtitulo) END) AS titulo FROM aulas_ministradas a JOIN licoes l ON l.id=a.licao_id WHERE a.turma_id=$1 ORDER BY a.data_aula,a.id`,[turma.id]),
    db.query('SELECT pa.aula_id,pa.inscricao_id,pa.presente FROM presenca_aulas pa JOIN aulas_ministradas a ON a.id=pa.aula_id JOIN inscricoes_turma i ON i.id=pa.inscricao_id AND i.turma_id=a.turma_id WHERE a.turma_id=$1',[turma.id])
  ]);
  res.json({alunos:alunos.rows,aulas:aulas.rows,chamadas:chamadas.rows});
});

// Relatório de presença (por aluno)
router.get('/turmas/:id/relatorio/presenca', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { rows } = await db.query(
    `SELECT p.nome,it.id AS inscricao_id,it.status,
       COUNT(am.id)::int AS total_aulas,
       COUNT(am.id) FILTER(WHERE pa.presente)::int AS total_presencas,
       ROUND(100.0*COUNT(am.id) FILTER(WHERE pa.presente)/NULLIF(COUNT(am.id),0),2) AS percentual_presenca
       FROM inscricoes_turma it JOIN pessoas p ON p.id=it.pessoa_id
       LEFT JOIN aulas_ministradas am ON am.turma_id=it.turma_id AND am.professora_confirmou
       LEFT JOIN presenca_aulas pa ON pa.aula_id=am.id AND pa.inscricao_id=it.id
       WHERE it.turma_id=$1 GROUP BY p.nome,it.id,it.status ORDER BY p.nome`,
    [turma.id]
  );
  
  res.json({ presenca: rows });
});

// Relatório de desempenho (provas)
router.get('/turmas/:id/relatorio/desempenho', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { rows } = await db.query(
    `SELECT p.nome, it.id AS inscricao_id, MAX(rp.percentual)::numeric AS melhor_nota,
            COUNT(DISTINCT rp.prova_id)::int AS total_tentativas,
            (SELECT COUNT(*) FROM aulas_ministradas WHERE turma_id = $1)::int AS total_aulas
       FROM inscricoes_turma it
       JOIN pessoas p ON p.id = it.pessoa_id
       LEFT JOIN respostas_prova rp ON rp.inscricao_id = it.id
      WHERE it.turma_id = $1
      GROUP BY p.nome, it.id
      ORDER BY melhor_nota DESC NULLS LAST, p.nome`,
    [turma.id]
  );
  
  res.json({ desempenho: rows });
});


// Uma autorização por aula nunca dá acesso às rotas da turma.
async function gerenciarAcessos(req){
  const u=req.usuario, aula=id(req.params.id);
  const row=(await db.query('SELECT turma_id FROM aulas_ministradas WHERE id=$1',[aula])).rows[0];
  const t=row&&await carregarTurma(u,row.turma_id);
  if(!t||!t.cidade_id||['CONCLUIDA','CANCELADA'].includes(t.status)||
    !(u.nivel<=3&&pode(u,'discipulado.turmas') || u.nivel<=4&&String(t.professor_id)===String(u.id)))
    throw erro(403,'Somente o titular ou a coordenação pode compartilhar aulas de turmas abertas.');
  return {aula,t};
}
router.get('/aulas/:id/acessos',async(req,res)=>{
  const {aula,t}=await gerenciarAcessos(req);
  const professores=(await docentes(req.usuario,t.cidade_id)).filter(p=>
    ![t.professor_id,t.co_professor_id,req.usuario.id].some(x=>String(x)===String(p.id)));
  const acessos=(await db.query(`SELECT a.professor_id,a.tipo,u.nome,a.situacao,a.justificativa,a.atribuido_em::text AS atribuido_em FROM acessos_aula a
    JOIN usuarios u ON u.id=a.professor_id WHERE a.aula_id=$1 AND a.situacao<>'CANCELADO' ORDER BY u.nome`,[aula])).rows;
  res.json({professores,acessos});
});
router.post('/aulas/:id/acessos',async(req,res)=>{
  const {aula,t}=await gerenciarAcessos(req);
  const professor=id(req.body?.professor_id), tipo=req.body?.tipo;
  if(tipo==='REVOGAR'){
    const result=await db.query(`UPDATE acessos_aula SET situacao='CANCELADO',visto_em=NOW()
      WHERE aula_id=$1 AND professor_id=$2 AND situacao IN ('PENDENTE','ACEITO','ANTERIOR')
      AND (atribuido_em::text=$3 OR ($3::text IS NULL AND situacao='ANTERIOR'))`,
      [aula,professor,req.body.atribuido_em??null]);
    if(!result.rowCount)throw erro(409,'O convite mudou. Atualize a lista.');
  }else{
    if(!['CONVITE','SUBSTITUICAO'].includes(tipo)||
      [t.professor_id,t.co_professor_id,req.usuario.id].some(x=>String(x)===String(professor))||
      !(await docentes(req.usuario,t.cidade_id)).some(p=>String(p.id)===String(professor)))
      throw erro(400,'Selecione outro professor ativo da mesma cidade e um tipo de acesso.');
    const result=await db.query(`INSERT INTO acessos_aula(aula_id,professor_id,tipo,concedido_por,situacao) VALUES($1,$2,$3,$4,'PENDENTE')
      ON CONFLICT(aula_id,professor_id) DO UPDATE SET tipo=EXCLUDED.tipo,concedido_por=EXCLUDED.concedido_por,visto_em=NULL,atribuido_em=clock_timestamp(),
        situacao='PENDENTE',justificativa=NULL,respondido_em=NULL
      WHERE acessos_aula.situacao IN ('CANCELADO','RECUSADO')`,
      [aula,professor,tipo,req.usuario.id]);
    if(!result.rowCount)throw erro(409,'Já existe um convite para este professor. Cancele-o antes de enviar outro.');
  }
  res.json({ok:true});
});
const acessoAtivo=`FROM acessos_aula a JOIN aulas_ministradas am ON am.id=a.aula_id
  JOIN turmas t ON t.id=am.turma_id JOIN licoes l ON l.id=am.licao_id
  JOIN usuarios u ON u.id=a.professor_id
  WHERE u.id=$1 AND u.ativo AND u.denominacao_id=$2 AND t.denominacao_id=$2 AND u.cidade_id=t.cidade_id
    AND (u.nivel=4 OR (u.nivel BETWEEN 1 AND 3 AND EXISTS(SELECT 1 FROM professores_cadastro p WHERE p.usuario_id=u.id)))
    AND t.status NOT IN ('CONCLUIDA','CANCELADA')`;
router.put('/professor/compartilhadas/:id/responder',async(req,res)=>{
  const u=req.usuario;
  if(u.delegacao||u.nivel>4)throw erro(403,'Somente o professor convidado pode responder com sua própria conta.');
  const {situacao,atribuido_em,justificativa}=req.body||{};
  const desistiu=situacao==='DESISTIR';
  if(!desistiu&&!['ACEITO','RECUSADO'].includes(situacao))throw erro(400,'Resposta inválida.');
  const motivo=situacao==='RECUSADO'?texto(justificativa,500,'Justificativa'):null;
  const aula=id(req.params.id);
  await transacao(async client=>{
    const params=[u.id,u.denominacao_id,aula,atribuido_em,desistiu];
    const convite=(await client.query(`SELECT a.tipo,a.concedido_por,t.professor_id,t.cidade_id,t.nome AS turma,
      u.nome,l.titulo,am.data_aula,am.parte,am.subtitulo ${acessoAtivo}
      AND a.aula_id=$3 AND a.atribuido_em::text=$4 AND (a.situacao='PENDENTE'
        OR ($5::boolean AND a.situacao IN ('ACEITO','ANTERIOR'))) FOR UPDATE OF a`,params)).rows[0];
    if(!convite)throw erro(409,'Convite indisponível ou já respondido. Atualize a lista.');
    await client.query(`UPDATE acessos_aula SET situacao=$3,justificativa=$4,respondido_em=NOW(),visto_em=NOW()
      WHERE professor_id=$1 AND aula_id=$2`,[u.id,aula,desistiu?'CANCELADO':situacao,motivo]);
    const tipo=convite.tipo==='SUBSTITUICAO'?'Substituição':'Convite';
    const resposta=desistiu?(tipo==='Convite'?'desistiu de participar':'desistiu da substituição'):
      (situacao==='ACEITO'?'aceitou':'recusou')+' '+(tipo==='Convite'?'o convite':'a substituição');
    const parte=convite.parte>1?' · Parte '+convite.parte+' — '+convite.subtitulo:'';
    const titulo=tipo+' · '+(desistiu?'Desistência':situacao==='ACEITO'?'Aceite confirmado':'Recusa');
    const mensagem=convite.nome+' '+resposta+' na aula '+convite.titulo+parte+' ('+convite.turma+', '+convite.data_aula+').'+
      (motivo?'\nJustificativa: '+motivo:'')+
      (desistiu?'\nA aula continua agendada. O titular pode ministrá-la ou convidar outra pessoa.':'');
    await client.query(`WITH destinatarios AS (
        SELECT id FROM usuarios WHERE id IN ($1,$2) AND ativo AND denominacao_id=$3
          AND (nivel=1 OR cidade_id=$4) AND id<>$5
      ), aviso AS (
        INSERT INTO comunicados(denominacao_id,autor_id,titulo,mensagem)
        SELECT $3,$5,$6,$7 WHERE EXISTS (SELECT 1 FROM destinatarios) RETURNING id
      ) INSERT INTO comunicado_destinatarios(comunicado_id,usuario_id)
        SELECT aviso.id,d.id FROM aviso CROSS JOIN destinatarios d`,
      [convite.professor_id,convite.concedido_por,u.denominacao_id,convite.cidade_id,u.id,titulo,mensagem]);
  });
  res.json({ok:true});
});

router.put('/professor/compartilhadas/:id/ver',async(req,res)=>{
  const u=req.usuario;
  if(u.delegacao)return res.json({ok:false});
  const result=await db.query(`UPDATE acessos_aula SET visto_em=COALESCE(visto_em,NOW())
    WHERE professor_id=$1 AND aula_id=$3 AND atribuido_em::text=$4 AND situacao='ANTERIOR'
      AND EXISTS(SELECT 1 ${acessoAtivo} AND a.aula_id=$3)`,
    [u.id,u.denominacao_id,id(req.params.id),req.body?.atribuido_em]);
  if(!result.rowCount)throw erro(409,'O convite mudou. Atualize a lista.');
  res.json({ok:true});
});
router.get('/professor/compartilhadas',async(req,res)=>{
  const u=req.usuario;
  const aulas=(await db.query(`SELECT am.id,am.data_aula,am.hora_inicio,am.hora_fim,am.tipo_aula,am.local,
    a.situacao,am.professora_confirmou,t.nome AS turma,concat(l.titulo, CASE WHEN am.parte>1 THEN concat(' · Parte ',am.parte,' — ',am.subtitulo) END) AS licao_titulo,
    CASE WHEN a.situacao IN ('ACEITO','ANTERIOR') THEN json_build_object(
      'objetivo',l.objetivo,'resumo',l.resumo,'tarefa',l.tarefa,'slides_url',l.slides_url,
      'conteudo_aula',am.conteudo_aula,'link_live',am.link_live) END AS material,
    a.tipo,a.visto_em,a.atribuido_em::text AS atribuido_em,
    (SELECT nome FROM usuarios WHERE id=a.concedido_por AND denominacao_id=$2) AS autor
    ${acessoAtivo} AND a.situacao<>'CANCELADO' ORDER BY (a.situacao='PENDENTE') DESC,a.atribuido_em DESC,am.data_aula DESC,am.id DESC`,
    [u.id,u.denominacao_id])).rows;
  res.json({aulas:aulas.map(({material,...a})=>({...a,...material})),pode_responder:!u.delegacao});
});
async function substituto(u,aula){
  return (await db.query(`SELECT 1 ${acessoAtivo} AND am.id=$3 AND a.tipo='SUBSTITUICAO' AND a.situacao IN ('ACEITO','ANTERIOR')`,
    [u.id,u.denominacao_id,aula])).rowCount>0;
}
router.get('/aulas/:id/presencas', async (req,res) => {
  const aula = (await db.query('SELECT * FROM aulas_ministradas WHERE id=$1',[id(req.params.id)])).rows[0];
  if (!aula || !(await carregarTurma(req.usuario,aula.turma_id)) && !(await substituto(req.usuario,aula.id))) throw erro(404,'Aula não encontrada.');
  const alunos = (await db.query(`SELECT it.id AS inscricao_id,p.nome,COALESCE(pa.presente,FALSE) AS presente,COALESCE(pa.presenca_automatica,FALSE) AS presenca_automatica,COALESCE(pa.tarefa_concluida,FALSE) AS tarefa_concluida,e.resposta AS entrega_resposta,e.entregue_em
    FROM inscricoes_turma it JOIN pessoas p ON p.id=it.pessoa_id
    LEFT JOIN presenca_aulas pa ON pa.inscricao_id=it.id AND pa.aula_id=$1
    LEFT JOIN entregas_aula e ON e.inscricao_id=it.id AND e.aula_id=$1
    WHERE it.turma_id=$2 AND it.status IN ('INSCRITO','ATIVO')
      AND (it.data_inscricao<=$3 OR EXISTS(SELECT 1 FROM turmas WHERE id=$2 AND modelo='CICLO')) ORDER BY p.nome`,[aula.id,aula.turma_id,aula.data_aula])).rows;
  const licao=(await db.query('SELECT tarefa FROM licoes WHERE id=$1',[aula.licao_id])).rows[0];
  res.json({alunos,tarefa:licao?.tarefa??null});
});
router.put('/aulas/:id/tarefas',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel>4||u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão.');
  const aula=id(req.params.id),inscricao=id(req.body.inscricao_id);
  if(typeof req.body.validada!=='boolean')throw erro(400,'Informe a validação.');
  await transacao(async client=>{
    const row=(await client.query(`SELECT i.turma_id FROM inscricoes_turma i
      JOIN aulas_ministradas a ON a.turma_id=i.turma_id JOIN licoes l ON l.id=a.licao_id
      WHERE a.id=$1 AND i.id=$2 AND a.professora_confirmou AND NULLIF(btrim(l.tarefa),'') IS NOT NULL
        AND i.status IN ('INSCRITO','ATIVO') FOR UPDATE OF i`,[aula,inscricao])).rows[0];
    const t=row&&await carregarTurma(u,row.turma_id,client);
    if(!t||!['ATIVA','PLANEJAMENTO'].includes(t.status))throw erro(409,'Confira a matrícula, a tarefa e a chamada.');
    await exigirDocente(u,t);
    const result=await client.query('UPDATE presenca_aulas SET tarefa_concluida=$3 WHERE aula_id=$1 AND inscricao_id=$2 AND presente',[aula,inscricao,req.body.validada]);
    if(!result.rowCount)throw erro(409,'É preciso confirmar a presença nesta aula.');
  });
  res.json({ok:true});
});

router.post('/aulas/:id/chamada', async (req,res) => {
  const u=req.usuario,aulaId=id(req.params.id);
  const aula=(await db.query('SELECT * FROM aulas_ministradas WHERE id=$1',[aulaId])).rows[0];
  const turma=aula&&await carregarTurma(u,aula.turma_id);
  if(!aula)throw erro(404,'Aula não encontrada.');
  if(!(await substituto(u,aulaId))){
    if(!turma)throw erro(404,'Aula não encontrada.');
    await exigirDocente(u,turma);
  }

  if (!(await db.query("SELECT 1 FROM aulas_ministradas WHERE id=$1 AND data_aula <= (NOW() AT TIME ZONE 'America/Recife')::date",[aulaId])).rowCount) throw erro(400,'A chamada só pode ser registrada no dia da aula ou depois.');
  if (u.nivel===4 && !pode(u,'acompanhamento.registrar')) throw erro(403,'Você não tem permissão para registrar a chamada.');
  const presencas=req.body.presencas;
  if (!Array.isArray(presencas) || !presencas.length || presencas.length>500) throw erro(400,'Chamada inválida.');
  if(presencas.some(x=>!x||typeof x!=='object'))throw erro(400,'Chamada inválida.');
  const ids=presencas.map(x=>id(x.inscricao_id,'Aluno'));
  if (new Set(ids).size!==ids.length || presencas.some(x=>typeof x.presente!=='boolean'||(x.tarefa_concluida!==undefined&&typeof x.tarefa_concluida!=='boolean')||(x.presenca_alterada!==undefined&&typeof x.presenca_alterada!=='boolean'))) throw erro(400,'Chamada inválida.');
  await transacao(async client=>{
    const alunos=await client.query(`SELECT id FROM inscricoes_turma WHERE turma_id=$1 AND status IN ('ATIVO','INSCRITO') AND (data_inscricao<=$2 OR EXISTS(SELECT 1 FROM turmas WHERE id=$1 AND modelo='CICLO')) ORDER BY id FOR UPDATE`,[aula.turma_id,aula.data_aula]);
    if (alunos.rowCount!==ids.length||alunos.rows.some(x=>!ids.includes(String(x.id)))) throw erro(400,'Há um aluno que não pertence a esta turma.');
    for (const x of presencas) await client.query(`INSERT INTO presenca_aulas (aula_id,inscricao_id,presente,tarefa_concluida) VALUES ($1,$2,$3,COALESCE($4::boolean,FALSE))
      ON CONFLICT (aula_id,inscricao_id) DO UPDATE SET
      presente=CASE WHEN NOT $5::boolean AND presenca_aulas.presenca_automatica THEN presenca_aulas.presente ELSE EXCLUDED.presente END,
      presenca_automatica=CASE WHEN $5::boolean THEN FALSE ELSE presenca_aulas.presenca_automatica END,
      tarefa_concluida=CASE WHEN $5::boolean AND NOT EXCLUDED.presente THEN FALSE ELSE presenca_aulas.tarefa_concluida END`,[aulaId,x.inscricao_id,x.presente,null,x.presenca_alterada!==false]);
    await client.query('UPDATE aulas_ministradas SET professora_confirmou=TRUE,data_confirmacao=NOW() WHERE id=$1',[aulaId]);
  });
  res.json({ok:true});
});

 // Correções administrativas: preservam conclusões e restringem o acesso à turma.
 router.delete('/aulas/:id/chamada', async (req,res)=>{
   const u=req.usuario;
   if(u.nivel>4||u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para excluir chamada.');
   await transacao(async client=>{
     const aula=(await client.query('SELECT * FROM aulas_ministradas WHERE id=$1 FOR UPDATE',[id(req.params.id)])).rows[0];
     const turma=aula&&await carregarTurma(u,aula.turma_id,client);
     if(!turma)throw erro(404,'Aula não encontrada.');
     if(!['PLANEJAMENTO','ATIVA'].includes(turma.status))throw erro(409,'Reabra a turma antes de corrigir a chamada.');
     if((await client.query("SELECT 1 FROM inscricoes_turma i WHERE i.turma_id=$1 AND i.status='CONCLUIDO' AND ($2='CICLO' OR EXISTS(SELECT 1 FROM presenca_aulas p WHERE p.aula_id=$3 AND p.inscricao_id=i.id)) LIMIT 1",[turma.id,turma.modelo,aula.id])).rowCount)throw erro(409,'Turma com conclusão registrada. Preserve o histórico.');
     await proximaParte(client,turma.id,aula.licao_id,aula.id);
     await client.query('DELETE FROM presenca_aulas WHERE aula_id=$1',[aula.id]);
     await client.query('UPDATE aulas_ministradas SET professora_confirmou=FALSE,confirmada=FALSE,data_confirmacao=NULL WHERE id=$1',[aula.id]);
   });
   res.json({ok:true});
 });
 router.delete('/aulas/:id', async(req,res)=>{
   const u=req.usuario;
   if(u.nivel>4||u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão para excluir aula.');
   await transacao(async client=>{
     const aula=(await client.query('SELECT * FROM aulas_ministradas WHERE id=$1 FOR UPDATE',[id(req.params.id)])).rows[0];
     const turma=aula&&await carregarTurma(u,aula.turma_id,client);
     if(!turma)throw erro(404,'Aula não encontrada.');
     if(!['PLANEJAMENTO','ATIVA'].includes(turma.status))throw erro(409,'Reabra a turma antes de excluir.');
     if(aula.professora_confirmou||aula.confirmada||(await client.query('SELECT 1 FROM presenca_aulas WHERE aula_id=$1 LIMIT 1',[aula.id])).rowCount)throw erro(409,'Exclua a chamada antes de excluir a aula.');
     if((await client.query("SELECT 1 FROM inscricoes_turma i WHERE i.turma_id=$1 AND i.status='CONCLUIDO' AND ($2='CICLO' OR EXISTS(SELECT 1 FROM presenca_aulas p WHERE p.aula_id=$3 AND p.inscricao_id=i.id)) LIMIT 1",[turma.id,turma.modelo,aula.id])).rowCount)throw erro(409,'Turma com conclusão registrada. Preserve o histórico.');
     await client.query('DELETE FROM aulas_ministradas WHERE id=$1',[aula.id]);
   });
   res.json({ok:true});
 });

module.exports = router;
