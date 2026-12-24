// Fluxo pastoral derivado de matrícula concluída, sem duplicar o cadastro.
async function candidatoBatismo(client,p){
 const {rows}=await client.query(`SELECT i.id,i.data_conclusao::text AS data_conclusao,t.nome AS turma FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id
 WHERE i.pessoa_id=$1 AND t.denominacao_id=$2 AND t.cidade_id=$3 AND i.status='CONCLUIDO' AND i.data_conclusao IS NOT NULL
 ORDER BY i.data_conclusao DESC,i.id DESC LIMIT 1`,[p.id,p.denominacao_id,p.cidade_id]);
 return rows[0]||null;
}
async function situacaoBatismo(client,p){
 const candidato=await candidatoBatismo(client,p);
 const autorizado=!!candidato&&String(candidato.id)===String(p.batismo_inscricao_id)&&!!p.batismo_autorizado_em;
 const etapa=p.status==='BATIZADO'?'REALIZADO':p.status==='AFASTADO'?'SUSPENSO':p.status!=='DISCIPULADO'||!candidato?'EM_FORMACAO':!autorizado?'AGUARDANDO':p.batismo_previsto?'AGENDADO':'AUTORIZADO';
 return {etapa,candidato,autorizado_em:autorizado?p.batismo_autorizado_em:null,previsto:autorizado?p.batismo_previsto:null,local:autorizado?p.batismo_local:null};
}
module.exports={candidatoBatismo,situacaoBatismo};
