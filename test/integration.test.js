const {test,before,after}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const express=require('express');
const bcrypt=require('bcryptjs');

// Safety: refuse every non-test database, including a production DATABASE_URL.
const expected='postgresql://ide_test:ide_test@127.0.0.1:5432/ide_test';
if(process.env.DATABASE_URL!==expected||process.env.NODE_ENV!=='test')throw new Error('Use somente o PostgreSQL isolado de testes.');
process.env.JWT_SECRET='fixture-local-only-not-production';
const db=require('../src/db');
const {gerarToken,BASE_POR_NIVEL}=require('../src/auth');
let server,base,fixture={};
const insert=async(sql,params=[])=>(await db.query(sql+' RETURNING id',params)).rows[0].id;
async function api(path,user,method='GET',body){
  const r=await fetch(base+'/api'+path,{method,headers:{...(user?{Authorization:'Bearer '+gerarToken({id:user})}:{}),'Content-Type':'application/json'},...(body===undefined?{}:{body:JSON.stringify(body)})});
  return {status:r.status,data:await r.json()};
}
async function apiToken(path,token,method='GET',body){
  const r=await fetch(base+'/api'+path,{method,headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},...(body===undefined?{}:{body:JSON.stringify(body)})});
  return {status:r.status,data:await r.json(),effective:r.headers.get('x-ide-usuario')};
}
before(async()=>{
  await db.query(fs.readFileSync('db/schema.sql','utf8'));
  for(const code of new Set(Object.values(BASE_POR_NIVEL).flat())){
    await db.query("INSERT INTO permissoes(codigo,modulo,descricao,ordem) VALUES($1,'Teste',$1,1) ON CONFLICT DO NOTHING",[code]);
  }
  const d=await insert("INSERT INTO denominacoes(nome) VALUES('Denominação teste A')");
  const d2=await insert("INSERT INTO denominacoes(nome) VALUES('Denominação teste B')");
  const city=await insert("INSERT INTO cidades(denominacao_id,nome,estado) VALUES($1,'Cidade A','PE')",[d]);
  const other=await insert("INSERT INTO cidades(denominacao_id,nome,estado) VALUES($1,'Cidade B','PE')",[d]);
  const foreign=await insert("INSERT INTO cidades(denominacao_id,nome,estado) VALUES($1,'Cidade C','PE')",[d2]);
  const g=await insert("INSERT INTO congregacoes(denominacao_id,cidade_id,nome) VALUES($1,$2,'Sede')",[d,city]);
  const g2=await insert("INSERT INTO congregacoes(denominacao_id,cidade_id,nome) VALUES($1,$2,'Outra')",[d,other]);
  const g3=await insert("INSERT INTO congregacoes(denominacao_id,cidade_id,nome) VALUES($1,$2,'Externa')",[d2,foreign]);
  const hash=await bcrypt.hash('senha-fixture',4);
  const user=async(n,c,mail,den=d)=>insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,$2,$3,$4,$5,$6)",[den,n,c,'Usuário '+n,mail,hash]);
  const president=await user(1,city,'presidente@fixture.invalid');
  const pastor=await user(2,city,'pastor@fixture.invalid');
  const coordinator=await user(3,city,'coordenador@fixture.invalid');
  const leader=await user(4,city,'lider@fixture.invalid');
  await db.query('UPDATE usuarios SET criado_por=$1 WHERE id=$2',[president,pastor]);
  await db.query('UPDATE usuarios SET criado_por=$1 WHERE id=$2',[pastor,coordinator]);
  await db.query('UPDATE usuarios SET criado_por=$1 WHERE id=$2',[coordinator,leader]);
  await db.query('UPDATE cidades SET responsavel_id=$1 WHERE id=$2',[pastor,city]);
  const missing=await user(2,null,'semcidade@fixture.invalid');
  const external=await user(1,foreign,'externo@fixture.invalid',d2);
  const origin=await insert("INSERT INTO config_itens(denominacao_id,tipo,nome) VALUES($1,'COMO_CHEGOU','Convite')",[d]);
  const person=async(den,c,cong,creator,name)=>insert("INSERT INTO pessoas(denominacao_id,cidade_id,congregacao_id,criado_por,nome,data_conversao) VALUES($1,$2,$3,$4,$5,'2026-01-05')",[den,c,cong,creator,name]);
  const own=await person(d,city,g,leader,'Pessoa A');
  const sameCity=await person(d,city,g,pastor,'Pessoa B');
  const another=await person(d,other,g2,president,'Pessoa C');
  const outside=await person(d2,foreign,g3,external,'Pessoa D');
  fixture={d,city,other,g,g2,president,pastor,coordinator,leader,missing,external,origin,own,sameCity,another,outside};
  const app=express();app.use(express.json());
  for(const route of ['auth','pessoas','config','painel','campanhas','nivel4','acompanhamento','fornecedor','discipulado','usuarios','estrutura','cargos'])app.use('/api/'+route,require('../src/routes/'+route));
  app.use((err,req,res,next)=>{if(err.status>=400&&err.status<500)return res.status(err.status).json({erro:err.message});console.error(err);res.status(500).json({erro:'Erro interno no teste'});});
  await new Promise(resolve=>{server=app.listen(0,'127.0.0.1',resolve);});
  base='http://127.0.0.1:'+server.address().port;
});
after(async()=>{if(server)await new Promise(resolve=>server.close(resolve));await db.end();});
test('Prontidão do login não exige credenciais nem revela usuário',async()=>{
  const ready=await Promise.all([api('/auth/pronto',null),api('/auth/pronto',null)]);
  for(const response of ready){assert.equal(response.status,200);assert.deepEqual(response.data,{ok:true});}
});
test('Login e perfil real; usuário sem cidade não obtém escopo geral',async()=>{
  const r=await api('/auth/login',null,'POST',{login:'presidente@fixture.invalid',senha:'senha-fixture'});
  assert.equal(r.status,200,JSON.stringify(r.data));assert.ok(r.data.token);
  assert.equal((await api('/auth/login',null,'POST',{login:'presidente@fixture.invalid',senha:'incorreta'})).status,401);
  assert.equal((await api('/auth/me',fixture.missing)).status,200);
  assert.equal((await api('/painel/resumo',fixture.missing)).status,409);
  assert.equal((await api('/pessoas',null)).status,401);
});
test('Pessoas respeitam denominação, cidade e atribuição do nível 4',async()=>{
  for(const [user,expected] of [[fixture.president,2],[fixture.pastor,2],[fixture.coordinator,2],[fixture.leader,2],[fixture.external,1]]){
    const r=await api('/pessoas',user);assert.equal(r.status,200,JSON.stringify(r.data));assert.equal(r.data.length,expected);
  }
  assert.equal((await api('/pessoas/'+fixture.outside,fixture.president)).status,404);
  assert.equal((await api('/pessoas/'+fixture.sameCity,fixture.leader)).status,200);
  assert.equal((await api('/pessoas/'+fixture.another,fixture.president)).status,404);
});
test('Configuração local não altera padrão geral e filtra opções desativadas',async()=>{
  const x=await api('/config/'+fixture.origin+'/cidade',fixture.pastor,'POST',{ativo:false});
  assert.equal(x.status,200,JSON.stringify(x.data));
  const geral=await api('/config?tipo=COMO_CHEGOU&ativos=1',fixture.president);
  assert.ok(geral.data.some(i=>i.id===fixture.origin));
  const local=await api('/config?tipo=COMO_CHEGOU&ativos=1&cidade_id='+fixture.city,fixture.president);
  assert.equal(local.status,200,JSON.stringify(local.data));assert.ok(!local.data.some(i=>i.id===fixture.origin));
  assert.equal((await api('/config/'+fixture.origin,fixture.leader,'PUT',{nome:'Não autorizado'})).status,403);
  assert.equal((await api('/config/'+fixture.origin+'/cidade',fixture.pastor,'POST',{ativo:true})).status,200);
});
test('Relatório por período e congregação concilia totais e preserva escopo',async()=>{
  const path='/painel/relatorio?inicio=2026-01-01&fim=2026-02-28';
  const r=await api(path,fixture.president);
  assert.equal(r.status,200,JSON.stringify(r.data));assert.equal(r.data.totais.conversoes_periodo,2);
  assert.equal(r.data.mensal.reduce((a,v)=>a+v.convertidos,0),2);
  const local=await api(path+'&congregacao_id='+fixture.g,fixture.pastor);
  assert.equal(local.status,200,JSON.stringify(local.data));assert.equal(local.data.totais.convertidos,2);
  assert.equal((await api(path+'&cidade_id='+fixture.other,fixture.pastor)).status,403);
  assert.equal((await api(path,fixture.leader)).data.totais.convertidos,2);
});
test('Cadastrar convertido e reutilizar cadastro em campanha sem duplicar vínculo',async()=>{
  const p=await api('/pessoas',fixture.pastor,'POST',{nome:'Novo convertido teste',congregacao_id:fixture.g,como_chegou_id:fixture.origin,endereco:'Rua teste',numero:'S/N',data_conversao:'2026-01-10',cpf:'12345678901'});
  assert.equal(p.status,201,JSON.stringify(p.data));
  const duplicate=await api('/pessoas',fixture.pastor,'POST',{nome:'Duplicado',congregacao_id:fixture.g,como_chegou_id:fixture.origin,endereco:'Rua teste',numero:'S/N',data_conversao:'2026-01-10',cpf:'12345678901'});
  assert.equal(duplicate.status,409);
  const c=await api('/campanhas',fixture.pastor,'POST',{nome:'Campanha teste',local:'Sede',inicio:'2026-01-10',responsavel_id:fixture.pastor,equipe_ids:[fixture.pastor],congregacao_ids:[fixture.g]});
  assert.equal(c.status,201,JSON.stringify(c.data));
  const link='/campanhas/'+c.data.id+'/pessoas';
  assert.equal((await api(link,fixture.pastor,'POST',{pessoa_id:p.data.id})).status,201);
  assert.equal((await api(link,fixture.pastor,'POST',{pessoa_id:p.data.id})).status,200);
  assert.notEqual((await api(link,fixture.pastor,'POST',{pessoa_id:fixture.outside})).status,201);
});

test('Acompanhamento: filtros, atribuição e preservação do plano',async()=>{
  const p='/acompanhamento/pessoas/'+fixture.own;
  const base='/acompanhamento';
  const first=await api(base+'?filtro=PRIMEIRO_CONTATO',fixture.leader);
  assert.equal(first.status,200,JSON.stringify(first.data));
  assert.equal(first.data.total,3); // Nível 4 consulta toda sua cidade, conforme regra vigente.
  assert.equal(first.data.resumo.primeiro_contato,3);
  assert.equal(first.data.pessoas.find(x=>String(x.id)===String(fixture.own)).sem_responsavel,true);
  const today=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
  const plan=await api(p+'/plano',fixture.pastor,'PUT',{proxima_acao:'Visita de teste',proxima_acao_data:today});
  assert.equal(plan.status,200,JSON.stringify(plan.data));
  const options=await api(p+'/responsaveis',fixture.pastor);
  assert.equal(options.status,200,JSON.stringify(options.data));
  assert.ok(options.data.responsaveis.some(u=>String(u.id)===String(fixture.leader)));
  assert.equal((await api(p+'/responsavel',fixture.leader,'PUT',{responsavel_id:fixture.pastor})).status,403);
  assert.equal((await api(p+'/responsavel',fixture.pastor,'PUT',{responsavel_id:fixture.external})).status,400);
  const assign=await api(p+'/responsavel',fixture.pastor,'PUT',{responsavel_id:fixture.leader});
  assert.equal(assign.status,200,JSON.stringify(assign.data));
  const detail=await api(p,fixture.leader);
  assert.equal(detail.status,200,JSON.stringify(detail.data));
  assert.equal(detail.data.pessoa.proxima_acao,'Visita de teste');
  const agenda=await api(base+'?filtro=HOJE&responsavel_id='+fixture.leader,fixture.pastor);
  assert.equal(agenda.status,200,JSON.stringify(agenda.data));assert.equal(agenda.data.total,1);
  const record=await api(p+'/registros',fixture.leader,'POST',{tipo:'CONTATO',data:today,observacao:'Contato realizado no teste',concluir_acao:true});
  assert.equal(record.status,201,JSON.stringify(record.data));
  const done=await api(base+'?filtro=PRIMEIRO_CONTATO',fixture.leader);
  assert.equal(done.status,200,JSON.stringify(done.data));assert.equal(done.data.total,2);
  assert.ok(!done.data.pessoas.some(x=>String(x.id)===String(fixture.own)));
  assert.equal((await api(p,fixture.external)).status,404);
});

test('Fornecedor: plano, cliente com senha provisória e mensalidade sem duplicação',async()=>{
  const hash=await bcrypt.hash('senha-fixture',4);
  const vendor=await insert("INSERT INTO usuarios(nivel,nome,email,senha_hash) VALUES(0,'Fornecedor teste','fornecedor@fixture.invalid',$1)",[hash]);
  assert.equal((await api('/fornecedor/clientes',fixture.president)).status,403);
  const vendorLogin=await api('/auth/login',null,'POST',{login:'fornecedor@fixture.invalid',senha:'senha-fixture'});
  assert.equal(vendorLogin.status,200);assert.ok(vendorLogin.data.token);
  const vendorMe=await fetch(base+'/api/auth/me',{headers:{Authorization:'Bearer '+vendorLogin.data.token}});
  assert.equal(vendorMe.status,200);assert.equal((await vendorMe.json()).nivel,0);
  for(const path of ['/pessoas','/painel/resumo','/painel/niveis','/estrutura/cidades','/usuarios','/cargos','/config','/campanhas','/discipulado/curriculos','/nivel4/turmas','/acompanhamento/cuidado']){
    assert.equal((await api(path,vendor)).status,403,path);
  }

  const invalid=await api('/fornecedor/planos',vendor,'POST',{nome:'Inválido',preco_mensal:-10});
  assert.equal(invalid.status,400,JSON.stringify(invalid.data));
  const plan=await api('/fornecedor/planos',vendor,'POST',{nome:'Plano teste',preco_mensal:99.90,max_congregacoes:5});
  assert.equal(plan.status,201,JSON.stringify(plan.data));
  const client=await api('/fornecedor/clientes',vendor,'POST',{nome:'Igreja teste fornecedor',plano_id:plan.data.id,admin_nome:'Admin teste',admin_email:'novo@fixture.invalid',admin_senha:'provisoria-teste'});
  assert.equal(client.status,201,JSON.stringify(client.data));
  const login=await api('/auth/login',null,'POST',{login:'novo@fixture.invalid',senha:'provisoria-teste'});
  assert.equal(login.status,200);assert.equal(login.data.trocar_senha,true);
  const first=await api('/fornecedor/cobrancas/gerar',vendor,'POST',{dia_vencimento:10});
  assert.equal(first.status,200,JSON.stringify(first.data));assert.equal(first.data.geradas,1);
  const second=await api('/fornecedor/cobrancas/gerar',vendor,'POST',{dia_vencimento:10});
  assert.equal(second.status,200);assert.equal(second.data.geradas,0);
  const bills=await api('/fornecedor/cobrancas',vendor);
  assert.equal(bills.status,200);const bill=bills.data.find(b=>String(b.denominacao_id)===String(client.data.id));assert.ok(bill);assert.equal(Number(bill.valor),99.9);
  const paid=await api('/fornecedor/cobrancas/'+bill.id,vendor,'PUT',{status:'PAGA'});
  assert.equal(paid.status,200,JSON.stringify(paid.data));assert.ok(paid.data.pago_em);
  const summary=await api('/fornecedor/resumo',vendor);assert.equal(summary.status,200);assert.equal(Number(summary.data.recebido_mes),99.9);
  const reopened=await api('/fornecedor/cobrancas/'+bill.id,vendor,'PUT',{status:'ABERTA'});
  assert.equal(reopened.status,200);assert.equal(reopened.data.pago_em,null);
  assert.equal((await api('/fornecedor/planos/'+plan.data.id,vendor,'DELETE')).status,409);
  const admin=(await db.query('SELECT id FROM usuarios WHERE denominacao_id=$1 AND nivel=1',[client.data.id])).rows[0].id;
  assert.equal((await api('/auth/me',admin,'PUT',{senha_nova:'senha-pessoal-fixture'})).status,200);
  assert.equal((await api('/painel/resumo',admin)).status,200);
  assert.equal((await api('/pessoas/'+fixture.own,admin)).status,404);
  const body={nome:'Igreja teste fornecedor',plano_id:plan.data.id,status:'SUSPENSO'};
  assert.equal((await api('/fornecedor/clientes/'+client.data.id,vendor,'PUT',body)).status,200);
  assert.equal((await api('/painel/resumo',admin)).status,403);
  assert.equal((await api('/fornecedor/clientes/'+client.data.id,vendor,'PUT',{...body,status:'ATIVO'})).status,200);
  assert.equal((await api('/painel/resumo',admin)).status,200);

});

