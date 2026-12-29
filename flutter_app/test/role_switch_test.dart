import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ide_plus_flutter/main.dart';

void main(){
  testWidgets('Presidente alterna professor e aluno e volta sem novo login',(tester)async{
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(1280,900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var loginCount=0;
    final api=IdeApi(client:MockClient((req)async{
      final path=req.url.path;
      final token=req.headers['Authorization'];
      Object result={};
      switch(path){
        case '/api/auth/pronto':result={'ok':true};
        case '/api/auth/login':
          loginCount++;
          result={'token':'presidente','trocar_senha':false};
        case '/api/auth/niveis/usuarios':
          expect(token,'Bearer presidente');
          result=[
            {'id':'40','nivel':4,'nome':'Professor teste','cidade':'Recife','estado':'PE','registros':1,'matriculas_ativas':5,'aulas_agendadas':2,'nomes_turmas':['Turma A']},
            {'id':'50','nivel':5,'nome':'Aluno teste','cidade':'Recife','estado':'PE','registros':1,'nomes_turmas':['Turma A']},
          ];
        case '/api/auth/delegar':
          expect(token,'Bearer presidente');
          final body=jsonDecode(req.body) as Map;
          if(body['usuario_id']=='50'){
            expect(body['delegacao_anterior'],'d4');
            result={'token':'aluno'};
          }else{
            expect(body['usuario_id'],'40');
            expect(body['delegacao_anterior'],isNull);
            result={'token':'professor'};
          }
        case '/api/auth/me':
          final level=token=='Bearer presidente'?1:token=='Bearer professor'?4:5;
          result={'id':level==1?'10':level==4?'40':'50','nome':level==1?'Presidente teste':level==4?'Professor teste':'Aluno teste',
            'nivel':level,'cidade_id':'20','cidade':'Recife','denominacao':'Igreja fictícia','trocar_senha':false,'permissoes':[],
            if(level!=1)'delegacao':{'id':level==4?'d4':'d5','presidente_id':'10'}};
        case '/api/painel/resumo':
          result={'funil':{'convertidos':1,'discipulados':0,'batizados':0,'afastados':0}};
        case '/api/nivel4/turmas':
          expect(token,'Bearer professor');
          result={'turmas':[{'id':'1','nome':'Turma A'}]};
        case '/api/nivel4/aluno/me':
          expect(token,'Bearer aluno');
          result={'matriculas':[{'id':'1','turma':'Turma A','status':'ATIVO','curriculo':'Teste','professor':'Professor teste','presencas':0,'aulas_confirmadas':0}],'aulas':[],'materiais':[]};
        case '/api/nivel4/comunicados':result={'nao_lidos':0};
        case '/api/auth/encerrar-delegacao':
          expect(token,'Bearer aluno');
          result={'ok':true};
        default:
          return http.Response('{"erro":"Não disponível no fixture"}',503);
      }
      return http.Response(jsonEncode(result),200,headers:{'content-type':'application/json; charset=utf-8'});
    }));
    addTearDown(api.client.close);
    await tester.pumpWidget(IdeApp(api:api));
    await tester.enterText(find.byType(TextFormField).at(0),'presidente@fixture.invalid');
    await tester.enterText(find.byType(TextFormField).at(1),'senha-teste');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alternar níveis 1 a 5').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 · Professor'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Professor teste'));
    expect(find.text('1 turma(s) · 5 matrícula(s) · 2 aula(s)'),findsOneWidget);
    await tester.tap(find.text('Professor teste'));
    await tester.pumpAndSettle();
    expect(find.text('Função: Professor'),findsNWidgets(2));
    await tester.tap(find.text('Trocar nível'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5 · Aluno'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Aluno teste'));
    await tester.tap(find.text('Aluno teste'));
    await tester.pumpAndSettle();
    expect(find.text('IDE+ · Aluno'),findsOneWidget);
    expect(find.text('Função: Aluno'),findsNWidgets(2));
    await tester.tap(find.text('Presidente'));
    await tester.pumpAndSettle();
    expect(find.text('Olá, Presidente teste'),findsOneWidget);
    expect(find.text('Função: Pastor Presidente'),findsOneWidget);
    expect(loginCount,1);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  },skip:const String.fromEnvironment('IDE_API_URL').isEmpty);
}
