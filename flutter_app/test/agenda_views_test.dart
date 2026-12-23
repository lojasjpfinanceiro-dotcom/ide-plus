import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/agenda.dart';

void main(){
 testWidgets('Agenda troca dia, semana e mês em tela estreita',(tester)async{
  await tester.binding.setSurfaceSize(const Size(390,844));
  addTearDown(()=>tester.binding.setSurfaceSize(null));
  final paths=<String>[];
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:AgendaPage(
    profile:const {'nivel':4},read:(_)async=>[],request:(path,method,body)async{paths.add(path);return {'eventos':[],'total':0};},
    upload:(name,type,bytes)async=>{},resolve:(path)=>Uri.parse('https://example.invalid'),
  )))));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Semana'));await tester.pumpAndSettle();
  expect(find.text('Compromissos da semana (0)'),findsOneWidget);
  final q=Uri.parse(paths.last).queryParameters;
  expect(DateTime.parse(q['fim']!).difference(DateTime.parse(q['inicio']!)).inDays,6);
  await tester.tap(find.text('Dia'));await tester.pumpAndSettle();
  final d=Uri.parse(paths.last).queryParameters;
  expect(d['inicio'],d['fim']);
  await tester.tap(find.text('Mês'));await tester.pumpAndSettle();
  expect(tester.takeException(),isNull);
 });

 for(final width in [320.0,390.0,900.0]){
  testWidgets('Novo evento mantém títulos externos e campos separados em $width',(tester)async{
   await tester.binding.setSurfaceSize(Size(width,844));
   addTearDown(()=>tester.binding.setSurfaceSize(null));
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(onPressed:()=>showDialog<void>(context:context,builder:(_)=>AgendaEventForm(
    request:(path,method,body)async=>{'congregacoes':[{'id':'1','nome':'Congregação teste'}],'responsaveis':[]},
    cities:const [],city:'10',date:DateTime(2026,12,23),
   )),child:const Text('Abrir'))))));
   await tester.tap(find.text('Abrir'));await tester.pumpAndSettle();
   final congregation=find.text('Congregação');
   final responsible=find.text('Responsável');
   expect(congregation,findsOneWidget);
   expect(responsible,findsOneWidget);
   final dropdowns=find.byType(DropdownButtonFormField<String>);
   expect(tester.getRect(congregation).bottom,lessThan(tester.getRect(dropdowns.at(0)).top));
   expect(tester.getRect(dropdowns.at(0)).bottom,lessThan(tester.getRect(responsible).top));
   expect(find.text('23/12/2026'),findsNWidgets(2));
   expect(find.text('Salvar'),findsOneWidget);
   expect(tester.takeException(),isNull);
  });
 }
}
