import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/reports.dart';

void main(){
  testWidgets('Comparativo troca indicador e abre detalhe em tela estreita',(tester)async{
    await tester.binding.setSurfaceSize(const Size(320,700));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:SingleChildScrollView(child:ProductivityComparison(
      title:'Comparativo',nameKey:'nome',rows:[
        {'nome':'Equipe A','atividades':5,'visitas':2,'contatos':3,'aulas':0,'pessoas_acompanhadas':2},
        {'nome':'Equipe B','atividades':3,'visitas':3,'contatos':0,'aulas':0,'pessoas_acompanhadas':1},
      ],
    )))));
    expect(find.text('Equipe A'),findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip,'Visitas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Equipe B'));
    await tester.pumpAndSettle();
    expect(find.text('Visitas: 3'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
