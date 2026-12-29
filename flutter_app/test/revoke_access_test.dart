import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/study.dart';

void main() {
  testWidgets('Revogar acesso anterior permite convidar de novo',
      (tester) async {
    bool revoked = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LessonAccess(
                lesson: const {'id': 3, 'licao_titulo': 'Graça'},
                request: (path, method, body) async {
                  expect(path, '/nivel4/aulas/3/acessos');
                  if (method == 'POST') {
                    expect(body, {
                      'tipo': 'REVOGAR',
                      'professor_id': 4,
                      'atribuido_em': 'v1'
                    });
                    revoked = true;
                  }
                  return {
                    'professores': [
                      {'id': 4, 'nome': 'Professor teste'}
                    ],
                    'acessos': [
                      if (!revoked)
                        {
                          'professor_id': 4,
                          'nome': 'Professor teste',
                          'situacao': 'ANTERIOR',
                          'tipo': 'CONVITE',
                          'atribuido_em': 'v1'
                        }
                    ]
                  };
                }))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revogar acesso'));
    await tester.pumpAndSettle();
    expect(find.text('Acesso anterior'), findsNothing);
    expect(find.textContaining('Acesso por convite removido'), findsOneWidget);
    expect(find.byTooltip('Definir acesso'), findsOneWidget);
  });
}
