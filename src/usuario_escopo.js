// Uma única regra de gestão e exclusão; jamais cruza denominação ou cidade.
function escopoUsuarios(u,alias='u'){
 if(u.nivel===1)return {sql:`${alias}.denominacao_id=$1 AND ${alias}.nivel BETWEEN 1 AND 5`,params:[u.denominacao_id]};
 if([2,3].includes(u.nivel))return {sql:`${alias}.denominacao_id=$1 AND ${alias}.cidade_id=$2 AND ${alias}.nivel>$3 AND ${alias}.nivel<=5`,params:[u.denominacao_id,u.cidade_id,u.nivel]};
 if(u.nivel===4)return {sql:`${alias}.denominacao_id=$1 AND ${alias}.cidade_id=$2 AND ${alias}.nivel=5
   AND (${alias}.criado_por=$3 OR EXISTS(SELECT 1 FROM pessoas p WHERE p.usuario_id=${alias}.id AND p.denominacao_id=$1 AND p.cidade_id=$2 AND (p.criado_por=$3 OR p.responsavel_id=$3)) OR EXISTS(SELECT 1 FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.usuario_aluno_id=${alias}.id AND t.denominacao_id=$1 AND t.cidade_id=$2 AND (t.professor_id=$3 OR t.co_professor_id=$3)))`,params:[u.denominacao_id,u.cidade_id,u.id]};
 return {sql:'FALSE',params:[]};
}
module.exports={escopoUsuarios};
