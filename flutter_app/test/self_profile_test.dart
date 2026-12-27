import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/settings.dart';

void main(){
 testWidgets('Perfil do aluno permite editar dados próprios sem editar nível', (tester) async {
   tester.view.devicePixelRatio=1;
   tester.view.physicalSize=const Size(900,1400);
   addTearDown(tester.view.resetPhysicalSize);
   addTearDown(tester.view.resetDevicePixelRatio);
   Map<String,dynamic>? body;
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:ProfilePage(
     profile:const {'id':5,'nome':'Aluno original','nivel':5,'telefone':'81912345678','email':'aluno@example.com','pessoa_perfil':{'endereco':'Rua','numero':'1','bairro':'Centro'}},
     request:(path,method,data)async{expect(path,'/auth/me');expect(method,'PUT');body=data;return {'ok':true};},
     onSaved:()async{},
   )))));
   await tester.pumpAndSettle();
   expect(find.text('Nome completo *'),findsOneWidget);
   expect(find.text('Endereço residencial'),findsOneWidget);
   await tester.enterText(find.byType(TextFormField).first,'Aluno atualizado');
   await tester.ensureVisible(find.text('Salvar perfil'));
   await tester.tap(find.text('Salvar perfil'));
   await tester.pumpAndSettle();
   expect(body,{'nome':'Aluno atualizado'});
   expect(find.text('Perfil salvo com sucesso.'),findsOneWidget);
 });
}
