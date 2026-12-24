// Nível 4: Professor/Líder — Turmas, Alunos, Aulas e Acompanhamento
// Recursos completos para gerenciar aulas, presença, provas e diplomas.
const express = require('express');
const jwt = require('jsonwebtoken');
const router = express.Router();
const db = require('../db');
const { autenticar, pode, exigirNivel } = require('../auth');
const { erro, id, transacao } = require('../acompanhamento');

const SEGREDO = () => process.env.JWT_SECRET || 'dev-inseguro';

// ======================== Autenticação e Acesso ========================
router.use(autenticar, exigirNivel(1,2,3,4));

// Carrega turma com verificação de acesso (professor ou coordenador)
async function carregarTurma(u, turmaId) {
  const turma = (await db.query(
    `SELECT t.*, cur.nome AS curriculo_nome, c.nome AS congregacao_nome
       FROM turmas t
       LEFT JOIN congregacoes c ON c.id = t.congregacao_id
       LEFT JOIN curriculos cur ON cur.id = t.curriculo_id
      WHERE t.id = $1 AND t.denominacao_id = $2 AND ($4 = 1 OR t.cidade_id = $3)`,
    [turmaId, u.denominacao_id, u.cidade_id, u.nivel]
  )).rows[0];
  
  if (!turma) return null;
  
  // Professor da turma ou Coordenador (nível 3) podem acessar
  const ehProfessor = String(turma.professor_id) === String(u.id) || String(turma.co_professor_id) === String(u.id);
  const ehCoordenador = u.nivel <= 3 && pode(u, 'discipulado.turmas');
  
  return ehProfessor || ehCoordenador ? turma : null;
}

// ======================== TURMAS ========================

// Listar turmas do professor
router.get('/turmas', async (req, res) => {
  const u = req.usuario;
  if (u.nivel > 4) return res.status(403).json({ erro: 'Acesso restrito.' });
  
  if (u.nivel < 4 && !pode(u,'discipulado.turmas')) throw erro(403,'Sem permissão para consultar turmas.');
  const query = u.nivel === 4
    ? `SELECT t.*, u.nome AS professor_nome, cu.nome AS curriculo_nome, COUNT(it.id)::int AS total_alunos
         FROM turmas t
         JOIN usuarios u ON u.id = t.professor_id
         JOIN curriculos cu ON cu.id = t.curriculo_id
         LEFT JOIN inscricoes_turma it ON it.turma_id = t.id AND it.status IN ('ATIVO','INSCRITO')
        WHERE t.denominacao_id = $1 AND t.cidade_id = $2 AND (t.professor_id = $3 OR t.co_professor_id = $3)
        GROUP BY t.id, u.nome, cu.nome
        ORDER BY t.data_inicio DESC`
    : `SELECT t.*, u.nome AS professor_nome, cu.nome AS curriculo_nome, COUNT(it.id)::int AS total_alunos
         FROM turmas t
         JOIN usuarios u ON u.id = t.professor_id
         JOIN curriculos cu ON cu.id = t.curriculo_id
         LEFT JOIN inscricoes_turma it ON it.turma_id = t.id AND it.status IN ('ATIVO','INSCRITO')
        WHERE t.denominacao_id = $1 AND ($3 = 1 OR t.cidade_id = $2)
        GROUP BY t.id, u.nome, cu.nome
        ORDER BY t.data_inicio DESC`;
  
  const { rows } = await db.query(query, u.nivel === 4 ? [u.denominacao_id, u.cidade_id, u.id] : [u.denominacao_id, u.cidade_id, u.nivel]);
  res.json({ turmas: rows });
});

