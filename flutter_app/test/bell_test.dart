import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ide_plus_flutter/main.dart';

void main() {
  for (final level in [4, 5]) {
    testWidgets('Sino da conta $level', (tester) async {
      bool seen = false;
      final api = IdeApi(client: MockClient((req) async {
        final result = switch (req.url.path) {
          '/api/auth/pronto' => {'ok': true},
          '/api/auth/login' => {'token': 'teste', 'trocar_senha': false},
          '/api/auth/me' => {
              'nivel': level,
              'nome': 'Ana',
              'id': '2',
              'permissoes': [],
              'trocar_senha': false
            },
          '/api/nivel4/comunicados' => {
              'nao_lidos': 1,
              'convites': level == 4 && !seen ? 1 : 0
            },
          '/api/nivel4/aluno/me/avisos' => {
              'avisos': [
                {'titulo': 'Aula hoje', 'tipo': 'AULA'}
              ]
            },
          '/api/nivel4/professor/compartilhadas' => {
              'aulas': [
                {
                  'id': '3',
                  'tipo': 'SUBSTITUICAO',
                  'autor': 'Rui',
                  'atribuido_em': 'v1',
                  'licao_titulo': 'Graça',
                  'turma': 'A'
                }
              ]
            },
          '/api/nivel4/professor/compartilhadas/3/ver' => {'ok': seen = true},
          _ => <String, dynamic>{},
        };
        return http.Response(jsonEncode(result), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }));
      addTearDown(api.client.close);
      await tester.pumpWidget(IdeApp(api: api));
      await tester.enterText(
          find.byType(TextFormField).first, 'teste@fixture.invalid');
      await tester.enterText(find.byType(TextFormField).at(1), 'senha-teste');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Central de avisos'));
      await tester.pumpAndSettle();
      expect(find.text('Comunicados'), findsOneWidget);
      if (level == 4) {
        await tester.tap(find.text('Convites e substituições').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('Rui indicou você'), findsOneWidget);
        expect(seen, isFalse);
        await tester.tap(find.text('Graça · Substituição'));
        await tester.pumpAndSettle();
        expect(seen, isTrue);
        await tester.tap(find.text('Fechar'));
        await tester.pumpAndSettle();
        expect(find.textContaining('nova atribuição'), findsNothing);
      } else {
        await tester.tap(find.text('Meus avisos').last);
        await tester.pumpAndSettle();
        expect(find.text('Aula hoje'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: const String.fromEnvironment('IDE_API_URL').isEmpty);
  }
}
