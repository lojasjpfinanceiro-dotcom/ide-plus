import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/materials.dart';

void main(){
  test('Aceita links HTTPS e bloqueia esquemas inseguros',(){
    expect(safeMaterialUrl('https://example.com/aula'),isNotNull);
    for(final v in ['javascript:alert(1)','file:///tmp/a.pdf','http://example.com/aula','https://user:pass@example.com','/aula']){
      expect(safeMaterialUrl(v),isNull);
    }
  });
  test('Confere assinatura básica de PDF e imagens',(){
    expect(validMaterialBytes('application/pdf',Uint8List.fromList([37,80,68,70,45,49])),isTrue);
    expect(validMaterialBytes('image/jpeg',Uint8List.fromList([255,216,255])),isTrue);
    expect(validMaterialBytes('image/png',Uint8List.fromList([137,80,78,71,13,10,26,10])),isTrue);
    expect(validMaterialBytes('image/webp',Uint8List.fromList([82,73,70,70,0,0,0,0,87,69,66,80])),isTrue);
    expect(validMaterialBytes('application/pdf',Uint8List.fromList([1,2,3])),isFalse);
    expect(validMaterialBytes('text/html',Uint8List.fromList([37,80,68,70,45])),isFalse);
  });
}
