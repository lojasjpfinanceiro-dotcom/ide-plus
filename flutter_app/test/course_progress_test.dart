import 'package:ide_plus_flutter/diploma_pdf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/course_progress.dart';
import 'package:ide_plus_flutter/study.dart' show AttendanceForm;

void main() {
  testWidgets('Visão da liderança abre turma e lições', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: CourseOverview(
            request: (path, method, body) async => {
                  'gestao': true,
                  'alunos': [
                    for (int n = 1; n <= 2; n++)
                      {
                        'id': n,
                        'nome': 'Aluno $n',
                        'cidade': 'Recife',
                        'turma': 'Turma A',
                        'turma_id': 2,
                        'programa': 'Programa',
                        'status': 'ATIVO',
                        'progresso': [
                          {'id': 1, 'titulo': 'Salvação', 'concluida': n == 1}
                        ]
                      }
                  ]
                })));
    await tester.pumpAndSettle();
    expect(find.textContaining('50% das lições'), findsOneWidget);
    await tester.tap(find.text('Progresso por turma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turma A · Recife'));
    await tester.pumpAndSettle();
    expect(find.text('Salvação'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('PDF de diplomação em lote', () async {
    final pdf = await buildDiplomasPdf([
      for (int i = 1; i < 3; i++)
        {
          'aluno': 'Aluno $i',
          'numero': 'DIP-$i',
          'denominacao': 'Igreja',
          'curriculo': 'Programa',
          'data_conclusao': '2026-02-01',
          'data_emissao': '2026-04-01',
          'frequencia': 100
        }
    ]);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
  });
  for (final width in [320.0, 390.0, 1024.0]) {
    testWidgets('Entrada na sexta lição em $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final student = {
        'nome': 'Maria',
        'progresso': [
          for (int n = 1; n <= 12; n++)
            {
              'titulo': 'Lição $n',
              'modulo': 'A',
              'concluida': n >= 6,
              'presente': n >= 6
            }
        ]
      };
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: CourseGrid(student: student))));
      expect(find.byIcon(Icons.check), findsNWidgets(7));
      expect(find.textContaining('58%'), findsOneWidget);
      await tester.tap(find.textContaining('58%'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Presença pendente'), findsNWidgets(5));
      expect(find.textContaining('Concluída'), findsNWidgets(7));
    });
  }
  testWidgets('Chamada só envia presença', (tester) async {
    Map<String, dynamic>? payload;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AttendanceForm(
                lesson: const {'id': 1},
                request: (path, method, body) async {
                  if (method == 'POST') payload = body;
                  return {
                    'tarefa': 'Pesquisar',
                    'alunos': [
                      {
                        'inscricao_id': 1,
                        'nome': 'Maria',
                        'presente': true,
                        'tarefa_concluida': true
                      }
                    ]
                  };
                }))));
    await tester.pumpAndSettle();
    expect(find.text('Tarefa concluída'), findsNothing);
    await tester.tap(find.text('Salvar chamada'));
    await tester.pumpAndSettle();
    expect(
        payload?['presencas'].first.containsKey('tarefa_concluida'), isFalse);
  });
}
