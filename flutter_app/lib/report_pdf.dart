import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const pdfNavy=PdfColor(0.075,0.161,0.294);
const pdfGold=PdfColor(0.851,0.643,0.255);
const pdfLight=PdfColor(0.94,0.96,0.98);

String reportDate(dynamic value){
  final s=value?.toString()??'';
  final match=RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  return match==null?s:'${match[3]}/${match[2]}/${match[1]}';
}
List<Map<String,dynamic>> _rows(dynamic v)=>v is List?v.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList():[];
String _n(Map row,String k)=>(row[k]??0).toString();
String _month(dynamic value){
  final s=value?.toString()??'';
  final m=RegExp(r'^(\d{4})-(\d{2})').firstMatch(s);
  return m==null?s:'${m[2]}/${m[1]}';
}
pw.Widget _heading(String title)=>pw.Padding(padding:const pw.EdgeInsets.only(top:16,bottom:6),child:pw.Text(title,style:pw.TextStyle(fontSize:14,color:pdfNavy,fontWeight:pw.FontWeight.bold)));
pw.Widget _table(List<String> headers,List<List<String>> rows,{Map<int,pw.TableColumnWidth>? widths})=>pw.TableHelper.fromTextArray(
  headers:headers,data:rows,columnWidths:widths,
  headerDecoration:const pw.BoxDecoration(color:pdfNavy),
  headerStyle:pw.TextStyle(color:PdfColors.white,fontWeight:pw.FontWeight.bold,fontSize:8),
  cellStyle:const pw.TextStyle(fontSize:8),
  cellPadding:const pw.EdgeInsets.symmetric(horizontal:5,vertical:6),
  oddRowDecoration:const pw.BoxDecoration(color:pdfLight),
  border:pw.TableBorder.all(color:PdfColors.grey300,width:0.4),
  cellAlignment:pw.Alignment.centerRight,cellAlignments:{0:pw.Alignment.centerLeft,1:pw.Alignment.centerLeft},
);
Future<Uint8List> buildReportPdf({required Map<String,dynamic> report,required String denomination,required String city,required String congregation,required String user,String pastor='Todos',String responsible='Todos'}) async{
  final totals=report['totais'] is Map?report['totais'] as Map:const {};
  final months=_rows(report['mensal']),groups=_rows(report['grupos']);
  final doc=pw.Document(title:'IDE+ - Relatório gerencial',author:'IDE+');
  final period='${reportDate(report['inicio'])} a ${reportDate(report['fim'])}';
  doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,margin:const pw.EdgeInsets.all(32),maxPages:1000,
    header:(context)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
        pw.RichText(text:pw.TextSpan(children:[
          pw.TextSpan(text:'IDE',style:pw.TextStyle(color:pdfNavy,fontSize:24,fontWeight:pw.FontWeight.bold)),
          pw.TextSpan(text:'+',style:pw.TextStyle(color:pdfGold,fontSize:24,fontWeight:pw.FontWeight.bold)),
        ])),
        pw.Text('RELATÓRIO GERENCIAL',style:pw.TextStyle(color:pdfNavy,fontSize:12,fontWeight:pw.FontWeight.bold)),
      ]),
      pw.Text(denomination,style:pw.TextStyle(fontSize:13,fontWeight:pw.FontWeight.bold)),
      pw.Text('Período: $period  |  Cidade: $city  |  Congregação: $congregation',style:const pw.TextStyle(fontSize:9)),
      pw.Text('Pastor: $pastor  |  Responsável: $responsible',style:const pw.TextStyle(fontSize:9)),
      pw.Divider(color:pdfGold),
    ]),
    footer:(context)=>pw.Column(children:[
      pw.Divider(color:PdfColors.grey300),
      pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
        pw.Text('Emitido por $user em ${reportDate(DateTime.now().toIso8601String())}',style:const pw.TextStyle(fontSize:8)),
        pw.Text('Página ${context.pageNumber} de ${context.pagesCount}',style:const pw.TextStyle(fontSize:8)),
      ]),
    ]),
    build:(context)=>[
      _heading('Eventos no período'),
      _table(['Indicador','Quantidade'],[
        ['Conversões',_n(totals,'conversoes_periodo')],
        ['Batismos',_n(totals,'batismos_periodo')],
        ['Afastamentos',_n(totals,'afastamentos_periodo')],
      ]),
      _heading('Situação acumulada atual'),
      _table(['Convertidos','Discipulados','Batizados','Afastados'],[
        ['convertidos','discipulados','batizados','afastados'].map((k)=>_n(totals,k)).toList(),
      ]),
      pw.SizedBox(height:5),
      pw.Text('Os acumulados incluem todos os cadastros da área selecionada, independentemente do período. As etapas alcançadas por afastados são preservadas.',style:const pw.TextStyle(fontSize:8)),
      _heading('Evolução mensal'),
      if(months.isEmpty)pw.Text('Nenhum evento no período.',style:const pw.TextStyle(fontSize:9))
      else _table(['Mês','Conversões','Batismos','Afastamentos'],[
        for(final m in months)[_month(m['mes']),_n(m,'convertidos'),_n(m,'batizados'),_n(m,'afastados')],
      ]),
      if(report['produtividade'] is Map)...[
        _heading('Produtividade no período'),
        _table(['Visitas','Contatos','Aulas registradas','Pessoas acompanhadas'],[
          [for(final k in ['visitas','contatos','aulas','pessoas_acompanhadas'])_n(report['produtividade'] as Map,k)],
        ]),
        _heading('Atividades por autor do registro'),
        _table(['Autor','Visitas','Contatos','Aulas','Pessoas acompanhadas'],[
          for(final a in _rows(report['produtividade_equipe']))[a['nome']?.toString()??'Sem autor identificado',for(final k in ['visitas','contatos','aulas','pessoas_acompanhadas'])_n(a,k)],
        ]),
      ],
      if(report['pendencias'] is Map)...[
        _heading('Pendências atuais (categorias podem se sobrepor)'),
        _table(['Atrasadas','Hoje','Sem agendamento','Sem responsável'],[
          [for(final k in ['atrasadas','hoje','sem_agendamento','sem_responsavel'])_n(report['pendencias'] as Map,k)],
        ]),
      ],
      _heading('Resultados por responsável'),
      if(_rows(report['equipe']).isEmpty)pw.Text('Nenhum cadastro neste escopo.',style:const pw.TextStyle(fontSize:9))
      else _table(['Responsável','Conversões no período','Batismos no período','Afastamentos no período','Convertidos total'],[for(final r in _rows(report['equipe']))[r['nome']?.toString()??'Sem responsável',for(final k in ['conversoes_periodo','batismos_periodo','afastamentos_periodo','convertidos'])_n(r,k)]]),
      _heading('Resultados por congregação'),
      if(groups.isEmpty)pw.Text('Nenhum cadastro neste escopo.',style:const pw.TextStyle(fontSize:9))
      else _table(['Cidade','Congregação','Conversões no período','Batismos no período','Afastamentos no período','Convertidos total','Discipulados total','Batizados total','Afastados atual'],[
        for(final g in groups)[g['cidade']?.toString()??'',g['congregacao']?.toString()??'',
          for(final k in ['conversoes_periodo','batismos_periodo','afastamentos_periodo','convertidos','discipulados','batizados','afastados'])_n(g,k)],
      ],widths:{0:const pw.FlexColumnWidth(1.35),1:const pw.FlexColumnWidth(1.65),for(var i=2;i<9;i++)i:const pw.FlexColumnWidth(1)}),
    ],
  ));
  return doc.save();
}
