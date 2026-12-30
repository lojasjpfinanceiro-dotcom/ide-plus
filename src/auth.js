const jwt = require('jsonwebtoken');
const db = require('./db');

// Permissões que cada nível já tem por natureza; o cargo acrescenta e a marcação individual
// (sim/não) prevalece sobre tudo. O Nível 1 tem acesso total.
const BASE_POR_NIVEL = {
  2: ['usuarios.gerenciar', 'cargos.gerenciar', 'pessoas.cadastrar', 'pessoas.editar', 'pessoas.excluir',
      'batismo.registrar', 'campanhas.gerenciar', 'discipulado.gerenciar', 'discipulado.curriculo',
      'discipulado.turmas', 'agenda.gerenciar', 'config.gerenciar', 'relatorios.ver'],
  3: ['usuarios.gerenciar', 'pessoas.cadastrar', 'pessoas.editar', 'campanhas.gerenciar',
      'discipulado.gerenciar', 'discipulado.curriculo', 'discipulado.turmas', 'agenda.gerenciar', 'relatorios.ver'],
  4: ['pessoas.cadastrar', 'acompanhamento.registrar', 'usuarios.gerenciar']
};

// Permissão vinda do cargo, respeitando o ajuste da cidade ($2 = cargo, $4 = cidade):
// cargo inativo não concede nada; permissões personalizadas na cidade substituem as do padrão.
const JOIN_DO_CARGO = `
  LEFT JOIN cargos cg ON cg.id = $2
  LEFT JOIN cargo_cidade_ajustes aj ON aj.cargo_id = $2 AND aj.cidade_id = $4
  LEFT JOIN cargo_permissoes cp ON cp.codigo = p.codigo AND cp.cargo_id = $2`;
const SQL_DO_CARGO = `(COALESCE(cg.ativo, FALSE) AND COALESCE(aj.ativo, TRUE) AND
  CASE WHEN aj.permissoes IS NOT NULL THEN p.codigo = ANY(aj.permissoes) ELSE cp.codigo IS NOT NULL END)`;

const SEGREDO = () => process.env.JWT_SECRET || 'dev-inseguro';
const consultaAuth = (text,values) => db.query({text,values,query_timeout:12000});

// A mesma projeção de identidade é usada no login direto e no acesso delegado.
const identidadeSQL=`SELECT u.id, u.nivel, u.nome, u.email, u.telefone, u.denominacao_id, u.cidade_id, u.cargo_id, u.ativo, u.trocar_senha, u.sessao_versao,
            d.status AS denominacao_status
       FROM usuarios u LEFT JOIN denominacoes d ON d.id=u.denominacao_id`;

function gerarToken(usuario) {
  return jwt.sign({ id: usuario.id, sv: usuario.sessao_versao || 0 }, SEGREDO(), { expiresIn: '12h' });
}

