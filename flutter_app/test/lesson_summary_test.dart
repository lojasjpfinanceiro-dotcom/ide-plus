import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/study.dart';

void main() {
  for (final width in [320.0, 390.0, 1024.0]) {
    testWidgets('Resumo, detalhes e menu em $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          home: ClassDetail(
              initialTab: 2,
              row: const {'id': 1, 'nome': 'Turma A', 'professor_id': 2},
              profile: const {'id': 2, 'nivel': 4},
              read: (_) async => [],
              resolve: Uri.parse,
              upload: (a, b, c) async => {},
              request: (path, method, body) async => {
                    'alunos': [],
                    'aulas': [
                      {
                        'id': 1,
                        'licao_titulo': 'Salvação pela graça',
                        'data_aula': '2026-12-29',
                        'professora_confirmou': false,
                        'hora_inicio': '19:00:00',
                        'hora_fim': '20:00:00'
                      },
                      {
                        'id': 2,
                        'licao_titulo': 'Arrependimento e nova vida',
                        'data_aula': '2026-12-28',
                        'professora_confirmou': true,
                        'presentes': 0
                      },
                    ]
                  })));
      await tester.pumpAndSettle();
      expect(find.text('Chamada realizada'), findsOneWidget);
      expect(find.text('Chamada pendente'), findsOneWidget);
      expect(find.text('Fazer chamada'), findsNothing);
      expect(find.text('29/12/2026 · 19:00–20:00'), findsOneWidget);
      await tester.tap(find.byTooltip('Ações da aula').first);
      await tester.pumpAndSettle();
      expect(find.text('Alterar aula'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('Fazer chamada'), findsNothing);
      final title = find.text('Salvação pela graça');
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(find.text('Fazer chamada'), findsOneWidget);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(find.text('Fazer chamada'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