test('Discipulado completo: currículo, matrícula, aulas, chamada, prova, conclusão e reemissão',async()=>{
  const p=fixture.president,local=fixture.pastor,teacher=fixture.leader,other=fixture.external;
  const curr=await api('/discipulado/curriculos',p,'POST',{nome:'Formação teste',frequencia_minima:75,nota_minima:70,tentativas_prova:2});
  assert.equal(curr.status,201,JSON.stringify(curr.data));
  const cid=curr.data.id;
  const m=await api('/discipulado/curriculos/'+cid+'/modulos',p,'POST',{nome:'Módulo teste'});
  assert.equal(m.status,201,JSON.stringify(m.data));
  const lid=await api('/discipulado/modulos/'+m.data.id+'/licoes',p,'POST',{titulo:'Lição teste',perguntas:[
    {pergunta:'Questão A',opcoes:['Certa','Errada'],correta:0},{pergunta:'Questão B',opcoes:['Errada','Certa'],correta:1}
  ]});
  assert.equal(lid.status,201,JSON.stringify(lid.data));
  const today=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
  const t=await api('/nivel4/turmas',local,'POST',{curriculo_id:cid,congregacao_id:fixture.g,nome:'Turma de teste',professor_id:teacher,data_inicio:today});
  assert.equal(t.status,201,JSON.stringify(t.data));
  const tp='/nivel4/turmas/'+t.data.id;
  assert.equal((await api(tp+'/alunos',other)).status,404);
  const enrolled=await api(tp+'/alunos',local,'POST',{pessoa_id:fixture.own});
  assert.equal(enrolled.status,201,JSON.stringify(enrolled.data));
  const ep='/nivel4/alunos/'+enrolled.data.id;
  assert.equal((await api(tp+'/alunos/'+enrolled.data.id,local,'PUT',{status:'CONCLUIDO'})).status,400);
  assert.equal((await api(ep+'/diploma',local,'POST',{})).status,400);
  assert.equal((await api(tp+'/alunos',local,'POST',{pessoa_id:fixture.own})).status,409);
  const hash=await bcrypt.hash('aluno-prova-fixture',4);
  const aluno=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,5,$2,'Aluno prova','aluno-prova@fixture.invalid',$3)",[fixture.d,fixture.city,hash]);
  await db.query('UPDATE inscricoes_turma SET usuario_aluno_id=$1 WHERE id=$2',[aluno,enrolled.data.id]);
  await db.query("UPDATE turmas SET status='ATIVA' WHERE id=$1",[t.data.id]);
  const duplicateTeacher=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) SELECT denominacao_id,nivel,cidade_id,nome,'professor-homonimo@fixture.invalid',senha_hash FROM usuarios WHERE id=$1",[teacher]);
  const options=await api('/auth/niveis/usuarios',p);
  assert.equal(options.status,200);assert.ok([local,fixture.coordinator,teacher,aluno].every(id=>options.data.some(u=>String(u.id)===String(id))));
  assert.ok(!options.data.some(u=>String(u.id)===String(other)));
  const linked=options.data.find(u=>String(u.id)===String(teacher));
  const homonym=options.data.find(u=>String(u.id)===String(duplicateTeacher));
  assert.equal(linked.nome,homonym.nome);assert.equal(linked.registros,1);assert.equal(linked.matriculas_ativas,1);
  assert.equal(homonym.registros,0);
  assert.ok(linked.nomes_turmas.includes('Turma de teste'));
  assert.equal(options.data.find(u=>String(u.id)===String(aluno)).registros,1);
  await db.query('DELETE FROM usuarios WHERE id=$1',[duplicateTeacher]);
  assert.equal((await api('/auth/niveis/usuarios',teacher)).status,403);
  const foreignScope=(await db.query('SELECT denominacao_id,cidade_id FROM usuarios WHERE id=$1',[other])).rows[0];
  const foreignTeacher=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,4,$2,'Professor externo','professor-externo@fixture.invalid',$3)",[foreignScope.denominacao_id,foreignScope.cidade_id,hash]);
  assert.equal((await api('/auth/delegar',p,'POST',{usuario_id:foreignTeacher})).status,404);
  await db.query('DELETE FROM usuarios WHERE id=$1',[foreignTeacher]);
  const selectAs=async(target,previous=null)=>{
    const delegated=await api('/auth/delegar',p,'POST',{usuario_id:target,...(previous?{delegacao_anterior:previous}:{})});
    assert.equal(delegated.status,200,JSON.stringify(delegated.data));
    const profile=await apiToken('/auth/me',delegated.data.token);
    assert.equal(profile.status,200,JSON.stringify(profile.data));
    assert.equal(String(profile.data.id),String(target));
    assert.equal(String(profile.data.delegacao.presidente_id),String(p));
    assert.equal(profile.effective,String(target));
    const directProfile=(await api('/auth/me',target)).data;
    for(const key of ['id','nivel','nome','denominacao_id','cidade_id','cargo_id','permissoes'])assert.deepEqual(profile.data[key],directProfile[key],key);
    return {token:delegated.data.token,id:profile.data.delegacao.id,level:profile.data.nivel};
  };
  const equalData=async(target,mode,paths)=>{
    for(const path of paths){
      const real=await api(path,target);
      const acting=await apiToken(path,mode.token);
      assert.equal(real.status,200,path);
      assert.equal(acting.status,200,path);
      assert.equal(acting.effective,String(target),path);
      assert.deepEqual(acting.data,real.data,path);
    }
  };
  const pastoralPaths=['/painel/resumo?compacto=1','/pessoas','/discipulado/curriculos','/nivel4/turmas','/nivel4/professor/painel'];
  const localMode=await selectAs(local);assert.equal(localMode.level,2);
  await equalData(local,localMode,[...pastoralPaths,'/config/limpeza/solicitacoes','/config/limpeza/pendencias']);
  assert.equal((await apiToken('/pessoas/'+fixture.another,localMode.token)).status,404);
  const coordinatorMode=await selectAs(fixture.coordinator,localMode.id);assert.equal(coordinatorMode.level,3);
  await equalData(fixture.coordinator,coordinatorMode,pastoralPaths);
  assert.equal((await apiToken('/auth/me',localMode.token)).status,403);
  const teacherMode=await selectAs(teacher,coordinatorMode.id);assert.equal(teacherMode.level,4);
  assert.equal((await apiToken('/auth/niveis/usuarios',teacherMode.token)).status,403);
  const schedule=await apiToken(tp+'/aulas',teacherMode.token,'POST',{licao_id:lid.data.id,modulo_id:m.data.id,data_aula:today,hora_inicio:'00:00',hora_fim:'23:59',local:'Sala teste',tipo_aula:'HIBRIDA',link_live:'https://meet.google.com/teste',fonte_conteudo:'TEXTO',conteudo_aula:'Texto original do professor'});
  assert.equal(schedule.status,201,JSON.stringify(schedule.data));
  await equalData(teacher,teacherMode,pastoralPaths);
  const actualTeacher=await apiToken(tp+'/aulas',teacherMode.token);
  assert.ok(actualTeacher.data.aulas.some(a=>String(a.id)===String(schedule.data.id)));
  await equalData(teacher,teacherMode,[tp+'/aulas',tp+'/alunos']);
  const ap='/nivel4/aulas/'+schedule.data.id;
  assert.equal((await api(ap+'/chamada',other,'POST',{presencas:[{inscricao_id:enrolled.data.id,presente:true}]})).status,404);
  assert.equal(schedule.data.fonte_conteudo,'TEXTO');
  assert.equal((await api(ap+'/conteudo',other,'PUT',{fonte_conteudo:'LIVRO',conteudo_aula:'Livro, páginas 1–3'})).status,404);
  assert.equal((await api(ap+'/conteudo',teacher,'PUT',{fonte_conteudo:'LIVRO',conteudo_aula:'Livro, páginas 1–3'})).status,200);
  assert.equal((await api(ap+'/conteudo',teacher,'PUT',{fonte_conteudo:'TEXTO',conteudo_aula:''})).status,400);
  const learner=await api('/nivel4/aluno/me',aluno);
  assert.equal(learner.status,200);assert.equal(learner.data.aulas.find(a=>String(a.id)===String(schedule.data.id)).conteudo_aula,'Livro, páginas 1–3');
  const arquivo=await insert("INSERT INTO arquivos(denominacao_id,nome,tipo,tamanho,dados,criado_por) VALUES($1,'Teste PDF','application/pdf',5,$2,$3)",[fixture.d,Buffer.from('%PDF-'),teacher]);
  const outroArquivo=await insert("INSERT INTO arquivos(denominacao_id,nome,tipo,tamanho,dados,criado_por) VALUES($1,'PDF sem vínculo','application/pdf',5,$2,$3)",[fixture.d,Buffer.from('%PDF-'),teacher]);
  await db.query('UPDATE licoes SET slides_arquivo_id=$1 WHERE id=$2',[arquivo,lid.data.id]);
  assert.equal((await api('/discipulado/arquivos/'+arquivo+'/link',aluno)).status,200);
  assert.equal((await api('/discipulado/arquivos/'+outroArquivo+'/link',aluno)).status,404);
  assert.equal((await api('/nivel4/turmas/'+t.data.id+'/alunos',aluno)).status,403);
  const alunoMode=await selectAs(aluno,teacherMode.id);assert.equal(alunoMode.level,5);
  assert.equal((await apiToken('/auth/me',teacherMode.token)).status,403);
  assert.equal((await apiToken(tp+'/alunos',alunoMode.token)).status,403);
  assert.equal((await apiToken('/auth/me',alunoMode.token,'PUT',{telefone:'999'})).status,403);
  const join='/nivel4/aluno/me/aulas/'+schedule.data.id+'/participar';
  assert.equal((await apiToken(join,alunoMode.token,'POST',{matricula_id:enrolled.data.id})).status,200);
  await equalData(aluno,alunoMode,['/nivel4/aluno/me','/nivel4/aluno/me/avisos','/nivel4/comunicados']);
  const actualStudent=(await apiToken('/nivel4/aluno/me',alunoMode.token)).data;
  assert.equal(actualStudent.aulas.find(a=>String(a.id)===String(schedule.data.id)).presente,true);
  const audit=await db.query('SELECT presidente_id,gestor_id,rota FROM ide_delegacao_auditoria WHERE delegacao_id=ANY($1::uuid[]) ORDER BY id',[[teacherMode.id,alunoMode.id]]);
  assert.ok(audit.rows.some(x=>String(x.presidente_id)===String(p)&&String(x.gestor_id)===String(teacher)&&x.rota.endsWith('/aulas')));
  assert.ok(audit.rows.some(x=>String(x.presidente_id)===String(p)&&String(x.gestor_id)===String(aluno)&&x.rota.endsWith('/participar')));
  assert.equal((await apiToken('/auth/encerrar-delegacao',alunoMode.token,'POST')).status,200);
  assert.equal((await apiToken('/auth/me',alunoMode.token)).status,403);
  assert.equal((await api('/auth/me',p)).data.nivel,1);
  assert.equal((await api(join,aluno,'POST',{matricula_id:enrolled.data.id})).status,200);
  const marked=await api(ap+'/presencas',teacher);
  assert.equal(marked.data.alunos[0].presenca_automatica,true);
  assert.equal((await db.query('SELECT COUNT(*)::int n FROM presenca_aulas WHERE aula_id=$1 AND inscricao_id=$2',[schedule.data.id,enrolled.data.id])).rows[0].n,1);
  const attendance=await api(ap+'/chamada',teacher,'POST',{presencas:[{inscricao_id:enrolled.data.id,presente:false,presenca_alterada:false}]});
  assert.equal(attendance.status,200,JSON.stringify(attendance.data));
  assert.equal((await api(ap+'/presencas',teacher)).data.alunos[0].presente,true);
  const assessment=await api(ep+'/avaliacao',teacher);
  assert.equal(assessment.status,200,JSON.stringify(assessment.data));
  assert.equal(assessment.data.frequencia,100);assert.equal(assessment.data.perguntas.length,2);
  assert.ok(assessment.data.perguntas.every(q=>!('correta' in q)));
  const wrong=await api(ep+'/avaliacao',teacher,'POST',{versao:assessment.data.versao,respostas:[1,0]});
  assert.equal(wrong.status,201,JSON.stringify(wrong.data));assert.equal(wrong.data.nota,0);assert.equal(wrong.data.aprovado,false);
  assert.equal((await api(ep+'/concluir',teacher,'POST',{})).status,400);
  const digital='/nivel4/aluno/me/avaliacao/'+enrolled.data.id;
  const locked=await api(digital,aluno);assert.equal(locked.status,200);assert.equal(locked.data.pode_aplicar,false);assert.equal(locked.data.perguntas.length,0);
  assert.equal((await api(digital,other)).status,404);
  assert.equal((await api(ep+'/avaliacao-digital',teacher,'PUT',{liberada:true})).status,200);
  const notices=await api('/nivel4/aluno/me/avisos',aluno);assert.equal(notices.status,200,JSON.stringify(notices.data));const avaliacaoAviso=notices.data.avisos.find(a=>a.tipo==='AVALIACAO');assert.ok(avaliacaoAviso);assert.equal(avaliacaoAviso.lido_em,null);
  assert.equal((await api('/nivel4/aluno/me/avisos/ler',other,'PUT',{chave:avaliacaoAviso.chave})).status,404);
  assert.equal((await api('/nivel4/aluno/me/avisos/ler',aluno,'PUT',{chave:avaliacaoAviso.chave})).status,200);
  const lidos=await api('/nivel4/aluno/me/avisos',aluno);assert.equal(lidos.data.nao_lidos,notices.data.nao_lidos-1);assert.ok(lidos.data.avisos.find(a=>a.chave===avaliacaoAviso.chave).lido_em);
  assert.equal((await api('/nivel4/aluno/me/avisos/ler',aluno,'PUT',{chave:avaliacaoAviso.chave})).status,200);
  const unlocked=await api(digital,aluno);assert.equal(unlocked.status,200);assert.equal(unlocked.data.pode_aplicar,true);assert.ok(unlocked.data.perguntas.every(q=>!('correta' in q)));
  const right=await api(digital,aluno,'POST',{versao:unlocked.data.versao,respostas:[0,1]});
  assert.equal((await api(digital,aluno,'POST',{versao:unlocked.data.versao,respostas:[0,1]})).status,409);
  assert.equal(right.status,201,JSON.stringify(right.data));assert.equal(right.data.nota,100);assert.equal(right.data.aprovado,true);
  assert.equal((await api(ep+'/avaliacao',teacher,'POST',{versao:assessment.data.versao,respostas:[0,1]})).status,409);
  const finish=await api(ep+'/concluir',teacher,'POST',{});
  assert.equal(finish.status,200,JSON.stringify(finish.data));
  const diploma=await api(ep+'/diploma',teacher,'POST',{});
  assert.equal(diploma.status,201,JSON.stringify(diploma.data));assert.ok(diploma.data.numero);
  const again=await api(ep+'/diploma',teacher,'POST',{});
  assert.equal(again.status,200,JSON.stringify(again.data));assert.equal(again.data.numero,diploma.data.numero);
  assert.equal((await api(ep+'/diploma',other,'POST',{})).status,404);
  // Comunicação usa uma matrícula ativa para validar o destinatário.
  await db.query("UPDATE inscricoes_turma SET status='ATIVO' WHERE id=$1",[enrolled.data.id]);
  const deviceToken='fixture-device-token-not-a-real-fcm-registration';
  assert.equal((await api('/nivel4/push/dispositivo',aluno,'PUT',{token:deviceToken,plataforma:'ios'})).status,200);
  const message=await api('/nivel4/comunicados',teacher,'POST',{tipo:'ALUNO',destino_id:enrolled.data.id,titulo:'Aviso teste',mensagem:'Mensagem de teste'});
  assert.equal(message.status,201,JSON.stringify(message.data));assert.equal(message.data.destinatarios,1);
  const queued=(await db.query('SELECT usuario_id,estado FROM push_fila WHERE comunicado_id=$1',[message.data.id])).rows;
  assert.equal(queued.length,1);assert.equal(String(queued[0].usuario_id),String(aluno));assert.equal(queued[0].estado,'PENDENTE');
  await api('/nivel4/push/dispositivo',other,'DELETE',{token:deviceToken});
  assert.equal((await db.query('SELECT COUNT(*)::int AS n FROM push_dispositivos WHERE token=$1',[deviceToken])).rows[0].n,1);
  assert.equal((await api('/nivel4/push/dispositivo',aluno,'DELETE',{token:deviceToken})).status,200);
  assert.equal((await db.query('SELECT COUNT(*)::int AS n FROM push_fila WHERE comunicado_id=$1',[message.data.id])).rows[0].n,0);
  const inbox=await api('/nivel4/comunicados',aluno);assert.equal(inbox.status,200);assert.ok(inbox.data.comunicados.some(c=>String(c.id)===String(message.data.id)));
  assert.equal((await api('/nivel4/comunicados/'+message.data.id+'/ler',other,'PUT',{})).status,404);
  assert.equal(inbox.data.nao_lidos,1);
  const sent=await api('/nivel4/comunicados/enviados',teacher);
  assert.equal(sent.status,200,JSON.stringify(sent.data));
  assert.equal(sent.data.comunicados[0].destinatarios,1);assert.equal(sent.data.comunicados[0].nao_lidos,1);
  assert.equal((await api('/nivel4/comunicados/enviados/'+message.data.id,other)).status,404);
  assert.equal((await api('/nivel4/comunicados/enviados',aluno)).status,403);
  assert.equal((await api('/nivel4/comunicados/'+message.data.id+'/ler',aluno,'PUT',{})).status,200);
  const receipt=await api('/nivel4/comunicados/enviados/'+message.data.id,teacher);
  assert.equal(receipt.status,200,JSON.stringify(receipt.data));assert.equal(receipt.data.destinatarios.length,1);assert.ok(receipt.data.destinatarios[0].lido_em);
  assert.equal((await api('/nivel4/comunicados',aluno)).data.nao_lidos,0);
  assert.equal((await api('/nivel4/comunicados/enviados',teacher)).data.comunicados[0].lidos,1);
  assert.equal((await api('/nivel4/comunicados',aluno,'POST',{tipo:'TURMA',destino_id:t.data.id,titulo:'x',mensagem:'x'})).status,403);
  await db.query("UPDATE inscricoes_turma SET status='CONCLUIDO' WHERE id=$1",[enrolled.data.id]);
  const finalNotices=await api('/nivel4/aluno/me/avisos',aluno);
  assert.equal(finalNotices.status,200);assert.ok(finalNotices.data.avisos.some(a=>a.tipo==='CERTIFICADO'));assert.ok(finalNotices.data.avisos.some(a=>a.tipo==='RESULTADO'));
  const foreignNotices=await api('/nivel4/aluno/me/avisos',other);assert.equal(foreignNotices.status,200);assert.equal(foreignNotices.data.avisos.length,0);
  await db.query('UPDATE inscricoes_turma SET usuario_aluno_id=NULL WHERE id=$1',[enrolled.data.id]);
  assert.equal((await fetch(base+'/api/nivel4/seed-test',{headers:{Authorization:'Bearer '+gerarToken({id:teacher})}})).status,404);
});

