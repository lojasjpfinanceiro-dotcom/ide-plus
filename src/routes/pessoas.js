// Pessoas (convertidos): cada nível vê só as pessoas da cidade em que atua
const router = require('express').Router();
const db = require('../db');
const { autenticar, exigirNivel, pode } = require('../auth');
const { escopoPessoa, pessoa, id, erro, transacao, data, texto } = require('../acompanhamento');

router.use(autenticar, exigirNivel(1, 2, 3, 4), (req, res, next) => {
  if (!req.usuario.cidade_id && req.usuario.nivel !== 1) {
    return res.status(409).json({ erro: req.usuario.nivel === 1
      ? 'Cadastre a cidade da igreja sede em Estrutura para começar a cadastrar pessoas.'
      : 'Seu usuário ainda não tem cidade definida. Fale com quem cadastrou você.' });
  }
  next();
});

const {situacaoBatismo}=require('../batismo');
const {contaDaPessoa}=require('../pessoa_identidade');
const CAMPOS = ['congregacao_id','nome','foto','cpf','telefone','email','nascimento','endereco','numero','bairro','observacao',
  'como_chegou_id','data_conversao','autoriza_dados','local_conversao'];

router.get('/', async (req, res) => {
  const u = req.usuario;
  const escopo = escopoPessoa(u);
  const cidade = req.query.cidade_id ? id(req.query.cidade_id, 'Cidade') : null;
  const busca = req.query.busca ? `%${String(req.query.busca).trim()}%` : null;
  const status = ['CADASTRO','CONVERTIDO','DISCIPULADO','BATIZADO','AFASTADO','FUNIL_DISCIPULADO','FUNIL_BATIZADO','CONVERSAO_MES','BATISMO_MES','BATISMO_PENDENTE'].includes(req.query.status) ? req.query.status : null;
  const { rows } = await db.query(
    `SELECT p.id, p.nome, p.foto, p.telefone, p.email, p.status, p.data_conversao, p.data_batismo, p.congregacao_id,p.usuario_id,ua.nivel AS nivel_acesso,
            p.etapa_antes_afastar, p.data_afastamento,
            g.nome AS congregacao, ci.nome AS como_chegou,
            COALESCE((SELECT json_agg(json_build_object('turma_id',t.id::text,'turma',t.nome,'status',i.status,'turma_status',t.status) ORDER BY t.nome,i.id) FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.pessoa_id=p.id AND t.denominacao_id=p.denominacao_id AND t.cidade_id=p.cidade_id),'[]'::json) AS matriculas,
            CASE WHEN p.status='DISCIPULADO' AND bc.id IS NOT NULL THEN CASE WHEN p.batismo_inscricao_id IS DISTINCT FROM bc.id OR p.batismo_autorizado_em IS NULL THEN 'AGUARDANDO' WHEN p.batismo_previsto IS NULL THEN 'AUTORIZADO' ELSE 'AGENDADO' END END AS preparacao_batismo
       FROM pessoas p
       LEFT JOIN usuarios ua ON ua.id=p.usuario_id AND ua.denominacao_id=p.denominacao_id
       LEFT JOIN congregacoes g ON g.id = p.congregacao_id
       LEFT JOIN config_itens ci ON ci.id = p.como_chegou_id
       LEFT JOIN LATERAL (SELECT i.id FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.pessoa_id=p.id AND t.denominacao_id=p.denominacao_id AND t.cidade_id=p.cidade_id AND i.status='CONCLUIDO' AND i.data_conclusao IS NOT NULL ORDER BY i.data_conclusao DESC,i.id DESC LIMIT 1) bc ON TRUE
      WHERE ${escopo.sql}
        AND ($4::text IS NULL OR p.nome ILIKE $4 OR p.telefone ILIKE $4 OR p.cpf ILIKE $4 OR p.email ILIKE $4)
        AND ($5::text IS NULL OR p.status = $5 OR ($5='BATISMO_PENDENTE' AND p.status='DISCIPULADO' AND bc.id IS NOT NULL) OR ($5='FUNIL_DISCIPULADO' AND (p.status IN ('DISCIPULADO','BATIZADO') OR p.status='AFASTADO' AND p.etapa_antes_afastar IN ('DISCIPULADO','BATIZADO'))) OR ($5='FUNIL_BATIZADO' AND (p.status='BATIZADO' OR p.status='AFASTADO' AND p.etapa_antes_afastar='BATIZADO')) OR ($5='CONVERSAO_MES' AND p.data_conversao>=date_trunc('month',CURRENT_DATE)) OR ($5='BATISMO_MES' AND p.data_batismo>=date_trunc('month',CURRENT_DATE)))
        AND ($6::bigint IS NULL OR p.cidade_id = $6)
      ORDER BY p.criado_em DESC LIMIT 500`, [...escopo.valores, busca, status, cidade]);
  res.json(rows);
});

