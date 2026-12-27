import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/users.dart';

void main(){
 test('Link do IDE+ usa telefone com DDD ou país e não inclui senha',(){
   final uri=ideWhatsAppLink('(81) 99999-9999')!;
   expect(uri.host,'wa.me');
   expect(uri.path,'/5581999999999');
   expect(uri.queryParameters['text'],contains('https://ide-plus.onrender.com/'));
   expect(ideWhatsAppLink('+351 912 345 678')?.path,'/351912345678');
   expect(ideWhatsAppLink('9999'),isNull);
   expect(ideWhatsAppLink('81999999999',denominacaoId:42)?.queryParameters['text'],contains('https://ide-plus.onrender.com/?denominacao=42'));
   expect(ideWhatsAppNumber('5581999999999'),'5581999999999');
 });
}
