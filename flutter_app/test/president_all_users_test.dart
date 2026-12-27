import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/users.dart';

void main(){
 testWidgets('Presidente abre todos os usuários por padrão e filtra os cinco níveis',(tester)async{
  tester.view.devicePixelRatio=1;
  tester.view.physicalSize=const Size(1200,1400);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final rows=<Map<String,dynamic>>[for(var n=1;n<=5;n++) {'id':n,'nome':'Conta $n','nivel':n,'ativo':n!=5,'gerenciavel':true,'cidade_id':n==1?null:2,'cidade':n==1?null:'Cidade A'}];
  final paths=<String>[];
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:UsersPage(
   profile:const {'id':1,'nivel':1},
   read:(path)async{paths.add(path);return path.startsWith('/usuarios')?rows:[];},
   request:(path,method,body)async=>{'ok':true},
  )))));
  await tester.pumpAndSettle();
  expect(paths,contains('/usuarios/cadastro-geral'));
  expect(find.text('5 usuários cadastrados'),findsOneWidget);
  expect(find.text('1 inativos'),findsOneWidget);
  for(var n=1;n<=5;n++){expect(find.text('Conta $n'),findsOneWidget);}
  expect(find.text('Novo usuário'),findsOneWidget);
  await tester.tap(find.text('Nível 5 · 1'));
  await tester.pumpAndSettle();
  expect(find.text('Conta 5'),findsOneWidget);
  expect(find.text('Conta 1'),findsNothing);
  await tester.tap(find.text('Todos os níveis'));
  await tester.pumpAndSettle();
  expect(find.text('Conta 1'),findsOneWidget);
 });
}
