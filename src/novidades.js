const db=require('./db');
const manifesto=require('./novidades.json');

function disponiveis(nivel, permissoes){
  return manifesto.filter(n=>n.niveis.includes(Number(nivel)) &&
    (!n.permissao || Number(nivel)===1 || (Array.isArray(permissoes) && permissoes.includes(n.permissao))));
}
async function listarNovidades(u){
  if(u.delegacao||u.trocar_senha)return [];
  const itens=disponiveis(u.nivel,u.permissoes);
  if(!itens.length)return [];
  const {rows}=await db.query({text:'SELECT novidade_id,ciente_em FROM ide_novidades_ciencia WHERE usuario_id=$1 AND novidade_id=ANY($2::text[])',values:[u.id,itens.map(n=>n.id)],query_timeout:5000});
  const vistos=new Map(rows.map(r=>[r.novidade_id,r.ciente_em]));
  return itens.map(({niveis,permissao,...n})=>({...n,ciente_em:vistos.get(n.id)||null}));
}
async function confirmarNovidade(u,id){
  if(u.delegacao||u.trocar_senha||!disponiveis(u.nivel,u.permissoes).some(n=>n.id===id))return false;
  await db.query({text:'INSERT INTO ide_novidades_ciencia(usuario_id,novidade_id) VALUES($1,$2) ON CONFLICT DO NOTHING',values:[u.id,id],query_timeout:5000});
  return true;
}
module.exports={disponiveis,listarNovidades,confirmarNovidade};
