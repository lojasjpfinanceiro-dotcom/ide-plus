import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/study.dart';

void main() {
  for (final accept in [true, false]) {
    testWidgets('Convite pendente até resposta: $accept', (tester) async {
      var status = 'PENDENTE';
      await tester.pumpWidget(MaterialApp(home:
          Scaffold(body: LessonAccess(request: (path, method, body) async {
        if (method == 'PUT') {
          expect(path, '/nivel4/professor/compartilhadas/9/responder');
          expect(body?['atribuido_em'], 'v1');
          if (!accept) expect(body?['justificativa'], 'Viagem');
          status = body!['situacao'];
        }
        return {
          'aulas': [
            {
              'id': 9,
              'tipo': 'SUBSTITUICAO',
              'autor': 'Ana',
              'licao_titulo': 'Graça',
              'atribuido_em': 'v1',
              'data_aula': '2026-12-29',
              'turma': 'A',
              'situacao': status,
              'conteudo_aula': 'Exclusivo',
              'link_live': 'https://example.com',
              'visto_em': status == 'PENDENTE' ? null : true
            }
          ]
        };
      }))));
      await tester.pumpAndSettle();
      final title = find.text('Graça · Substituição');
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(find.text('Pendente'), findsOneWidget);
      expect(find.text('Fazer chamada'), findsNothing);
      expect(find.text('Entrar na aula'), findsNothing);
      await tester.tap(find.text(accept ? 'Aceitar' : 'Recusar'));
      await tester.pumpAndSettle();
      if (!accept) {
        await tester.enterText(find.byType(TextField), 'Viagem');
        await tester.tap(find.text('Confirmar recusa'));
        await tester.pumpAndSettle();
      }
      expect(find.text(accept ? 'Aceito' : 'Recusado'), findsOneWidget);
      if (find.text('Fazer chamada').evaluate().isEmpty) {
        await tester.tap(title);
        await tester.pumpAndSettle();
      }
      expect(
          find.text('Fazer chamada'), accept ? findsOneWidget : findsNothing);
      expect(
          find.text('Entrar na aula'), accept ? findsOneWidget : findsNothing);
    });
  }
}
