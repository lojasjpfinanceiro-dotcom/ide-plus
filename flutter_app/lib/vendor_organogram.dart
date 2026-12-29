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
 int selection=-2;
 final palette=['#1E40AF','#047857','#7E22CE','#B45309','#0369A1','#475569'];
 @override void initState(){super.initState();load();}
 Future<Map<String,dynamic>> fresh()=>widget.request('/fornecedor/organograma','GET',null);
 List<Map> pages(Map r)=>((r['mapa'] as Map)['paginas'] as List).whereType<Map>().where((p)=>selection==-2||p['nivel']==selection).toList();
 Future<void> load()async{
  setState((){busy=true;error=null;});
  try{final r=await fresh();if(mounted)setState(()=>data=r);}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 pw.Widget node(String text,PdfColor color,{double height=30,double size=10})=>pw.Container(height:height,alignment:pw.Alignment.center,padding:const pw.EdgeInsets.all(4),decoration:pw.BoxDecoration(color:color,borderRadius:pw.BorderRadius.circular(5)),child:pw.Text(text,textAlign:pw.TextAlign.center,style:pw.TextStyle(color:PdfColors.white,fontSize:size)));
 pw.Widget stem([double height=10])=>pw.Center(child:pw.Container(width:1,height:height,color:PdfColors.grey600));
 Future<void> download()async{
  setState((){busy=true;error=null;});
  try{
   final r=await fresh();if(!mounted)return;setState(()=>data=r);
   final font=pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
   final doc=pw.Document(title:'IDE+ - Mapa funcional');
   final list=pages(r);
   if(list.isEmpty)throw StateError('Mapa indisponível.');
   for(var k=0;k<list.length;k++){
    final p=list[k],groups=(p['grupos'] as List).cast<Map>(),flows=(p['fluxos'] as List).cast<Map>();
    doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4.landscape,margin:const pw.EdgeInsets.all(24),theme:pw.ThemeData.withFont(base:font,bold:font),build:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
     pw.Text('IDE+ | MAPA FUNCIONAL',style:pw.TextStyle(fontSize:12,color:PdfColor.fromHex('#1E40AF'))),
     pw.Text(p['titulo'].toString(),style:const pw.TextStyle(fontSize:22)),
     pw.SizedBox(height:8),
     pw.Center(child:pw.SizedBox(width:250,child:node(p['nivel']==-1?'IDE+':"Nível ${p['nivel']}",PdfColor.fromHex('#172554'),height:32,size:13))),
     stem(),
     pw.Container(height:1,color:PdfColors.grey600,margin:pw.EdgeInsets.symmetric(horizontal: (PdfPageFormat.a4.landscape.width-48)/(groups.length*2))),
     pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[for(var i=0;i<groups.length;i++)pw.Expanded(child:pw.Padding(padding:const pw.EdgeInsets.symmetric(horizontal:3),child:pw.Column(children:[
      stem(),node(groups[i]['titulo'].toString(),PdfColor.fromHex(palette[i%palette.length]),height:34,size:11),
      for(final item in groups[i]['itens'] as List)...[stem(7),node(item.toString(),PdfColor.fromHex('#334155'),height:32,size:9)],
     ])))]),
     pw.SizedBox(height:14),
     for(final f in flows)...[
      pw.Text(f['titulo'].toString(),style:const pw.TextStyle(fontSize:12)),pw.SizedBox(height:4),
      pw.Row(children:[for(var i=0;i<(f['passos'] as List).length;i++)...[
       if(i>0)pw.Padding(padding:const pw.EdgeInsets.symmetric(horizontal:3),child:pw.Text('>',style:const pw.TextStyle(fontSize:12))),
       pw.Expanded(child:node((f['passos'] as List)[i].toString(),PdfColor.fromHex('#0F766E'),height:36,size:9)),
      ]]),pw.SizedBox(height:8),
     ],
     pw.Spacer(),pw.Text((r['mapa'] as Map)['nota'].toString(),style:const pw.TextStyle(fontSize:8)),
     pw.Divider(),pw.Text("Versão: ${r['versao']} | Consulta: ${r['consultado_em']} | ${k+1}/${list.length}",style:const pw.TextStyle(fontSize:8)),
    ])));
   }
   await Printing.sharePdf(bytes:await doc.save(),filename:'IDE-mapa-${selection==-2?"completo":selection==-1?"geral":"nivel-$selection"}.pdf');
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Text('Mapa funcional do IDE+',style:Theme.of(context).textTheme.titleLarge),
  const Text('Selecione o mapa geral, um nível ou todos. Cada PDF consulta a versão publicada.'),
  Wrap(spacing:6,runSpacing:6,children:[for(final i in [-2,-1,0,1,2,3,4,5])ChoiceChip(label:Text(i==-2?'Completo':i==-1?'Geral':'Nível $i'),selected:selection==i,onSelected:busy?null:(_)=>setState(()=>selection=i))]),
  Wrap(spacing:8,children:[OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Atualizar')),FilledButton.icon(onPressed:busy?null:download,icon:const Icon(Icons.picture_as_pdf),label:const Text('Baixar PDF atualizado'))]),
  if(busy)const LinearProgressIndicator(),
  if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
  if(data!=null)...[
   Text("Versão: ${data!['versao']}"),
   for(final p in pages(data!))Card(child:ExpansionTile(title:Text(p['titulo'].toString()),children:[for(final g in p['grupos'] as List)ListTile(title:Text(g['titulo'].toString()),subtitle:Text((g['itens'] as List).join(' • '))),for(final f in p['fluxos'] as List)ListTile(title:Text(f['titulo'].toString()),subtitle:Text((f['passos'] as List).join(' → ')))])),
  ],
 ]);
}
