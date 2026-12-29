import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/study.dart';

void main() {
  for (final status in ['PENDENTE', 'ACEITO', 'ANTERIOR']) {
    testWidgets('Desistir apenas após confirmação: $status', (tester) async {
      var calls = 0;
      await tester.pumpWidget(MaterialApp(home:
          Scaffold(body: LessonAccess(request: (path, method, body) async {
        if (method == 'PUT') {
          expect(path, '/nivel4/professor/compartilhadas/2/responder');
          expect(body, {'situacao': 'DESISTIR', 'atribuido_em': 'v1'});
          calls++;
          return {'ok': true};
        }
        return {
          'pode_responder': true,
          'aulas': [
            {
              'id': 2,
              'tipo': 'SUBSTITUICAO',
              'licao_titulo': 'Graça',
              'turma': 'A',
              'data_aula': '2026-12-30',
              'situacao': status,
              'visto_em': true,
              'atribuido_em': 'v1'
            }
          ]
        };
      }))));
      await tester.pumpAndSettle();
      final title = find.text('Graça · Substituição');
      await tester.tap(title);
      await tester.pumpAndSettle();
      for (final action in ['Voltar', 'Confirmar desistência']) {
        final exit = find.text('Desistir e remover');
        await tester.ensureVisible(exit);
        await tester.tap(exit);
        await tester.pumpAndSettle();
        expect(calls, 0);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }
      expect(calls, 1);
      expect(title, findsNothing);
      expect(find.textContaining('Desistência registrada'), findsOneWidget);
    });
  }
}