async function autenticar(req, res, next) {
  const h = req.headers.authorization || '';
  const token = h.startsWith('Bearer ') ? h.slice(7) : null;
  if (!token) return res.status(401).json({ erro: 'Faça login para continuar.' });
  let dados;
  try { dados = jwt.verify(token, SEGREDO()); }
  catch { return res.status(401).json({ erro: 'Sessão expirada. Entre novamente.' }); }

  const { rows } = await consultaAuth(
    identidadeSQL+' WHERE u.id=$1', [dados.id]);
  let u = rows[0];
  if (!u || !u.ativo) return res.status(401).json({ erro: 'Usuário inativo.' });
  if ((dados.sv ?? 0)!==u.sessao_versao) return res.status(401).json({erro:'Sessão expirada. Entre novamente.'});
  if (u.nivel > 0 && u.denominacao_status !== 'ATIVO') {
    return res.status(403).json({ erro: 'Acesso suspenso. Fale com o administrador do IDE+.' });
  }

  // A identidade real permanece na sessão assinada; o gestor só define o escopo efetivo.
  if (dados.delegacao) {
    const caminho = req.originalUrl.split('?')[0].replace(/\/+$/, '');
    if (u.nivel !== 1 || u.trocar_senha || !process.env.JWT_SECRET)
      return res.status(403).json({erro:'Delegação não autorizada.'});
    const ator = u;
    const alvo = (await consultaAuth(
      identidadeSQL+` JOIN ide_delegacoes s ON s.gestor_id=u.id
       JOIN cidades c ON c.id=u.cidade_id AND c.denominacao_id=u.denominacao_id
       WHERE s.id=$1 AND s.presidente_id=$2 AND s.denominacao_id=$3 AND s.encerrado_em IS NULL AND s.expira_em>NOW()
       AND u.denominacao_id=$3 AND u.cidade_id=s.cidade_id AND u.nivel=s.nivel_alvo AND u.nivel BETWEEN 2 AND 5
       AND d.status='ATIVO' AND u.ativo AND NOT u.trocar_senha AND (u.nivel<>2 OR u.criado_por=$2 OR c.responsavel_id=u.id)`,
      [dados.delegacao,ator.id,ator.denominacao_id])).rows[0];
    if(!alvo) return res.status(403).json({erro:'Modo de atuação expirado ou indisponível. Volte à presidência.'});
    if ((caminho==='/api/auth/me' && req.method!=='GET') || caminho.startsWith('/api/nivel4/push/') || (caminho.startsWith('/api/auth/') && !['/api/auth/me','/api/auth/encerrar-delegacao'].includes(caminho)))
      return res.status(403).json({erro:'Esta ação não está disponível no modo de atuação.'});
    if(!['GET','HEAD','OPTIONS'].includes(req.method) && caminho!=='/api/auth/encerrar-delegacao'){
      const registro=(await consultaAuth(
        'INSERT INTO ide_delegacao_auditoria(delegacao_id,presidente_id,gestor_id,cidade_id,metodo,rota) VALUES($1,$2,$3,$4,$5,$6) RETURNING id',
        [dados.delegacao,ator.id,alvo.id,alvo.cidade_id,req.method,caminho.slice(0,500)])).rows[0];
      res.once('finish',()=>consultaAuth('UPDATE ide_delegacao_auditoria SET status_http=$2 WHERE id=$1',[registro.id,res.statusCode]).catch(()=>console.error('[delegacao] auditoria de resultado indisponível')));
    }
    u={...alvo,delegacao:{id:dados.delegacao,presidente_id:ator.id,presidente_nome:ator.nome}};
  }

  // Identidade efetiva confirmada pelo servidor: o cliente não deve aceitar
  // dados pertencentes a outro perfil, incluindo respostas de uma sessão anterior.
  res.set('X-IDE-Usuario',String(u.id));
  res.set('X-IDE-Nivel',String(u.nivel));
  res.set('Cache-Control','no-store');
  // Senha provisória: antes de qualquer coisa, a pessoa precisa criar a própria senha
  if (u.trocar_senha && !/^\/api\/auth\/me\/?$/.test(req.originalUrl.split('?')[0])) {
    return res.status(403).json({ erro: 'Crie a sua senha para continuar.', trocar_senha: true });
  }

  // Novidades são pessoais, não concedem acesso a nenhum módulo pastoral.
  const caminhoNovidades=req.originalUrl.split('?')[0].replace(/\/+$/,'');
  const novidadesPessoais=(caminhoNovidades==='/api/auth/novidades' && req.method==='GET') ||
    (/^\/api\/auth\/novidades\/[a-z0-9-]{1,80}\/ciencia$/.test(caminhoNovidades) && req.method==='PUT');
  if(novidadesPessoais && !u.delegacao && [0,5].includes(u.nivel)){u.permissoes=[];req.usuario=u;return next();}

  // Um usuário local sem cidade jamais deve cair no escopo geral por cidade NULL.
  if (u.nivel >= 2 && !u.cidade_id && !novidadesPessoais && !/^\/api\/auth\/me\/?$/.test(req.originalUrl.split('?')[0])) {
    return res.status(409).json({ erro: 'Sua cidade de atuação ainda não está definida. Fale com o administrador.' });
  }

  // Fornecedor: acesso comercial exclusivamente, sem rotas pastorais.
  if (u.nivel === 0) {
    const caminho=req.originalUrl.split('?')[0];
    const pessoal=/^\/api\/auth\/me\/?$/.test(caminho)&&['GET','PUT'].includes(req.method);
    const comercial=/^\/api\/fornecedor(?:\/|$)/.test(caminho);
    if(!pessoal&&!comercial)return res.status(403).json({erro:'Acesso exclusivo à administração comercial do fornecedor.'});
    u.permissoes=[];
    req.usuario=u;
    return next();
  }

  // Aluno: lista fechada de rotas pessoais, independentemente de cargo ou permissões antigas.
  if (u.nivel === 5) {
    const caminho=req.originalUrl.split('?')[0];
    const pessoal=/^\/api\/auth\/me\/?$/.test(caminho) && ['GET','PUT'].includes(req.method);
    const leitura=/^\/api\/nivel4\/aluno\/me(?:\/avisos|\/certificado\/[1-9]\d*)?\/?$/.test(caminho) && req.method==='GET';
    const avaliacao=/^\/api\/nivel4\/aluno\/me\/avaliacao\/[1-9]\d*\/?$/.test(caminho)&&['GET','POST'].includes(req.method);
    const comunicados=(caminho==='/api/nivel4/comunicados'&&req.method==='GET')||
      (/^\/api\/nivel4\/comunicados\/[1-9]\d*\/ler$/.test(caminho)&&req.method==='PUT');
    const push=caminho==='/api/nivel4/push/dispositivo'&&['PUT','DELETE'].includes(req.method);
    const aula=/^\/api\/nivel4\/aluno\/me\/aulas\/[1-9]\d*\/(participar|entrega)\/?$/.test(caminho)&&req.method==='POST';
    const material=/^\/api\/discipulado\/arquivos\/[1-9]\d*\/link\/?$/.test(caminho)&&req.method==='GET';
    const encerrar=!!u.delegacao&&caminho==='/api/auth/encerrar-delegacao'&&req.method==='POST';
    const leituraAviso=/^\/api\/nivel4\/aluno\/me\/avisos\/ler\/?$/.test(caminho)&&req.method==='PUT';
    if(!pessoal&&!leitura&&!leituraAviso&&!avaliacao&&!comunicados&&!push&&!aula&&!material&&!encerrar)return res.status(403).json({erro:'Acesso exclusivo à área do aluno.'});
    u.permissoes=[];
    req.usuario=u;
    return next();
  }
  if (u.nivel === 1) {
    u.permissoes = null; // acesso total
  } else {
    const p = await consultaAuth(
      `SELECT p.codigo, COALESCE(up.permitido, ${SQL_DO_CARGO} OR p.codigo = ANY($3::text[])) AS ok
         FROM permissoes p ${JOIN_DO_CARGO}
         LEFT JOIN usuario_permissoes up ON up.codigo = p.codigo AND up.usuario_id = $1`,
      [u.id, u.cargo_id, BASE_POR_NIVEL[u.nivel] || [], u.cidade_id]);
    u.permissoes = p.rows.filter(r => r.ok).map(r => r.codigo);
  }
  req.usuario = u;
  next();
}

const pode = (u, codigo) => u.nivel === 1 || (u.permissoes || []).includes(codigo);

function exigirNivel(...niveis) {
  return (req, res, next) => niveis.includes(req.usuario.nivel)
    ? next() : res.status(403).json({ erro: 'Seu nível de acesso não permite esta ação.' });
}

function exigir(codigo) {
  return (req, res, next) => pode(req.usuario, codigo)
    ? next() : res.status(403).json({ erro: 'Você não tem permissão para esta ação.' });
}

module.exports = { BASE_POR_NIVEL, JOIN_DO_CARGO, SQL_DO_CARGO, gerarToken, autenticar, exigirNivel, exigir, pode };
