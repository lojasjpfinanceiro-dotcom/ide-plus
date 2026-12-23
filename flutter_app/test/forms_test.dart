import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/people.dart';
import 'package:ide_plus_flutter/vendor.dart';
import 'package:ide_plus_flutter/users.dart';
import 'package:ide_plus_flutter/structure.dart';

Future<void> openForm(WidgetTester tester, Widget child, {double width=320})async{
  tester.view.devicePixelRatio=1;
  tester.view.physicalSize=Size(width,720);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(ctx)=>Center(child:FilledButton(
    onPressed:()=>showDialog<bool>(context:ctx,barrierDismissible:false,builder:(_)=>child),
    child:const Text('Abrir formulário')))))));
  await tester.tap(find.text('Abrir formulário'));
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog),findsOneWidget);
  expect(tester.takeException(),isNull);
}
Future<void> typeField(WidgetTester tester,String label,String value)async{
  final field=find.widgetWithText(TextFormField,label);
  await tester.ensureVisible(field);
  await tester.enterText(field,value);
  await tester.pumpAndSettle();
}
Future<void> saveForm(WidgetTester tester,String label)async{
  final button=find.widgetWithText(FilledButton,label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}
Future<List<Map<String,dynamic>>> options(String path)async{
  if(path=='/estrutura/cidades'||path=='/pessoas/destinos/cidades')return [{'id':'20','nome':'Cidade teste','congregacoes':[{'id':'30','nome':'Sede'}]}];
  if(path.startsWith('/config?')||path.startsWith('/pessoas/destinos/origens/'))return [{'id':'40','nome':'Convite'}];
  fail('Consulta inesperada: $path');
}
void main(){
  testWidgets('Edição preserva origem desativada e dados não alterados',(tester)async{
    Map<String,dynamic>? sent;
    await openForm(tester,PersonForm(read:options,profile:{'nivel':2,'cidade_id':'20'},
      initial:{'id':'1','cidade_id':'20','congregacao_id':'30','como_chegou_id':'41','nome':'Pessoa teste','endereco':'Rua teste','numero':'S/N','cpf':'12345678901','autoriza_dados':true,'data_conversao':'2025-01-10'},
      save:(data)async{sent=data;}));
    await typeField(tester,'Telefone / WhatsApp','81900000000');
    await saveForm(tester,'Salvar alterações');
    expect(sent,isNotNull);
    expect(sent!['como_chegou_id'],'41');
    expect(sent!['cpf'],'12345678901');
    expect(sent!['nome'],'Pessoa teste');
    expect(sent!['autoriza_dados'],true);
    expect(sent!['telefone'],'81900000000');
    expect(find.byType(AlertDialog),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Cadastro não envia formulário incompleto nem CPF curto',(tester)async{
    var calls=0;
    await openForm(tester,PersonForm(read:options,profile:{'nivel':2,'cidade_id':'20'},save:(_)async{calls++;}));
    await typeField(tester,'CPF','123');
    await saveForm(tester,'Cadastrar');
    expect(calls,0);
    expect(find.text('Informe os 11 dígitos do CPF.'),findsOneWidget);
    expect(find.text('Campo obrigatório'),findsWidgets);
    expect(find.byType(AlertDialog),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Retorno envia somente a operação selecionada',(tester)async{
    Map<String,dynamic>? sent;
    await openForm(tester,PersonStageForm(person:{'nome':'Pessoa teste','status':'AFASTADO','etapa_antes_afastar':'BATIZADO'},options:const ['VOLTOU'],save:(body)async{sent=body;}));
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar retorno').last);
    await tester.pumpAndSettle();
    expect(find.text('Retornará à etapa anterior: Batizados.'),findsOneWidget);
    await saveForm(tester,'Confirmar alteração');
    expect(sent,{'status':'VOLTOU'});
    expect(tester.takeException(),isNull);
  });
  testWidgets('Plano recusa valor negativo e aceita decimal brasileiro',(tester)async{
    Map<String,dynamic>? sent;
    await openForm(tester,VendorForm(kind:'plano',row:null,clients:const [],plans:const [],
      request:(path,method,body)async{expect(path,'/fornecedor/planos');expect(method,'POST');sent=body;return {'id':'10'};}));
    await typeField(tester,'Nome do plano *','Plano teste');
    await typeField(tester,'Mensalidade (R\$) *','-10');
    await saveForm(tester,'Salvar');
    expect(sent,isNull);
    expect(find.text('Informe um valor válido.'),findsOneWidget);
    await typeField(tester,'Mensalidade (R\$) *','99,90');
    await saveForm(tester,'Salvar');
    expect(sent!['preco_mensal'],99.9);
    expect(sent!['nome'],'Plano teste');
    expect(tester.takeException(),isNull);
  });
  testWidgets('Cliente não salva quando falta administrador',(tester)async{
    var calls=0;
    await openForm(tester,VendorForm(kind:'cliente',row:null,clients:const [],plans:const [],
      request:(path,method,body)async{calls++;return {}; }));
    await typeField(tester,'Denominação *','Igreja teste');
    await saveForm(tester,'Salvar');
    expect(calls,0);
    expect(find.text('Campo obrigatório.'),findsWidgets);
    expect(find.byType(AlertDialog),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('CPF de conta existente abre edição sem criar novo login',(tester)async{
    final calls=<String>[];
    Map<String,dynamic>? sent;
    await openForm(tester,UserForm(initial:{'nome':'Pessoa teste','cpf':'52998224725','cidade_id':'20'},profile:{'id':'2','nivel':3,'cidade_id':'20'},
      cities:const [{'id':'20','nome':'Cidade teste'}],cargos:const [{'id':'40','nome':'Professor','nivel':4,'ativo':true}],
      request:(path,method,body)async{
        calls.add('$method $path');
        if(path=='/usuarios/localizar-cpf')return {'encontrado':true,'usuario':{'id':'15','nome':'Conta existente','cpf':'52998224725','tem_cpf':true,'nivel':4,'cidade_id':'20','cargo_id':'40','ativo':true}};
        expect(path,'/usuarios/15');expect(method,'PUT');sent=body;return {};
      }));
    await saveForm(tester,'Cadastrar');
    expect(calls,['POST /usuarios/localizar-cpf']);
    expect(find.text('Alterar usuário'),findsOneWidget);
    await saveForm(tester,'Salvar alterações');
    expect(calls,['POST /usuarios/localizar-cpf','PUT /usuarios/15']);
    expect(sent!['cargo_id'],'40');
    expect(sent!.containsKey('senha'),false);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Permissões individuais preservam padrão e exceções',(tester)async{
    Map<String,dynamic>? sent;
    await openForm(tester,IndividualPermissions(user:{'id':'15','nome':'Professor teste'},
      request:(path,method,body)async{
        expect(path,'/usuarios/15/permissoes');
        if(method=='GET'){return {'acesso_total':false,'permissoes':[
          {'codigo':'pessoas.cadastrar','descricao':'Cadastrar pessoas','modulo':'Pessoas','padrao':true,'individual':null},
          {'codigo':'pessoas.editar','descricao':'Alterar pessoas','modulo':'Pessoas','padrao':false,'individual':true},
          {'codigo':'pessoas.excluir','descricao':'Excluir pessoas','modulo':'Pessoas','padrao':false,'individual':false}
        ]};}
        sent=body;return {};
      }));
    await saveForm(tester,'Salvar acessos');
    expect(sent!['permissoes'],[
      {'codigo':'pessoas.cadastrar','individual':null},
      {'codigo':'pessoas.editar','individual':true},
      {'codigo':'pessoas.excluir','individual':false}
    ]);
    expect(tester.takeException(),isNull);
  });

  testWidgets('Congregação seleciona responsável por atalho e preserva dados preenchidos',(tester)async{
    const cities=<Map<String,dynamic>>[{'id':'20','nome':'Cidade teste','pais':'Brasil','estado':'PE'}];
    const account={'id':'99','nome':'Responsável teste','nivel':4,'cidade_id':'20','ativo':true};
    Map<String,dynamic>? sent;
    await openForm(tester,StructureForm(kind:'congregacao',initial:{'cidade_id':'20'},level:1,cities:cities,users:const [],profile:const {'nivel':1},read:(path)async{
      if(path=='/estrutura/cidades'){return cities;}
      if(path=='/estrutura/responsaveis'){return [account];}
      if(path=='/cargos'||path.startsWith('/usuarios/pessoas-existentes?')){return [];}
      fail('Consulta inesperada: $path');
    },request:(path,method,body)async{
      expect(path,'/estrutura/congregacoes');expect(method,'POST');sent=body;return {'id':'101'};
    }));
    await typeField(tester,'Nome *','Congregação teste');
    await typeField(tester,'Bairro','Bairro teste');
    final shortcut=find.text('Cadastrar responsável');
    await tester.ensureVisible(shortcut);await tester.tap(shortcut);await tester.pumpAndSettle();
    expect(find.text('Selecionar responsável'),findsOneWidget);
    await tester.ensureVisible(find.text('Responsável teste').last);
    await tester.tap(find.text('Responsável teste').last);await tester.pumpAndSettle();
    expect(find.text('Responsável teste'),findsOneWidget);
    expect(find.text('Congregação teste'),findsOneWidget);
    await saveForm(tester,'Salvar');
    expect(sent!['nome'],'Congregação teste');
    expect(sent!['bairro'],'Bairro teste');
    expect(sent!['responsavel_id'],'99');
    expect(sent!['cidade_id'],'20');
    expect(tester.takeException(),isNull);
  });

}
