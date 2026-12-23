const db=require('./db');
const bcrypt=require('bcryptjs');
const {randomUUID}=require('node:crypto');
const {erro}=require('./acompanhamento');
const operacionais=['comunicados','tarefas_equipes','agenda_eventos_administrativos','agenda_eventos','metas_estrategicas','campanhas','turmas','pessoas','licoes','curriculos','arquivos','config_itens'];
const estrutura=['congregacoes','cargos','cidades'];
const frase=m=>m==='GERAL'?'APAGAR TUDO':'LIMPEZA PARCIAL';
function modalidade(m){if(!['GERAL','PARCIAL'].includes(m))throw erro(400,'Modalidade inválida.');return m;}
function autorizado(u,m){
 if(![1,2,3,4].includes(u.nivel)||u.delegacao||u.trocar_senha||!u.denominacao_id||(u.nivel>1&&!u.cidade_id))throw erro(403,'Limpeza indisponível neste perfil.');
 if(u.nivel>=3&&m==='GERAL')throw erro(403,'Este nível pode limpar somente seus registros operacionais.');
}
async function plano(c,u,m){
 const den=u.denominacao_id;
 if(u.nivel===1){
  const p=operacionais.map(t=>({t,w:'denominacao_id=$1',v:[den]}));
  p.push({t:'usuarios',w:m==='GERAL'?'denominacao_id=$1 AND id<>$2':'denominacao_id=$1 AND nivel=5',v:m==='GERAL'?[den,u.id]:[den]});
  if(m==='GERAL')for(const t of estrutura)p.push({t,w:'denominacao_id=$1',v:[den]});
  return p;
 }
 const cidade=u.cidade_id;
 const base='denominacao_id=$1 AND cidade_id=$2';
 if(u.nivel===2){
  const official=(await c.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2 AND responsavel_id=$3',[cidade,den,u.id])).rowCount;
  if(!official)throw erro(403,'A limpeza da cidade exige que você seja seu responsável oficial.');
  const p=operacionais.filter(t=>!['comunicados','arquivos'].includes(t)).map(t=>({t,w:base,v:[den,cidade]}));
  // Sem cidade própria: somente registros de autoria local, sem destinatários externos ou vínculos a lições de outras cidades.
  const ids="SELECT id FROM usuarios WHERE denominacao_id=$1 AND cidade_id=$2 AND nivel>=2";
  p.unshift({t:'comunicados',w:'denominacao_id=$1 AND autor_id IN ('+ids+') AND NOT EXISTS (SELECT 1 FROM comunicado_destinatarios cd WHERE cd.comunicado_id=comunicados.id AND cd.usuario_id NOT IN ('+ids+'))',v:[den,cidade]});
  p.push({t:'arquivos',w:'denominacao_id=$1 AND criado_por IN ('+ids+') AND NOT EXISTS (SELECT 1 FROM licoes WHERE slides_arquivo_id=arquivos.id AND (cidade_id IS DISTINCT FROM $2 OR denominacao_id<>$1))',v:[den,cidade]});
  p.push({t:'usuarios',w:base+(m==='GERAL'?' AND nivel>=3':' AND nivel=5'),v:[den,cidade]});
  if(m==='GERAL')for(const t of ['congregacoes','cargos'])p.push({t,w:base,v:[den,cidade]});
  return p;
 }
 // Equipes: atribuição explícita, mesma cidade e denominação. Registros compartilhados são preservados.
 const ids=u.nivel===3?(await c.query('SELECT id FROM usuarios WHERE denominacao_id=$1 AND cidade_id=$2 AND (id=$3 OR (nivel=4 AND criado_por=$3))',[den,cidade,u.id])).rows.map(r=>r.id):[u.id];
 const v=[den,cidade,ids];
 const own=col=>col+'=ANY($3::bigint[])';
 const optional=col=>'('+col+' IS NULL OR '+own(col)+')';
 const p=[];
 // Não excluir pessoas/turmas/campanhas compartilhadas: remover apenas registros operacionais individuais
 // cujos vínculos não atingem a equipe de terceiros.
 p.push({t:'tarefas_equipes',w:base+' AND '+own('criado_por')+' AND '+optional('responsavel_id')+' AND NOT EXISTS (SELECT 1 FROM tarefas_historico h WHERE h.tarefa_id=tarefas_equipes.id AND h.usuario_id IS NOT NULL AND NOT (h.usuario_id=ANY($3::bigint[])))',v});
 p.push({t:'agenda_eventos_administrativos',w:base+' AND '+own('criado_por')+' AND '+optional('responsavel_id'),v});
 p.push({t:'agenda_eventos',w:base+' AND '+own('criado_por')+' AND campanha_id IS NULL',v});
 p.push({t:'metas_estrategicas',w:base+' AND '+own('criado_por'),v});
 p.push({t:'pessoa_acompanhamentos',w:'usuario_id=ANY($3::bigint[]) AND EXISTS (SELECT 1 FROM pessoas p WHERE p.id=pessoa_acompanhamentos.pessoa_id AND p.denominacao_id=$1 AND p.cidade_id=$2)',v});
 p.push({t:'visitas',w:'usuario_id=ANY($3::bigint[]) AND EXISTS (SELECT 1 FROM pessoas p WHERE p.id=visitas.pessoa_id AND p.denominacao_id=$1 AND p.cidade_id=$2)',v});
 return p;
}
async function contar(c,p){const out={};for(const {t,w,v} of p)out[t]=Number((await c.query('SELECT count(*)::int AS n FROM '+t+' WHERE '+w,v)).rows[0].n);return out;}
async function previa(u,m){
 modalidade(m);autorizado(u,m);
 const contagem=await contar(db,await plano(db,u,m));
 const chave=randomUUID();
 await db.query("INSERT INTO ide_limpeza_previa(id,denominacao_id,usuario_id,modalidade,contagem,expira_em) VALUES($1,$2,$3,$4,$5,NOW()+INTERVAL '10 minutes')",[chave,u.denominacao_id,u.id,m,JSON.stringify(contagem)]);
 return {chave,modalidade:m,contagem,frase:frase(m),escopo:u.nivel===1?'Denominação':u.nivel===2?'Cidade':u.nivel===3?'Equipe':'Registros próprios'};
}
async function executar(u,b){
 const m=modalidade(b.modalidade);autorizado(u,m);
 if(b.confirmacao!==frase(m)||typeof b.senha!=='string'||!b.senha||b.senha.length>256||typeof b.chave!=='string'||!/^[0-9a-f-]{36}$/i.test(b.chave))throw erro(400,'Revise a prévia e confirme a frase e a senha.');
 // Reautenticação usa o mesmo controle de bloqueio da conta, inclusive para tentativas erradas.
 const c=await db.connect();
 try{
 await c.query('BEGIN');
 await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[u.denominacao_id]);
 const a=(await c.query('SELECT id,nivel,cidade_id,ativo,trocar_senha,senha_hash,tentativas_login,bloqueado_ate FROM usuarios WHERE id=$1 AND denominacao_id=$2 FOR UPDATE',[u.id,u.denominacao_id])).rows[0];
 if(!a||a.nivel!==u.nivel||String(a.cidade_id)!==String(u.cidade_id)||!a.ativo||a.trocar_senha)throw erro(403,'Acesso não autorizado.');
 if(a.bloqueado_ate&&new Date(a.bloqueado_ate)>new Date())throw erro(429,'Conta temporariamente bloqueada.');
 if(!await bcrypt.compare(b.senha,a.senha_hash)){
 const n=(a.tentativas_login||0)+1;
 await c.query("UPDATE usuarios SET tentativas_login=$2,bloqueado_ate=CASE WHEN $3 THEN NOW()+INTERVAL '10 minutes' ELSE bloqueado_ate END WHERE id=$1",[u.id,n>=5?0:n,n>=5]);
 await c.query('COMMIT');throw erro(403,'Senha atual incorreta.');
 }
 const chave=(await c.query('SELECT * FROM ide_limpeza_previa WHERE id=$1 AND denominacao_id=$2 AND usuario_id=$3 AND modalidade=$4 AND usado_em IS NULL AND expira_em>NOW() FOR UPDATE',[b.chave,u.denominacao_id,u.id,m])).rows[0];
 if(!chave)throw erro(409,'Prévia expirada ou já utilizada. Gere uma nova.');
 const p=await plano(c,u,m);
 const atual=await contar(c,p);
 if(Object.keys(atual).some(k=>atual[k]!==Number(chave.contagem[k])))throw erro(409,'Os registros mudaram desde a prévia. Revise novamente.');
 // Todas as exclusões são explícitas por denominação; dependentes são removidos pelas FKs.
 // Não se altera a denominação, faturamento, plano, geografia global ou registros de auditoria.
 if(u.nivel===1)await c.query('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE denominacao_id=$1 AND encerrado_em IS NULL',[u.denominacao_id]);
 if(u.nivel===2)await c.query('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE denominacao_id=$1 AND cidade_id=$2 AND encerrado_em IS NULL',[u.denominacao_id,u.cidade_id]);
 for(const {t,w,v} of p)await c.query('DELETE FROM '+t+' WHERE '+w,v);
 if(m==='GERAL'&&u.nivel===1)await c.query('UPDATE usuarios SET cidade_id=NULL,cargo_id=NULL,criado_por=NULL WHERE id=$1 AND denominacao_id=$2',[u.id,u.denominacao_id]);
 await c.query('UPDATE usuarios SET tentativas_login=0,bloqueado_ate=NULL WHERE id=$1',[u.id]);
 await c.query('UPDATE ide_limpeza_previa SET usado_em=NOW() WHERE id=$1',[b.chave]);
 await c.query('INSERT INTO ide_limpeza_auditoria(denominacao_id,usuario_id,modalidade,contagem) VALUES($1,$2,$3,$4)',[u.denominacao_id,u.id,m,JSON.stringify(atual)]);
 await c.query('COMMIT');return {ok:true,modalidade:m,contagem:atual};
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
module.exports={previa,executar};
