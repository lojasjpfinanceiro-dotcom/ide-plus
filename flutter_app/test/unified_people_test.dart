import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/users.dart';
void main(){
 testWidgets('Cadastro único mostra pessoa sem acesso junto com usuário existente',(tester)async{
  tester.view.devicePixelRatio=1;
  tester.view.physicalSize=const Size(1200,1500);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final users=<Map<String,dynamic>>[{'id':6,'nome':'Professor cadastrado','nivel':4,'ativo':true,'gerenciavel':true}];
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:UsersPage(profile:const {'id':1,'nivel':1},
    read:(path)async=>path=='/usuarios/pessoas-sem-nivel'?[{'id':6,'nome':'Convertido sem login','status':'CONVERTIDO','cidade':'Cidade A'}]:path=='/usuarios'||path=='/usuarios/cadastro-geral'?users:[],
    request:(p,m,b)async=>{},onPastoral:(){},onNewPerson:(){},
  )))));
  await tester.pumpAndSettle();
  expect(find.text('Professor cadastrado'),findsOneWidget);
  expect(find.text('Convertido sem login'),findsOneWidget);
  expect(find.text('2 pessoas cadastradas'),findsOneWidget);
  await tester.tap(find.text('Sem nível · 1'));
  await tester.pumpAndSettle();
  expect(find.text('Professor cadastrado'),findsNothing);
  expect(find.text('Convertido sem login'),findsOneWidget);
 });
}
