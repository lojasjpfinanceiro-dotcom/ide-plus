import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/settings.dart';

void main(){
 testWidgets('Cadastros auxiliares carregam com uma consulta e preservam lista na atualização',(tester)async{
  final pending=Completer<Map<String,dynamic>>();
  final calls=<String>[];
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:SettingsPage(
   auxiliary:true,profile:const {'nivel':2,'permissoes':['config.gerenciar']},
   read:(_)async=>throw StateError('Consulta duplicada'),
   request:(path,method,body)async{
    calls.add('$method $path');
    if(method=='PUT')return {'ok':true};
    if(calls.length==1)return {'tipos':{'COMO_CHEGOU':'Como chegou'},'itens':[{'id':'1','tipo':'COMO_CHEGOU','nome':'Visita','padrao':false,'ativo':true}]};
    return pending.future;
   },
  )))));
  await tester.pumpAndSettle();
  expect(calls,['GET /config?completo=1']);
  expect(find.text('Visita'),findsOneWidget);
  await tester.tap(find.text('Desativar'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds:300));
  expect(find.text('Visita'),findsOneWidget);
  expect(find.text('Atualizando a lista…'),findsOneWidget);
  pending.completeError(StateError('timeout'));
  await tester.pumpAndSettle();
  expect(find.text('Visita'),findsOneWidget);
  expect(find.textContaining('Os dados anteriores foram mantidos'),findsOneWidget);
  expect(calls,['GET /config?completo=1','PUT /config/1','GET /config?completo=1']);
 });
}
