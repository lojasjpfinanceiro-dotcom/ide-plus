import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/diploma_pdf.dart';

void main(){
  test('Gera certificado com identificação da matrícula e critérios',()async{
    final bytes=await buildDiplomaPdf({'numero':'DIP-2026-TESTE','aluno':'João de Teste','denominacao':'Igreja de Teste',
      'curriculo':'Fundamentos da fé cristã','turma':'Turma A','cidade':'Recife','congregacao':'Sede',
      'professor':'Professor de Teste','data_conclusao':'2026-12-22','data_emissao':'2026-12-22','frequencia':95,'nota':90});
    expect(ascii.decode(bytes.take(5).toList()),'%PDF-');
    expect(bytes.length,greaterThan(1000));
  });
  test('Não emite certificado sem identificação',()async{
    await expectLater(buildDiplomaPdf({'aluno':'Teste'}),throwsFormatException);
  });
}
