import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'report_pdf.dart' show pdfNavy,pdfGold,reportDate;

String _value(Map<String,dynamic> data,String key)=>data[key]?.toString()??'';
String _percent(Map<String,dynamic> data,String key)=>data[key]==null?'Não informado':'${data[key].toString().replaceAll('.',',')}%';

Future<Uint8List> buildDiplomaPdf(Map<String,dynamic> data)=>buildDiplomasPdf([data]);
Future<Uint8List> buildDiplomasPdf(List<Map<String,dynamic>> items) async {
  final doc=pw.Document(title:'IDE+ - Certificado de discipulado');
  for(final data in items){
  for(final k in ['numero','aluno','denominacao','curriculo','data_conclusao']){
    if(_value(data,k).trim().isEmpty)throw FormatException('Certificado sem informação obrigatória: $k');
  }

  pw.Widget text(String value,double size,{bool bold=false,PdfColor color=pdfNavy})=>pw.Text(value,
    textAlign:pw.TextAlign.center,style:pw.TextStyle(fontSize:size,color:color,fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal));
  doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4.landscape,margin:const pw.EdgeInsets.all(24),build:(ctx)=>pw.Container(
    decoration:pw.BoxDecoration(border:pw.Border.all(color:pdfNavy,width:3)),
    padding:const pw.EdgeInsets.all(7),
    child:pw.Container(decoration:pw.BoxDecoration(border:pw.Border.all(color:pdfGold,width:1.5)),
      padding:const pw.EdgeInsets.symmetric(horizontal:28,vertical:20),
      child:pw.Column(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
        pw.Column(children:[
          pw.RichText(text:pw.TextSpan(children:[pw.TextSpan(text:'IDE',style:pw.TextStyle(color:pdfNavy,fontSize:25,fontWeight:pw.FontWeight.bold)),
            pw.TextSpan(text:'+',style:pw.TextStyle(color:pdfGold,fontSize:25,fontWeight:pw.FontWeight.bold))])),
          text(_value(data,'denominacao'),15,bold:true),
          pw.SizedBox(height:12),
          text('CERTIFICADO DE CONCLUSÃO',27,bold:true),
          text('DISCIPULADO',13,bold:true,color:pdfGold),
        ]),
        pw.Expanded(child:pw.Center(child:pw.FittedBox(fit:pw.BoxFit.scaleDown,child:pw.SizedBox(width:640,child:pw.Column(mainAxisSize:pw.MainAxisSize.min,children:[
          text('Certificamos que',13),
          pw.SizedBox(height:12),
          text(_value(data,'aluno'),29,bold:true),
          pw.SizedBox(height:12),
          text('concluiu o currículo de discipulado',13),
          text(_value(data,'curriculo'),20,bold:true),
          pw.SizedBox(height:8),
          text('Turma: ${_value(data,'turma')}',12),
          text('Conclusão: ${reportDate(data['data_conclusao'])}',12),
          pw.SizedBox(height:8),
          text('Frequência: ${_percent(data,'frequencia')}     |     Nota final: ${_percent(data,'nota')}',12,bold:true),
          pw.SizedBox(height:5),
          text([_value(data,'cidade'),_value(data,'congregacao')].where((v)=>v.isNotEmpty).join(' - '),11),
        ]))))),
        pw.Column(children:[
          pw.Container(width:270,child:pw.Divider(color:pdfNavy)),
          text(_value(data,'professor'),12,bold:true),
          text('Professor responsável',10),
          pw.SizedBox(height:16),
          pw.Divider(color:pdfGold),
          pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
            pw.Text('Registro: ${_value(data,'numero')}',style:const pw.TextStyle(fontSize:9,color:pdfNavy)),
            pw.Text('Emissão: ${reportDate(data['data_emissao'])}',style:const pw.TextStyle(fontSize:9,color:pdfNavy)),
          ]),
        ]),
      ]),
    ),
  )));
  }
  return doc.save();
}
