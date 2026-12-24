import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/program_import.dart';

void main(){
  test('Sumário numerado e explicação por aula',(){
    final a=parseProgramOutline('1. Salvação\nAula 2 — Oração | Aprender a orar\n\n• Perdão');
    expect(a.map((v)=>v['titulo']).toList(),['Salvação','Oração','Perdão']);
    expect(a[1]['resumo'],'Aprender a orar');
  });
  test('Sumário vazio não cria aulas',(){
    expect(parseProgramOutline(' \n\n '),isEmpty);
  });
}
