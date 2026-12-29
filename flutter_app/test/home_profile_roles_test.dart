import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/main.dart';

void main() {
  testWidgets('Identifica os cinco perfis, inclusive cargo e liderança', (tester) async {
    final dynamic session = const SessionPage().createState();
    const roles = ['Pastor Presidente', 'Pastor Local', 'Coordenador', 'Professor', 'Aluno'];
    for (var i = 0; i < roles.length; i++) {
      for (final cargo in [null, roles[i].toUpperCase(), 'Secretário']) {
        session.profile = <String, dynamic>{
          'nivel': i + 1, 'nome': 'Teste', 'cargo': cargo,
          'pastor_presidente_nome': 'Ana', 'pastor_local_nome': 'Rui',
        };
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
          width: 240, child: Column(children: session.profileIdentityLines()),
        ))));
        final suffix = cargo == 'Secretário' ? ' · Secretário' : '';
        expect(find.text('Função: ${roles[i]}$suffix'), findsOneWidget);
        expect(find.textContaining('Nível'), findsNothing);
        expect(find.text('Pastor Presidente: Ana'), i == 0 ? findsNothing : findsOneWidget);
      }
    }
  });
}
