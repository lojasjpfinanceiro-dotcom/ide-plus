// FCM HTTP v1, sem credenciais no repositório. Notificação genérica protege a tela bloqueada.
const jwt=require('jsonwebtoken');
const db=require('./db');
let cached=null, running=false;
const timeout=()=>AbortSignal.timeout(12000);
function config(){
 const raw=process.env.FCM_SERVICE_ACCOUNT_JSON;
 if(!raw)return null;
 const c=JSON.parse(raw);
 if(!/^[a-z][a-z0-9-]{4,62}$/.test(c.project_id)||!c.client_email||!c.private_key)throw Error('Configuração FCM inválida');
 return c;
}
async function access(c){
 if(cached&&cached.until>Date.now()+60000)return cached.token;
 const now=Math.floor(Date.now()/1000);
 const assertion=jwt.sign({iss:c.client_email,scope:'https://www.googleapis.com/auth/firebase.messaging',aud:'https://oauth2.googleapis.com/token',iat:now,exp:now+3600},c.private_key,{algorithm:'RS256'});
 const r=await fetch('https://oauth2.googleapis.com/token',{method:'POST',body:new URLSearchParams({grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer',assertion}),signal:timeout()});
 if(!r.ok)throw Error('Falha OAuth FCM');
 const j=await r.json();if(!j.access_token)throw Error('Token OAuth ausente');
 cached={token:j.access_token,until:Date.now()+Number(j.expires_in||3600)*1000};return cached.token;
}
async function tick(c){
 if(running)return;running=true;
 try{
  const token=await access(c);
  for(let k=0;k<10;k++){
   const client=await db.connect();
   try{
    await client.query('BEGIN');
    const f=(await client.query(`SELECT f.*,p.token,p.usuario_id AS titular,u.ativo,d.status AS denominacao_status
      FROM push_fila f JOIN push_dispositivos p ON p.id=f.dispositivo_id JOIN usuarios u ON u.id=p.usuario_id
      JOIN denominacoes d ON d.id=u.denominacao_id JOIN comunicados c ON c.id=f.comunicado_id
      JOIN comunicado_destinatarios cd ON cd.comunicado_id=c.id AND cd.usuario_id=f.usuario_id
      WHERE f.estado='PENDENTE' AND f.proxima_tentativa<=NOW()
      ORDER BY f.id LIMIT 1 FOR UPDATE OF f,p SKIP LOCKED`)).rows[0];
    if(!f){await client.query('COMMIT');break;}
    if(String(f.titular)!==String(f.usuario_id)||!f.ativo||f.denominacao_status!=='ATIVO'){
     await client.query("UPDATE push_fila SET estado='FALHOU' WHERE id=$1",[f.id]);
    }else{
     let status=0,invalid=false;
     try{
      const r=await fetch('https://fcm.googleapis.com/v1/projects/'+c.project_id+'/messages:send',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({message:{token:f.token,notification:{title:'IDE+',body:'Você tem um novo comunicado. Abra o aplicativo.'},data:{tipo:'COMUNICADO'}}}),signal:timeout()});
      status=r.status;
      if(!r.ok){const e=await r.json().catch(()=>({}));invalid=(e.error?.details||[]).some(x=>x.errorCode==='UNREGISTERED');}
     }catch{}
     if(status>=200&&status<300)await client.query("UPDATE push_fila SET estado='ENVIADO',enviado_em=NOW(),tentativas=tentativas+1 WHERE id=$1",[f.id]);
     else if(invalid)await client.query('DELETE FROM push_dispositivos WHERE id=$1',[f.dispositivo_id]);
     else await client.query(`UPDATE push_fila SET tentativas=tentativas+1,
       estado=CASE WHEN tentativas>=5 OR $2 THEN 'FALHOU' ELSE 'PENDENTE' END,
       proxima_tentativa=NOW()+make_interval(secs=>LEAST(3600,60*power(2,tentativas)::int)) WHERE id=$1`,[f.id,status===400||status===403]);
     if(status===401)cached=null;
    }
    await client.query('COMMIT');
   }catch(e){await client.query('ROLLBACK');throw e;}finally{client.release();}
  }
 }finally{running=false;}
}
function start(){
 let c;try{c=config();}catch{console.error('[push] configuração inválida');return;}
 if(!c)return;
 const run=()=>tick(c).catch(()=>console.error('[push] falha temporária de processamento'));
 const timer=setInterval(run,30000);timer.unref();run();
}
module.exports={start};