test('Painel compacto conserva indicadores e série mensal completa',async()=>{
  for(const user of [fixture.president,fixture.pastor,fixture.coordinator,fixture.leader]){
    const full=await api('/painel/resumo',user);
    assert.equal(full.status,200,JSON.stringify(full.data));
    const small=await api('/painel/resumo?compacto=1',user);
    assert.equal(small.status,200,JSON.stringify(small.data));
    assert.deepEqual(small.data.funil,full.data.funil);
    assert.equal(full.data.mensal.length,12);
    assert.equal('mensal' in small.data,false);
    assert.equal('porCidade' in small.data,false);
    assert.ok(full.data.mensal.every(m=>Number.isInteger(m.convertidos)&&Number.isInteger(m.batizados)&&Number.isInteger(m.afastados)));
  }
});

test('Etapas: batismo autorizado, afastamento, retorno e histórico',async()=>{
  const path='/pessoas/'+fixture.sameCity+'/status';
  const today=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
  assert.equal((await api(path,fixture.coordinator,'POST',{status:'BATIZADO',data_batismo:today})).status,403);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'BATIZADO',data_batismo:'2099-01-01'})).status,400);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'DISCIPULADO'})).status,200);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'BATIZADO',data_batismo:today,confirmar:true})).status,400);
  const turma=(await db.query("SELECT id FROM turmas WHERE denominacao_id=$1 AND cidade_id=$2 AND nome='Turma de teste'",[fixture.d,fixture.city])).rows[0];
  assert.ok(turma);
  const inscricao=await insert("INSERT INTO inscricoes_turma(turma_id,pessoa_id,status,data_conclusao,prova_concluida) VALUES($1,$2,'CONCLUIDO',$3,true)",[turma.id,fixture.sameCity,today]);
  assert.ok(inscricao);
  const candidates=await api('/pessoas?status=BATISMO_PENDENTE',fixture.pastor);
  assert.equal(candidates.status,200);assert.ok(candidates.data.some(p=>String(p.id)===String(fixture.sameCity)&&p.preparacao_batismo==='AGUARDANDO'));
  assert.equal((await api(path,fixture.coordinator,'POST',{status:'BATISMO_AUTORIZAR',confirmar:true})).status,403);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'BATISMO_AGENDAR',data_prevista:today,local:'Sede'})).status,400);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'BATISMO_AUTORIZAR',confirmar:true})).status,200);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'BATISMO_AGENDAR',data_prevista:today,local:'Sede'})).status,200);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'BATIZADO',data_batismo:today})).status,400);
  const baptism=await api(path,fixture.pastor,'POST',{status:'BATIZADO',data_batismo:today,confirmar:true});
  assert.equal(baptism.status,200,JSON.stringify(baptism.data));
  const leave=await api(path,fixture.pastor,'POST',{status:'AFASTADO',data_afastamento:today,motivo:'Motivo fictício'});
  assert.equal(leave.status,200,JSON.stringify(leave.data));
  const detail='/acompanhamento/pessoas/'+fixture.sameCity;
  let r=await api(detail,fixture.pastor);
  assert.equal(r.data.pessoa.etapa_antes_afastar,'BATIZADO');
  assert.equal(r.data.pessoa.data_batismo,today);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'CONVERTIDO'})).status,400);
  assert.equal((await api(path,fixture.pastor,'POST',{status:'VOLTOU'})).status,200);
  r=await api(detail,fixture.pastor);
  assert.equal(r.data.pessoa.status,'BATIZADO');assert.equal(r.data.pessoa.data_batismo,today);
  assert.equal(r.data.pessoa.motivo_afastamento,null);
  assert.ok(r.data.historico.some(h=>h.tipo==='ETAPA'&&h.observacao.includes('AFASTADO')));
});
test('Guia inicial usa dados reais e etapas por nível',async()=>{
  for(const u of [fixture.president,fixture.pastor,fixture.coordinator]){
    const r=await api('/painel/passos',u);
    assert.equal(r.status,200,JSON.stringify(r.data));assert.ok(r.data.total>0);
    assert.equal(r.data.feitos,r.data.passos.filter(p=>p.feito).length);
  }
});

test('Edição parcial preserva cadastro e impede CPF duplicado',async()=>{
  const p=(await db.query("SELECT id,cpf,nome,congregacao_id FROM pessoas WHERE denominacao_id=$1 AND cpf='12345678901'",[fixture.d])).rows[0];
  assert.ok(p);
  const update=await api('/pessoas/'+p.id,fixture.pastor,'PUT',{telefone:'81900000000'});
  assert.equal(update.status,200,JSON.stringify(update.data));
  const after=await api('/pessoas/'+p.id,fixture.pastor);
  assert.equal(after.data.nome,p.nome);assert.equal(after.data.cpf,p.cpf);assert.equal(after.data.congregacao_id,p.congregacao_id);
  const created=await api('/pessoas',fixture.pastor,'POST',{nome:'Outro cadastro teste',congregacao_id:fixture.g,como_chegou_id:fixture.origin,endereco:'Rua teste',numero:'S/N',data_conversao:'2026-01-10'});
  assert.equal(created.status,201,JSON.stringify(created.data));
  assert.equal((await api('/pessoas/'+created.data.id,fixture.pastor,'PUT',{cpf:p.cpf})).status,409);
  assert.equal((await api('/pessoas/'+created.data.id,fixture.pastor,'PUT',{data_conversao:'2099-01-01'})).status,400);
  assert.equal((await api('/pessoas/'+p.id,fixture.pastor,'DELETE')).status,409);
  assert.equal((await api('/pessoas/'+created.data.id,fixture.pastor,'DELETE')).status,200);
});
test('Protege estrutura, formação e cargos de outra cidade',async()=>{
  const curriculum=(await db.query("SELECT id FROM curriculos WHERE denominacao_id=$1 AND nome='Formação teste'",[fixture.d])).rows[0];
  assert.equal((await api('/discipulado/curriculos/'+curriculum.id,fixture.president,'DELETE')).status,409);
  assert.equal((await api('/estrutura/cidades/'+fixture.other,fixture.president,'DELETE',{confirmar:true})).status,409);
  assert.equal((await api('/estrutura/congregacoes/'+fixture.g,fixture.president,'DELETE')).status,409);
  const cargo=await insert("INSERT INTO cargos(denominacao_id,cidade_id,nivel,nome) VALUES($1,$2,4,'Cargo da outra cidade')",[fixture.d,fixture.other]);
  const user=await api('/usuarios',fixture.pastor,'POST',{nome:'Cargo incompatível',nivel:4,fora_do_brasil:true,email:'cargo-teste@fixture.invalid',senha:'senha-fixture',cargo_id:cargo});
  assert.equal(user.status,400,JSON.stringify(user.data));
  assert.equal((await api('/usuarios/'+fixture.leader+'/permissoes',fixture.pastor,'GET')).status,200);
  const malformed=await api('/usuarios/'+fixture.coordinator+'/permissoes',fixture.pastor,'PUT',{permissoes:[{codigo:'inexistente',individual:true}]});
  assert.equal(malformed.status,400,JSON.stringify(malformed.data));
});

test('Agenda reúne compromissos sem cruzar denominações ou cidades',async()=>{
  const today=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
  const p='/acompanhamento/pessoas/'+fixture.own+'/plano';
  const plan=await api(p,fixture.pastor,'PUT',{proxima_acao:'Visita agendada na homologação',proxima_acao_data:today,responsavel_id:fixture.leader});
  assert.equal(plan.status,200,JSON.stringify(plan.data));
  const path='/acompanhamento/agenda?inicio='+today+'&fim='+today;
  const result=await api(path,fixture.pastor);
  assert.equal(result.status,200,JSON.stringify(result.data));
  assert.ok(result.data.eventos.some(e=>e.tipo==='ACAO'&&e.referencia===fixture.own));
  assert.ok(result.data.eventos.some(e=>e.tipo==='AULA'));
  const leader=await api(path,fixture.leader);
  assert.equal(leader.status,200);
  assert.ok(leader.data.eventos.some(e=>e.tipo==='ACAO'&&e.referencia===fixture.own));
  const other=await api(path,fixture.external);
  assert.equal(other.status,200);assert.equal(other.data.total,0);
  const city=await api(path+'&cidade_id='+fixture.other,fixture.pastor);
  assert.equal(city.status,200);assert.equal(city.data.total,0);
  assert.equal((await api('/acompanhamento/agenda?inicio=2026-01-01&fim=2026-12-31',fixture.pastor)).status,400);
});