// Criar turma
router.post('/turmas', async (req, res) => {
  const u = req.usuario;
  if (u.nivel > 4) return res.status(403).json({ erro: 'Acesso restrito.' });
  if (!pode(u,'discipulado.turmas')) throw erro(403,'Você não tem permissão para criar turmas.');
  
  const { curriculo_id, congregacao_id, nome, professor_id, co_professor_id, data_inicio, data_fim, minimo_alunos } = req.body;
  
  if (!curriculo_id || !nome) return res.status(400).json({ erro: 'Informe currículo e nome da turma.' });
  
  // Nível 4: cria turma própria. Nível 3: pode criar para qualquer professor
  const prof_id = u.nivel === 4 ? u.id : (professor_id || u.id);
  const valido = await db.query(`SELECT 1 FROM curriculos WHERE id=$1 AND denominacao_id=$2
    AND (cidade_id IS NULL OR cidade_id=$3)`,[curriculo_id,u.denominacao_id,u.cidade_id]);
  if (!valido.rowCount) throw erro(400,'Currículo de outra cidade ou denominação.');
  const professor = await db.query(`SELECT 1 FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 AND ativo`,
    [prof_id,u.denominacao_id,u.cidade_id]);
  if (!professor.rowCount) throw erro(400,'Professor inválido.');
  if (co_professor_id && !(await db.query('SELECT 1 FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 AND ativo',
    [co_professor_id,u.denominacao_id,u.cidade_id])).rowCount) throw erro(400,'Professor auxiliar inválido.');
  if (congregacao_id && !(await db.query('SELECT 1 FROM congregacoes WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3',
    [congregacao_id,u.denominacao_id,u.cidade_id])).rowCount) throw erro(400,'Congregação de outra cidade.');
  
  try {
    const { rows } = await db.query(
      `INSERT INTO turmas (denominacao_id, cidade_id, congregacao_id, curriculo_id, nome, professor_id, co_professor_id, 
                           data_inicio, data_fim, minimo_alunos, criado_por)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) RETURNING *`,
      [u.denominacao_id, u.cidade_id, congregacao_id || null, curriculo_id, nome, prof_id, co_professor_id || null,
       data_inicio || new Date().toISOString().split('T')[0], data_fim || null, minimo_alunos || 2, u.id]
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
  
  const { nome, data_fim, status, minimo_alunos } = req.body;
  
  await db.query(
    `UPDATE turmas SET nome = COALESCE($1, nome), data_fim = COALESCE($2, data_fim), 
                      status = COALESCE($3, status), minimo_alunos = COALESCE($4, minimo_alunos) 
     WHERE id = $5`,
    [nome, data_fim || null, status, minimo_alunos || null, turma.id]
  );
  res.json({ ok: true });
});

// Deletar turma (apenas se em planejamento)
router.delete('/turmas/:id', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  if (turma.status !== 'PLANEJAMENTO') return res.status(400).json({ erro: 'Só turmas em planejamento podem ser deletadas.' });
  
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
    `SELECT it.id, p.nome, p.cpf, p.telefone, p.foto, it.status, it.presenca_total_aulas, it.nota_prova,
            it.tentativas_prova, it.prova_concluida, it.data_conclusao, it.encaminhado_batismo_em, p.status AS etapa_pessoa, p.id AS pessoa_id,
            (SELECT COUNT(*) FROM presenca_aulas pa 
             JOIN aulas_ministradas am ON am.id = pa.aula_id 
             WHERE pa.inscricao_id = it.id AND pa.presente AND am.professora_confirmou) AS presencas_confirmadas,
            (SELECT COUNT(*) FROM aulas_ministradas WHERE turma_id = $1 AND professora_confirmou) AS total_aulas_ministradas
       FROM inscricoes_turma it
       JOIN pessoas p ON p.id = it.pessoa_id
      WHERE it.turma_id = $1
      ORDER BY p.nome`,
    [turma.id]
  );
  
  res.json({ alunos: rows, turma: { id: turma.id, nome: turma.nome, status: turma.status } });
});

// Pessoas elegíveis para matrícula, sem duplicar o cadastro original.
router.get('/turmas/:id/candidatos',async(req,res)=>{
  const u=req.usuario,turma=await carregarTurma(u,req.params.id);
  if(!turma) throw erro(404,'Turma não encontrada.');
  if(u.nivel===4&&!pode(u,'acompanhamento.registrar')) throw erro(403,'Sem permissão.');
  const busca=String(req.query.busca||'').trim().slice(0,100);
  const {rows}=await db.query(`SELECT p.id,p.nome,p.status FROM pessoas p WHERE p.denominacao_id=$1 AND p.cidade_id=$2 AND p.status IN ('CONVERTIDO','DISCIPULADO') AND ($3::bigint IS NULL OR p.criado_por=$3 OR p.responsavel_id=$3) AND p.nome ILIKE $4 AND NOT EXISTS(SELECT 1 FROM inscricoes_turma it WHERE it.pessoa_id=p.id AND (it.turma_id=$5 OR it.status IN ('INSCRITO','ATIVO'))) ORDER BY p.nome LIMIT 200`,[u.denominacao_id,turma.cidade_id,u.nivel===4?u.id:null,'%'+busca+'%',turma.id]);
  res.json({pessoas:rows});
});
router.post('/turmas/:id/alunos',async(req,res)=>{
  const u=req.usuario,turma=await carregarTurma(u,req.params.id);
  if(!turma) throw erro(404,'Turma não encontrada.');
  if(u.nivel===4&&!pode(u,'acompanhamento.registrar')) throw erro(403,'Sem permissão.');
  if(!['ATIVA','PLANEJAMENTO'].includes(turma.status)) throw erro(400,'Turma fechada para inscrições.');
  const pessoaId=id(req.body.pessoa_id,'Pessoa');
  const resultado=await transacao(async client=>{
    const p=(await client.query(`SELECT id,status FROM pessoas WHERE id=$1 AND denominacao_id=$2 AND cidade_id=$3 AND ($4::bigint IS NULL OR criado_por=$4 OR responsavel_id=$4) FOR UPDATE`,[pessoaId,u.denominacao_id,turma.cidade_id,u.nivel===4?u.id:null])).rows[0];
    if(!p||!['CONVERTIDO','DISCIPULADO'].includes(p.status)) throw erro(400,'Pessoa indisponível para inscrição.');
    if((await client.query("SELECT 1 FROM inscricoes_turma WHERE pessoa_id=$1 AND (turma_id=$2 OR status IN ('INSCRITO','ATIVO'))",[p.id,turma.id])).rowCount) throw erro(409,'Pessoa já inscrita em uma turma.');
    const nova=(await client.query("INSERT INTO inscricoes_turma(turma_id,pessoa_id,status) VALUES($1,$2,'INSCRITO') RETURNING id,status",[turma.id,p.id])).rows[0];
    if(p.status==='CONVERTIDO'){
      await client.query("UPDATE pessoas SET status='DISCIPULADO' WHERE id=$1",[p.id]);
      await client.query("INSERT INTO pessoa_acompanhamentos(pessoa_id,usuario_id,tipo,observacao) VALUES($1,$2,'ETAPA',$3)",[p.id,u.id,'Inscrição em turma: '+turma.nome+'; convertido → discipulado.']);
    }
    return nova;
  });
  res.status(201).json(resultado);
});

