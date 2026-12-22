// Recuperação manual pelo operador autorizado do servidor, nunca por rota HTTP.
require('dotenv').config();
const bcrypt=require('bcryptjs');
const db=require('../src/db');
async function run(){
 const email=String(process.env.FORNECEDOR_EMAIL||'').trim().toLowerCase();
 const senha=process.env.FORNECEDOR_NOVA_SENHA||'';
 if(process.env.CONFIRMAR_RECUPERACAO_FORNECEDOR!=='SIM')throw Error('Confirmação explícita obrigatória.');
 if(!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)||senha.length<12||Buffer.byteLength(senha)>72)throw Error('Informe e-mail e senha nova de 12 a 72 bytes.');
 const c=await db.connect();
 try{
 await c.query('BEGIN');
 const {rows}=await c.query('SELECT id,senha_hash FROM usuarios WHERE nivel=0 AND LOWER(email)=$1 AND ativo FOR UPDATE',[email]);
 if(rows.length!==1)throw Error('Conta ativa de fornecedor não encontrada de forma inequívoca.');
 if(await bcrypt.compare(senha,rows[0].senha_hash))throw Error('A senha nova precisa ser diferente da atual.');
 await c.query('UPDATE usuarios SET senha_hash=$2,trocar_senha=TRUE,tentativas_login=0,bloqueado_ate=NULL WHERE id=$1 AND nivel=0',[rows[0].id,await bcrypt.hash(senha,12)]);
 await c.query('COMMIT');
 console.log('Senha provisória do fornecedor redefinida. Troca obrigatória no próximo login.');
 }catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
run().catch(e=>{console.error('Recuperação não concluída:',e.message);process.exitCode=1;}).finally(()=>db.end());
