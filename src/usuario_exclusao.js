// Exclusão individual de professor/aluno. Preserva pessoas, contas de terceiros,
// turmas de outro titular e trilhas de auditoria. A prévia inclui o efeito em alunos da turma.
const db=require('./db');
const bcrypt=require('bcryptjs');
const {randomUUID}=require('node:crypto');
const {erro}=require('./acompanhamento');
const {escopoUsuarios}=require('./usuario_escopo');
const frase='EXCLUIR DEFINITIVAMENTE';
const ator=u=>u.delegacao?.presidente_id||u.id;
async function alvo(c,u,id){
 if(!/^[1-9][0-9]*$/.test(String(id)))throw erro(400,'Conta inválida.');
 if(![1,2,3,4].includes(u.nivel)||u.nivel>1&&!u.cidade_id)throw erro(403,'Acesso não autorizado.');
 if(String(id)===String(u.id)||String(id)===String(ator(u)))throw erro(400,'Não é possível excluir a própria conta em uso.');
 const e=escopoUsuarios(u,'x');
 const x=(await c.query(`SELECT x.id,x.nome,x.nivel,x.denominacao_id,x.cidade_id,x.ativo FROM usuarios x WHERE ${e.sql} AND x.id=$${e.params.length+1} FOR UPDATE OF x`,[...e.params,id])).rows[0];
 if(!x)throw erro(404,'Usuário não encontrado na sua área de gestão.');
 if(u.nivel===4&&(await c.query('SELECT 1 FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.usuario_aluno_id=$1 AND t.professor_id<>$2 AND t.co_professor_id IS DISTINCT FROM $2 LIMIT 1',[x.id,u.id])).rowCount)throw erro(409,'Este aluno também possui histórico com outro professor. O coordenador pode realizar a exclusão.');
 return x;
}
const T='SELECT id FROM turmas WHERE professor_id=$1';
const I='SELECT id FROM inscricoes_turma WHERE usuario_aluno_id=$1 OR turma_id IN ('+T+')';
const A='SELECT id FROM aulas_ministradas WHERE turma_id IN ('+T+')';
// Consultas fixas (não recebem nomes de tabelas do cliente).
const plano=[
 ['turmas','id','professor_id=$1'],
 ['inscricoes_turma','id','usuario_aluno_id=$1 OR turma_id IN ('+T+')'],
 ['aulas_ministradas','id','turma_id IN ('+T+')'],
 ['presenca_aulas','id','aula_id IN ('+A+') OR inscricao_id IN ('+I+')'],
 ['provas','id','turma_id IN ('+T+')'],
 ['respostas_prova','id','prova_id IN (SELECT id FROM provas WHERE turma_id IN ('+T+')) OR inscricao_id IN ('+I+')'],
 ['diplomas','id','inscricao_id IN ('+I+') OR turma_id IN ('+T+')'],
 ['entregas_aula',"aula_id::text||':'||inscricao_id::text",'aula_id IN ('+A+') OR inscricao_id IN ('+I+')'],
 ['chamada_checkins',"aula_id::text||':'||inscricao_id::text",'aula_id IN ('+A+') OR inscricao_id IN ('+I+')'],
 ['visitas','id','usuario_id=$1 AND pessoa_id IN (SELECT id FROM pessoas WHERE denominacao_id=$2 AND cidade_id=$3)'],
 ['pessoa_acompanhamentos','id','usuario_id=$1 AND pessoa_id IN (SELECT id FROM pessoas WHERE denominacao_id=$2 AND cidade_id=$3)'],
 ['turmas_auxiliar','id','co_professor_id=$1 AND professor_id<>$1'],
 ['cidades_responsaveis','id','responsavel_id=$1'],
 ['congregacoes_responsaveis','id','responsavel_id=$1 OR dirigente_id=$1'],
 ['usuarios_subordinados','id','criado_por=$1'],
 ['ide_congregacao_solicitacoes','id','pastor_id=$1'],
 ['usuarios','id','id=$1'],
];
const params=(where,x)=>where.includes('$3')?[x.id,x.denominacao_id,x.cidade_id]:[x.id];
async function verificarVinculos(c,x){
 const q=await c.query(`SELECT 1 FROM turmas t WHERE (t.professor_id=$1 OR t.co_professor_id=$1 OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.turma_id=t.id AND i.usuario_aluno_id=$1))
   AND (t.denominacao_id IS DISTINCT FROM $2 OR t.cidade_id IS DISTINCT FROM $3) LIMIT 1`,[x.id,x.denominacao_id,x.cidade_id]);
 if(q.rowCount)throw erro(409,'Há vínculos desta conta em outra cidade. Corrija os vínculos antes de excluir.');
}
async function contar(c,x){
 await verificarVinculos(c,x);
 const out={};
 for(const [nome,chave,where] of plano){
   const t=({turmas_auxiliar:'turmas',cidades_responsaveis:'cidades',congregacoes_responsaveis:'congregacoes',usuarios_subordinados:'usuarios'})[nome]||nome;
   const r=(await c.query(`SELECT count(*)::int AS n,md5(COALESCE(string_agg((${chave})::text,',' ORDER BY (${chave})::text),'')) AS hash FROM ${t} WHERE ${where}`,params(where,x))).rows[0];
   out[nome]=r;
 }
 return out;
}
const contagem=p=>Object.fromEntries(Object.entries(p).map(([k,r])=>[k,r.n]));
const mesmos=(a,b)=>Object.keys(a).length===Object.keys(b).length&&Object.keys(a).every(k=>a[k]?.n===b[k]?.n&&a[k]?.hash===b[k]?.hash);
async function previa(u,id){
 const c=await db.connect();
 try{
   await c.query('BEGIN ISOLATION LEVEL REPEATABLE READ');
   const x=await alvo(c,u,id),p=await contar(c,x),chave=randomUUID();
   await c.query("INSERT INTO ide_usuario_exclusao_previa(id,denominacao_id,ator_id,gestor_id,alvo_id,cidade_id,plano,expira_em) VALUES($1,$2,$3,$4,$5,$6,$7,NOW()+INTERVAL '10 minutes')",[chave,x.denominacao_id,ator(u),u.id,x.id,x.cidade_id,JSON.stringify(p)]);
   await c.query('COMMIT');
   return {chave,frase,contagem:contagem(p),nome:x.nome,nivel:x.nivel,id:x.id};
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
async function executar(u,id,b){
 if(b.confirmacao!==frase||typeof b.senha!=='string'||b.senha.length<1||b.senha.length>256||!(/^[0-9a-f-]{36}$/i.test(b.chave||'')))throw erro(400,'Revise a prévia, digite a frase e confirme sua senha atual.');
 const c=await db.connect();
 try{
   await c.query('BEGIN ISOLATION LEVEL SERIALIZABLE');
   await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[u.denominacao_id]);
   // A senha é da conta que iniciou a sessão, inclusive no modo de atuação.
   const a=(await c.query('SELECT id,ativo,senha_hash,bloqueado_ate,tentativas_login,trocar_senha FROM usuarios WHERE id=$1 AND denominacao_id=$2 FOR UPDATE',[ator(u),u.denominacao_id])).rows[0];
   if(!a?.ativo||a.trocar_senha)throw erro(403,'Sessão não autorizada.');
   if(a.bloqueado_ate&&new Date(a.bloqueado_ate)>new Date())throw erro(429,'Conta temporariamente bloqueada.');
   if(!await bcrypt.compare(b.senha,a.senha_hash)){
      const n=(a.tentativas_login||0)+1;
      await c.query("UPDATE usuarios SET tentativas_login=$2,bloqueado_ate=CASE WHEN $3 THEN NOW()+INTERVAL '10 minutes' ELSE bloqueado_ate END WHERE id=$1",[a.id,n>=5?0:n,n>=5]);
      await c.query('COMMIT');throw erro(403,'Senha atual incorreta.');
   }
   const x=await alvo(c,u,id);
   const chave=(await c.query('SELECT plano FROM ide_usuario_exclusao_previa WHERE id=$1 AND denominacao_id=$2 AND ator_id=$3 AND gestor_id=$4 AND alvo_id=$5 AND cidade_id IS NOT DISTINCT FROM $6 AND usado_em IS NULL AND expira_em>NOW() FOR UPDATE',[b.chave,x.denominacao_id,ator(u),u.id,x.id,x.cidade_id])).rows[0];
   if(!chave)throw erro(409,'Prévia expirada, utilizada ou pertencente a outra conta.');
   // Bloqueie os pais das FKs antes da nova conferência para não apagar movimento novo sem a prévia.
   await c.query('SELECT id FROM turmas WHERE professor_id=$1 FOR UPDATE',[x.id]);
   await c.query('SELECT id FROM inscricoes_turma WHERE usuario_aluno_id=$1 OR turma_id IN ('+T+') FOR UPDATE',[x.id]);
   await c.query('SELECT id FROM aulas_ministradas WHERE turma_id IN ('+T+') FOR UPDATE',[x.id]);
   const p=await contar(c,x);
   if(!mesmos(p,chave.plano))throw erro(409,'O histórico mudou desde a prévia. Revise novamente.');
   // Preserve cadastro das pessoas e dados de batismo já realizado; desvincule somente a referência removida.
   await c.query('UPDATE pessoas SET batismo_inscricao_id=NULL WHERE denominacao_id=$2 AND cidade_id=$3 AND batismo_inscricao_id IN ('+I+')',[x.id,x.denominacao_id,x.cidade_id]);
   for(const nome of ['visitas','pessoa_acompanhamentos']){
     const [, ,w]=plano.find(e=>e[0]===nome);
     await c.query('DELETE FROM '+nome+' WHERE '+w,params(w,x));
   }
   await c.query('DELETE FROM inscricoes_turma WHERE usuario_aluno_id=$1',[x.id]);
   // Cascata controlada: histórico acadêmico das turmas em que era titular.
   await c.query('DELETE FROM turmas WHERE professor_id=$1',[x.id]);
   await c.query('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE denominacao_id=$2 AND gestor_id=$1 AND encerrado_em IS NULL',[x.id,x.denominacao_id]);
   await c.query('UPDATE usuarios SET criado_por=NULL WHERE denominacao_id=$2 AND criado_por=$1',[x.id,x.denominacao_id]);
   await c.query('DELETE FROM usuarios WHERE id=$1 AND denominacao_id=$2',[x.id,x.denominacao_id]);
   await c.query('UPDATE usuarios SET tentativas_login=0,bloqueado_ate=NULL WHERE id=$1',[a.id]);
   await c.query('UPDATE ide_usuario_exclusao_previa SET usado_em=NOW() WHERE id=$1',[b.chave]);
   await c.query('INSERT INTO ide_usuario_exclusao_auditoria(denominacao_id,ator_id,gestor_id,alvo_id,nivel_alvo,contagem) VALUES($1,$2,$3,$4,$5,$6)',[x.denominacao_id,ator(u),u.id,x.id,x.nivel,JSON.stringify(contagem(p))]);
   await c.query('COMMIT');return {ok:true,contagem:contagem(p)};
 }catch(e){await c.query('ROLLBACK');if(e.code==='40001'||e.code==='40P01')throw erro(409,'Registros alterados durante a exclusão. Revise novamente.');throw e;}finally{c.release();}
}
module.exports={previa,executar};
