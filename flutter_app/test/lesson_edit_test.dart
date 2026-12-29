import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/study.dart';

void main() {
  testWidgets('Completa agendamento sem recriar a aula', (tester) async {
    Map<String, dynamic>? sent;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showDialog<bool>(
                        context: context,
                        builder: (_) => LessonSchedule(
                            curriculum: '1',
                            path: '/nivel4/aulas/42/agendamento',
                            lesson: const {
                              'licao_titulo': 'Salvação',
                              'data_aula': '2026-12-29',
                              'tipo_aula': 'PRESENCIAL'
                            },
                            request: (path, method, body) async {
                              expect(method, 'PUT');
                              expect(path, '/nivel4/aulas/42/agendamento');
                              sent = body;
                              return <String, dynamic>{};
                            })),
                    child: const Text('Editar'))))));
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    expect(find.text('Data: 2026-12-29'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Salvar');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Sala 1');
    for (final label in ['Início: Selecionar', 'Fim: Selecionar']) {
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(sent?['hora_inicio'], '19:00');
    expect(sent?['hora_fim'], '20:00');
    expect(sent?.containsKey('conteudo_aula'), isFalse);
  });
}