async function buscar(req) {
  return pessoa(req.usuario, req.params.id);
}

// Diretório mínimo para encaminhar novos convertidos, sem expor pessoas de outras cidades.
router.get('/destinos/offline',async(req,res)=>{
 if(!pode(req.usuario,'pessoas.cadastrar')||req.usuario.delegacao)throw erro(403,'Cadastro offline indisponível neste acesso.');
 const {rows}=await db.query(`SELECT c.id,c.nome,c.estado,c.pais,
 COALESCE((SELECT json_agg(json_build_object('id',g.id,'nome',g.nome) ORDER BY g.nome) FROM congregacoes g WHERE g.cidade_id=c.id AND g.denominacao_id=c.denominacao_id),'[]'::json) AS congregacoes,
 COALESCE((SELECT json_agg(json_build_object('id',i.id,'nome',i.nome) ORDER BY i.nome) FROM config_itens i WHERE i.denominacao_id=c.denominacao_id AND i.tipo='COMO_CHEGOU' AND i.ativo AND (i.cidade_id IS NULL OR i.cidade_id=c.id) AND NOT EXISTS(SELECT 1 FROM config_desativados d WHERE d.item_id=i.id AND d.cidade_id=c.id)),'[]'::json) AS origens
 FROM cidades c WHERE c.denominacao_id=$1 ORDER BY c.nome`,[req.usuario.denominacao_id]);
 res.json({cidades:rows});
});
router.get('/destinos/cidades',async(req,res)=>{
 if(!pode(req.usuario,'pessoas.cadastrar'))throw erro(403,'Sem permissão para cadastrar.');
 const {rows}=await db.query(`SELECT c.id,c.nome,c.estado,c.pais,COALESCE((SELECT json_agg(json_build_object('id',g.id,'nome',g.nome) ORDER BY g.nome) FROM congregacoes g WHERE g.cidade_id=c.id AND g.denominacao_id=c.denominacao_id),'[]'::json) AS congregacoes FROM cidades c WHERE c.denominacao_id=$1 ORDER BY c.nome`,[req.usuario.denominacao_id]);
 res.json(rows);
});
router.get('/destinos/origens/:cidade',async(req,res)=>{
 if(!pode(req.usuario,'pessoas.cadastrar'))throw erro(403,'Sem permissão para cadastrar.');
 const cidade=id(req.params.cidade,'Cidade');
 if(!(await db.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2',[cidade,req.usuario.denominacao_id])).rowCount)throw erro(404,'Cidade não encontrada.');
 const {rows}=await db.query(`SELECT i.id,i.nome FROM config_itens i WHERE i.denominacao_id=$1 AND i.tipo='COMO_CHEGOU' AND i.ativo AND (i.cidade_id IS NULL OR i.cidade_id=$2) AND NOT EXISTS(SELECT 1 FROM config_desativados d WHERE d.item_id=i.id AND d.cidade_id=$2) ORDER BY i.nome`,[req.usuario.denominacao_id,cidade]);res.json(rows);
});
router.get('/:id', async (req, res) => {
  const p = await buscar(req);
  if (!p) return res.status(404).json({ erro: 'Pessoa não encontrada.' });
  res.json(p);
});

async function limpar(req, b, cidadeId, atual=null, client=db) {
  const v = {};
  for (const k of CAMPOS) v[k] = b[k] === undefined ? (atual?.[k]??null) : b[k] === '' ? null : b[k];
  v.autoriza_dados = v.autoriza_dados === true;
  const geral=atual?.status==='CADASTRO';
  const OBRIG = geral?{nome:'Nome completo'}:{ nome: 'Nome completo', data_conversao: 'Data da conversão', congregacao_id: 'Congregação',
    como_chegou_id: 'Como chegou', endereco: 'Endereço', numero: 'Número' };
  const faltando = Object.keys(OBRIG).filter((k) => !v[k] || !String(v[k]).trim());
  if (faltando.length) throw Object.assign(new Error('Preencha os campos obrigatórios: ' + faltando.map((k) => OBRIG[k]).join(', ') + '.'), { status: 400 });
  for(const [campo,max] of Object.entries({nome:160,telefone:30,endereco:200,numero:20,bairro:100,observacao:4000,local_conversao:200})){
    v[campo]=texto(v[campo],max,campo,(geral?['nome']:['nome','endereco','numero']).includes(campo));
  }
  v.email=texto(v.email,180,'E-mail')?.toLowerCase() || null;
  if(v.email&&!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v.email))throw erro(400,'E-mail inválido.');
  if(v.cpf){v.cpf=String(v.cpf).replace(/\D/g,'');if(!/^\d{11}$/.test(v.cpf))throw erro(400,'CPF precisa ter 11 dígitos.');}
  v.data_conversao=geral?null:data(v.data_conversao,'Data da conversão',true);
  v.nascimento=data(v.nascimento,'Nascimento');
  const hoje=new Date().toLocaleDateString('en-CA',{timeZone:'America/Recife'});
  if(v.nascimento&&v.nascimento>hoje||v.data_conversao&&v.data_conversao>hoje||v.nascimento&&v.data_conversao&&v.nascimento>v.data_conversao||atual?.data_batismo&&v.data_conversao>atual.data_batismo||atual?.data_afastamento&&v.data_conversao>atual.data_afastamento)throw erro(400,'Confira as datas do cadastro.');
  if(v.foto&&(typeof v.foto!=='string'||v.foto.length>2800000||!/^data:image\/(jpeg|png|webp);base64,/i.test(v.foto)))throw erro(400,'Foto inválida.');
  if (v.congregacao_id) {
    const ok = (await client.query('SELECT 1 FROM congregacoes WHERE id = $1 AND cidade_id = $2 AND denominacao_id = $3', [v.congregacao_id, cidadeId, req.usuario.denominacao_id])).rowCount;
    if (!ok) throw Object.assign(new Error('Congregação de outra cidade.'), { status: 400 });
  }
  if (v.como_chegou_id && String(v.como_chegou_id)!==String(atual?.como_chegou_id??'') && !(await client.query(`SELECT 1 FROM config_itens i WHERE i.id = $1 AND i.denominacao_id = $2
    AND i.tipo = 'COMO_CHEGOU' AND i.ativo AND (i.cidade_id IS NULL OR i.cidade_id = $3)
    AND NOT EXISTS (SELECT 1 FROM config_desativados d WHERE d.item_id = i.id AND d.cidade_id = $3)`,
    [v.como_chegou_id, req.usuario.denominacao_id, cidadeId])).rowCount) throw erro(400, 'Origem inválida para esta cidade.');
  return v;
}

router.post('/', async (req, res) => {
  const u = req.usuario;
  if (!pode(u, 'pessoas.cadastrar')) return res.status(403).json({ erro: 'Você não tem permissão para cadastrar pessoas.' });
  const cidadeId = id(req.body.cidade_id || u.cidade_id, 'Cidade de destino');
  if(req.body.campanha_id&&String(cidadeId)!==String(u.cidade_id))throw erro(400,'Para encaminhar a outra cidade, use o cadastro independente de campanha.');
  if (!(await db.query('SELECT 1 FROM cidades WHERE id=$1 AND denominacao_id=$2',[cidadeId,u.denominacao_id])).rowCount) throw erro(400,'Cidade inválida.');
  const chave=req.body.offline_id;
  if(chave!==undefined&&(typeof chave!=='string'||!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(chave)||req.body.campanha_id||u.delegacao))throw erro(400,'Identificador offline inválido.');
  const resultado = await transacao(async client => {
    if(chave){
      await client.query('SELECT pg_advisory_xact_lock(hashtext($1))',['offline:'+u.denominacao_id+':'+u.id+':'+chave]);
      const anterior=(await client.query('SELECT pessoa_id AS id FROM pessoa_cadastro_offline_recibos WHERE denominacao_id=$1 AND usuario_id=$2 AND chave=$3',[u.denominacao_id,u.id,chave])).rows[0];
      if(anterior)return anterior;
    }
    const v=await limpar(req,req.body,cidadeId,null,client);
    // Reaproveita a ficha geral de um usuário que se tornou novo convertido.
    let fichaGeral=null;
    if (v.cpf) {
      await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [u.denominacao_id + ':' + cidadeId + ':' + v.cpf]);
      const matches=(await client.query("SELECT id,status,cidade_id FROM pessoas WHERE denominacao_id=$1 AND regexp_replace(cpf,'[^0-9]','','g')=$2 FOR UPDATE",[u.denominacao_id,v.cpf])).rows;
      if(matches.length){
        if(matches.length===1&&matches[0].status==='CADASTRO'&&String(matches[0].cidade_id)===String(cidadeId))fichaGeral=matches[0];
        else throw erro(409,'Já existe uma pessoa com este CPF na denominação. Aproveite o cadastro existente.');
      }
    }
    const campanhaId = id(req.body.campanha_id, 'Campanha', true);
    if (campanhaId) {
      const camp = await client.query(`SELECT c.id FROM campanhas c WHERE c.id=$1 AND c.denominacao_id=$2 AND c.cidade_id=$3
        AND ($4::bigint IS NULL OR c.criado_por=$4 OR c.responsavel_id=$4 OR EXISTS (
          SELECT 1 FROM campanha_colaboradores cc WHERE cc.campanha_id=c.id AND cc.usuario_id=$4))`,
        [campanhaId,u.denominacao_id,cidadeId,u.nivel===4 ? u.id : null]);
      if (!camp.rowCount) throw erro(400,'Campanha indisponível para este cadastro.');
    }
    const { rows } = fichaGeral?await client.query(`UPDATE pessoas SET ${CAMPOS.map((k,i)=>k+'=$'+(i+2)).join(',')},status='CONVERTIDO' WHERE id=$1 RETURNING id`,[fichaGeral.id,...CAMPOS.map(k=>v[k])]):await client.query(
    `INSERT INTO pessoas (denominacao_id, cidade_id, criado_por, ${CAMPOS.join(', ')})
     VALUES ($1, $2, $3, ${CAMPOS.map((_, i) => '$' + (i + 4)).join(', ')}) RETURNING id`,
    [u.denominacao_id, cidadeId, u.id, ...CAMPOS.map(k => v[k])]);
    const pessoaCriada=(await client.query('SELECT * FROM pessoas WHERE id=$1',[rows[0].id])).rows[0];
    await contaDaPessoa(client,pessoaCriada,u.id);
    if (campanhaId) await client.query('INSERT INTO campanha_pessoas (campanha_id,pessoa_id,registrado_por) VALUES ($1,$2,$3)',
      [campanhaId,rows[0].id,u.id]);
    if(chave)await client.query('INSERT INTO pessoa_cadastro_offline_recibos(denominacao_id,usuario_id,chave,pessoa_id) VALUES($1,$2,$3,$4)',[u.denominacao_id,u.id,chave,rows[0].id]);
    return rows[0];
  });
  res.status(201).json(resultado);
});

