const {createHash}=require('node:crypto');
const db=require('./db');
const chaveAviso=(partes)=>createHash('sha256').update(JSON.stringify(partes)).digest('hex');
async function leituras(u,origem,avisos){
  if(!avisos.length)return [];
  const {rows}=await db.query('SELECT chave,lido_em FROM ide_avisos_leituras WHERE usuario_id=$1 AND origem=$2 AND chave=ANY($3::text[])',[u.id,origem,avisos.flatMap(a=>[a.chave,...(a.chaves_anteriores||[])])]);
  const map=new Map(rows.map(r=>[r.chave,r.lido_em]));
  return avisos.map(({chaves_anteriores,...a})=>({...a,lido_em:map.get(a.chave)||(chaves_anteriores||[]).map(k=>map.get(k)).find(Boolean)||null}));
}
async function registrarLeitura(u,origem,chave,avisos){
  if(typeof chave!=='string'||!(/^[0-9a-f]{64}$/).test(chave))throw Object.assign(new Error('Aviso inválido.'),{status:400});
  if(!avisos.some(a=>a.chave===chave))throw Object.assign(new Error('Aviso não está mais disponível. Atualize a lista.'),{status:404});
  await db.query('INSERT INTO ide_avisos_leituras(usuario_id,origem,chave) VALUES($1,$2,$3) ON CONFLICT DO NOTHING',[u.id,origem,chave]);
}
module.exports={chaveAviso,leituras,registrarLeitura};
