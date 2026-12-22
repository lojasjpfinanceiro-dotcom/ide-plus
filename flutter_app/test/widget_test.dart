import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ide_plus_flutter/main.dart';

void main() {
  testWidgets('Exibe formulário e valida campos vazios', (tester) async {
    await tester.pumpWidget(const IdeApp());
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
