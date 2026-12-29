import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'users.dart';

class VendorOrganogram extends StatefulWidget {
 const VendorOrganogram({super.key,required this.request});
 final UserRequest request;
 @override State<VendorOrganogram> createState()=>_VendorOrganogramState();
}
class _VendorOrganogramState extends State<VendorOrganogram>{
 Map<String,dynamic>? data;
 String? error;
 bool busy=false;
 @override void initState(){super.initState();load();}
 Future<Map<String,dynamic>> fresh()=>widget.request('/fornecedor/organograma','GET',null);
 Future<void> load()async{
  setState((){busy=true;error=null;});
  try{final r=await fresh();if(mounted)setState(()=>data=r);}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> download()async{
  setState((){busy=true;error=null;});
  try{
   final r=await fresh();
   if(!mounted)return;
   setState(()=>data=r);
   final font=pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
   final doc=pw.Document(title:'IDE+ - Organograma geral');
   final source=r['documento'].toString();
   final hierarchy=RegExp(r'^\s*(?:F|P|L|C|T|A)\["N([0-5]) ([^"]+)"\]',multiLine:true);
   final names=<int,String>{for(final m in hierarchy.allMatches(source))int.parse(m[1]!):m[2]!};
   // Extract nodes even when they occur on the right side of an edge.
   for(final m in RegExp(r'\["N([0-5]) ([^"]+)"\]').allMatches(source)){names[int.parse(m[1]!)]=m[2]!;}
   if(names.length!=6)throw StateError('A documentação deve conter os seis níveis.');
   final colors=[PdfColor.fromHex('#334155'),PdfColor.fromHex('#1e40af'),PdfColor.fromHex('#0369a1'),PdfColor.fromHex('#0f766e'),PdfColor.fromHex('#7e22ce'),PdfColor.fromHex('#15803d')];
   final descriptions=['Clientes, planos e recebíveis','Estrutura e gestão da denominação','Cidades, congregações e batismo','Equipes, campanhas e discipulado','Ensino e atividades conforme atribuições','Aulas, frequência, avaliações e certificado'];
   doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),theme:pw.ThemeData.withFont(base:font,bold:font),build:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
    pw.Text('IDE+',style:pw.TextStyle(fontSize:30,color:colors[1])),
    pw.Text('ORGANOGRAMA GERAL',style:const pw.TextStyle(fontSize:21)),
    pw.Text('Hierarquia administrativa e jornada de discipulado',style:const pw.TextStyle(fontSize:11)),
    pw.SizedBox(height:14),
    for(var i=0;i<6;i++)...[
     if(i>0)pw.Center(child:pw.Container(height:17,width:2,color:PdfColors.grey500)),
     pw.Container(height:76,padding:const pw.EdgeInsets.symmetric(horizontal:15,vertical:9),decoration:pw.BoxDecoration(color:colors[i],borderRadius:pw.BorderRadius.circular(9)),child:pw.Row(children:[
      pw.Container(width:42,height:42,alignment:pw.Alignment.center,decoration:const pw.BoxDecoration(color:PdfColors.white,shape:pw.BoxShape.circle),child:pw.Text('$i',style:pw.TextStyle(fontSize:23,color:colors[i]))),
      pw.SizedBox(width:14),pw.Expanded(child:pw.Column(mainAxisAlignment:pw.MainAxisAlignment.center,crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
       pw.Text('Nível $i - ${names[i]}',style:const pw.TextStyle(fontSize:14,color:PdfColors.white)),
       pw.SizedBox(height:4),pw.Text(descriptions[i],style:const pw.TextStyle(fontSize:10,color:PdfColors.white)),
      ])),
     ])),
    ],
    pw.SizedBox(height:12),
    pw.Text('Nível 0: administração comercial separada da gestão pastoral.',style:const pw.TextStyle(fontSize:9)),
    pw.Spacer(),pw.Divider(),pw.Text('Versão: ${r['versao']}',style:const pw.TextStyle(fontSize:8)),pw.Text('Consulta: ${r['consultado_em']}',style:const pw.TextStyle(fontSize:8)),
   ])));
   await Printing.sharePdf(bytes:await doc.save(),filename:'IDE-organograma.pdf');
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Text('Organograma e documentação do IDE+',style:Theme.of(context).textTheme.titleLarge),
  const Text('Documento da versão publicada. A cada download é feita uma nova consulta ao servidor.'),
  Wrap(spacing:8,runSpacing:8,children:[
   OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Atualizar')),
   FilledButton.icon(onPressed:busy?null:download,icon:const Icon(Icons.picture_as_pdf),label:const Text('Baixar PDF atualizado')),
  ]),
  if(busy)const LinearProgressIndicator(),
  if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
  if(data!=null)...[
   Text("Versão: ${data!['versao']}"),
   Text("Consulta: ${data!['consultado_em']}"),
   const Divider(),
   SelectableText(data!['documento'].toString()),
  ],
 ]);
}
