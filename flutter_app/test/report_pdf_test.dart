import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ide_plus_flutter/report_pdf.dart';

void main(){
  test('Gera PDF com cabeçalho, filtros e tabelas',()async{
    final bytes=await buildReportPdf(
      report:{'inicio':'2026-12-01','fim':'2026-12-22',
        'totais':{'conversoes_periodo':5,'batismos_periodo':2,'afastamentos_periodo':1,'convertidos':12,'discipulados':7,'batizados':4,'afastados':1},
        'mensal':[{'mes':'2026-12','convertidos':5,'batizados':2,'afastados':1}],
        'grupos':[{'cidade':'Palmares','congregacao':'Sede','conversoes_periodo':5,'batismos_periodo':2,'afastamentos_periodo':1,'convertidos':12,'discipulados':7,'batizados':4,'afastados':1}]},
      denomination:'Igreja de teste',city:'Palmares',congregation:'Sede',user:'Usuário de teste');
    expect(ascii.decode(bytes.take(5).toList()),'%PDF-');
    expect(bytes.length,greaterThan(1000));
  });
  test('Gera PDF com relatório vazio',()async{
    final bytes=await buildReportPdf(report:{'inicio':'2026-12-01','fim':'2026-12-22','totais':{},'mensal':[],'grupos':[]},
      denomination:'Igreja de teste',city:'Todas',congregation:'Todas',user:'Teste');
    expect(ascii.decode(bytes.take(5).toList()),'%PDF-');
  });
}