test('Avisos apresentam contadores atuais e respeitam escopo',async()=>{
  for(const u of [fixture.president,fixture.pastor,fixture.coordinator,fixture.leader,fixture.external]){
    const alerts=await api('/acompanhamento/avisos',u);
    assert.equal(alerts.status,200,JSON.stringify(alerts.data));
    const r=await api('/acompanhamento?filtro=TODOS',u);
    assert.equal(r.status,200,JSON.stringify(r.data));
    for(const [a,b] of [['acoes_hoje','hoje'],['atrasados','atrasados'],['sem_responsavel','sem_responsavel'],['primeiro_contato','primeiro_contato']]){
      assert.equal(alerts.data[a],r.data.resumo[b],a);
    }
    for(const k of ['aulas_hoje','aulas_atrasadas','aulas_proximas','campanhas_hoje'])assert.ok(Number.isInteger(alerts.data[k])&&alerts.data[k]>=0,k);
  }
  const local=await api('/acompanhamento/avisos',fixture.pastor);
  assert.ok(local.data.acoes_hoje>=1);
  const other=await api('/acompanhamento/avisos',fixture.external);
  assert.equal(other.data.acoes_hoje,0);
});


test('Sino conserva pendências reais até resolver e respeita leituras antigas de informações',async()=>{
  const hoje=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
  const path='/acompanhamento/avisos';
  const pessoa=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,congregacao_id,criado_por,nome,data_conversao,proxima_acao_data) VALUES($1,$2,$3,$4,'Pendência teste',$5,$5)",[fixture.d,fixture.city,fixture.g,fixture.pastor,hoje]);
  const campanha=await insert("INSERT INTO campanhas(denominacao_id,cidade_id,nome,inicio,fim,status,criado_por) VALUES($1,$2,'Aviso campanha',$3,$3,'PLANEJADA',$4)",[fixture.d,fixture.city,hoje,fixture.pastor]);
  try{
    const before=await api(path,fixture.pastor);assert.equal(before.status,200);
    const work=before.data.avisos.find(a=>a.categoria==='sem_responsavel');
    const info=before.data.avisos.find(a=>a.categoria==='campanhas_hoje');
    assert.ok(work.exige_acao);assert.equal(info.exige_acao,false);
    assert.equal(before.data.total_sino,before.data.pendencias+before.data.nao_lidos);
    // Simula recibos persistidos pela versão anterior, antes da correção.
    await db.query("INSERT INTO ide_avisos_leituras(usuario_id,origem,chave) VALUES($1,'OPERACIONAL',$2),($1,'OPERACIONAL',$3) ON CONFLICT DO NOTHING",[fixture.pastor,work.chave,info.chave]);
    const legacy=await api(path,fixture.pastor);
    assert.equal(legacy.data.pendencias,before.data.pendencias);
    assert.equal(legacy.data.nao_lidos,before.data.nao_lidos-1);
    assert.equal(legacy.data.avisos.find(a=>a.categoria==='sem_responsavel').lido_em,null);
    assert.ok(legacy.data.avisos.find(a=>a.categoria==='campanhas_hoje').lido_em);
    assert.equal((await api(path+'/ler',fixture.pastor,'PUT',{chave:work.chave})).status,404);
    assert.equal((await api(path+'/ler',fixture.external,'PUT',{chave:info.chave})).status,404);
    assert.equal((await api(path+'/ler',fixture.pastor,'PUT',{chave:info.chave})).status,200);
    const other=await api(path,fixture.coordinator);
    assert.equal(other.data.avisos.find(a=>a.categoria==='campanhas_hoje').lido_em,null);
    const resolved=await api('/acompanhamento/pessoas/'+pessoa+'/responsavel',fixture.pastor,'PUT',{responsavel_id:fixture.leader});
    assert.equal(resolved.status,200,JSON.stringify(resolved.data));
    const after=await api(path,fixture.pastor);
    assert.equal(after.data.sem_responsavel,before.data.sem_responsavel-1);
    assert.equal(after.data.pendencias,before.data.pendencias-1);
    assert.equal(after.data.total_sino,legacy.data.total_sino-1);
    const nova=await insert("INSERT INTO campanhas(denominacao_id,cidade_id,nome,inicio,fim,status,criado_por) VALUES($1,$2,'Novo informativo',$3,$3,'PLANEJADA',$4)",[fixture.d,fixture.city,hoje,fixture.pastor]);
    try{
      const updated=await api(path,fixture.pastor);
      const novo=updated.data.avisos.find(a=>a.categoria==='campanhas_hoje');
      assert.notEqual(novo.chave,info.chave);assert.equal(novo.lido_em,null);
    }finally{await db.query('DELETE FROM campanhas WHERE id=$1',[nova]);}
  }finally{
    await db.query('DELETE FROM pessoas WHERE id=$1',[pessoa]);
    await db.query('DELETE FROM campanhas WHERE id=$1',[campanha]);
  }
});

test('Dois avisos do mesmo aluno têm leitura independente, persistente e restrita ao destinatário',async()=>{
  const den=fixture.d,cidade=fixture.city;
  const alunos=await insert("INSERT INTO usuarios(denominacao_id,cidade_id,nivel,nome,email,senha_hash) VALUES($1,$2,5,'Aluno leitura','leitura@fixture.invalid',$3)",[den,cidade,await bcrypt.hash('senha-fixture',4)]);
  const pessoa=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,congregacao_id,nome,criado_por,usuario_id) VALUES($1,$2,$3,'Aluno leitura',$4,$5)",[den,cidade,fixture.g,fixture.leader,alunos]);
  const curr=await insert("INSERT INTO curriculos(denominacao_id,cidade_id,nome) VALUES($1,$2,'Curso leitura')",[den,cidade]);
  try{
    const modulo=await insert("INSERT INTO modulos(curriculo_id,nome) VALUES($1,'Módulo leitura')",[curr]);
    const licao=await insert("INSERT INTO licoes(denominacao_id,cidade_id,modulo_id,titulo) VALUES($1,$2,$3,'Lição leitura')",[den,cidade,modulo]);
    const turma=await insert("INSERT INTO turmas(denominacao_id,cidade_id,congregacao_id,curriculo_id,nome,professor_id) VALUES($1,$2,$3,$4,'Turma leitura',$5)",[den,cidade,fixture.g,curr,fixture.leader]);
    await insert("INSERT INTO inscricoes_turma(turma_id,pessoa_id,usuario_aluno_id,avaliacao_digital_liberada) VALUES($1,$2,$3,TRUE)",[turma,pessoa,alunos]);
    await insert("INSERT INTO aulas_ministradas(turma_id,licao_id,modulo_id,data_aula,hora_inicio,hora_fim) VALUES($1,$2,$3,(NOW() AT TIME ZONE 'America/Recife')::date,'08:00','09:00')",[turma,licao,modulo]);
    const endpoint='/nivel4/aluno/me/avisos';
    const antes=await api(endpoint,alunos);assert.equal(antes.status,200,JSON.stringify(antes.data));
    assert.equal(antes.data.nao_lidos,2);
    const aula=antes.data.avisos.find(a=>a.tipo==='AULA'),avaliacao=antes.data.avisos.find(a=>a.tipo==='AVALIACAO');
    assert.ok(aula);assert.ok(avaliacao);assert.notEqual(aula.chave,avaliacao.chave);
    assert.equal((await api(endpoint+'/ler',fixture.external,'PUT',{chave:aula.chave})).status,404);
    assert.equal((await api(endpoint+'/ler',alunos,'PUT',{chave:aula.chave})).status,200);
    assert.equal((await api(endpoint+'/ler',alunos,'PUT',{chave:aula.chave})).status,200);
    const depois=await api(endpoint,alunos);assert.equal(depois.data.nao_lidos,1);
    assert.ok(depois.data.avisos.find(a=>a.chave===aula.chave).lido_em);
    assert.equal(depois.data.avisos.find(a=>a.chave===avaliacao.chave).lido_em,null);
    assert.equal((await db.query('SELECT professora_confirmou FROM aulas_ministradas WHERE turma_id=$1',[turma])).rows[0].professora_confirmou,false);
  }finally{
    await db.query('DELETE FROM curriculos WHERE id=$1',[curr]);
    await db.query('DELETE FROM pessoas WHERE id=$1',[pessoa]);
    await db.query('DELETE FROM usuarios WHERE id=$1',[alunos]);
  }
});

test('Painel gerencial filtra responsáveis e pastores sem ampliar escopo',async()=>{
  const path='/painel/relatorio?inicio=2026-01-01&fim=2026-12-31';
  for(const u of [fixture.president,fixture.pastor,fixture.leader,fixture.external]){
    const r=await api(path,u);
    assert.equal(r.status,200,JSON.stringify(r.data));
    assert.equal(r.data.equipe.reduce((n,x)=>n+x.convertidos,0),r.data.totais.convertidos);
    for(const o of r.data.opcoes.filter(x=>x.responsavel_id)){
      const filtered=await api(path+'&responsavel_id='+o.responsavel_id,u);
      assert.equal(filtered.status,200);
      assert.ok(filtered.data.equipe.every(x=>String(x.id)===String(o.responsavel_id)));
    }
  }
  const other=await api(path+'&responsavel_id='+fixture.external,fixture.pastor);
  assert.equal(other.status,200);assert.equal(other.data.totais.convertidos,0);
  assert.equal((await api(path+'&pastor_id=invalid',fixture.pastor)).status,400);
});


test('Produtividade contabiliza visitas e registros sem duplicar pessoas',async()=>{
  const today=new Date().toLocaleDateString('en-CA',{timeZone:'America/Recife'});
  const path='/painel/relatorio?inicio='+today+'&fim='+today;
  const before=await api(path,fixture.pastor);
  assert.equal(before.status,200,JSON.stringify(before.data));
  for(const tipo of ['VISITA','CONTATO','AULA']){
    const r=await api('/acompanhamento/pessoas/'+fixture.own+'/registros',fixture.pastor,'POST',{tipo,data:today,observacao:'Registro de produtividade teste'});
    assert.equal(r.status,201,JSON.stringify(r.data));
  }
  const after=await api(path,fixture.pastor);
  assert.equal(after.status,200,JSON.stringify(after.data));
  for(const k of ['visitas','contatos','aulas'])assert.equal(after.data.produtividade[k],before.data.produtividade[k]+1,k);
  assert.equal(after.data.produtividade.atividades,before.data.produtividade.atividades+3);
  assert.ok(after.data.produtividade.pessoas_acompanhadas-before.data.produtividade.pessoas_acompanhadas<=1);
  assert.equal(after.data.produtividade_equipe.reduce((n,a)=>n+a.atividades,0),after.data.produtividade.atividades);
  const external=await api(path,fixture.external);
  assert.equal(external.status,200);assert.equal(external.data.produtividade.atividades,0);
});


test('Evolução mensal de produtividade corresponde aos totais do período',async()=>{
  const today=new Date().toLocaleDateString('en-CA',{timeZone:'America/Recife'});
  const start=today.slice(0,7)+'-01';
  const path='/painel/relatorio?inicio='+start+'&fim='+today;
  for(const u of [fixture.pastor,fixture.leader,fixture.external]){
    const r=await api(path,u);assert.equal(r.status,200,JSON.stringify(r.data));
    assert.equal(r.data.produtividade_mensal.length,1);
    for(const k of ['visitas','contatos','aulas','atividades','pessoas_acompanhadas'])assert.equal(r.data.produtividade_mensal[0][k],r.data.produtividade[k]);
  }
});


test('Ficha individual agrega acompanhamento e frequência no escopo autorizado',async()=>{
  const path='/acompanhamento/pessoas/'+fixture.own;
  const r=await api(path,fixture.pastor);
  assert.equal(r.status,200,JSON.stringify(r.data));
  assert.ok(Array.isArray(r.data.formacao));assert.ok(Array.isArray(r.data.aulas));
  for(const k of ['visitas','contatos','aulas_individuais'])assert.ok(Number.isInteger(r.data.resumo[k]));
  const count=await db.query('SELECT COUNT(*)::int AS n FROM visitas WHERE pessoa_id=$1',[fixture.own]);
  assert.equal(r.data.resumo.visitas,count.rows[0].n);
  for(const f of r.data.formacao)assert.equal(f.presencas+f.faltas,f.frequencia_registrada);
  assert.equal((await api(path,fixture.external)).status,404);
});


test('Painel do professor usa apenas turmas próprias ou de auxiliar',async()=>{
  for(const u of [fixture.pastor,fixture.leader,fixture.external]){
    const r=await api('/nivel4/professor/painel',u);assert.equal(r.status,200,JSON.stringify(r.data));
    const expected=(await db.query('SELECT id FROM turmas WHERE professor_id=$1 OR co_professor_id=$1',[u])).rows.map(x=>String(x.id));
    assert.ok(r.data.turmas.every(t=>expected.includes(String(t.id))));
    assert.ok(r.data.aulas.every(a=>expected.includes(String(a.turma_id))));
    assert.equal(r.data.resumo.aulas_hoje,r.data.aulas.filter(a=>a.situacao==='HOJE').length);
  }
});


test('Área do aluno só retorna matrículas explicitamente vinculadas ao login',async()=>{
  const enrollment=(await db.query('SELECT id FROM inscricoes_turma WHERE pessoa_id=$1 ORDER BY id LIMIT 1',[fixture.own])).rows[0];
  assert.ok(enrollment);
  await db.query('UPDATE inscricoes_turma SET usuario_aluno_id=$1 WHERE id=$2',[fixture.leader,enrollment.id]);
  try{
    const r=await api('/nivel4/aluno/me',fixture.leader);assert.equal(r.status,200,JSON.stringify(r.data));
    assert.equal(r.data.matriculas.length,1);assert.equal(String(r.data.matriculas[0].id),String(enrollment.id));
    const other=await api('/nivel4/aluno/me?aluno_id='+enrollment.id,fixture.external);
    assert.equal(other.status,200);assert.equal(other.data.matriculas.length,0);assert.equal(other.data.aulas.length,0);assert.equal(other.data.materiais.length,0);
  }finally{await db.query('UPDATE inscricoes_turma SET usuario_aluno_id=NULL WHERE id=$1',[enrollment.id]);}
});


