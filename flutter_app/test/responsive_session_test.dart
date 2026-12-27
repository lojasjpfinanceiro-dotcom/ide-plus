import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ide_plus_flutter/main.dart';

IdeApi fixtureApi(int level,List<String> calls){
  return IdeApi(client:MockClient((req)async{
    final path=req.url.path;
    calls.add(path);
    Object result;
    switch(path){
      case '/api/auth/pronto':
        expect(req.method,'GET');
        expect(req.body,isEmpty);
        result={'ok':true};
      case '/api/auth/login':
        expect(req.method,'POST');
        final body=jsonDecode(req.body) as Map;
        expect(body['login'],'teste@fixture.invalid');
        result={'token':'fixture-token-$level','trocar_senha':false};
      case '/api/auth/me':
        expect(req.headers['Authorization'],'Bearer fixture-token-$level');
        result={'id':'10','nome':'Usuário de validação','nivel':level,'cidade_id':level==0?null:'20','cidade':'Recife','denominacao':'Igreja fictícia',
          'trocar_senha':false,'permissoes':level<=1?null:['pessoas.cadastrar','acompanhamento.registrar','usuarios.gerenciar']};
      case '/api/fornecedor/resumo':
        expect(level,0);
        result={'clientes_ativos':2,'clientes':3,'a_receber':'12345678.90','vencido':'10.00','recebido_mes':'1000.00'};
      case '/api/painel/resumo':
        expect(level,greaterThan(0));
        expect(req.url.queryParameters['compacto'],'1');
        result={'funil':{'convertidos':123456789,'discipulados':10,'batizados':5,'afastados':2,'convertidos_mes':1,'batizados_mes':0}};
      case '/api/pessoas':
      case '/api/usuarios/pessoas-sem-nivel':
        result=[{'id':'101','nome':'Pessoa fictícia','status':'CONVERTIDO','congregacao':'Sede'}];
      case '/api/usuarios':
      case '/api/usuarios/cadastro-geral':
      case '/api/cargos':
      case '/api/estrutura/cidades':
      case '/api/fornecedor/clientes':
      case '/api/fornecedor/planos':
      case '/api/fornecedor/cobrancas':
        result=[];
      case '/api/painel/passos':
        result={'passos':[{'id':'sede','titulo':'Cadastrar sede','texto':'Configuração fictícia','rota':'estrutura','feito':false}],'feitos':0,'total':1,'concluido':false};
      default:
        fail('Rota inesperada no teste: $path');
    }
    return http.Response(jsonEncode(result),200,headers:{'content-type':'application/json; charset=utf-8'});
  }));
}

void main(){
  for(final width in [320.0,390.0,1280.0]){
    for(var level=0;level<=4;level++){
      final role=level;
      testWidgets('Login e navegação nível $role em largura $width',(tester)async{
        tester.view.devicePixelRatio=1;
        tester.view.physicalSize=Size(width,width>=900?900:720);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final calls=<String>[];
        final api=fixtureApi(role,calls);
        addTearDown(api.client.close);
        await tester.pumpWidget(IdeApp(api:api));
        await tester.enterText(find.byType(TextFormField).at(0),'teste@fixture.invalid');
        await tester.enterText(find.byType(TextFormField).at(1),'senha-teste');
        await tester.tap(find.text('Entrar'));
        await tester.pumpAndSettle();
        expect(find.text('Olá, Usuário de validação'),findsOneWidget);
        expect(calls.where((p)=>p=='/api/auth/login').length,1);
        expect(calls.indexOf('/api/auth/pronto'),lessThan(calls.indexOf('/api/auth/login')));
        expect(calls,contains(role==0?'/api/fornecedor/resumo':'/api/painel/resumo'));
        expect(tester.takeException(),isNull);
        if(width<900&&role>0){
          expect(find.text('Convertidos'),findsOneWidget);
          expect(find.text('Discipulados'),findsOneWidget);
          final firstCard=find.ancestor(of:find.text('Convertidos'),matching:find.byType(Card));
          final secondCard=find.ancestor(of:find.text('Discipulados'),matching:find.byType(Card));
          expect(firstCard,findsOneWidget);
          expect(secondCard,findsOneWidget);
          final firstRect=tester.getRect(firstCard);
          final secondRect=tester.getRect(secondCard);
          expect(firstRect.top,closeTo(secondRect.top,0.5));
          expect(firstRect.right,lessThanOrEqualTo(secondRect.left));
          expect(firstRect.height,closeTo(secondRect.height,0.5));
        }
        if(width<900){
          await tester.tap(find.byType(DrawerButton));
          await tester.pumpAndSettle();
        }
        expect(find.widgetWithText(ListTile,'Meu perfil'),findsNothing);
        expect(find.widgetWithText(ListTile,'Primeiros passos'),findsNothing);
        expect(find.widgetWithText(ListTile,'Sair'),findsNothing);
        expect(find.widgetWithText(FilledButton,'Pessoas'),findsNothing);
        expect(find.widgetWithText(ListTile,'Central de avisos'),findsNothing);
        final avatar=find.byKey(ValueKey(width<900?'profile-drawer':'profile-home'));
        if(width<900){
          expect(avatar,findsOneWidget);
          await tester.tap(avatar);await tester.pumpAndSettle();
          expect(find.text('Salvar perfil'),findsOneWidget);
          await tester.tap(find.byTooltip('Início'));await tester.pumpAndSettle();
          await tester.tap(find.byType(DrawerButton));await tester.pumpAndSettle();
        }
        final title=role==0?'Clientes, planos e recebíveis':'Pessoas';
        final tile=find.widgetWithText(ListTile,title);
        expect(tile,findsOneWidget);
        if(role==0){
          expect(find.widgetWithText(ListTile,'Pessoas'),findsNothing);
        }else{
          expect(find.widgetWithText(ListTile,'Clientes, planos e recebíveis'),findsNothing);
        }
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text(role==0?'Administração do fornecedor':'Pessoa fictícia'),findsOneWidget);
        expect(tester.takeException(),isNull);
        await tester.tap(find.byTooltip('Sair'));
        await tester.pumpAndSettle();
        expect(find.text('CPF ou e-mail'),findsOneWidget);
        expect(api.token,isNull);
        expect(tester.takeException(),isNull);
      },skip:const String.fromEnvironment('IDE_API_URL').isEmpty);
    }
  }
}
