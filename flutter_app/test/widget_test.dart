import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ide_plus_flutter/main.dart';

void main() {
  testWidgets('Exibe formulário e valida campos vazios', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const IdeApp());
    await tester.pumpAndSettle();
    expect(find.text('CPF ou e-mail'), findsOneWidget);
    expect(find.text('Senha'), findsOneWidget);
    await tester.tap(find.text('Entrar'));
    await tester.pump();
    expect(find.text('Informe seu CPF ou e-mail.'), findsOneWidget);
    expect(find.text('Informe sua senha.'), findsOneWidget);
  });

  test('API envia token e interpreta dados do painel', () async {
    final api = IdeApi(client: MockClient((request) async {
      expect(request.url.path, '/api/painel/resumo');
      expect(request.headers['Authorization'], 'Bearer teste');
      return http.Response('{"funil":{"convertidos":3}}', 200);
    }));
    api.token = 'teste';
    final result = await api.request('/painel/resumo');
    expect(result['funil']['convertidos'], 3);
    api.client.close();
  }, skip: const String.fromEnvironment('IDE_API_URL').isEmpty);
  test('Primeiro login aguarda prontidão, tenta conexão de novo sem repetir senha', () async {
    final paths=<String>[];
    var readyCalls=0;
    final api=IdeApi(client:MockClient((request)async{
      paths.add(request.url.path);
      if(request.url.path=='/api/auth/pronto'){
        expect(request.method,'GET');
        expect(request.body,isEmpty);
        readyCalls++;
        return http.Response(readyCalls==1?'{"ok":false}':'{"ok":true}',readyCalls==1?503:200);
      }
      expect(request.url.path,'/api/auth/login');
      expect(request.method,'POST');
      return http.Response('{"token":"fixture","trocar_senha":false}',200);
    }));
    final result=await api.authenticate('aluno@fixture.invalid','senha-fixture');
    expect(result['token'],'fixture');
    expect(paths,['/api/auth/pronto','/api/auth/pronto','/api/auth/login']);
    api.client.close();
  },skip:const String.fromEnvironment('IDE_API_URL').isEmpty);

  test('Senha incorreta não é reenviada automaticamente',()async{
    var attempts=0;
    final api=IdeApi(client:MockClient((request)async{
      if(request.url.path=='/api/auth/pronto'){return http.Response('{"ok":true}',200);}
      attempts++;
      return http.Response('{"erro":"Senha incorreta"}',401);
    }));
    await expectLater(api.authenticate('aluno@fixture.invalid','senha-fixture'),throwsA(isA<ApiFailure>()));
    expect(attempts,1);
    api.client.close();
  },skip:const String.fromEnvironment('IDE_API_URL').isEmpty);

  test('Rejeita dados com identidade efetiva de outro perfil',()async{
    final api=IdeApi(client:MockClient((request)async=>http.Response('{"turmas":[]}',200,headers:{'x-ide-usuario':'99'})));
    api.token='sessao-professor';
    api.bindIdentity('40');
    await expectLater(api.request('/nivel4/turmas'),throwsA(isA<ApiFailure>()));
    api.client.close();
  },skip:const String.fromEnvironment('IDE_API_URL').isEmpty);
  test('Resposta de sessão anterior não é usada depois de sair', () async {
    final started=Completer<void>();
    final pending=Completer<http.Response>();
    final api=IdeApi(client:MockClient((request) async {
      started.complete();
      return pending.future;
    }));
    api.token='sessao-antiga';
    final result=api.request('/auth/me');
    await started.future;
    api.token='sessao-nova';
    final check=expectLater(result,throwsA(isA<ApiFailure>()));
    pending.complete(http.Response('{"nome":"Conta anterior"}',200));
    await check;
    api.client.close();
  },skip:const String.fromEnvironment('IDE_API_URL').isEmpty);

}