test('Nível 5 autentica mas não acessa nenhuma rota de gestão',async()=>{
  const hash=await bcrypt.hash('senha-aluno-teste',4);
  const u=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,5,$2,'Aluno teste','aluno5@fixture.invalid',$3)",[fixture.d,fixture.city,hash]);
  assert.equal((await api('/auth/login',null,'POST',{login:'aluno5@fixture.invalid',senha:'senha-aluno-teste'})).status,200);
  assert.equal((await api('/auth/me',u)).data.nivel,5);
  assert.equal((await api('/nivel4/aluno/me',u)).status,200);
  for(const path of ['/pessoas','/painel/resumo','/nivel4/turmas','/nivel4/professor/painel','/usuarios','/estrutura/cidades','/discipulado/curriculos'])assert.equal((await api(path,u)).status,403,path);
  assert.equal((await api('/nivel4/aluno/me/certificado/1',u)).status,404);
});

test('Eventos administrativos aparecem na agenda e respeitam cidade e responsável',async()=>{
 const path='/acompanhamento/agenda/eventos';
 const today=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
 const body={cidade_id:fixture.city,congregacao_id:fixture.g,responsavel_id:fixture.leader,categoria:'REUNIAO',titulo:'Reunião teste',inicio:today,fim:today,hora_inicio:'19:00',hora_fim:'20:00',status:'CONFIRMADO'};
 assert.equal((await api(path,fixture.leader,'POST',body)).status,403);
 const created=await api(path,fixture.pastor,'POST',body);
 assert.equal(created.status,201,JSON.stringify(created.data));
 const event=path+'/'+created.data.id;
 assert.equal((await api(event,fixture.external)).status,404);
 assert.equal((await api(event,fixture.leader)).status,200);
 assert.equal((await api(event,fixture.leader,'PUT',body)).status,403);
 const agenda=await api('/acompanhamento/agenda?inicio='+today+'&fim='+today,fixture.leader);
 assert.ok(agenda.data.eventos.some(e=>e.tipo==='REUNIAO'&&String(e.referencia)===String(created.data.id)));
 assert.equal((await api(event,fixture.pastor,'PUT',{...body,status:'CANCELADO'})).status,200);
 assert.equal((await api(event,fixture.pastor)).data.evento.status,'CANCELADO');
 assert.equal((await api(path,fixture.pastor,'POST',{...body,hora_fim:'18:00'})).status,400);
});

test('Tarefas delegadas: escopo, execução, histórico e agenda',async()=>{
 const path='/acompanhamento/tarefas';
 const today=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
 const body={cidade_id:fixture.city,responsavel_id:fixture.leader,titulo:'Tarefa de teste',prazo:today,prioridade:'ALTA'};
 assert.equal((await api(path,fixture.leader,'POST',body)).status,403);
 const created=await api(path,fixture.pastor,'POST',body);assert.equal(created.status,201,JSON.stringify(created.data));
 const ep=path+'/'+created.data.id;
 assert.equal((await api(ep,fixture.external)).status,404);
 assert.equal((await api(ep,fixture.leader)).status,200);
 const agenda=await api('/acompanhamento/agenda?inicio='+today+'&fim='+today,fixture.leader);assert.equal(agenda.status,200);assert.ok(agenda.data.eventos.some(e=>e.tipo==='TAREFA'&&String(e.referencia)===String(created.data.id)));
 assert.equal((await api(ep+'/status',fixture.leader,'PUT',{status:'CONCLUIDA'})).status,409);
 assert.equal((await api(ep+'/status',fixture.leader,'PUT',{status:'ANDAMENTO'})).status,200);
 assert.equal((await api(ep+'/status',fixture.leader,'PUT',{status:'CONCLUIDA',observacao:'Executada'})).status,200);
 const detail=await api(ep,fixture.leader);assert.equal(detail.data.tarefa.status,'CONCLUIDA');assert.equal(detail.data.historico.length,3);
 const performance=await api('/acompanhamento/tarefas/desempenho?inicio='+today+'&fim='+today+'&responsavel_id='+fixture.leader,fixture.pastor);
 assert.equal(performance.status,200,JSON.stringify(performance.data));assert.equal(performance.data.resumo.concluidas,1);assert.equal(performance.data.resumo.no_prazo,1);
 assert.equal(Number(performance.data.resumo.taxa_prazo),100);
 assert.equal((await api('/acompanhamento/tarefas/desempenho?inicio='+today+'&fim='+today,fixture.leader)).status,403);

});

test('Painel pastoral: indicadores reais e escopo por cidade',async()=>{
 const path='/painel/estrategico';
 const general=await api(path,fixture.president);assert.equal(general.status,200,JSON.stringify(general.data));
 const local=await api(path,fixture.pastor);assert.equal(local.status,200,JSON.stringify(local.data));
 const filtered=await api(path+'?cidade_id='+fixture.city,fixture.president);assert.equal(filtered.status,200);assert.deepEqual(filtered.data,local.data);
 assert.ok(general.data.pessoas.convertidos>=local.data.pessoas.convertidos);
 assert.equal((await api(path+'?cidade_id='+fixture.other,fixture.pastor)).status,403);
 assert.equal((await api(path,fixture.leader)).status,403);
 const summary=await api('/painel/resumo?compacto=1',fixture.pastor);assert.equal(local.data.pessoas.convertidos,summary.data.funil.convertidos);
});

test('Metas estratégicas: resultado automático e isolamento por cidade',async()=>{
 const path='/painel/metas';
 const today=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
 const body={cidade_id:fixture.city,indicador:'CONVERSOES',inicio:today,fim:today,meta:10};
 assert.equal((await api(path,fixture.leader,'PUT',body)).status,403);
 const a=await api(path,fixture.pastor,'PUT',body);assert.equal(a.status,200,JSON.stringify(a.data));
 const b=await api(path,fixture.pastor,'PUT',{...body,meta:12});assert.equal(b.status,200);assert.equal(String(a.data.id),String(b.data.id));
 const local=await api(path,fixture.pastor);assert.equal(local.status,200,JSON.stringify(local.data));assert.equal(local.data.metas.length,1);assert.equal(local.data.metas[0].meta,12);
 const expected=(await db.query('SELECT COUNT(*)::int n FROM pessoas WHERE denominacao_id=$1 AND cidade_id=$2 AND data_conversao=$3',[fixture.d,fixture.city,today])).rows[0].n;
 assert.equal(local.data.metas[0].realizado,expected);
 assert.equal((await api(path+'?cidade_id='+fixture.other,fixture.pastor)).status,403);
 assert.equal((await api(path,fixture.president)).data.metas.length,0);
 assert.equal((await api(path+'?cidade_id='+fixture.city,fixture.president)).data.metas.length,1);
});

test('Evangelismo: pessoas distintas e isolamento no consolidado',async()=>{
 const path='/campanhas/indicadores?inicio=2000-01-01&fim=2000-12-31';
 const empty=await api(path,fixture.pastor);assert.equal(empty.status,200,JSON.stringify(empty.data));
 assert.equal(empty.data.resumo.pessoas_vinculadas,0);
 const now=(await db.query("SELECT to_char((NOW() AT TIME ZONE 'America/Recife')::date,'YYYY-MM-DD') AS dia")).rows[0].dia;
 const query='/campanhas/indicadores?inicio='+now+'&fim='+now;
 const result=await api(query,fixture.pastor);assert.equal(result.status,200,JSON.stringify(result.data));
 assert.equal(result.data.resumo.pessoas_vinculadas,result.data.resumo.acompanhadas+result.data.resumo.sem_acompanhamento);
 const outside=await api(query+'&cidade_id='+fixture.other,fixture.pastor);assert.equal(outside.status,200);assert.equal(outside.data.resumo.pessoas_vinculadas,0);
 const leader=await api(query,fixture.leader);assert.equal(leader.status,200);assert.ok(leader.data.resumo.pessoas_vinculadas<=result.data.resumo.pessoas_vinculadas);
});

test('Visão territorial inclui cidades sem campanha e respeita escopo',async()=>{
 const path='/campanhas/territorio?inicio=2000-01-01&fim=2000-12-31';
 const r=await api(path,fixture.pastor);assert.equal(r.status,200,JSON.stringify(r.data));
 assert.equal(r.data.cidades.length,1);assert.equal(String(r.data.cidades[0].id),String(fixture.city));assert.equal(r.data.cidades[0].campanhas,0);
 assert.ok(r.data.bairros.every(b=>b.pessoas>=5));
 assert.equal((await api(path+'&cidade_id='+fixture.other,fixture.pastor)).status,403);
 assert.equal((await api(path,fixture.leader)).status,403);
 const general=await api(path,fixture.president);assert.equal(general.status,200);assert.ok(general.data.cidades.length>=r.data.cidades.length);
});

test('Supervisão presidencial: níveis e matrículas sem impersonação',async()=>{
 const levels=await api('/painel/niveis',fixture.president);assert.equal(levels.status,200,JSON.stringify(levels.data));
 assert.deepEqual(levels.data.niveis.map(x=>x.nivel),[1,2,3,4,5]);
 const students=await api('/painel/alunos-supervisao',fixture.president);assert.equal(students.status,200,JSON.stringify(students.data));
 assert.ok(students.data.alunos.every(x=>!('senha_hash' in x)&&!('cpf' in x)));
 for(const u of [fixture.pastor,fixture.coordinator,fixture.leader]){
 assert.equal((await api('/painel/niveis',u)).status,403);assert.equal((await api('/painel/alunos-supervisao',u)).status,403);
 }
});

test('Recuperação do fornecedor: código único, tentativas e revogação de sessão',async()=>{
 const crypto=require('node:crypto');
 process.env.RESEND_API_KEY='fixture-no-real-email';process.env.RECUPERACAO_EMAIL_DE='fixture@fixture.invalid';
 try{
 const email='fornecedor@fixture.invalid';
 const u=(await db.query('SELECT id FROM usuarios WHERE nivel=0 AND email=$1',[email])).rows[0];
 const codigo='01234567';
 const hash=crypto.createHmac('sha256',process.env.JWT_SECRET).update('fornecedor-reset:'+u.id+':'+codigo).digest('hex');
 await db.query("INSERT INTO fornecedor_recuperacao(usuario_id,codigo_hash,expira_em) VALUES($1,$2,NOW()+INTERVAL '15 minutes')",[u.id,hash]);
 const old=await api('/auth/login',null,'POST',{login:email,senha:'senha-fixture'});
 assert.equal(old.status,200);
 const path='/auth/fornecedor/redefinir',body={email,codigo,senha:'nova-senha-fixture'};
 assert.equal((await api(path,null,'POST',{...body,codigo:'99999999'})).status,400);
 assert.equal((await api(path,null,'POST',body)).status,200);
 assert.equal((await api(path,null,'POST',body)).status,400);
 assert.equal((await fetch(base+'/api/fornecedor/resumo',{headers:{Authorization:'Bearer '+old.data.token}})).status,401);
 assert.equal((await api('/auth/login',null,'POST',{login:email,senha:body.senha})).status,200);
 }finally{delete process.env.RESEND_API_KEY;delete process.env.RECUPERACAO_EMAIL_DE;}
});

test('Novidades: destinatários por nível e ciência persistente apenas para o usuário autenticado',async()=>{
 const id='central-novidades-20261223';
 const a=await api('/auth/novidades',fixture.president);
 const b=await api('/auth/novidades',fixture.pastor);
 assert.equal(a.status,200);assert.equal(b.status,200);
 assert.ok(a.data.some(n=>n.id==='gestor-local-20261223'));
 assert.ok(!b.data.some(n=>n.id==='gestor-local-20261223'));
 assert.equal((await api('/auth/novidades/'+id+'/ciencia',null,'PUT')).status,401);
 assert.equal((await api('/auth/novidades/gestor-local-20261223/ciencia',fixture.pastor,'PUT')).status,404);
 assert.equal((await api('/auth/novidades/'+id+'/ciencia',fixture.president,'PUT',{usuario_id:fixture.pastor})).status,200);
 assert.equal((await api('/auth/novidades/'+id+'/ciencia',fixture.president,'PUT')).status,200);
 assert.ok((await api('/auth/me',fixture.president)).data.novidades.find(n=>n.id===id).ciente_em);
 assert.equal((await api('/auth/novidades',fixture.pastor)).data.find(n=>n.id===id).ciente_em,null);
});
test('Gestão de usuários: hierarquia completa dentro da denominação e cidade',async()=>{
 const p=await api('/usuarios',fixture.president);
 const g=await api('/usuarios',fixture.pastor);
 const c=await api('/usuarios',fixture.coordinator);
 assert.equal(p.status,200);assert.equal(g.status,200);assert.equal(c.status,200);
 assert.ok(p.data.some(n=>n.id===fixture.pastor));
 assert.ok(p.data.some(n=>n.id===fixture.coordinator)&&p.data.some(n=>n.id===fixture.leader));
 assert.ok(g.data.some(n=>n.id===fixture.coordinator));
 assert.ok(g.data.some(n=>n.id===fixture.leader));
 assert.ok(c.data.some(n=>n.id===fixture.leader));
 assert.equal((await api('/usuarios/'+fixture.leader+'/permissoes',fixture.pastor)).status,200);
 assert.equal((await api('/usuarios/'+fixture.president+'/permissoes',fixture.pastor)).status,404);
});

test('Diretório estrutural retorna somente nomes e vínculos, sem dados de login',async()=>{
 const r=await api('/estrutura/responsaveis',fixture.president);
 assert.equal(r.status,200);
 assert.ok(r.data.some(x=>x.id===fixture.leader));
 assert.ok(r.data.every(x=>Object.keys(x).every(k=>['id','nome','nivel','cidade_id','ativo'].includes(k))));
 assert.ok(!r.data.some(x=>x.id===fixture.external));
 assert.equal((await api('/estrutura/responsaveis',fixture.leader)).status,403);
});