router.put('/:id', async (req, res) => {
  if (!pode(req.usuario, 'pessoas.editar')) return res.status(403).json({ erro: 'Você não tem permissão para alterar pessoas.' });
  await transacao(async client=>{
    const p=await pessoa(req.usuario,req.params.id,client);
    const v=await limpar(req,req.body,p.cidade_id,p,client);
    // Os dados da conta são editados no Meu perfil ou por um gestor autorizado de usuários.
    if(p.usuario_id)for(const k of ['nome','cpf','email','telefone','foto','nascimento'])v[k]=p[k];
    if(v.cpf&&v.cpf!==String(p.cpf??'').replace(/\D/g,'')){
      await client.query('SELECT pg_advisory_xact_lock(hashtext($1))',[p.denominacao_id+':'+p.cidade_id+':'+v.cpf]);
      if((await client.query(`SELECT 1 FROM pessoas WHERE denominacao_id=$1 AND cidade_id=$2 AND regexp_replace(cpf,'[^0-9]','','g')=$3 AND id<>$4`,[p.denominacao_id,p.cidade_id,v.cpf,p.id])).rowCount)throw erro(409,'Já existe uma pessoa com este CPF nesta cidade.');
    }
    await client.query(`UPDATE pessoas SET ${CAMPOS.map((k,i)=>k+' = $'+(i+1)).join(', ')} WHERE id=$${CAMPOS.length+1}`,[...CAMPOS.map(k=>v[k]),p.id]);
  });
  res.json({ ok: true });
});

