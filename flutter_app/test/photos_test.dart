import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ide_plus_flutter/photos.dart';

void main(){
  test('Compacta e conserva proporção de foto em JPEG',(){
    final original=img.Image(width:1600,height:800);
    final result=compactPhoto(Uint8List.fromList(img.encodePng(original)));
    expect(result,startsWith('data:image/jpeg;base64,'));
    final bytes=photoBytes(result)!;
    expect(bytes.length,lessThanOrEqualTo(maxPhotoBytes));
    final decoded=img.decodeJpg(bytes)!;
    expect(decoded.width,800);
    expect(decoded.height,400);
  });
  test('Rejeita imagem inválida e não quebra avatar sem foto',(){
    expect(()=>compactPhoto(Uint8List.fromList([1,2,3])),throwsFormatException);
    expect(photoBytes(null),isNull);
    expect(photoBytes('data:image/jpeg;base64,INVALID!'),isNull);
  });
}