test('Limpeza presidencial: prévia sem exclusão, senha, isolamento e duas modalidades',async()=>{
 const d=await insert("INSERT INTO denominacoes(nome) VALUES('Limpeza fixture')");
 const hash=await bcrypt.hash('senha-fixture',4);
 const p=await insert("INSERT INTO usuarios(denominacao_id,nivel,nome,email,senha_hash) VALUES($1,1,'Presidente limpeza','limpeza@fixture.invalid',$2)",[d,hash]);
 const city=await insert("INSERT INTO cidades(denominacao_id,nome,estado) VALUES($1,'Cidade limpeza','PE')",[d]);
 const g=await insert("INSERT INTO congregacoes(denominacao_id,cidade_id,nome) VALUES($1,$2,'Congregação limpeza')",[d,city]);
 const gestor=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,2,$2,'Gestor limpeza','gestor-limpeza@fixture.invalid',$3)",[d,city,hash]);
 await insert("INSERT INTO pessoas(denominacao_id,cidade_id,congregacao_id,nome,data_conversao) VALUES($1,$2,$3,'Pessoa limpeza','2026-01-01')",[d,city,g]);
 const preview='/config/limpeza/previa',execute='/config/limpeza/executar';
 assert.equal((await api(preview,gestor,'POST',{modalidade:'GERAL'})).status,403);
 const first=await api(preview,p,'POST',{modalidade:'PARCIAL'});assert.equal(first.status,200,JSON.stringify(first.data));assert.equal(first.data.contagem.pessoas,undefined);
 const body={modalidade:'PARCIAL',chave:first.data.chave,confirmacao:first.data.frase,senha:'incorreta'};
 assert.equal((await api(execute,p,'POST',body)).status,403);
 assert.equal((await db.query('SELECT count(*)::int n FROM pessoas WHERE denominacao_id=$1',[d])).rows[0].n,1);
 assert.equal((await api(execute,p,'POST',{...body,senha:'senha-fixture'})).status,200);
 assert.equal((await db.query('SELECT count(*)::int n FROM pessoas WHERE denominacao_id=$1',[d])).rows[0].n,1);
 assert.equal((await db.query('SELECT count(*)::int n FROM usuarios WHERE denominacao_id=$1',[d])).rows[0].n,2);
 assert.equal((await db.query('SELECT count(*)::int n FROM congregacoes WHERE denominacao_id=$1',[d])).rows[0].n,1);
 const second=await api(preview,p,'POST',{modalidade:'GERAL'});assert.equal(second.status,200);
 const done=await api(execute,p,'POST',{modalidade:'GERAL',chave:second.data.chave,confirmacao:second.data.frase,senha:'senha-fixture'});assert.equal(done.status,200,JSON.stringify(done.data));
 assert.equal((await db.query('SELECT count(*)::int n FROM usuarios WHERE denominacao_id=$1',[d])).rows[0].n,1);
 assert.equal((await db.query('SELECT count(*)::int n FROM cidades WHERE denominacao_id=$1',[d])).rows[0].n,0);
 assert.equal((await db.query('SELECT count(*)::int n FROM pessoas WHERE id=$1',[fixture.outside])).rows[0].n,1);
 assert.equal((await db.query('SELECT count(*)::int n FROM ide_limpeza_auditoria WHERE denominacao_id=$1',[d])).rows[0].n,2);
});

test('Limpeza local respeita cidade e mantém conta do pastor; coordenadores e líderes não apagam estrutura',async()=>{
 const d=await insert("INSERT INTO denominacoes(nome) VALUES('Limpeza local fixture')");
 const hash=await bcrypt.hash('senha-fixture',4);
 const c1=await insert("INSERT INTO cidades(denominacao_id,nome,estado) VALUES($1,'Local A','PE')",[d]);
 const c2=await insert("INSERT INTO cidades(denominacao_id,nome,estado) VALUES($1,'Local B','PE')",[d]);
 const user=async(n,c,email,creator=null)=>insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash,criado_por) VALUES($1,$2,$3,'Conta limpeza',$4,$5,$6)",[d,n,c,email,hash,creator]);
 const pastor=await user(2,c1,'local-a@fixture.invalid');
 const outro=await user(2,c2,'local-b@fixture.invalid');
 const coord=await user(3,c1,'coord-a@fixture.invalid',pastor);
 const lider=await user(4,c1,'lider-a@fixture.invalid',coord);
 await db.query('UPDATE cidades SET responsavel_id=$1 WHERE id=$2',[pastor,c1]);
 const g=await insert("INSERT INTO congregacoes(denominacao_id,cidade_id,nome) VALUES($1,$2,'Congregação local')",[d,c1]);
 const p2=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,nome) VALUES($1,$2,'Outra cidade')",[d,c2]);
 const t1=await insert("INSERT INTO tarefas_equipes(denominacao_id,cidade_id,titulo,prazo,criado_por,responsavel_id) VALUES($1,$2,'Equipe A',CURRENT_DATE,$3,$3)",[d,c1,lider]);
 const t2=await insert("INSERT INTO tarefas_equipes(denominacao_id,cidade_id,titulo,prazo,criado_por,responsavel_id) VALUES($1,$2,'Pastor A',CURRENT_DATE,$3,$3)",[d,c1,pastor]);
 const preview='/config/limpeza/previa',execute='/config/limpeza/executar';
 assert.equal((await api(preview,coord,'POST',{modalidade:'GERAL'})).status,403);
 assert.equal((await api(preview,lider,'POST',{modalidade:'GERAL'})).status,403);
 assert.equal((await api(preview,outro,'POST',{modalidade:'GERAL'})).status,403);
 const a=await api(preview,coord,'POST',{modalidade:'PARCIAL'});assert.equal(a.status,200,JSON.stringify(a.data));assert.equal(a.data.contagem.tarefas_equipes,0);
 const b={modalidade:'PARCIAL',chave:a.data.chave,confirmacao:a.data.frase,senha:'senha-fixture'};
 assert.equal((await api(execute,lider,'POST',b)).status,409);
 assert.equal((await api(execute,coord,'POST',b)).status,200);
 assert.equal((await db.query('SELECT id FROM tarefas_equipes WHERE id=$1',[t1])).rowCount,1);
 assert.equal((await db.query('SELECT id FROM tarefas_equipes WHERE id=$1',[t2])).rowCount,1);
 const pres=await user(1,c1,'pres-local@fixture.invalid');
 assert.equal((await api(preview,pastor,'POST',{modalidade:'GERAL'})).status,403);
 assert.equal((await api('/config/limpeza/autorizar-cidade',pres,'POST',{cidade_id:c1})).status,410);
 await db.query("INSERT INTO ide_limpeza_autorizacao(denominacao_id,cidade_id,pastor_id,presidente_id,expira_em) VALUES($1,$2,$3,$4,NOW()+INTERVAL '24 hours')",[d,c1,pastor,pres]);
 assert.equal((await api(preview,pastor,'POST',{modalidade:'GERAL'})).status,403);
 const req=await api('/config/limpeza/solicitacoes',pastor,'POST',{motivo:'Reiniciar os testes da cidade'});
 assert.equal(req.status,200,JSON.stringify(req.data));
 const list=await api('/config/limpeza/solicitacoes',pres);
 assert.equal(list.status,200);assert.ok(list.data.solicitacoes.some(s=>s.id===req.data.id&&s.situacao==='PENDENTE'));
 assert.equal((await api('/config/limpeza/solicitacoes/'+req.data.id,pastor,'PUT',{decisao:'AUTORIZADA'})).status,403);
 assert.equal((await api('/config/limpeza/solicitacoes/'+req.data.id,pres,'PUT',{decisao:'AUTORIZADA'})).status,200);
 assert.equal((await db.query('SELECT id FROM congregacoes WHERE id=$1',[g])).rowCount,1);
 const q=await api(preview,pastor,'POST',{modalidade:'GERAL'});assert.equal(q.status,200,JSON.stringify(q.data));
 const done=await api(execute,pastor,'POST',{modalidade:'GERAL',chave:q.data.chave,confirmacao:q.data.frase,senha:'senha-fixture'});assert.equal(done.status,200,JSON.stringify(done.data));
 assert.equal((await db.query('SELECT id FROM congregacoes WHERE id=$1',[g])).rowCount,0);
 assert.equal((await api(preview,pastor,'POST',{modalidade:'GERAL'})).status,403);
 const nova=await api('/config/limpeza/solicitacoes',pastor,'POST',{motivo:'Nova limpeza independente'});assert.equal(nova.status,200);assert.notEqual(nova.data.id,req.data.id);
 assert.equal((await api('/config/limpeza/solicitacoes/'+nova.data.id+'/acao',pastor,'POST',{acao:'DESISTIR'})).status,200);
 assert.equal((await api('/config/limpeza/solicitacoes/'+nova.data.id,pres,'PUT',{decisao:'AUTORIZADA'})).status,409);
 const terceira=await api('/config/limpeza/solicitacoes',pastor,'POST',{motivo:'Teste de desistência após aprovação'});assert.equal(terceira.status,200);
 assert.equal((await api('/config/limpeza/solicitacoes/'+terceira.data.id,pres,'PUT',{decisao:'AUTORIZADA'})).status,200);
 assert.equal((await api('/config/limpeza/solicitacoes/'+terceira.data.id+'/acao',pastor,'POST',{acao:'DESISTIR'})).status,200);
 assert.equal((await api(preview,pastor,'POST',{modalidade:'GERAL'})).status,403);
 assert.equal((await db.query('SELECT id FROM usuarios WHERE id=$1',[pastor])).rowCount,1);
 assert.equal((await db.query('SELECT id FROM cidades WHERE id=$1',[c1])).rowCount,1);
 assert.equal((await db.query('SELECT id FROM pessoas WHERE id=$1',[p2])).rowCount,1);
 assert.equal((await db.query('SELECT id FROM usuarios WHERE id=$1',[outro])).rowCount,1);
});

test('Limpeza parcial presidencial não exclui tarefas de subordinados ou tarefas repassadas',async()=>{
 const d=fixture.d,c=fixture.city,p=fixture.president,g=fixture.pastor;
 const make=async(a,b)=>insert("INSERT INTO tarefas_equipes(denominacao_id,cidade_id,titulo,prazo,criado_por,responsavel_id) VALUES($1,$2,'Teste individual',CURRENT_DATE,$3,$4)",[d,c,a,b]);
 const own=await make(p,p),shared=await make(p,g),other=await make(g,g);
 const a=await api('/config/limpeza/previa',p,'POST',{modalidade:'PARCIAL'});assert.equal(a.status,200,JSON.stringify(a.data));
 const r=await api('/config/limpeza/executar',p,'POST',{modalidade:'PARCIAL',chave:a.data.chave,confirmacao:a.data.frase,senha:'senha-fixture'});assert.equal(r.status,200,JSON.stringify(r.data));
 assert.equal((await db.query('SELECT id FROM tarefas_equipes WHERE id=$1',[own])).rowCount,0);
 assert.equal((await db.query('SELECT id FROM tarefas_equipes WHERE id=ANY($1::bigint[])',[[shared,other]])).rowCount,2);
});

test('Cadastros auxiliares: consulta única preserva escopo e formato legado',async()=>{
 const lista=await api('/config',fixture.pastor);
 const completo=await api('/config?completo=1',fixture.pastor);
 assert.equal(lista.status,200);
 assert.equal(completo.status,200);
 assert.deepEqual(completo.data.itens.map(({em_uso,pode_excluir,...i})=>i),lista.data);
 assert.equal(completo.data.tipos.COMO_CHEGOU,'Como chegou');
});

test('Cadastro auxiliar: exclusão individual sem vínculo e proteção de origem',async()=>{
 const unused=await insert("INSERT INTO config_itens(denominacao_id,cidade_id,tipo,nome,criado_por) VALUES($1,$2,'COMO_CHEGOU','Sem movimento',$3)",[fixture.d,fixture.city,fixture.pastor]);
 const used=await insert("INSERT INTO config_itens(denominacao_id,cidade_id,tipo,nome,criado_por) VALUES($1,$2,'COMO_CHEGOU','Com movimento',$3)",[fixture.d,fixture.city,fixture.pastor]);
 await insert("INSERT INTO pessoas(denominacao_id,cidade_id,nome,como_chegou_id) VALUES($1,$2,'Vínculo protegido',$3)",[fixture.d,fixture.city,used]);
 const r=await api('/config?completo=1',fixture.pastor);
 assert.equal(r.data.itens.find(i=>String(i.id)===String(unused)).pode_excluir,true);
 assert.equal(r.data.itens.find(i=>String(i.id)===String(used)).pode_excluir,false);
 assert.equal((await api('/config/'+fixture.origin,fixture.pastor,'DELETE')).status,403);
 assert.equal((await api('/config/'+used,fixture.pastor,'DELETE')).status,409);
 assert.equal((await api('/config/'+unused,fixture.pastor,'DELETE')).status,200);
});

test('Encaminhamento de convertido para outra cidade não concede acesso ao autor',async()=>{
 const r=await api('/pessoas',fixture.leader,'POST',{cidade_id:fixture.other,congregacao_id:fixture.g2,nome:'Encaminhado',como_chegou_id:fixture.origin,endereco:'Rua',numero:'S/N',data_conversao:'2026-01-10',local_conversao:'Cidade A'});
 assert.equal(r.status,201,JSON.stringify(r.data));
 assert.equal((await api('/pessoas/'+r.data.id,fixture.leader)).status,404);
 assert.equal((await api('/pessoas/'+r.data.id,fixture.president)).status,404);
 assert.equal((await db.query('SELECT cidade_id FROM pessoas WHERE id=$1',[r.data.id])).rows[0].cidade_id,fixture.other);
});

test('Indicadores do início são exclusivos por etapa e as listas correspondem aos totais',async()=>{
 const u=fixture.pastor;
 const person=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,congregacao_id,criado_por,nome,data_conversao) VALUES($1,$2,$3,$4,'Teste de indicador exclusivo',CURRENT_DATE)",[fixture.d,fixture.city,fixture.g,u]);
 const keys=['convertidos','discipulados','batizados','afastados'];
 const states=['CONVERTIDO','DISCIPULADO','BATIZADO','AFASTADO'];
 const summary=async()=>{const r=await api('/painel/resumo?compacto=1',u);assert.equal(r.status,200,JSON.stringify(r.data));return r.data.funil;};
 const first=await summary();
 try{
 for(let i=0;i<states.length;i++){
  await db.query("UPDATE pessoas SET status=$2::varchar,etapa_antes_afastar=CASE WHEN $2::varchar='AFASTADO' THEN 'DISCIPULADO' ELSE NULL END WHERE id=$1",[person,states[i]]);
  const current=await summary();
  for(let j=0;j<keys.length;j++){
   assert.equal(current[keys[j]],first[keys[j]]-(j===0?1:0)+(j===i?1:0),keys[j]);
   const list=await api('/pessoas?status='+states[j],u);
   assert.equal(list.status,200);assert.equal(list.data.some(p=>String(p.id)===String(person)),i===j);
   assert.equal(list.data.length,current[keys[j]]);
  }
  assert.equal(current.convertidos_mes,first.convertidos_mes);
 }
 }finally{await db.query('DELETE FROM pessoas WHERE id=$1',[person]);}
});

