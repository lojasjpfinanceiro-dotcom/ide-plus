import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/study.dart';
import 'package:ide_plus_flutter/student.dart';

void main(){
  testWidgets('Professor escolhe livro ou texto próprio', (tester) async {
    final controller=TextEditingController();
    var source='BIBLIOTECA';
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:StatefulBuilder(builder:(ctx,refresh)=>LessonContentFields(
      source:source,controller:controller,enabled:true,onChanged:(v)=>refresh(()=>source=v),
    )))));
    await tester.tap(find.text('Livro / caderno'));
    await tester.pumpAndSettle();
    expect(find.text('Livro, capítulo, páginas e orientação'),findsOneWidget);
    await tester.tap(find.text('Texto do professor'));
    await tester.pumpAndSettle();
    expect(find.text('Texto da lição'),findsOneWidget);
    await tester.enterText(find.byType(TextField),'Conteúdo original');
    expect(controller.text,'Conteúdo original');
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets('Aluno vê conteúdo e frequência na mesma aula', (tester) async {
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:StudentArea(embedded:true,request:(path,method,body)async{
      if(path=='/nivel4/aluno/me'){
        return {
        'matriculas':[{'id':1,'turma':'Turma teste','curriculo':'Discipulado','status':'ATIVO','professor':'Professor teste','presencas':0,'aulas_confirmadas':0}],
        'aulas':[{'id':2,'matricula_id':1,'licao_id':3,'titulo':'Oração','tipo_aula':'HIBRIDA','data_aula':'2026-12-26','hora_inicio':'09:00','status_live':'EM_ANDAMENTO','link_live':'https://meet.google.com/teste','fonte_conteudo':'TEXTO','conteudo_aula':'Texto original da aula','presente':true}],
        'materiais':[],
        };
      }
      return {'nao_lidos':0};
    }))));
    await tester.pumpAndSettle();
    expect(find.text('Texto original da aula'),findsOneWidget);
    expect(find.text('Presença registrada'),findsOneWidget);
    expect(find.text('Entrar na aula ao vivo'),findsOneWidget);
  });
}