// Atualizar status do aluno
router.put('/turmas/:turmaId/alunos/:alunoId', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.turmaId);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { status } = req.body;
  if (!status) return res.status(400).json({ erro: 'Informe o status.' });
  
  await db.query(
    `UPDATE inscricoes_turma SET status = $1 WHERE id = $2 AND turma_id = $3`,
    [status, req.params.alunoId, turma.id]
  );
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
            am.confirmada, am.professora_confirmou, l.titulo AS licao_titulo, l.objetivo, 
            m.nome AS modulo_nome, m.ordem AS modulo_ordem, l.ordem AS licao_ordem,
            COUNT(pa.id)::int AS presencas, COUNT(CASE WHEN pa.presente THEN 1 END)::int AS presentes
       FROM aulas_ministradas am
       JOIN licoes l ON l.id = am.licao_id
       JOIN modulos m ON m.id = am.modulo_id
       LEFT JOIN presenca_aulas pa ON pa.aula_id = am.id
      WHERE am.turma_id = $1
      GROUP BY am.id, l.titulo, l.objetivo, m.nome, m.ordem, l.ordem
      ORDER BY am.data_aula DESC`,
    [turma.id]
  );
  
  res.json({ aulas: rows });
});

// Criar aula
router.post('/turmas/:id/aulas', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { licao_id, modulo_id, data_aula, hora_inicio, hora_fim, tipo_aula, local, link_live } = req.body;
  
  if (!licao_id || !data_aula) return res.status(400).json({erro:'Informe aula e data.'});
  const l = (await db.query(`SELECT l.modulo_id FROM licoes l JOIN modulos m ON m.id=l.modulo_id JOIN curriculos c ON c.id=m.curriculo_id WHERE l.id=$1 AND l.denominacao_id=$2 AND c.denominacao_id=$2 AND (c.cidade_id IS NULL OR c.cidade_id=$3) AND c.ativo AND NOT EXISTS (SELECT 1 FROM curriculo_desativados d WHERE d.curriculo_id=c.id AND d.cidade_id=$3)`,[licao_id,u.denominacao_id,turma.cidade_id])).rows[0];
  if(!l) throw erro(400,'Aula indisponível para esta turma.');
  
  const { rows } = await db.query(
    `INSERT INTO aulas_ministradas (turma_id, licao_id, modulo_id, data_aula, hora_inicio, hora_fim, 
                                    tipo_aula, local, link_live, criado_por)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING *`,
    [turma.id, licao_id, l.modulo_id, data_aula, hora_inicio || null, hora_fim || null, 
     tipo_aula || 'PRESENCIAL', local || null, link_live || null, u.id]
  );
  
  res.status(201).json(rows[0]);
});

// Confirmar aula (professor marca como concluída)
router.post('/aulas/:id/confirmar', async (req, res) => {
  const u = req.usuario;
  
  const aula = (await db.query('SELECT * FROM aulas_ministradas WHERE id = $1', [req.params.id])).rows[0];
  if (!aula) return res.status(404).json({ erro: 'Aula não encontrada.' });
  
  const turma = await carregarTurma(u, aula.turma_id);
  if (!turma) return res.status(403).json({ erro: 'Acesso negado.' });
  
  if (u.nivel===4 && !pode(u,'acompanhamento.registrar')) throw erro(403,'Sem permissão para confirmar aula.');
  const confirmada=await db.query(
    `UPDATE aulas_ministradas SET professora_confirmou = TRUE, data_confirmacao = NOW() WHERE id = $1 AND data_aula <= (NOW() AT TIME ZONE 'America/Recife')::date RETURNING id`,
    [aula.id]
  );
  if (!confirmada.rowCount) throw erro(400,'Não é possível confirmar uma aula futura.');
  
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

  if (u.nivel===4 && !pode(u,'acompanhamento.registrar')) throw erro(403,'Sem permissão para registrar presença.');
  if (typeof presente !== 'boolean') throw erro(400,'Informe presença ou falta.');
  if (!(await db.query("SELECT 1 FROM aulas_ministradas WHERE id=$1 AND data_aula <= (NOW() AT TIME ZONE 'America/Recife')::date",[aula.id])).rowCount) throw erro(400,'Não é possível registrar presença em aula futura.');
  if (!(await db.query('SELECT 1 FROM inscricoes_turma WHERE id=$1 AND turma_id=$2', [inscricao_id,turma.id])).rowCount)
    return res.status(400).json({ erro: 'Aluno de outra turma.' });
  try {
    await db.query(
      `INSERT INTO presenca_aulas (aula_id, inscricao_id, presente)
       VALUES ($1, $2, $3)
       ON CONFLICT (aula_id, inscricao_id) DO UPDATE
       SET presente = $3`,
      [aula.id, inscricao_id, presente === true]
    );
    res.json({ ok: true });
  } catch (e) {
    if (e.code === '23503') return res.status(400).json({ erro: 'Aluno ou aula inválido.' });
    throw e;
  }
});

// ======================== PROVAS E RESULTADOS ========================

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

// Avaliação acompanhada pelo professor. O gabarito permanece no servidor.
async function inscricaoAutorizada(u, alunoId){
 const a=(await db.query('SELECT it.*,p.nome AS pessoa_nome FROM inscricoes_turma it JOIN pessoas p ON p.id=it.pessoa_id WHERE it.id=$1',[id(alunoId,'Aluno')])).rows[0];
 if(!a)throw erro(404,'Aluno não encontrado.');
 const turma=await carregarTurma(u,a.turma_id);
 if(!turma)throw erro(404,'Aluno não encontrado.');
 return {a,turma};
}
router.post('/alunos/:alunoId/avaliacao/iniciar',async(req,res)=>{
 const u=req.usuario,{a,turma}=await inscricaoAutorizada(u,req.params.alunoId);
 if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão.');
 const resultado=await transacao(async client=>{
  const atual=(await client.query('SELECT * FROM inscricoes_turma WHERE id=$1 FOR UPDATE',[a.id])).rows[0];
  if(!['INSCRITO','ATIVO'].includes(atual.status)||atual.prova_concluida)throw erro(400,'Aluno indisponível para nova avaliação.');
  const regra=(await client.query('SELECT tentativas_prova FROM curriculos WHERE id=$1',[turma.curriculo_id])).rows[0];
  const pendente=(await client.query(`SELECT p.id,p.perguntas,p.numero_tentativa FROM provas p WHERE p.turma_id=$1 AND p.perguntas->>'inscricao'=$2 AND NOT EXISTS(SELECT 1 FROM respostas_prova r WHERE r.prova_id=p.id AND r.inscricao_id=$3) ORDER BY p.id DESC LIMIT 1`,[turma.id,String(a.id),a.id])).rows[0];
  if(pendente)return {prova_id:pendente.id,tentativa:pendente.numero_tentativa,perguntas:pendente.perguntas.itens.map(({pergunta,opcoes})=>({pergunta,opcoes}))};
  if(atual.tentativas_prova>=regra.tentativas_prova)throw erro(400,'Limite de tentativas atingido.');
  if((await client.query('SELECT 1 FROM aulas_ministradas WHERE turma_id=$1 AND NOT professora_confirmou LIMIT 1',[turma.id])).rowCount)throw erro(400,'Conclua as aulas programadas antes da avaliação.');
  const {rows}=await client.query(`SELECT DISTINCT l.id,l.perguntas FROM aulas_ministradas am JOIN licoes l ON l.id=am.licao_id WHERE am.turma_id=$1 AND am.professora_confirmou ORDER BY l.id`,[turma.id]);
  const itens=rows.flatMap(x=>Array.isArray(x.perguntas)?x.perguntas:[]).filter(p=>p.pergunta&&Array.isArray(p.opcoes)&&p.opcoes.length>=2&&Number.isInteger(p.correta)&&p.correta>=0&&p.correta<p.opcoes.length).slice(0,100);
  if(!itens.length)throw erro(400,'Nenhuma pergunta de fixação nas aulas ministradas.');
  const tentativa=atual.tentativas_prova+1;
  const prova=(await client.query('INSERT INTO provas(turma_id,curriculo_id,numero_tentativa,perguntas) VALUES($1,$2,$3,$4) RETURNING id',[turma.id,turma.curriculo_id,tentativa,JSON.stringify({inscricao:String(a.id),itens})])).rows[0];
  return {prova_id:prova.id,tentativa,perguntas:itens.map(({pergunta,opcoes})=>({pergunta,opcoes}))};
 });
 res.json(resultado);
});
router.post('/alunos/:alunoId/avaliacao/responder',async(req,res)=>{
 const u=req.usuario,{a,turma}=await inscricaoAutorizada(u,req.params.alunoId);
 if(u.nivel===4&&!pode(u,'acompanhamento.registrar'))throw erro(403,'Sem permissão.');
 const provaId=id(req.body.prova_id,'Avaliação'), respostas=req.body.respostas;
 const resultado=await transacao(async client=>{
  const atual=(await client.query('SELECT * FROM inscricoes_turma WHERE id=$1 FOR UPDATE',[a.id])).rows[0];
  if(!['INSCRITO','ATIVO'].includes(atual.status)||atual.prova_concluida)throw erro(400,'Avaliação indisponível.');
  const p=(await client.query('SELECT * FROM provas WHERE id=$1 AND turma_id=$2',[provaId,turma.id])).rows[0];
  if(!p||p.perguntas.inscricao!==String(a.id)||p.numero_tentativa!==atual.tentativas_prova+1)throw erro(400,'Avaliação inválida.');
  const itens=p.perguntas.itens;
  if(!Array.isArray(respostas)||respostas.length!==itens.length||respostas.some((v,i)=>!Number.isInteger(v)||v<0||v>=itens[i].opcoes.length))throw erro(400,'Responda todas as perguntas.');
  const acertos=respostas.filter((v,i)=>v===itens[i].correta).length, percentual=Math.round(acertos*10000/itens.length)/100, aprovado=percentual>=turma.nota_minima_prova;
  await client.query('INSERT INTO respostas_prova(prova_id,inscricao_id,respostas,pontuacao,percentual,aprovado) VALUES($1,$2,$3,$4,$5,$6)',[p.id,a.id,JSON.stringify(respostas),acertos,percentual,aprovado]);
  await client.query('UPDATE inscricoes_turma SET tentativas_prova=tentativas_prova+1,nota_prova=GREATEST(COALESCE(nota_prova,0),$2),prova_concluida=$3 WHERE id=$1',[a.id,percentual,aprovado]);
  return {acertos,total:itens.length,percentual,aprovado};
 });
 res.json(resultado);
});
// Emissão idempotente, com acesso à turma validado antes de gravar.
router.post('/alunos/:alunoId/diploma',async(req,res)=>{
 const u=req.usuario,{a,turma}=await inscricaoAutorizada(u,req.params.alunoId);
 if(u.nivel>3||!pode(u,'discipulado.turmas'))throw erro(403,'Emissão reservada à coordenação autorizada.');
 const resultado=await transacao(async client=>{
  const atual=(await client.query('SELECT * FROM inscricoes_turma WHERE id=$1 FOR UPDATE',[a.id])).rows[0];
  if(atual.status!=='CONCLUIDO'||!atual.data_conclusao)throw erro(400,'Aluno ainda não concluiu o discipulado.');
  let d=(await client.query('SELECT * FROM diplomas WHERE inscricao_id=$1 ORDER BY id LIMIT 1',[a.id])).rows[0];
  if(!d){
   const numero='DIP-'+require('crypto').randomBytes(12).toString('hex').toUpperCase();
   d=(await client.query(`INSERT INTO diplomas(inscricao_id,turma_id,pessoa_id,curriculo_id,numero_diploma,data_conclusao,presenca_percentual,nota_final)
    SELECT $1,$2,$3,$4,$5,$6,ROUND(COUNT(*) FILTER(WHERE pa.presente)::numeric*100/NULLIF(COUNT(*),0),2),$7 FROM aulas_ministradas am LEFT JOIN presenca_aulas pa ON pa.aula_id=am.id AND pa.inscricao_id=$1 WHERE am.turma_id=$2 AND am.professora_confirmou RETURNING *`,[a.id,turma.id,a.pessoa_id,turma.curriculo_id,numero,atual.data_conclusao,atual.nota_prova])).rows[0];
  }
  return {diploma_id:d.id,numero:d.numero_diploma,data_conclusao:d.data_conclusao,data_emissao:d.data_emissao,presenca:d.presenca_percentual,nota:d.nota_final,nome:a.pessoa_nome,turma:turma.nome};
 });
 res.json(resultado);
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
      (SELECT ROUND(AVG(CASE WHEN nota_prova IS NOT NULL THEN nota_prova ELSE 0 END), 2))::numeric AS media_notas,
      (SELECT COUNT(*) FROM inscricoes_turma WHERE turma_id = $1 AND prova_concluida)::int AS alunos_com_prova`,
    [turma.id]
  )).rows[0];
  
  res.json({ resumo, turma: { nome: turma.nome, status: turma.status, data_inicio: turma.data_inicio } });
});

