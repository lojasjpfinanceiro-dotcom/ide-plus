import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/study.dart';

void main() {
  for (final done in [false, true]) {
    testWidgets('Agendamento com chamada registrada: $done', (tester) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: LessonSchedule(
        curriculum: '3',
        path: '/turmas/1/aulas',
        history: [
          {'licao_id': '7', 'parte': 1, 'professora_confirmou': done}
        ],
        request: (path, method, body) async => {
          'modulos': [
            {
              'id': 1,
              'nome': 'M',
              'licoes': [
                {'id': 7, 'titulo': 'Graça'}
              ]
            }
          ]
        },
      ))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lição'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('M · Graça').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Lição já ativa'),
          done ? findsNothing : findsOneWidget);
      expect(
          find.textContaining('Parte 2'), done ? findsOneWidget : findsNothing);
      expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Salvar'))
              .onPressed,
          isNull);
      expect(find.text('Online', skipOffstage: false), findsNothing);
    });
  }
}
