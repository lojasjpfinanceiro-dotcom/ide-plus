const db=require('./db');
const bcrypt=require('bcryptjs');
const {randomUUID}=require('node:crypto');
const {erro}=require('./acompanhamento');
const operacionais=['comunicados','tarefas_equipes','agenda_eventos_administrativos','agenda_eventos','metas_estrategicas','campanhas','turmas','pessoas','licoes','curriculos','arquivos','config_itens'];
const estrutura=['congregacoes','cargos','cidades'];
const frase=m=>m==='GERAL'?'APAGAR TUDO':'LIMPEZA PARCIAL';
function modalidade(m){if(!['GERAL','PARCIAL'].includes(m))throw erro(400,'Modalidade inválida.');return m;}
function autorizado(u){if(u.nivel!==1||u.delegacao||u.trocar_senha)throw erro(403,'Exclusivo do Pastor Presidente em seu próprio perfil.');}
function plano(u,m){
 const p=operacionais.map(t=>({t,w:'denominacao_id=$1',v:[u.denominacao_id]}));
 p.push({t:'usuarios',w:m==='GERAL'?'denominacao_id=$1 AND id<>$2':'denominacao_id=$1 AND nivel=5',v:m==='GERAL'?[u.denominacao_id,u.id]:[u.denominacao_id]});
 if(m==='GERAL')for(const t of estrutura)p.push({t,w:'denominacao_id=$1',v:[u.denominacao_id]});
 return p;
}
async function contar(c,p){const out={};for(const {t,w,v} of p)out[t]=Number((await c.query('SELECT count(*)::int AS n FROM '+t+' WHERE '+w,v)).rows[0].n);return out;}
async function previa(u,m){
 autorizado(u);modalidade(m);
 const contagem=await contar(db,plano(u,m));
 const chave=randomUUID();
 await db.query("INSERT INTO ide_limpeza_previa(id,denominacao_id,usuario_id,modalidade,contagem,expira_em) VALUES($1,$2,$3,$4,$5,NOW()+INTERVAL '10 minutes')",[chave,u.denominacao_id,u.id,m,JSON.stringify(contagem)]);
 return {chave,modalidade:m,contagem,frase:frase(m)};
}
async function executar(u,b){
 autorizado(u);const m=modalidade(b.modalidade);
 if(b.confirmacao!==frase(m)||typeof b.senha!=='string'||!b.senha||b.senha.length>256||typeof b.chave!=='string'||!/^[0-9a-f-]{36}$/i.test(b.chave))throw erro(400,'Revise a prévia e confirme a frase e a senha.');
 // Reautenticação usa o mesmo controle de bloqueio da conta, inclusive para tentativas erradas.
 const c=await db.connect();
 try{
 await c.query('BEGIN');
 await c.query('SELECT pg_advisory_xact_lock($1::bigint)',[u.denominacao_id]);
 const a=(await c.query('SELECT id,nivel,ativo,trocar_senha,senha_hash,tentativas_login,bloqueado_ate FROM usuarios WHERE id=$1 AND denominacao_id=$2 FOR UPDATE',[u.id,u.denominacao_id])).rows[0];
 if(!a||a.nivel!==1||!a.ativo||a.trocar_senha)throw erro(403,'Acesso não autorizado.');
 if(a.bloqueado_ate&&new Date(a.bloqueado_ate)>new Date())throw erro(429,'Conta temporariamente bloqueada.');
 if(!await bcrypt.compare(b.senha,a.senha_hash)){
 const n=(a.tentativas_login||0)+1;
 await c.query("UPDATE usuarios SET tentativas_login=$2,bloqueado_ate=CASE WHEN $3 THEN NOW()+INTERVAL '10 minutes' ELSE bloqueado_ate END WHERE id=$1",[u.id,n>=5?0:n,n>=5]);
 await c.query('COMMIT');throw erro(403,'Senha atual incorreta.');
 }
 const chave=(await c.query('SELECT * FROM ide_limpeza_previa WHERE id=$1 AND denominacao_id=$2 AND usuario_id=$3 AND modalidade=$4 AND usado_em IS NULL AND expira_em>NOW() FOR UPDATE',[b.chave,u.denominacao_id,u.id,m])).rows[0];
 if(!chave)throw erro(409,'Prévia expirada ou já utilizada. Gere uma nova.');
 const p=plano(u,m);
 const atual=await contar(c,p);
 if(Object.keys(atual).some(k=>atual[k]!==Number(chave.contagem[k])))throw erro(409,'Os registros mudaram desde a prévia. Revise novamente.');
 // Todas as exclusões são explícitas por denominação; dependentes são removidos pelas FKs.
 // Não se altera a denominação, faturamento, plano, geografia global ou registros de auditoria.
 await c.query('UPDATE ide_delegacoes SET encerrado_em=NOW() WHERE denominacao_id=$1 AND encerrado_em IS NULL',[u.denominacao_id]);
 for(const {t,w,v} of p)await c.query('DELETE FROM '+t+' WHERE '+w,v);
 if(m==='GERAL')await c.query('UPDATE usuarios SET cidade_id=NULL,cargo_id=NULL,criado_por=NULL WHERE id=$1 AND denominacao_id=$2',[u.id,u.denominacao_id]);
 await c.query('UPDATE usuarios SET tentativas_login=0,bloqueado_ate=NULL WHERE id=$1',[u.id]);
 await c.query('UPDATE ide_limpeza_previa SET usado_em=NOW() WHERE id=$1',[b.chave]);
 await c.query('INSERT INTO ide_limpeza_auditoria(denominacao_id,usuario_id,modalidade,contagem) VALUES($1,$2,$3,$4)',[u.denominacao_id,u.id,m,JSON.stringify(atual)]);
 await c.query('COMMIT');return {ok:true,modalidade:m,contagem:atual};
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
module.exports={previa,executar};