// Relatório de presença (por aluno)
router.get('/turmas/:id/relatorio/presenca', async (req, res) => {
  const u = req.usuario;
  const turma = await carregarTurma(u, req.params.id);
  if (!turma) return res.status(404).json({ erro: 'Turma não encontrada.' });
  
  const { rows } = await db.query(
    `SELECT p.nome, it.id AS inscricao_id, COUNT(pa.id)::int AS total_presencas,
            ROUND(COUNT(CASE WHEN pa.presente THEN 1 END)::numeric / 
                  NULLIF(COUNT(pa.id), 0) * 100, 2)::numeric AS percentual_presenca
       FROM inscricoes_turma it
       JOIN pessoas p ON p.id = it.pessoa_id
       LEFT JOIN presenca_aulas pa ON pa.inscricao_id = it.id
      WHERE it.turma_id = $1 AND it.status IN ('ATIVO','CONCLUIDO')
      GROUP BY p.nome, it.id
      ORDER BY p.nome`,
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
      WHERE it.turma_id = $1 AND it.status IN ('ATIVO','CONCLUIDO')
      GROUP BY p.nome, it.id
      ORDER BY melhor_nota DESC, p.nome`,
    [turma.id]
  );
  
  res.json({ desempenho: rows });
});

// ======================== SEED DE TESTE ========================
router.get('/seed-test', async (req, res) => {
  try {
    // Criar/buscar denominação
    let result = await db.query(
      `INSERT INTO denominacoes (nome, status, contato_nome, contato_telefone)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (nome) DO UPDATE SET id = denominacoes.id
       RETURNING id`,
      ['Assembleia de Deus', 'ATIVO', 'Pr Ailton', '85987654321']
    );
    const denomId = result.rows[0].id;

    // Criar/buscar cidade
    result = await db.query(
      `INSERT INTO cidades (denominacao_id, pais, estado, nome, is_sede)
       VALUES ($1, $2, $3, $4, $5)
       ON CONFLICT (denominacao_id, nome) DO UPDATE SET id = cidades.id
       RETURNING id`,
      [denomId, 'Brasil', 'Ceará', 'Fortaleza', true]
    );
    const cidadeId = result.rows[0].id;

    // Criar/buscar usuário teste (Nível 4)
    result = await db.query(
      `INSERT INTO usuarios (denominacao_id, nivel, nome, email, senha_hash, telefone, cidade_id, ativo)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
       ON CONFLICT (LOWER(email)) DO UPDATE SET id = usuarios.id
       RETURNING id`,
      [denomId, 4, 'Pr Ailton', 'ailton@test.local', 'hash_test', '85987654321', cidadeId, true]
    );
    const usuarioId = result.rows[0].id;

    // Criar currículos de teste
    const curriculos = [
      ['Novos Convertidos', 'Discipulado básico para novos convertidos', 75, 70, 2],
      ['Crescimento Espiritual', 'Aprofundamento na fé cristã e práticas espirituais', 80, 75, 2],
      ['Liderança Cristã', 'Treinamento para líderes e obreiros da igreja', 85, 75, 3]
    ];

    for (const [nome, desc, freq, nota, tent] of curriculos) {
      await db.query(
        `INSERT INTO curriculos (denominacao_id, cidade_id, nome, descricao, frequencia_minima, nota_minima, tentativas_prova, criado_por)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
         ON CONFLICT (denominacao_id, nome) DO NOTHING`,
        [denomId, cidadeId, nome, desc, freq, nota, tent, usuarioId]
      );
    }

    res.json({ ok: true, msg: 'Dados de teste criados', denom_id: denomId, cidade_id: cidadeId, usuario_id: usuarioId });
  } catch (e) {
    console.error('[seed-test]', e);
    res.status(500).json({ erro: e.message });
  }
});

router.get('/aulas/:id/presencas', async (req,res) => {
  const aula = (await db.query('SELECT * FROM aulas_ministradas WHERE id=$1',[id(req.params.id)])).rows[0];
  if (!aula || !(await carregarTurma(req.usuario,aula.turma_id))) throw erro(404,'Aula não encontrada.');
  const alunos = (await db.query(`SELECT it.id AS inscricao_id,p.nome,COALESCE(pa.presente,FALSE) AS presente,COALESCE(pa.tarefa_concluida,FALSE) AS tarefa_concluida
    FROM inscricoes_turma it JOIN pessoas p ON p.id=it.pessoa_id
    LEFT JOIN presenca_aulas pa ON pa.inscricao_id=it.id AND pa.aula_id=$1
    WHERE it.turma_id=$2 AND it.status IN ('INSCRITO','ATIVO') ORDER BY p.nome`,[aula.id,aula.turma_id])).rows;
  res.json({alunos});
});
router.post('/aulas/:id/chamada', async (req,res) => {
  const u=req.usuario,aulaId=id(req.params.id);
  const aula=(await db.query('SELECT * FROM aulas_ministradas WHERE id=$1',[aulaId])).rows[0];
  if (!aula || !(await carregarTurma(u,aula.turma_id))) throw erro(404,'Aula não encontrada.');
  if (!(await db.query("SELECT 1 FROM aulas_ministradas WHERE id=$1 AND data_aula <= (NOW() AT TIME ZONE 'America/Recife')::date",[aulaId])).rowCount) throw erro(400,'A chamada só pode ser registrada no dia da aula ou depois.');
  if (u.nivel===4 && !pode(u,'acompanhamento.registrar')) throw erro(403,'Você não tem permissão para registrar a chamada.');
  const presencas=req.body.presencas;
  if (!Array.isArray(presencas) || !presencas.length || presencas.length>500) throw erro(400,'Chamada inválida.');
  const ids=presencas.map(x=>id(x.inscricao_id,'Aluno'));
  if (new Set(ids).size!==ids.length || presencas.some(x=>typeof x.presente!=='boolean' || (x.tarefa_concluida!==undefined && typeof x.tarefa_concluida!=='boolean'))) throw erro(400,'Chamada inválida.');
  await transacao(async client=>{
    const alunos=await client.query(`SELECT id FROM inscricoes_turma WHERE turma_id=$1 AND id=ANY($2::bigint[]) AND status IN ('ATIVO','INSCRITO')`,[aula.turma_id,ids]);
    if (alunos.rowCount!==ids.length) throw erro(400,'Há um aluno que não pertence a esta turma.');
    for (const x of presencas) await client.query(`INSERT INTO presenca_aulas (aula_id,inscricao_id,presente,tarefa_concluida) VALUES ($1,$2,$3,COALESCE($4::boolean,FALSE))
      ON CONFLICT (aula_id,inscricao_id) DO UPDATE SET presente=EXCLUDED.presente,tarefa_concluida=COALESCE($4::boolean,presenca_aulas.tarefa_concluida)`,[aulaId,x.inscricao_id,x.presente,x.tarefa_concluida??null]);
    await client.query('UPDATE aulas_ministradas SET professora_confirmou=TRUE,data_confirmacao=NOW() WHERE id=$1',[aulaId]);
  });
  res.json({ok:true});
});
// Encaminhamento é uma recomendação; não altera o estado da pessoa para batizado.
router.post('/turmas/:id/alunos/:aluno/encaminhar-batismo', async (req,res)=>{
  const u=req.usuario, turma=await carregarTurma(u,req.params.id);
  if(!turma) throw erro(404,'Turma não encontrada.');
  if(u.nivel===4 && !pode(u,'acompanhamento.registrar')) throw erro(403,'Sem permissão.');
  const resultado=await transacao(async client=>{
    const a=(await client.query(`SELECT it.*,p.status AS etapa FROM inscricoes_turma it JOIN pessoas p ON p.id=it.pessoa_id WHERE it.id=$1 AND it.turma_id=$2 FOR UPDATE OF it,p`,[req.params.aluno,turma.id])).rows[0];
    if(!a || !['INSCRITO','ATIVO','CONCLUIDO'].includes(a.status) || a.etapa!=='DISCIPULADO') throw erro(400,'Aluno deve estar em discipulado.');
    const f=(await client.query(`SELECT COUNT(*)::int AS total, COUNT(*) FILTER(WHERE pa.presente)::int AS presentes FROM aulas_ministradas am LEFT JOIN presenca_aulas pa ON pa.aula_id=am.id AND pa.inscricao_id=$2 WHERE am.turma_id=$1 AND am.professora_confirmou`,[turma.id,a.id])).rows[0];
    if(!f.total || f.presentes*100/f.total < turma.minimo_presenca) throw erro(400,'Frequência mínima ainda não atingida.');
    if((await client.query('SELECT 1 FROM aulas_ministradas WHERE turma_id=$1 AND NOT professora_confirmou LIMIT 1',[turma.id])).rowCount) throw erro(400,'Ainda há aulas programadas sem confirmação.');
    if((await client.query("SELECT 1 FROM aulas_ministradas WHERE turma_id=$1 AND data_aula > (NOW() AT TIME ZONE 'America/Recife')::date LIMIT 1",[turma.id])).rowCount) throw erro(400,'Ainda existem aulas com data futura.');
    if((await client.query('SELECT 1 FROM aulas_ministradas am LEFT JOIN presenca_aulas pa ON pa.aula_id=am.id AND pa.inscricao_id=$2 WHERE am.turma_id=$1 AND am.professora_confirmou AND pa.presente IS NULL LIMIT 1',[turma.id,a.id])).rowCount) throw erro(400,'Registre presença ou falta do aluno em todas as aulas ministradas.');
    if(req.body.confirmar!==true) throw erro(400,'Confirme a conclusão e o encaminhamento.');
    await client.query(`UPDATE inscricoes_turma SET status='CONCLUIDO',data_conclusao=COALESCE(data_conclusao,CURRENT_DATE),encaminhado_batismo_em=COALESCE(encaminhado_batismo_em,NOW()),encaminhado_batismo_por=COALESCE(encaminhado_batismo_por,$2) WHERE id=$1`,[a.id,u.id]);
    return {ok:true};
  });
  res.json(resultado);
});
router.get('/encaminhados-batismo',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel>3 || !pode(u,'discipulado.turmas')) throw erro(403,'Sem permissão.');
  const {rows}=await db.query(`SELECT it.id,p.id AS pessoa_id,p.nome,p.status AS etapa,t.nome AS turma,it.encaminhado_batismo_em FROM inscricoes_turma it JOIN turmas t ON t.id=it.turma_id JOIN pessoas p ON p.id=it.pessoa_id WHERE t.denominacao_id=$1 AND ($3=1 OR t.cidade_id=$2) AND it.encaminhado_batismo_em IS NOT NULL AND p.status='DISCIPULADO' ORDER BY it.encaminhado_batismo_em DESC`,[u.denominacao_id,u.cidade_id,u.nivel]);
  res.json({alunos:rows});
});
// Histórico individual, sempre restrito à turma autorizada.
router.get('/turmas/:id/alunos/:aluno/progresso',async(req,res)=>{
  const turma=await carregarTurma(req.usuario,req.params.id);
  if(!turma) throw erro(404,'Turma não encontrada.');
  const aluno=(await db.query(`SELECT it.id,it.status,it.data_inscricao,it.data_conclusao,it.encaminhado_batismo_em,p.nome,p.status AS etapa,p.data_batismo FROM inscricoes_turma it JOIN pessoas p ON p.id=it.pessoa_id WHERE it.id=$1 AND it.turma_id=$2`,[req.params.aluno,turma.id])).rows[0];
  if(!aluno) throw erro(404,'Aluno não encontrado.');
  const {rows:aulas}=await db.query(`SELECT am.id,am.data_aula,am.professora_confirmou AS ministrada,l.titulo,l.tarefa,pa.presente,COALESCE(pa.tarefa_concluida,FALSE) AS tarefa_concluida FROM aulas_ministradas am JOIN licoes l ON l.id=am.licao_id LEFT JOIN presenca_aulas pa ON pa.aula_id=am.id AND pa.inscricao_id=$2 WHERE am.turma_id=$1 ORDER BY am.data_aula,am.id`,[turma.id,aluno.id]);
  const ministradas=aulas.filter(a=>a.ministrada), presentes=ministradas.filter(a=>a.presente).length, tarefas=ministradas.filter(a=>a.tarefa&&a.tarefa.trim());
  res.json({aluno,turma:turma.nome,aulas,resumo:{previstas:aulas.length,ministradas:ministradas.length,presentes,frequencia:ministradas.length?Math.round(presentes*100/ministradas.length):null,minimo:turma.minimo_presenca,tarefas:tarefas.length,tarefas_concluidas:tarefas.filter(a=>a.tarefa_concluida).length}});
});
// Registro pastoral de batismo, apenas de pessoa encaminhada e ainda em discipulado.
router.post('/encaminhados-batismo/:id/registrar',async(req,res)=>{
  const u=req.usuario;
  if(u.nivel>2 || !pode(u,'batismo.registrar')) throw erro(403,'Somente o pastor autorizado pode registrar o batismo.');
  const data=String(req.body.data_batismo||'');
  if(!/^\d{4}-\d{2}-\d{2}$/.test(data)||req.body.confirmar!==true) throw erro(400,'Informe a data e confirme a realização do batismo.');
  await transacao(async client=>{
    const a=(await client.query(`SELECT p.id,p.status FROM inscricoes_turma it JOIN turmas t ON t.id=it.turma_id JOIN pessoas p ON p.id=it.pessoa_id WHERE it.id=$1 AND t.denominacao_id=$2 AND ($3=1 OR t.cidade_id=$4) AND p.denominacao_id=$2 AND p.cidade_id=t.cidade_id AND it.encaminhado_batismo_em IS NOT NULL AND it.status='CONCLUIDO' FOR UPDATE OF p,it`,[req.params.id,u.denominacao_id,u.nivel,u.cidade_id])).rows[0];
    if(!a || a.status!=='DISCIPULADO') throw erro(400,'Encaminhamento indisponível ou pessoa já atualizada.');
    const valido=(await client.query("SELECT $1::date <= (NOW() AT TIME ZONE 'America/Recife')::date AS ok",[data])).rows[0].ok;
    if(!valido) throw erro(400,'O batismo não pode ser registrado em data futura.');
    await client.query("UPDATE pessoas SET status='BATIZADO',data_batismo=$1,batizado_por=$2,etapa_antes_afastar=NULL,data_afastamento=NULL,motivo_afastamento=NULL WHERE id=$3",[data,u.id,a.id]);
    await client.query("INSERT INTO pessoa_acompanhamentos (pessoa_id,usuario_id,tipo,observacao) VALUES ($1,$2,'ETAPA',$3)",[a.id,u.id,'Batismo registrado após conclusão do discipulado.']);
  });
  res.json({ok:true});
});
module.exports = router;
