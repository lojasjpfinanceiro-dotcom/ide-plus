import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ide_plus_flutter/main.dart';

void main(){
 test('Autenticação envia código da denominação quando informado',()async{
  var attempts=0;
  final api=IdeApi(client:MockClient((req)async{
    if(req.url.path=='/api/auth/pronto')return http.Response('{"ok":true}',200);
    attempts++;
    final data=jsonDecode(req.body) as Map;
    expect(data['login'],'mesmo@example.com');
    expect(data['denominacao_id'],'42');
    return http.Response('{"token":"fixture-42","trocar_senha":false}',200);
  }));
  addTearDown(api.client.close);
  final result=await api.authenticate('mesmo@example.com','senha-teste',denominationCode:'42');
  expect(result['token'],'fixture-42');
  expect(attempts,1);
 });
}
