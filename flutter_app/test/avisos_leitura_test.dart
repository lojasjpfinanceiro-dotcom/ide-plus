import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/communication.dart';
import 'package:ide_plus_flutter/student.dart';
import 'package:ide_plus_flutter/avisos.dart';
import 'package:ide_plus_flutter/novidades.dart';

void main(){
  testWidgets('Comunicado aberto sai dos pendentes e permanece no histórico',(tester)async{
    bool read=false;
    int updates=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:CommunicationInbox(
      request:(path,method,body)async{
        if(method=='PUT'){
          expect(path,'/nivel4/comunicados/1/ler');
          read=true;
          return {'ok':true};
        }
        return {'nao_lidos':read?0:1,'comunicados':[{'id':'1','titulo':'Comunicado teste','mensagem':'Conteúdo','autor':'José','criado_em':'2026-12-30','lido_em':read?'2026-12-30':null}]};
      },onRead:()=>updates++,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comunicado teste'));
    await tester.pumpAndSettle();
    expect(read,isTrue);
    expect(updates,1);
    await tester.tap(find.text('Fechar').last);
    await tester.pumpAndSettle();
    expect(find.text('Comunicado teste'),findsNothing);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('Comunicado teste'),findsOneWidget);
  });
  testWidgets('Aluno lê aviso de aula sem alterar a matrícula',(tester)async{
    bool read=false;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:StudentNotices(
      request:(path,method,body)async{
        if(method=='PUT'){
          expect(path,'/nivel4/aluno/me/avisos/ler');
          expect(body,{'chave':'aula-chave'});
          read=true;
          return {'ok':true};
        }
        return {'avisos':[{'matricula_id':'1','tipo':'AULA','titulo':'Graça','turma':'Turma A','detalhe':'Aula hoje','chave':'aula-chave','lido_em':read?'2026-12-30':null}],'nao_lidos':read?0:1};
      },
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Graça'));
    await tester.pumpAndSettle();
    expect(read,isTrue);
    await tester.tap(find.text('Fechar').last);
    await tester.pumpAndSettle();
    expect(find.text('Graça'),findsNothing);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('Graça'),findsOneWidget);
  });
  testWidgets('Aviso operacional entra em lidos e abre o módulo correspondente',(tester)async{
    bool read=false;
    String? target;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()async{
        target=await showDialog<String>(context:context,builder:(_)=>AvisosDialog(level:4,request:(path,method,body)async{
          if(method=='PUT'){
            expect(path,'/acompanhamento/avisos/ler');
            expect(body,{'chave':'operacional-chave'});
            read=true;
            return {'ok':true};
          }
          return {'acoes_hoje':1,'nao_lidos':read?0:1,'avisos':[{'categoria':'acoes_hoje','chave':'operacional-chave','lido_em':read?'2026-12-30':null}]};
        }));
      },child:const Text('Abrir sino'),
    )))));
    await tester.tap(find.text('Abrir sino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acompanhamentos de hoje'));
    await tester.pumpAndSettle();
    expect(read,isTrue);
    expect(target,'HOJE');
    await tester.tap(find.text('Abrir sino'));
    await tester.pumpAndSettle();
    expect(find.text('Acompanhamentos de hoje'),findsNothing);
    expect(find.text('Nenhum aviso operacional pendente de leitura.'),findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('Acompanhamentos de hoje'),findsOneWidget);
  });
  testWidgets('Novidade aberta confirma leitura e aparece no histórico',(tester)async{
    bool read=false;
    List<Map<String,dynamic>> rows()=>[{'id':'1','titulo':'Nova função','modulo':'IDE+','data':'2026-12-30','descricao':'Descrição','como_usar':'Abrir','ciente_em':read?'2026-12-30':null}];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:NewsCenter(initial:rows(),read:()async=>rows(),acknowledge:(_)async{read=true;},onChanged:(_){}))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nova função'));
    await tester.pumpAndSettle();
    expect(read,isTrue);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.text('Nova função'),findsNothing);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('Nova função'),findsOneWidget);
  });
}
