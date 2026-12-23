import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/geo_fields.dart';

const locations=<Map<String,dynamic>>[
  {'id':'1','pais':'Brasil','estado':'PE','nome':'Recife'},
  {'id':'2','pais':'Brasil','estado':'PE','nome':'Vitória de Santo Antão'},
  {'id':'3','pais':'Brasil','estado':'SP','nome':'São Paulo'},
  {'id':'4','pais':'Portugal','estado':'Lisboa','nome':'Lisboa'},
];

Future<void> choose(WidgetTester tester,String label,String query,String result)async{
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField),'$query');
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of:find.byType(AlertDialog),matching:find.text(result)).last);
  await tester.pumpAndSettle();
  expect(tester.takeException(),isNull);
}
void main(){
  test('Busca ignora acentos e aceita siglas de estado',(){
    expect(geoSearch('Vitória de Santo Antão'),'vitoria de santo antao');
    expect(cityState(locations.first),'Pernambuco (PE)');
    expect(cityCountry(locations.last),'Portugal');
  });
  testWidgets('Seleção em cascata mantém apenas cidades do país e estado escolhidos',(tester)async{
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(320,720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    String? city='1';
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:StatefulBuilder(builder:(context,setState)=>SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(12),child:CityFields(
      cities:locations,value:city,onChanged:(v)=>setState(()=>city=v),
    )))))));
    expect(find.text('Brasil'),findsOneWidget);
    expect(find.text('Pernambuco (PE)'),findsOneWidget);
    expect(find.text('Recife'),findsOneWidget);
    await choose(tester,'Cidade','vitoria','Vitória de Santo Antão');
    expect(city,'2');
    await choose(tester,'Estado','sp','São Paulo (SP)');
    expect(city,isNull);
    await choose(tester,'Cidade','sao','São Paulo');
    expect(city,'3');
    await choose(tester,'País','port','Portugal');
    expect(city,isNull);
    await choose(tester,'Cidade','lis','Lisboa');
    expect(city,'4');
  });
}