// Etapas do fluxo: convertido → discipulado → batizado; em qualquer etapa a pessoa pode se afastar (e voltar)
router.post('/:id/status', async (req, res) => {
  const u = req.usuario;
  const resultado = await transacao(async client => {
  const p = await pessoa(u, req.params.id, client);
  // pessoa() já bloqueia a linha dentro da transação.
  const hoje=new Date().toLocaleDateString('en-CA',{timeZone:'America/Recife'});
  const registrar = async (destino,detalhes='') => client.query(
    `INSERT INTO pessoa_acompanhamentos (pessoa_id,usuario_id,tipo,observacao) VALUES ($1,$2,'ETAPA',$3)`,
    [p.id,u.id, 'Etapa atualizada: ' + p.status + ' → ' + destino + detalhes]);
  const { status, data_batismo, data_afastamento, motivo } = req.body;

  if (['BATISMO_AUTORIZAR','BATISMO_AGENDAR','BATISMO_REVISAR'].includes(status)) {
    if(u.nivel>2||!pode(u,'batismo.registrar'))throw erro(403,'Somente o pastor autorizado pode decidir sobre o batismo.');
    const b=await situacaoBatismo(client,p);
    if(p.status!=='DISCIPULADO'||!b.candidato)throw erro(400,'Conclua o discipulado antes da preparação pastoral.');
    if(status==='BATISMO_AUTORIZAR'){
      if(req.body.confirmar!==true||b.etapa!=='AGUARDANDO')throw erro(400,'Confirme a avaliação pastoral do candidato.');
      await client.query('UPDATE pessoas SET batismo_autorizado_em=NOW(),batismo_autorizado_por=$2,batismo_inscricao_id=$3,batismo_previsto=NULL,batismo_local=NULL WHERE id=$1',[p.id,u.id,b.candidato.id]);
      await registrar('AUTORIZADO PARA BATISMO',' — avaliação pastoral confirmada.');
    }else if(status==='BATISMO_AGENDAR'){
      if(!['AUTORIZADO','AGENDADO'].includes(b.etapa))throw erro(400,'Autorize o candidato primeiro.');
      const prevista=data(req.body.data_prevista,'Data prevista',true),local=texto(req.body.local,200,'Local do batismo',true);
      if(prevista<hoje)throw erro(400,'Escolha uma data de hoje em diante.');
      await client.query('UPDATE pessoas SET batismo_previsto=$2,batismo_local=$3 WHERE id=$1',[p.id,prevista,local]);
      await registrar('BATISMO AGENDADO',' em '+prevista+' — '+local);
    }else{
      const razao=texto(req.body.motivo,1000,'Motivo da revisão',true);
      await client.query('UPDATE pessoas SET batismo_autorizado_em=NULL,batismo_autorizado_por=NULL,batismo_inscricao_id=NULL,batismo_previsto=NULL,batismo_local=NULL WHERE id=$1',[p.id]);
      await registrar('AGUARDANDO AVALIAÇÃO PASTORAL',' — '+razao);
    }
    return {ok:true};
  }
  if (status === 'VOLTOU') {
    if (!pode(u, 'pessoas.editar')) throw erro(403,'Você não tem permissão para alterar pessoas.');
    if (p.status !== 'AFASTADO') throw erro(400,'Esta pessoa não está afastada.');
    await client.query(`UPDATE pessoas SET status = COALESCE(etapa_antes_afastar, 'CONVERTIDO'), etapa_antes_afastar = NULL,
                           data_afastamento = NULL, motivo_afastamento = NULL WHERE id = $1`, [p.id]);
    await client.query(`UPDATE pessoa_afastamentos SET data_retorno=$2,retorno_por=$3
      WHERE pessoa_id=$1 AND data_retorno IS NULL`,[p.id,hoje,u.id]);
    await registrar(status === 'VOLTOU' ? (p.etapa_antes_afastar || 'CONVERTIDO') : status);
    return { ok: true };
  }
  if(status==='DISCIPULADO')throw erro(400,'O discipulado começa automaticamente pela matrícula em uma turma.');
  if(status==='CONVERTIDO'&&p.status==='DISCIPULADO')throw erro(400,'Gerencie a matrícula no módulo de discipulado.');
  if (!['CONVERTIDO','BATIZADO','AFASTADO'].includes(status)) throw erro(400,'Etapa inválida.');

  if(p.status==='AFASTADO'&&status!=='AFASTADO')throw erro(400,'Registre o retorno antes de alterar a etapa.');
  if (status === 'AFASTADO') {
    if (!pode(u, 'pessoas.editar')) throw erro(403,'Você não tem permissão para alterar pessoas.');
    if (p.status === 'AFASTADO') throw erro(400,'Esta pessoa já está como afastada.');
    const quando=data(data_afastamento,'Data do afastamento')||hoje;
    if(quando>hoje||quando<p.data_conversao||(p.data_batismo&&quando<p.data_batismo))throw erro(400,'Data do afastamento fora do período válido.');
    const razao=texto(motivo,1000,'Motivo do afastamento');
    await client.query(`UPDATE pessoas SET status = 'AFASTADO', etapa_antes_afastar = $1,
                           data_afastamento = COALESCE($2::date, CURRENT_DATE), motivo_afastamento = $3 WHERE id = $4`,
      [p.status, quando, razao, p.id]);
    await client.query(`INSERT INTO pessoa_afastamentos(pessoa_id,denominacao_id,cidade_id,etapa_anterior,data_afastamento,registrado_por)
      VALUES($1,$2,$3,$4,$5,$6)`,[p.id,p.denominacao_id,p.cidade_id,p.status,quando,u.id]);
    await registrar(status,' em '+quando+(razao?'. Motivo: '+razao:'.'));
    return { ok: true };
  }

  const limparAfastamento = 'etapa_antes_afastar = NULL, data_afastamento = NULL, motivo_afastamento = NULL';
  if (status === 'BATIZADO') {
    if (u.nivel>2||!pode(u, 'batismo.registrar')) throw erro(403,'O batismo é registrado pelo Pastor Local.');
    const quando=data(data_batismo,'Data do batismo')||hoje;
    if(quando>hoje||quando<p.data_conversao)throw erro(400,'Data do batismo fora do período válido.');
    if(p.status==='BATIZADO'&&p.data_batismo===quando)return {ok:true};
    if(p.status!=='BATIZADO'){
      const b=await situacaoBatismo(client,p);
      if(b.etapa!=='AGENDADO')throw erro(400,'Conclua o discipulado, autorize e agende o batismo antes de registrar sua realização.');
      if(req.body.confirmar!==true)throw erro(400,'Confirme que o batismo foi realizado.');
      const valida=(await client.query('SELECT $1::date >= GREATEST($2::date,$3::date) AS ok',[quando,b.previsto,b.candidato.data_conclusao])).rows[0].ok;
      if(!valida)throw erro(400,'Ajuste o agendamento antes de registrar uma data anterior.');
    }
    await client.query(`UPDATE pessoas SET status = 'BATIZADO', data_batismo = COALESCE($1::date, CURRENT_DATE), batizado_por = $2, ${limparAfastamento} WHERE id = $3`,
      [quando, u.id, p.id]);
    await registrar(status,' em '+quando+'.');
    return {ok:true};
  } else {
    if (!pode(u, 'pessoas.editar')) throw erro(403,'Você não tem permissão para alterar pessoas.');
    if(p.status===status)return {ok:true};
    if(p.status==='BATIZADO'&&!pode(u,'batismo.registrar'))throw erro(403,'Somente quem registra batismo pode corrigir essa etapa.');
    await client.query(`UPDATE pessoas SET status = $1, data_batismo = NULL, batizado_por = NULL, batismo_autorizado_em=NULL,batismo_autorizado_por=NULL,batismo_inscricao_id=NULL,batismo_previsto=NULL,batismo_local=NULL, ${limparAfastamento} WHERE id = $2`, [status, p.id]);
  }
  await registrar(status);
  return { ok: true };
  });
  res.json(resultado);
});

