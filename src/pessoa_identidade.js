// Uma identidade de pessoa pode ter uma conta de acesso. Nunca combine por nome.
const {erro}=require('./acompanhamento');
const scope=(u,city)=>String(u.cidade_id)===String(city)||(u.nivel===1&&!u.cidade_id);
async function pessoaDaConta(c,account,den,city,actor,create=true){
 const u=(await c.query('SELECT * FROM usuarios WHERE id=$1 AND denominacao_id=$2 AND nivel BETWEEN 1 AND 5 FOR UPDATE',[account,den])).rows[0];
 if(!u||!scope(u,city))throw erro(404,'Usuário indisponível nesta cidade.');
 const found=(await c.query(`SELECT p.* FROM pessoas p WHERE p.denominacao_id=$2
 AND (p.usuario_id=$1 OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=p.id AND i.usuario_aluno_id=$1)
 OR ($3::text IS NOT NULL AND regexp_replace(p.cpf,'[^0-9]','','g')=$3))
 ORDER BY p.id FOR UPDATE OF p`,[u.id,den,u.cpf])).rows;
 if(found.length>1)throw erro(409,'Há cadastros de pessoa ambíguos para esta conta. Revise os vínculos antes de matricular.');
 let p=found[0];
 if(p){
  if(String(p.cidade_id)!==String(city)||p.usuario_id&&String(p.usuario_id)!==String(u.id))throw erro(409,'A pessoa está vinculada a outra conta ou cidade.');
  if((await c.query('SELECT 1 FROM inscricoes_turma WHERE pessoa_id=$1 AND usuario_aluno_id IS NOT NULL AND usuario_aluno_id<>$2 LIMIT 1',[p.id,u.id])).rowCount)throw erro(409,'O histórico desta pessoa pertence a outra conta.');
  await c.query('UPDATE pessoas SET usuario_id=$1 WHERE id=$2',[u.id,p.id]);
  return {p,u};
 }
 if(!create)return {p:null,u};
 if(u.email&&!u.email.endsWith('.invalid')&&(await c.query('SELECT 1 FROM pessoas WHERE denominacao_id=$1 AND lower(email)=lower($2) LIMIT 1',[den,u.email])).rowCount)throw erro(409,'Há pessoa com este e-mail sem vínculo confirmado. Revise o CPF antes de criar outra ficha.');
 // Cadastro geral de usuário, NÃO um registro de conversão nem de batismo.
 p=(await c.query(`INSERT INTO pessoas(denominacao_id,cidade_id,usuario_id,nome,cpf,email,telefone,foto,nascimento,criado_por,status,data_conversao)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'CADASTRO',NULL) RETURNING *`,[den,city,u.id,u.nome,u.cpf,u.email,u.telefone,u.foto,u.nascimento,actor])).rows[0];
 return {p,u};
}
async function contaDaPessoa(c,p,actor){
 const rows=(await c.query(`SELECT DISTINCT x.id FROM usuarios x WHERE x.denominacao_id=$2 AND x.nivel BETWEEN 1 AND 5
 AND (x.id=$1 OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.pessoa_id=$3 AND i.usuario_aluno_id=x.id)
 OR (x.cpf IS NOT NULL AND x.cpf=NULLIF(regexp_replace($4::text,'[^0-9]','','g'),'')))`,[p.usuario_id,p.denominacao_id,p.id,p.cpf])).rows;
 if(rows.length>1)throw erro(409,'Há mais de uma conta ligada a esta pessoa. Revise o vínculo.');
 if(!rows.length)return null;
 const linked=await pessoaDaConta(c,rows[0].id,p.denominacao_id,p.cidade_id,actor,false);
 if(!linked.p||String(linked.p.id)!==String(p.id))throw erro(409,'Pessoa vinculada a outro cadastro.');
 return linked.u;
}
module.exports={pessoaDaConta,contaDaPessoa};
