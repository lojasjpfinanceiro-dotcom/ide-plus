const db=require('./db');
const bcrypt=require('bcryptjs');
const {randomUUID,createHash}=require('node:crypto');
const {EventEmitter}=require('node:events');
const changes=new EventEmitter();changes.setMaxListeners(0);
const signal=u=>changes.emit(String(u.denominacao_id));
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
 if(u.nivel===1&&m==='GERAL'){
  const p=operacionais.map(t=>({t,w:'denominacao_id=$1',v:[den]}));
  p.push({t:'usuarios',w:m==='GERAL'?'denominacao_id=$1 AND id<>$2':'denominacao_id=$1 AND nivel=5',v:m==='GERAL'?[den,u.id]:[den]});
  if(m==='GERAL')for(const t of estrutura)p.push({t,w:'denominacao_id=$1',v:[den]});
  return p;
 }
 const cidade=u.cidade_id;
 const base='denominacao_id=$1 AND cidade_id=$2';
 if(u.nivel===2&&m==='GERAL'){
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
 // PARCIAL: somente autoria individual, inclusive para a presidência.
 // Registros compartilhados ou com dependências de outros usuários não são excluídos.
 const v=[den,cidade,u.id];
 const scope=u.nivel===1?'denominacao_id=$1 AND ($2::bigint IS NULL OR $2::bigint IS NOT NULL)':base;
 const own=col=>col+'=$3';
 const optional=col=>'('+col+' IS NULL OR '+own(col)+')';
 const p=[];
 p.push({t:'tarefas_equipes',w:scope+' AND '+own('criado_por')+' AND '+optional('responsavel_id')+' AND NOT EXISTS (SELECT 1 FROM tarefas_historico h WHERE h.tarefa_id=tarefas_equipes.id AND h.usuario_id IS DISTINCT FROM $3)',v});
 p.push({t:'agenda_eventos_administrativos',w:scope+' AND '+own('criado_por')+' AND '+optional('responsavel_id')+' AND congregacao_id IS NULL',v});
 p.push({t:'agenda_eventos',w:scope+' AND '+own('criado_por')+' AND campanha_id IS NULL AND privado=TRUE',v});
 // Metas estratégicas são distribuídas aos subordinados; preservar em vez de excluir.
 p.push({t:'pessoa_acompanhamentos',w:'usuario_id=$3 AND EXISTS (SELECT 1 FROM pessoas p WHERE p.id=pessoa_acompanhamentos.pessoa_id AND p.denominacao_id=$1 AND ('+(u.nivel===1?'$2::bigint IS NULL OR $2::bigint IS NOT NULL':'p.cidade_id=$2')+'))',v});
 p.push({t:'visitas',w:'usuario_id=$3 AND EXISTS (SELECT 1 FROM pessoas p WHERE p.id=visitas.pessoa_id AND p.denominacao_id=$1 AND ('+(u.nivel===1?'$2::bigint IS NULL OR $2::bigint IS NOT NULL':'p.cidade_id=$2')+'))',v});
 // Pessoas, campanhas, turmas, currículos, comunicados, configurações e estrutura
 // são registros compartilhados; não há exclusão em cascata no modo individual.
 return p;
}
async function contar(c,p){const out={};for(const {t,w,v} of p)out[t]=Number((await c.query('SELECT count(*)::int AS n FROM '+t+' WHERE '+w,v)).rows[0].n);return out;}
async function verificarAutorizacao(c,u,m,lock=false){
 if(u.nivel!==2||m!=='GERAL')return;
 const q=await c.query("SELECT a.solicitacao_id FROM ide_limpeza_autorizacao a JOIN ide_limpeza_solicitacoes s ON s.id=a.solicitacao_id AND s.denominacao_id=a.denominacao_id AND s.cidade_id=a.cidade_id AND s.pastor_id=a.pastor_id AND s.presidente_id=a.presidente_id JOIN usuarios p ON p.id=a.presidente_id AND p.denominacao_id=a.denominacao_id AND p.nivel=1 AND p.ativo WHERE a.denominacao_id=$1 AND a.cidade_id=$2 AND a.pastor_id=$3 AND a.usado_em IS NULL AND a.expira_em>NOW() AND s.estado='AUTORIZADA' AND s.desistido_em IS NULL AND s.decidido_em IS NOT NULL AND s.decidido_em>=s.criado_em"+(lock?' FOR UPDATE OF a,s':''),[u.denominacao_id,u.cidade_id,u.id]);
 if(!q.rowCount)throw erro(403,'Solicite uma nova autorização ao pastor presidente pelo sininho.');
 return q.rows[0].solicitacao_id;
}
async function previa(u,m){
 modalidade(m);autorizado(u,m);
 const solicitacaoId=await verificarAutorizacao(db,u,m)||null;
 const contagem=await contar(db,await plano(db,u,m));
 const chave=randomUUID();
 await db.query("INSERT INTO ide_limpeza_previa(id,denominacao_id,usuario_id,modalidade,contagem,expira_em,solicitacao_id) VALUES($1,$2,$3,$4,$5,NOW()+INTERVAL '10 minutes',$6)",[chave,u.denominacao_id,u.id,m,JSON.stringify(contagem),solicitacaoId]);
 return {chave,modalidade:m,contagem,frase:frase(m),escopo:m==='PARCIAL'?'Registros próprios':u.nivel===1?'Denominação':'Cidade'};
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
 const solicitacaoId=await verificarAutorizacao(c,u,m,true)||null;
 if(m==='GERAL'&&u.nivel===2&&(!chave.solicitacao_id||chave.solicitacao_id!==solicitacaoId))throw erro(409,'Prévia de outra autorização. Revise novamente.');
 const p=await plano(c,u,m);
 const atual=await contar(c,p);
 if(m==='GERAL'&&u.nivel===2){const approved=(await c.query('SELECT s.contagem FROM ide_limpeza_autorizacao a JOIN ide_limpeza_solicitacoes s ON s.id=a.solicitacao_id WHERE a.denominacao_id=$1 AND a.cidade_id=$2 AND a.pastor_id=$3',[u.denominacao_id,u.cidade_id,u.id])).rows[0];if(approved&&(Object.keys(atual).length!==Object.keys(approved.contagem).length||Object.keys(atual).some(k=>atual[k]!==Number(approved.contagem[k]))))throw erro(409,'Os registros mudaram após a autorização. Solicite nova autorização após o vencimento.');}
 if(Object.keys(atual).length!==Object.keys(chave.contagem).length||Object.keys(atual).some(k=>atual[k]!==Number(chave.contagem[k])))throw erro(409,'Os registros mudaram desde a prévia. Revise novamente.');
 // Todas as exclusões são explícitas por denominação; dependentes são removidos pelas FKs.
 // Não se altera a denominação, faturamento, plano, geografia global ou registros de auditoria.
 if(m==='GERAL'&&u.nivel===1)await c.query('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE denominacao_id=$1 AND encerrado_em IS NULL',[u.denominacao_id]);
 if(m==='GERAL'&&u.nivel===2)await c.query('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE denominacao_id=$1 AND cidade_id=$2 AND encerrado_em IS NULL',[u.denominacao_id,u.cidade_id]);
 for(const {t,w,v} of p)await c.query('DELETE FROM '+t+' WHERE '+w,v);
 if(m==='GERAL'&&u.nivel===1)await c.query('UPDATE usuarios SET cidade_id=NULL,cargo_id=NULL,criado_por=NULL WHERE id=$1 AND denominacao_id=$2',[u.id,u.denominacao_id]);
 await c.query('UPDATE usuarios SET tentativas_login=0,bloqueado_ate=NULL WHERE id=$1',[u.id]);
 if(m==='GERAL'&&u.nivel===2)await c.query('UPDATE ide_limpeza_autorizacao SET usado_em=NOW() WHERE denominacao_id=$1 AND cidade_id=$2 AND pastor_id=$3',[u.denominacao_id,u.cidade_id,u.id]);
 await c.query('UPDATE ide_limpeza_previa SET usado_em=NOW() WHERE id=$1',[b.chave]);
 await c.query('INSERT INTO ide_limpeza_auditoria(denominacao_id,usuario_id,modalidade,contagem) VALUES($1,$2,$3,$4)',[u.denominacao_id,u.id,m,JSON.stringify(atual)]);
 if(m==='GERAL'&&u.nivel===2)await c.query('UPDATE ide_limpeza_solicitacoes SET executado_em=NOW() WHERE id=$1',[solicitacaoId]);
 await c.query('COMMIT');signal(u);return {ok:true,modalidade:m,contagem:atual};
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
function acessoSolicitacoes(u,leitura=false){
 if(![1,2].includes(u.nivel)||(!leitura&&u.delegacao)||u.trocar_senha||!u.denominacao_id)throw erro(403,'Acesso indisponível.');
}
async function solicitarCidade(u,motivo){
 acessoSolicitacoes(u);if(u.nivel!==2)throw erro(403,'Exclusivo do pastor local.');
 if(typeof motivo!=='string'||motivo.trim().length<5||motivo.trim().length>500)throw erro(400,'Informe o motivo (5 a 500 caracteres).');
 const c=await db.connect();
 try{
  await c.query('BEGIN');
  await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[u.denominacao_id]);
  const contagem=await contar(c,await plano(c,u,'GERAL'));
  const existing=await c.query("SELECT id FROM ide_limpeza_solicitacoes WHERE denominacao_id=$1 AND cidade_id=$2 AND pastor_id=$3 AND estado='PENDENTE' AND desistido_em IS NULL",[u.denominacao_id,u.cidade_id,u.id]);
  if(existing.rowCount){await c.query('COMMIT');return {ok:true,id:existing.rows[0].id,estado:'PENDENTE'};}
  const valid=await c.query("SELECT a.solicitacao_id FROM ide_limpeza_autorizacao a JOIN ide_limpeza_solicitacoes s ON s.id=a.solicitacao_id AND s.denominacao_id=a.denominacao_id AND s.cidade_id=a.cidade_id AND s.pastor_id=a.pastor_id AND s.presidente_id=a.presidente_id JOIN usuarios p ON p.id=a.presidente_id AND p.denominacao_id=a.denominacao_id AND p.nivel=1 AND p.ativo WHERE a.denominacao_id=$1 AND a.cidade_id=$2 AND a.pastor_id=$3 AND a.usado_em IS NULL AND a.expira_em>NOW() AND s.estado='AUTORIZADA' AND s.desistido_em IS NULL AND s.decidido_em IS NOT NULL AND s.decidido_em>=s.criado_em",[u.denominacao_id,u.cidade_id,u.id]);
  if(valid.rowCount)throw erro(409,'Você já possui autorização válida.');
  const id=randomUUID();
  await c.query("INSERT INTO ide_limpeza_solicitacoes(id,denominacao_id,cidade_id,pastor_id,motivo,contagem) VALUES($1,$2,$3,$4,$5,$6)",[id,u.denominacao_id,u.cidade_id,u.id,motivo.trim(),JSON.stringify(contagem)]);
  await c.query('COMMIT');signal(u);return {ok:true,id,estado:'PENDENTE'};
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
async function listarSolicitacoes(u){
 acessoSolicitacoes(u,true);
 const {rows}=await db.query(`SELECT s.id,s.motivo,s.contagem,s.criado_em,s.decidido_em,s.estado,c.nome AS cidade,g.nome AS pastor,
 s.visualizado_em,s.ciente_em,s.desistido_em,s.executado_em, CASE WHEN s.desistido_em IS NOT NULL THEN 'CANCELADA' WHEN s.executado_em IS NOT NULL THEN 'EXECUTADA' WHEN s.estado='AUTORIZADA' AND a.solicitacao_id=s.id AND a.usado_em IS NOT NULL THEN 'EXECUTADA'
 WHEN s.estado='AUTORIZADA' AND (a.solicitacao_id IS DISTINCT FROM s.id OR a.expira_em<=NOW()) THEN 'EXPIRADA'
 ELSE s.estado END AS situacao
 FROM ide_limpeza_solicitacoes s JOIN cidades c ON c.id=s.cidade_id AND c.denominacao_id=s.denominacao_id
 JOIN usuarios g ON g.id=s.pastor_id AND g.denominacao_id=s.denominacao_id
 LEFT JOIN ide_limpeza_autorizacao a ON a.denominacao_id=s.denominacao_id AND a.cidade_id=s.cidade_id
 WHERE s.denominacao_id=$1 AND ($2=1 OR (s.pastor_id=$3 AND s.cidade_id=$4))
 ORDER BY (s.estado='PENDENTE') DESC,s.criado_em DESC LIMIT 100`,[u.denominacao_id,u.nivel,u.id,u.cidade_id]);
 return {solicitacoes:rows,pendentes:rows.filter(s=>u.nivel===1?s.situacao==='PENDENTE':s.situacao==='AUTORIZADA'||(s.situacao==='RECUSADA'&&!s.ciente_em)).length};
}
async function decidirSolicitacao(u,id,decisao){
 acessoSolicitacoes(u);if(u.nivel!==1)throw erro(403,'Exclusivo da presidência.');
 if(!/^[0-9a-f-]{36}$/i.test(String(id))||!['AUTORIZADA','RECUSADA'].includes(decisao))throw erro(400,'Decisão inválida.');
 const c=await db.connect();
 try{
  await c.query('BEGIN');
  await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[u.denominacao_id]);
  const s=(await c.query("SELECT * FROM ide_limpeza_solicitacoes WHERE id=$1 AND denominacao_id=$2 AND estado='PENDENTE' AND desistido_em IS NULL FOR UPDATE",[id,u.denominacao_id])).rows[0];
  if(!s)throw erro(409,'Solicitação indisponível ou já respondida.');
  if(decisao==='AUTORIZADA'){
   const g=(await c.query('SELECT g.id,g.nivel,g.cidade_id,g.denominacao_id FROM cidades c JOIN usuarios g ON g.id=c.responsavel_id AND g.cidade_id=c.id AND g.denominacao_id=c.denominacao_id AND g.nivel=2 AND g.ativo WHERE c.id=$1 AND c.denominacao_id=$2 AND g.id=$3',[s.cidade_id,u.denominacao_id,s.pastor_id])).rows[0];
   if(!g)throw erro(409,'O responsável pela cidade mudou.');
   const atual=await contar(c,await plano(c,g,'GERAL'));
   if(Object.keys(atual).length!==Object.keys(s.contagem).length||Object.keys(atual).some(k=>atual[k]!==Number(s.contagem[k])))throw erro(409,'Os registros mudaram. Recuse e solicite uma nova revisão ao pastor local.');
   await c.query("INSERT INTO ide_limpeza_autorizacao(denominacao_id,cidade_id,pastor_id,presidente_id,expira_em,solicitacao_id) VALUES($1,$2,$3,$4,NOW()+INTERVAL '24 hours',$5) ON CONFLICT(denominacao_id,cidade_id) DO UPDATE SET pastor_id=EXCLUDED.pastor_id,presidente_id=EXCLUDED.presidente_id,expira_em=EXCLUDED.expira_em,solicitacao_id=EXCLUDED.solicitacao_id,usado_em=NULL",[u.denominacao_id,s.cidade_id,s.pastor_id,u.id,id]);
  }
  await c.query('UPDATE ide_limpeza_solicitacoes SET estado=$2,presidente_id=$3,decidido_em=NOW() WHERE id=$1',[id,decisao,u.id]);
  await c.query('COMMIT');signal(u);return {ok:true};
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
async function marcarSolicitacao(u,id,acao){
 acessoSolicitacoes(u);
 if(!/^[0-9a-f-]{36}$/i.test(String(id))||!['VISUALIZAR','DESISTIR','CIENTE'].includes(acao))throw erro(400,'Ação inválida.');
 if((acao==='VISUALIZAR'&&u.nivel!==1)||(acao!=='VISUALIZAR'&&u.nivel!==2))throw erro(403,'Ação não permitida.');
 const c=await db.connect();
 try{
  await c.query('BEGIN');
  await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[u.denominacao_id]);
  const s=(await c.query('SELECT * FROM ide_limpeza_solicitacoes WHERE id=$1 AND denominacao_id=$2 FOR UPDATE',[id,u.denominacao_id])).rows[0];
  if(!s||(u.nivel===2&&(String(s.pastor_id)!==String(u.id)||String(s.cidade_id)!==String(u.cidade_id))))throw erro(404,'Solicitação não encontrada.');
  if(acao==='VISUALIZAR'){
   await c.query('UPDATE ide_limpeza_solicitacoes SET visualizado_em=COALESCE(visualizado_em,NOW()) WHERE id=$1',[id]);
  }else if(acao==='CIENTE'){
   if(s.estado!=='RECUSADA')throw erro(409,'Ação indisponível.');
   await c.query('UPDATE ide_limpeza_solicitacoes SET ciente_em=COALESCE(ciente_em,NOW()) WHERE id=$1',[id]);
  }else{
   if(!['PENDENTE','AUTORIZADA'].includes(s.estado)||s.executado_em||s.desistido_em)throw erro(409,'Solicitação já encerrada.');
   if(s.estado==='AUTORIZADA'){
    const a=await c.query('UPDATE ide_limpeza_autorizacao SET expira_em=NOW() WHERE solicitacao_id=$1 AND usado_em IS NULL AND expira_em>NOW()',[id]);
    if(!a.rowCount)throw erro(409,'Autorização já encerrada.');
   }
   await c.query('UPDATE ide_limpeza_solicitacoes SET desistido_em=NOW() WHERE id=$1',[id]);
   await c.query('UPDATE ide_limpeza_previa SET expira_em=NOW() WHERE solicitacao_id=$1 AND usado_em IS NULL',[id]);
  }
  await c.query('COMMIT');signal(u);return {ok:true};
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
async function contarPendencias(u){
 acessoSolicitacoes(u,true);
 const {rows}=await db.query(`SELECT count(*)::int AS n FROM ide_limpeza_solicitacoes s
 JOIN cidades c ON c.id=s.cidade_id AND c.denominacao_id=s.denominacao_id AND c.responsavel_id=s.pastor_id
 JOIN usuarios g ON g.id=s.pastor_id AND g.denominacao_id=s.denominacao_id AND g.ativo AND g.nivel=2
 LEFT JOIN ide_limpeza_autorizacao a ON a.denominacao_id=s.denominacao_id AND a.cidade_id=s.cidade_id AND a.solicitacao_id=s.id
 WHERE s.denominacao_id=$1 AND s.desistido_em IS NULL AND (($2=1 AND s.estado='PENDENTE') OR ($2=2 AND s.pastor_id=$3 AND s.cidade_id=$4 AND ((s.estado='AUTORIZADA' AND a.usado_em IS NULL AND a.expira_em>NOW()) OR (s.estado='RECUSADA' AND s.ciente_em IS NULL))))`,[u.denominacao_id,u.nivel,u.id,u.cidade_id]);
 return {pendentes:rows[0].n};
}
async function acompanhar(u,cursor,res){
 acessoSolicitacoes(u,true);
 const key=String(u.denominacao_id);
 let wake, timer, closed=false, dirty=false;
 const notify=()=>{dirty=true;if(wake)wake();};
 const close=()=>{closed=true;if(wake)wake();};
 changes.on(key,notify);res.once('close',close);
 try{
  const snapshot=async()=>{const data=await listarSolicitacoes(u);const count=await contarPendencias(u);const result={...data,pendentes:count.pendentes};return {...result,cursor:createHash('sha256').update(JSON.stringify(result)).digest('hex')};};
  let result=await snapshot();
  if(cursor===result.cursor&&!dirty&&!closed){
   await new Promise(resolve=>{wake=resolve;timer=setTimeout(resolve,15000);});
   result=await snapshot();
  }
  if(!closed&&!res.destroyed)res.json(result);
 }finally{clearTimeout(timer);changes.off(key,notify);res.off('close',close);}
}
module.exports={previa,executar,solicitarCidade,listarSolicitacoes,decidirSolicitacao,contarPendencias,acompanhar,marcarSolicitacao};