// Prévia e exclusão usam o mesmo escopo e a mesma contagem de vínculos.
async function previaExclusao(client,p){
  const {rows}=await client.query(`SELECT
    (SELECT COUNT(*)::int FROM inscricoes_turma WHERE pessoa_id=$1) AS matriculas,
    (SELECT COUNT(*)::int FROM presenca_aulas a JOIN inscricoes_turma i ON i.id=a.inscricao_id WHERE i.pessoa_id=$1) AS frequencias,
    (SELECT COUNT(*)::int FROM respostas_prova a JOIN inscricoes_turma i ON i.id=a.inscricao_id WHERE i.pessoa_id=$1) AS avaliacoes,
    (SELECT COUNT(*)::int FROM diplomas d WHERE d.pessoa_id=$1 OR EXISTS(SELECT 1 FROM inscricoes_turma i WHERE i.id=d.inscricao_id AND i.pessoa_id=$1)) AS certificados,
    (SELECT COUNT(*)::int FROM discipulados WHERE pessoa_id=$1) AS discipulados,
    (SELECT COUNT(*)::int FROM discipulado_aulas a JOIN discipulados d ON d.id=a.discipulado_id WHERE d.pessoa_id=$1) AS aulas_individuais,
    (SELECT COUNT(*)::int FROM visitas WHERE pessoa_id=$1) AS visitas,
    (SELECT COUNT(*)::int FROM pessoa_acompanhamentos WHERE pessoa_id=$1) AS acompanhamentos,
    (SELECT COUNT(*)::int FROM campanha_pessoas WHERE pessoa_id=$1) AS campanhas,
    (SELECT COUNT(*)::int FROM pessoa_afastamentos WHERE pessoa_id=$1) AS afastamentos,
    (SELECT COUNT(DISTINCT usuario_aluno_id)::int FROM inscricoes_turma WHERE pessoa_id=$1) AS acessos_aluno`,[p.id]);
  const contagem={...rows[0],batismo:p.data_batismo||p.status==='BATIZADO'||p.batismo_autorizado_em||p.batismo_previsto?1:0,plano:p.proxima_acao_data||p.proxima_acao||p.responsavel_id?1:0};
  const turmas=(await client.query(`SELECT t.nome,i.status FROM inscricoes_turma i JOIN turmas t ON t.id=i.turma_id WHERE i.pessoa_id=$1 ORDER BY t.nome,i.id`,[p.id])).rows;
  return {nome:p.nome,status:p.status,contagem,turmas,tem_movimento:p.status!=='CONVERTIDO'||Object.values(contagem).some(n=>n>0)};
}
router.get('/:id/exclusao',async(req,res)=>{
  if(!pode(req.usuario,'pessoas.excluir'))throw erro(403,'Você não tem permissão para excluir pessoas.');
  const p=await pessoa(req.usuario,req.params.id);
  res.json(await previaExclusao(db,p));
});
router.delete('/:id', async (req, res) => {
  if (!pode(req.usuario, 'pessoas.excluir')) throw erro(403,'Você não tem permissão para excluir pessoas.');
  await transacao(async client=>{
    const p=await pessoa(req.usuario,req.params.id,client);
    // Bloqueia alterações nas matrículas enquanto a exclusão é confirmada.
    await client.query('SELECT id FROM inscricoes_turma WHERE pessoa_id=$1 ORDER BY id FOR UPDATE',[p.id]);
    const atual=await previaExclusao(client,p);
    if(req.body?.confirmar!==true)throw erro(400,'Confirme a exclusão do cadastro.');
    if(atual.tem_movimento){
      if(req.body?.excluir_movimentacao!==true)throw erro(409,'Esta pessoa possui movimentação. Confirme a exclusão de todos os vínculos.');
      const anterior=req.body?.contagem;
      if(!anterior||Object.entries(atual.contagem).some(([k,v])=>anterior[k]!==v)||req.body?.status!==atual.status)throw erro(409,'A movimentação mudou. Abra novamente a prévia de exclusão.');
      if(atual.contagem.batismo&&!pode(req.usuario,'batismo.registrar'))throw erro(403,'Sem permissão para excluir histórico de batismo.');
    }
    // As FKs ON DELETE CASCADE removem somente os registros da pessoa, inclusive
    // matrículas, presenças, respostas e certificados. Turmas e usuários permanecem.
    await client.query('DELETE FROM pessoas WHERE id=$1',[p.id]);
  });
  res.json({ ok: true });
});

module.exports = router;
