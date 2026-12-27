import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/users.dart';

void main(){
  testWidgets('Presidente tem ações para professor indireto no diretório geral', (tester) async {
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(1200,1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final professor=<String,dynamic>{'id':6,'nome':'Professor existente','nivel':4,'cidade_id':1,'ativo':true,'gerenciavel':true,'cpf':'12345678901'};
    final profile=<String,dynamic>{'id':1,'nivel':1};
    Map<String,dynamic>? edited;
    String? called;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:DenominationDirectory(
      read:(path)async=>[professor],
      profile:profile,
      onEdit:(u)async{edited=u;},
      onPermissions:(u)async{},
      request:(path,method,body)async{called='$method $path';professor['ativo']=false;return {'ok':true};},
    )))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ações do usuário').first);
    await tester.pumpAndSettle();
    expect(tester.widget<PopupMenuItem<String>>(find.widgetWithText(PopupMenuItem<String>,'Alterar dados')).enabled,isTrue);
    expect(tester.widget<PopupMenuItem<String>>(find.widgetWithText(PopupMenuItem<String>,'Alterar permissões')).enabled,isTrue);
    await tester.tap(find.text('Alterar dados'));
    await tester.pumpAndSettle();
    expect(edited?['id'],6);
    await tester.tap(find.byTooltip('Ações do usuário').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir acesso (preserva histórico)'));
    await tester.pumpAndSettle();
    expect(called,isNull);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(called,'DELETE /usuarios/6');
  });
}