test('Presidência administra usuários da denominação e coordenador vê docentes reais sem duplicar contas',async()=>{
 const hash=await bcrypt.hash('senha-fixture',4);
 const docente=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash,criado_por) VALUES($1,4,$2,'Professor de outro cadastro','docente-diretorio@fixture.invalid',$3,$4)",[fixture.d,fixture.city,hash,fixture.president]);
 const outro=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,4,$2,'Professor outra cidade','docente-outra-cidade@fixture.invalid',$3)",[fixture.d,fixture.other,hash]);
 const aluno=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,5,$2,'Aluno diretório','aluno-diretorio@fixture.invalid',$3)",[fixture.d,fixture.city,hash]);
 const lista=await api('/usuarios',fixture.coordinator);
 assert.equal(lista.status,200);
 const visivel=lista.data.find(x=>x.id===docente);
 assert.ok(visivel);
 assert.equal(visivel.gerenciavel,true);
 assert.ok(lista.data.some(x=>x.id===aluno));
 assert.ok(!lista.data.some(x=>x.id===outro));
 assert.equal((await api('/usuarios/'+outro,fixture.coordinator,'DELETE')).status,404);
 const professores=await api('/nivel4/professores',fixture.coordinator);
 assert.equal(professores.status,200);
 assert.ok(professores.data.professores.some(x=>x.id===docente));
 assert.ok(!professores.data.professores.some(x=>x.id===outro));
 assert.ok(!professores.data.professores.some(x=>x.id===aluno));
 assert.equal((await api('/nivel4/professor/cadastro',docente)).data.cadastrado,true);
 const painel=await api('/nivel4/turmas',fixture.coordinator);
 assert.ok(painel.data.professores.some(x=>x.id===docente));
 const geral=await api('/usuarios/cadastro-geral',fixture.president);
 assert.equal(geral.status,200);
 assert.equal(geral.data.find(x=>x.id===docente).gerenciavel,true);
 assert.ok(!geral.data.some(x=>x.id===fixture.external));
 assert.equal((await api('/usuarios/'+docente+'/permissoes',fixture.president)).status,200);
 assert.equal((await api('/usuarios/'+docente+'/permissoes',fixture.president,'PUT',{permissoes:[]})).status,200);
 const edicao={nivel:4,nome:'Professor preservado',email:'docente-diretorio@fixture.invalid',cidade_id:fixture.city,ativo:true};
 assert.equal((await api('/usuarios/'+docente,fixture.president,'PUT',edicao)).status,200);
 assert.equal((await api('/usuarios/'+docente,fixture.president,'PUT',{...edicao,nivel:0})).status,400);
 assert.equal((await api('/usuarios/'+aluno,fixture.president,'PUT',{nivel:5,nome:'Aluno atualizado',email:'aluno-diretorio@fixture.invalid',cidade_id:fixture.city})).status,200);
 assert.equal((await api('/usuarios/'+aluno,fixture.coordinator,'PUT',{nivel:3,nome:'Aluno atualizado',email:'aluno-diretorio@fixture.invalid',cidade_id:fixture.city})).status,400);
 assert.equal((await api('/usuarios/'+fixture.external,fixture.president,'DELETE')).status,404);
 assert.equal((await api('/usuarios/'+fixture.president,fixture.president,'DELETE')).status,400);
 assert.equal((await api('/usuarios/'+docente,fixture.president,'DELETE')).status,200);
 const desativado=(await db.query('SELECT ativo,nome FROM usuarios WHERE id=$1',[docente])).rows[0];
 assert.deepEqual(desativado,{ativo:false,nome:'Professor preservado'});
 assert.ok(!(await api('/nivel4/professores',fixture.coordinator)).data.professores.some(x=>x.id===docente));
 assert.equal((await api('/usuarios/'+docente,fixture.president,'PUT',edicao)).status,200);
 assert.ok((await api('/nivel4/professores',fixture.coordinator)).data.professores.some(x=>x.id===docente));
});

test('Coordenador exclui professor inativo e aluno com prévia, senha e histórico delimitado',async()=>{
 const hash=await bcrypt.hash('senha-fixture',4);
 const make=(nivel,city,email,ativo=true)=>insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash,ativo,criado_por) VALUES($1,$2,$3,$4,$5,$6,$7,$8)",[fixture.d,nivel,city,'Conta exclusão',email,hash,ativo,fixture.president]);
 const teacher=await make(4,fixture.city,'prof-purge@fixture.invalid',false);
 const student=await make(5,fixture.city,'student-purge@fixture.invalid');
 const other=await make(4,fixture.other,'outside-purge@fixture.invalid');
 const cur=await insert("INSERT INTO curriculos(denominacao_id,nome) VALUES($1,'Currículo exclusão')",[fixture.d]);
 const mod=await insert("INSERT INTO modulos(curriculo_id,nome) VALUES($1,'Módulo exclusão')",[cur]);
 const lesson=await insert("INSERT INTO licoes(denominacao_id,modulo_id,titulo) VALUES($1,$2,'Lição exclusão')",[fixture.d,mod]);
 const turma=await insert("INSERT INTO turmas(denominacao_id,cidade_id,curriculo_id,nome,professor_id) VALUES($1,$2,$3,'Turma a excluir',$4)",[fixture.d,fixture.city,cur,teacher]);
 const shared=await insert("INSERT INTO turmas(denominacao_id,cidade_id,curriculo_id,nome,professor_id,co_professor_id) VALUES($1,$2,$3,'Turma a preservar',$4,$5)",[fixture.d,fixture.city,cur,fixture.leader,teacher]);
 const ins=await insert("INSERT INTO inscricoes_turma(turma_id,pessoa_id,usuario_aluno_id) VALUES($1,$2,$3)",[turma,fixture.own,student]);
 const ins2=await insert("INSERT INTO inscricoes_turma(turma_id,pessoa_id,usuario_aluno_id) VALUES($1,$2,$3)",[shared,fixture.own,student]);
 const a=await insert("INSERT INTO aulas_ministradas(turma_id,licao_id,modulo_id,data_aula,criado_por) VALUES($1,$2,$3,CURRENT_DATE,$4)",[turma,lesson,mod,teacher]);
 await insert("INSERT INTO presenca_aulas(aula_id,inscricao_id,presente) VALUES($1,$2,true)",[a,ins]);
 const path=id=>'/usuarios/'+id+'/exclusao';
 assert.equal((await api(path(other)+'/previa',fixture.coordinator,'POST',{})).status,404);
 assert.equal((await api(path(fixture.pastor)+'/previa',fixture.coordinator,'POST',{})).status,404);
 assert.equal((await api(path(teacher)+'/previa',fixture.leader,'POST',{})).status,404);
 let p=await api(path(teacher)+'/previa',fixture.coordinator,'POST',{});
 assert.equal(p.status,200,JSON.stringify(p.data));assert.equal(p.data.contagem.turmas,1);assert.equal(p.data.contagem.inscricoes_turma,1);assert.equal(p.data.contagem.aulas_ministradas,1);assert.equal(p.data.contagem.presenca_aulas,1);assert.equal(p.data.contagem.turmas_auxiliar,1);
 const body=()=>({chave:p.data.chave,confirmacao:p.data.frase,senha:'senha-fixture'});
 assert.equal((await api(path(teacher)+'/executar',fixture.coordinator,'POST',{...body(),confirmacao:'x'})).status,400);
 assert.equal((await api(path(teacher)+'/executar',fixture.coordinator,'POST',{...body(),senha:'errada'})).status,403);
 assert.equal((await api(path(student)+'/executar',fixture.coordinator,'POST',body())).status,409);
 await insert("INSERT INTO pessoa_acompanhamentos(pessoa_id,usuario_id,tipo,observacao) VALUES($1,$2,'CONTATO','Teste novo após prévia')",[fixture.own,teacher]);
 assert.equal((await api(path(teacher)+'/executar',fixture.coordinator,'POST',body())).status,409);
 p=await api(path(teacher)+'/previa',fixture.coordinator,'POST',{});
 const done=await api(path(teacher)+'/executar',fixture.coordinator,'POST',body());
 assert.equal(done.status,200,JSON.stringify(done.data));
 assert.equal((await db.query('SELECT 1 FROM usuarios WHERE id=$1',[teacher])).rowCount,0);
 assert.equal((await db.query('SELECT 1 FROM turmas WHERE id=$1',[turma])).rowCount,0);
 assert.equal((await db.query('SELECT co_professor_id FROM turmas WHERE id=$1',[shared])).rows[0].co_professor_id,null);
 assert.equal((await db.query('SELECT 1 FROM pessoas WHERE id=$1',[fixture.own])).rowCount,1);
 assert.equal((await db.query('SELECT 1 FROM usuarios WHERE id=$1',[student])).rowCount,1);
 assert.equal((await db.query('SELECT 1 FROM inscricoes_turma WHERE id=$1',[ins2])).rowCount,1);
 p=await api(path(student)+'/previa',fixture.coordinator,'POST',{});
 assert.equal(p.status,200);assert.equal(p.data.contagem.inscricoes_turma,1);
 assert.equal((await api(path(student)+'/executar',fixture.coordinator,'POST',body())).status,200);
 assert.equal((await db.query('SELECT 1 FROM inscricoes_turma WHERE id=$1',[ins2])).rowCount,0);
 assert.equal((await db.query('SELECT 1 FROM turmas WHERE id=$1',[shared])).rowCount,1);
 assert.equal((await db.query('SELECT 1 FROM pessoas WHERE id=$1',[fixture.own])).rowCount,1);
 assert.equal((await db.query('SELECT 1 FROM licoes WHERE id=$1',[lesson])).rowCount,1);
 assert.equal((await db.query('SELECT 1 FROM ide_usuario_exclusao_auditoria WHERE alvo_id IN ($1,$2)',[teacher,student])).rowCount,2);
});

test('Matriz 1 a 4 gerencia subordinados e usa telefone da pessoa vinculada',async()=>{
 const hash=await bcrypt.hash('senha-fixture',4);
 const make=(nivel,city,email)=>insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,$2,$3,'Conta hierarquia',$4,$5)",[fixture.d,nivel,city,email,hash]);
 const p=await make(1,null,'presidente-hierarquia@fixture.invalid');
 const coord=await make(3,fixture.city,'coordenador-hierarquia@fixture.invalid');
 const aluno=await make(5,fixture.city,'aluno-hierarquia@fixture.invalid');
 const outro=await make(5,fixture.city,'aluno-outra-turma@fixture.invalid');
 const pe=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,nome,telefone) VALUES($1,$2,'Aluno telefone','81999999999')",[fixture.d,fixture.city]);
 const cur=await insert("INSERT INTO curriculos(denominacao_id,nome) VALUES($1,'Currículo hierarquia')",[fixture.d]);
 const turma=await insert("INSERT INTO turmas(denominacao_id,cidade_id,curriculo_id,nome,professor_id) VALUES($1,$2,$3,'Turma hierarquia',$4)",[fixture.d,fixture.city,cur,fixture.leader]);
 await insert("INSERT INTO inscricoes_turma(turma_id,pessoa_id,usuario_aluno_id) VALUES($1,$2,$3)",[turma,pe,aluno]);
 const list=await api('/usuarios',fixture.leader);
 assert.equal(list.status,200);assert.equal(list.data.find(x=>x.id===aluno).whatsapp,'81999999999');
 assert.ok(!list.data.some(x=>x.id===outro||x.id===coord||x.id===fixture.leader));
 const general=await api('/usuarios/cadastro-geral',fixture.pastor);
 assert.equal(general.data.find(x=>x.id===aluno).whatsapp,'81999999999');
 assert.ok(general.data.some(x=>x.id===outro));
 assert.equal((await api('/usuarios/'+aluno,fixture.leader,'PUT',{nivel:5,nome:'Aluno editado',email:'aluno-hierarquia@fixture.invalid',cidade_id:fixture.city})).status,200);
 const path=id=>'/usuarios/'+id+'/exclusao';
 assert.equal((await api(path(outro)+'/previa',fixture.leader,'POST',{})).status,404);
 assert.equal((await api(path(fixture.pastor)+'/previa',fixture.pastor,'POST',{})).status,400);
 assert.equal((await api(path(fixture.president)+'/previa',fixture.president,'POST',{})).status,400);
 for(const [manager,target] of [[fixture.leader,aluno],[fixture.pastor,coord],[fixture.president,p]]){
  const prev=await api(path(target)+'/previa',manager,'POST',{});
  assert.equal(prev.status,200,JSON.stringify(prev.data));
  const done=await api(path(target)+'/executar',manager,'POST',{chave:prev.data.chave,confirmacao:prev.data.frase,senha:'senha-fixture'});
  assert.equal(done.status,200,JSON.stringify(done.data));
  assert.equal((await db.query('SELECT 1 FROM usuarios WHERE id=$1',[target])).rowCount,0);
 }
 assert.equal((await db.query('SELECT 1 FROM pessoas WHERE id=$1',[pe])).rowCount,1);
 assert.equal((await db.query('SELECT 1 FROM turmas WHERE id=$1',[turma])).rowCount,1);
 assert.equal((await db.query('SELECT 1 FROM usuarios WHERE id=$1',[outro])).rowCount,1);
});

test('Todos os níveis editam o próprio perfil sem alterar escopo; aluno atualiza pessoa vinculada',async()=>{
 const hash=await bcrypt.hash('senha-fixture',4);
 const ids=[];
 for(let n=0;n<=5;n++){
  const id=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,$2,$3,'Nome anterior',$4,$5)",[n===0?null:fixture.d,n,n===0?null:fixture.city,'perfil-'+n+'@fixture.invalid',hash]);
  ids.push(id);
  const r=await api('/auth/me',id,'PUT',{nome:'Novo nome '+n,telefone:'81912345678',nascimento:'1990-02-15'});
  assert.equal(r.status,200,JSON.stringify(r.data));
  const me=await api('/auth/me',id);
  assert.equal(me.status,200);assert.equal(me.data.nome,'Novo nome '+n);assert.equal(me.data.telefone,'81912345678');assert.equal(me.data.nascimento,'1990-02-15');assert.equal(me.data.nivel,n);
  assert.equal((await api('/auth/me',id,'PUT',{nivel:1,denominacao_id:fixture.d})).status,403);
  assert.equal((await api('/auth/me',id,'PUT',{email:'novo-'+n+'@fixture.invalid'})).status,400);
  assert.equal((await api('/auth/me',id,'PUT',{email:'novo-'+n+'@fixture.invalid',senha_atual:'senha-fixture'})).status,200);
  assert.equal((await api('/auth/me',id)).data.email,'novo-'+n+'@fixture.invalid');
 }
 const aluno=ids[5];
 const cur=await insert("INSERT INTO curriculos(denominacao_id,nome) VALUES($1,'Currículo perfil')",[fixture.d]);
 const turma=await insert("INSERT INTO turmas(denominacao_id,cidade_id,curriculo_id,nome,professor_id) VALUES($1,$2,$3,'Turma perfil',$4)",[fixture.d,fixture.city,cur,fixture.leader]);
 const pe=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,nome,cpf,telefone) VALUES($1,$2,'Pessoa vinculada','529.982.247-25','81900000000')",[fixture.d,fixture.city]);
 await insert("INSERT INTO inscricoes_turma(turma_id,pessoa_id,usuario_aluno_id) VALUES($1,$2,$3)",[turma,pe,aluno]);
 assert.equal((await api('/auth/me',aluno)).data.pessoa_perfil.bairro,null);
 const r=await api('/auth/me',aluno,'PUT',{nome:'Aluno atualizado',cpf:'52998224725',bairro:'Bairro novo',endereco:'Rua nova',numero:'10',telefone:'81987654321',senha_atual:'senha-fixture'});
 assert.equal(r.status,200,JSON.stringify(r.data));
 const me=await api('/auth/me',aluno);
 assert.equal(me.data.cpf_proprio,'52998224725');assert.equal(me.data.pessoa_perfil.endereco,'Rua nova');
 const pessoa=(await db.query('SELECT nome,cpf,bairro,endereco,numero,telefone FROM pessoas WHERE id=$1',[pe])).rows[0];
 assert.deepEqual(pessoa,{nome:'Aluno atualizado',cpf:'52998224725',bairro:'Bairro novo',endereco:'Rua nova',numero:'10',telefone:'81987654321'});
 assert.equal((await api('/auth/me',ids[4],'PUT',{cpf:'52998224725',senha_atual:'senha-fixture'})).status,409);
 assert.equal((await api('/auth/me',aluno,'PUT',{cpf:'11111111111',senha_atual:'senha-fixture'})).status,400);
 assert.equal((await api('/auth/me',aluno,'PUT',{nascimento:'2025-02-31'})).status,400);
 assert.equal((await api('/auth/me',aluno,'PUT',{foto:null})).status,200);
 assert.equal((await api('/auth/me',aluno)).data.nome,'Aluno atualizado');
});

