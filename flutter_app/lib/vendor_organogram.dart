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
   final lines=r['documento'].toString().split('\n');
   doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),maxPages:200,theme:pw.ThemeData.withFont(base:font,bold:font),
    header:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Text('IDE+ | Organograma geral',style:const pw.TextStyle(fontSize:18)),pw.Text('Versão: ${r['versao']}'),pw.Text('Consulta: ${r['consultado_em']}'),pw.Divider()]),
    footer:(c)=>pw.Text('Página ${c.pageNumber} de ${c.pagesCount}',style:const pw.TextStyle(fontSize:9)),
    build:(_)=>[for(final line in lines)pw.Padding(padding:const pw.EdgeInsets.only(bottom:3),child:pw.Text(line,style:pw.TextStyle(fontSize:line.startsWith('#')?13:9))) ]));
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
