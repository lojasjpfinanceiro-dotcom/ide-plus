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
  testWidgets('Informativo sai do sino; pendência real continua mesmo com leitura antiga',(tester)async{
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
          return {'sem_responsavel':2,'campanhas_hoje':1,'pendencias':2,'nao_lidos':read?0:1,'avisos':[{'categoria':'sem_responsavel','exige_acao':true,'chave':'pendencia-chave','lido_em':'2026-12-29'},{'categoria':'campanhas_hoje','exige_acao':false,'chave':'operacional-chave','lido_em':read?'2026-12-30':null}]};
        }));
      },child:const Text('Abrir sino'),
    )))));
    await tester.tap(find.text('Abrir sino'));
    await tester.pumpAndSettle();
    expect(find.text('Sem responsável ativo'),findsOneWidget);
    await tester.ensureVisible(find.text('Campanhas de hoje'));
    await tester.tap(find.text('Campanhas de hoje'));
    await tester.pumpAndSettle();
    expect(read,isTrue);
    expect(target,'AGENDA_HOJE_CAMPANHA');
    await tester.tap(find.text('Abrir sino'));
    await tester.pumpAndSettle();
    expect(find.text('Campanhas de hoje'),findsNothing);
    expect(find.text('Sem responsável ativo'),findsOneWidget);
    expect(find.text('Pendências de trabalho: 2'),findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('Campanhas de hoje'),findsOneWidget);
    expect(find.text('Sem responsável ativo'),findsOneWidget);
    await tester.ensureVisible(find.text('Sem responsável ativo'));
    await tester.tap(find.text('Sem responsável ativo'));
    await tester.pumpAndSettle();
    expect(target,'SEM_RESPONSAVEL');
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
  testWidgets('Novidades antigas reconhecidas ficam fora das pendências; usuário pode reconhecer antigas sem recibo',(tester)async{
    bool recognized=false;
    List<Map<String,dynamic>> rows()=>[
      {'id':'1','titulo':'Lida antes','modulo':'IDE+','data':'2026-12-29','descricao':'Antiga','como_usar':'Abrir','ciente_em':'2026-12-29'},
      {'id':'2','titulo':'Antiga sem recibo','modulo':'IDE+','data':'2026-12-29','descricao':'Antiga','como_usar':'Abrir','ciente_em':recognized?'2026-12-30':null}
    ];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:NewsCenter(initial:rows(),read:()async=>rows(),acknowledge:(id)async{expect(id,'2');recognized=true;},onChanged:(_){}))));
    await tester.pumpAndSettle();
    expect(find.text('Lida antes'),findsNothing);
    await tester.tap(find.text('Já li as novidades exibidas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(recognized,isTrue);
    expect(find.text('Antiga sem recibo'),findsNothing);
  });
}