test('Cadastro geral presidencial retorna exatamente todos os usuários da denominação, inclusive inativos e sem cidade',async()=>{
 const hash=await bcrypt.hash('senha-fixture',4);
 const ids=[];
 for(let n=1;n<=5;n++){
  const x=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash,ativo) VALUES($1,$2,$3,$4,$5,$6,$7)",[fixture.d,n,n===1?null:fixture.other,'Diretório '+n,'todos-'+n+'@fixture.invalid',hash,n!==5]);
  ids.push(x);
 }
 const a=await api('/usuarios',fixture.president),b=await api('/usuarios/cadastro-geral',fixture.president);
 assert.equal(a.status,200);assert.equal(b.status,200);
 const expected=(await db.query('SELECT id FROM usuarios WHERE denominacao_id=$1 AND nivel BETWEEN 1 AND 5 ORDER BY id',[fixture.d])).rows.map(x=>String(x.id)).sort();
 assert.deepEqual(a.data.map(x=>String(x.id)).sort(),expected);
 assert.deepEqual(b.data.map(x=>String(x.id)).sort(),expected);
 assert.ok(ids.every(id=>b.data.some(x=>x.id===id)));
 assert.equal(b.data.find(x=>x.id===ids[0]).cidade_id,null);
 assert.equal(b.data.find(x=>x.id===ids[4]).ativo,false);
 assert.ok(!b.data.some(x=>x.id===fixture.external));
});

test('Identidades iguais em denominações distintas não vazam nem geram conflito; login exige código quando ambíguo',async()=>{
 const outside=(await db.query('SELECT denominacao_id,cidade_id FROM usuarios WHERE id=$1',[fixture.external])).rows[0];
 const hashA=await bcrypt.hash('senha-conta-a',4),hashB=await bcrypt.hash('senha-conta-b',4);
 const cpf='11144477735',email='mesmo-login@fixture.invalid';
 const a=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,1,$2,'Presidente A','pres-a-isolado@fixture.invalid',$3)",[fixture.d,fixture.city,hashA]);
 const b=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,cpf,senha_hash) VALUES($1,1,$2,'Presidente B',$3,$4,$5)",[outside.denominacao_id,outside.cidade_id,email,cpf,hashB]);
 const busca=await api('/usuarios/localizar-cpf',a,'POST',{cpf});
 assert.equal(busca.status,200);assert.deepEqual(busca.data,{encontrado:false,indisponivel:false});
 const p=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,nome,cpf) VALUES($1,$2,'Pessoa A isolada',$3)",[fixture.d,fixture.city,cpf]);
 const existentes=await api('/usuarios/pessoas-existentes?busca=Pessoa A isolada',a);
 assert.equal(existentes.data.find(x=>x.id===p).tem_usuario,false);
 const detalhe=await api('/usuarios/pessoas-existentes/'+p,a);
 assert.equal(detalhe.data.tem_usuario,undefined);
 // CPF da pessoa acima não deve ser apropriado por outra conta. O CPF será informado ao perfil antes de criar outra pessoa.
 await db.query('DELETE FROM pessoas WHERE id=$1',[p]);
 assert.equal((await api('/auth/me',a,'PUT',{email,cpf,senha_atual:'senha-conta-a'})).status,200);
 assert.equal((await api('/auth/me',b)).data.email,email);
 const c=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,1,$2,'Presidente C','pres-c-isolado@fixture.invalid',$3)",[fixture.d,fixture.city,hashA]);
 assert.equal((await api('/auth/me',c,'PUT',{email,senha_atual:'senha-conta-a'})).status,409);
 assert.equal((await api('/auth/me',c,'PUT',{cpf,senha_atual:'senha-conta-a'})).status,409);
 assert.equal((await api('/auth/login',null,'POST',{login:email,senha:'senha-conta-a'})).status,401);
 assert.equal((await api('/auth/login',null,'POST',{login:cpf,senha:'senha-conta-b'})).status,401);
 for(const [den,senha,id] of [[fixture.d,'senha-conta-a',a],[outside.denominacao_id,'senha-conta-b',b]]){
   const login=await api('/auth/login',null,'POST',{login:email,senha,denominacao_id:den});
   assert.equal(login.status,200,JSON.stringify(login.data));
   const me=await apiToken('/auth/me',login.data.token);
   assert.equal(me.data.id,id);assert.equal(me.data.denominacao_id,den);
   const rows=await apiToken('/usuarios/cadastro-geral',login.data.token);
   assert.ok(rows.data.some(u=>u.id===id));assert.ok(!rows.data.some(u=>u.id===(id===a?b:a)));
 }
 assert.equal((await api('/auth/login',null,'POST',{login:email,senha:'senha-conta-b',denominacao_id:fixture.d})).status,401);
 // A migração deve poder ser reaplicada mesmo depois de criar identificadores repetidos entre denominações.
 await db.query(fs.readFileSync('db/schema.sql','utf8'));
 assert.equal((await api('/auth/me',a,'PUT',{email:'',senha_atual:'senha-conta-a'})).status,200);
 assert.equal((await api('/auth/me',a)).data.email,null);
 assert.equal((await api('/auth/me',b)).data.email,email);
 assert.equal((await api('/auth/login',null,'POST',{login:cpf,senha:'senha-conta-a',denominacao_id:fixture.d})).status,200);
 assert.equal((await api('/auth/me',c,'PUT',{email:'',senha_atual:'senha-conta-a'})).status,400);
 // O convite de aluno também ignora dados de outras denominações.
 const cpfAluno='39053344705',emailAluno='mesmo-aluno@example.com';
 await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,cpf,senha_hash) VALUES($1,5,$2,'Aluno externo',$3,$4,$5)",[outside.denominacao_id,outside.cidade_id,emailAluno,cpfAluno,hashB]);
 const pessoa=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,nome,cpf,email) VALUES($1,$2,'Aluno local',$3,$4)",[fixture.d,fixture.city,cpfAluno,emailAluno]);
 const cur=await insert("INSERT INTO curriculos(denominacao_id,nome) VALUES($1,'Isolamento convite')",[fixture.d]);
 const turma=await insert("INSERT INTO turmas(denominacao_id,cidade_id,curriculo_id,nome,professor_id) VALUES($1,$2,$3,'Turma isolada',$4)",[fixture.d,fixture.city,cur,fixture.leader]);
 const ins=await insert("INSERT INTO inscricoes_turma(turma_id,pessoa_id) VALUES($1,$2)",[turma,pessoa]);
 const convite=await api('/nivel4/alunos/'+ins+'/acesso',fixture.leader,'POST',{});
 assert.equal(convite.status,201,JSON.stringify(convite.data));assert.ok(convite.data.codigo);
 const conta=(await db.query('SELECT u.denominacao_id,u.email,u.cpf FROM usuarios u JOIN inscricoes_turma i ON i.usuario_aluno_id=u.id WHERE i.id=$1',[ins])).rows[0];
 assert.equal(conta.denominacao_id,fixture.d);assert.equal(conta.email,emailAluno);assert.equal(conta.cpf,cpfAluno);
});

test('Uma pessoa recebe acesso, muda nível e mantém a matrícula; usuários participam como alunos',async()=>{
 const hash=await bcrypt.hash('senha-fixture',4);
 const pe=await insert("INSERT INTO pessoas(denominacao_id,cidade_id,nome,email,criado_por) VALUES($1,$2,'Aluno que evolui','evolucao@example.com',$3)",[fixture.d,fixture.city,fixture.leader]);
 const sem=await api('/usuarios/pessoas-sem-nivel',fixture.leader);
 assert.equal(sem.status,200);assert.ok(sem.data.some(p=>p.id===pe));
 assert.equal((await api('/usuarios/pessoas/'+pe+'/acesso',fixture.leader,'POST',{nivel:4,senha:'senha-provisoria'})).status,403);
 const acesso=await api('/usuarios/pessoas/'+pe+'/acesso',fixture.leader,'POST',{nivel:5,senha:'senha-provisoria'});
 assert.equal(acesso.status,201,JSON.stringify(acesso.data));const aluno=acesso.data.usuario_id;
 const person=(await db.query('SELECT usuario_id FROM pessoas WHERE id=$1',[pe])).rows[0];assert.equal(person.usuario_id,aluno);
 assert.ok(!(await api('/usuarios/pessoas-sem-nivel',fixture.leader)).data.some(p=>p.id===pe));
 const cur=await insert("INSERT INTO curriculos(denominacao_id,nome) VALUES($1,'Formação evolução')",[fixture.d]);
 const mod=await insert("INSERT INTO modulos(curriculo_id,nome) VALUES($1,'Módulo evolução')",[cur]);
 const licao=await insert("INSERT INTO licoes(denominacao_id,modulo_id,titulo) VALUES($1,$2,'Aula evolução')",[fixture.d,mod]);
 const turma=await insert("INSERT INTO turmas(denominacao_id,cidade_id,curriculo_id,nome,professor_id) VALUES($1,$2,$3,'Turma evolução',$4)",[fixture.d,fixture.city,cur,fixture.leader]);
 const path='/nivel4/turmas/'+turma;
 const converted=await api(path+'/candidatos?filtro=CONVERTIDOS',fixture.coordinator);assert.equal(converted.status,200,JSON.stringify(converted.data));assert.equal(converted.data.candidatos.filter(p=>p.pessoa_id===pe).length,1);
 const mat=await api(path+'/alunos',fixture.leader,'POST',{pessoa_id:pe,usuario_id:aluno});
 assert.equal(mat.status,201,JSON.stringify(mat.data));assert.equal(mat.data.usuario_aluno_id,aluno);
 assert.ok(!(await api(path+'/candidatos?filtro=CONVERTIDOS',fixture.leader)).data.candidatos.some(p=>p.pessoa_id===pe));
 const login=await api('/auth/login',null,'POST',{login:'evolucao@example.com',senha:'senha-provisoria'});assert.equal(login.status,200);
 assert.equal((await apiToken('/auth/me',login.data.token,'PUT',{senha_nova:'senha-pessoal'})).status,200);
 const edit={nivel:4,nome:'Aluno que evolui',email:'evolucao@example.com',cidade_id:fixture.city,ativo:true};
 assert.equal((await api('/usuarios/'+aluno,fixture.leader,'PUT',edit)).status,400);
 const promovido=await api('/usuarios/'+aluno,fixture.coordinator,'PUT',edit);assert.equal(promovido.status,200,JSON.stringify(promovido.data));
 assert.equal((await apiToken('/auth/me',login.data.token)).status,401);
 const login4=await api('/auth/login',null,'POST',{login:'evolucao@example.com',senha:'senha-pessoal'});assert.equal(login4.status,200);
 const area=await apiToken('/nivel4/aluno/me',login4.data.token);assert.equal(area.status,200);assert.equal(area.data.matriculas[0].id,mat.data.id);
 const aula=await insert("INSERT INTO aulas_ministradas(turma_id,licao_id,modulo_id,data_aula,tipo_aula,link_live) VALUES($1,$2,$3,(NOW() AT TIME ZONE 'America/Recife')::date,'HIBRIDA','https://meet.example.com/aula')",[turma,licao,mod]);
 const participa=await apiToken('/nivel4/aluno/me/aulas/'+aula+'/participar',login4.data.token,'POST',{matricula_id:mat.data.id});assert.equal(participa.status,200,JSON.stringify(participa.data));
 const downgrade=await api('/usuarios/'+aluno,fixture.coordinator,'PUT',{...edit,nivel:5});assert.equal(downgrade.status,200,JSON.stringify(downgrade.data));
 const up=await api('/usuarios/pessoas/'+pe+'/acesso',fixture.pastor,'POST',{nivel:3});assert.equal(up.status,200,JSON.stringify(up.data));assert.equal(up.data.usuario_id,aluno);
 const novo=await api('/auth/login',null,'POST',{login:'evolucao@example.com',senha:'senha-pessoal'});assert.equal(novo.status,200);assert.equal((await apiToken('/auth/me',novo.data.token)).data.nivel,3);
 assert.equal((await db.query('SELECT count(*)::int n FROM pessoas WHERE usuario_id=$1',[aluno])).rows[0].n,1);
 assert.equal((await db.query('SELECT usuario_aluno_id FROM inscricoes_turma WHERE id=$1',[mat.data.id])).rows[0].usuario_aluno_id,aluno);
 assert.equal((await db.query('SELECT presente FROM presenca_aulas WHERE aula_id=$1 AND inscricao_id=$2',[aula,mat.data.id])).rows[0].presente,true);
 const professor=await insert("INSERT INTO usuarios(denominacao_id,nivel,cidade_id,nome,email,senha_hash) VALUES($1,4,$2,'Professor também aluno','prof-aluno@example.com',$3)",[fixture.d,fixture.city,hash]);
 const todos=await api(path+'/candidatos?filtro=TODOS',fixture.coordinator);assert.equal(todos.status,200);assert.equal(todos.data.candidatos.filter(p=>p.usuario_id===professor).length,1);
 const mat2=await api(path+'/alunos',fixture.coordinator,'POST',{usuario_id:professor});assert.equal(mat2.status,201,JSON.stringify(mat2.data));
 const p2=(await db.query('SELECT status,data_conversao,usuario_id FROM pessoas WHERE id=$1',[mat2.data.pessoa_id])).rows[0];assert.deepEqual(p2,{status:'CADASTRO',data_conversao:null,usuario_id:professor});
 assert.equal((await api(path+'/alunos',fixture.coordinator,'POST',{usuario_id:professor})).status,409);
 assert.equal((await api('/nivel4/aluno/me',professor)).data.matriculas[0].id,mat2.data.id);
});
