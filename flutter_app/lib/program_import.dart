import 'dart:convert';
import 'dart:typed_data' show Uint8List;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'materials.dart';
import 'users.dart';

List<Map<String,String>> parseProgramOutline(String text) {
  final result=<Map<String,String>>[];
  for(final raw in text.split(RegExp(r'\r?\n'))){
    var line=raw.replaceFirst(RegExp(r'^\uFEFF'),'').trim();
    if(line.isEmpty){continue;}
    line=line.replaceFirst(RegExp(r'^(?:(?:aula|lição|licao|capítulo|capitulo)\s+)?\d+\s*[.)–—:\-]\s*',caseSensitive:false),'').trim();
    line=line.replaceFirst(RegExp(r'^[-•]\s+'),'').trim();
    final separator=line.indexOf('|');
    final title=(separator<0?line:line.substring(0,separator)).trim();
    final summary=separator<0?'':line.substring(separator+1).trim();
    if(title.isNotEmpty){result.add({'titulo':title,'resumo':summary});}
  }
  return result;
}
class ProgramImportDialog extends StatefulWidget {
  const ProgramImportDialog({super.key,required this.request,required this.upload,required this.materialMode});
  final UserRequest request;
  final MaterialUpload upload;
  final bool materialMode;
  @override
  State<ProgramImportDialog> createState()=>_ProgramImportDialogState();
}
class _ProgramImportDialogState extends State<ProgramImportDialog>{
  final name=TextEditingController(),outline=TextEditingController();
  String? filename,mime,error;
  Uint8List? bytes;
  dynamic uploadedId;
  bool busy=false,reviewed=false;
  List<Map<String,String>> lessons=[];
  @override
  void dispose(){name.dispose();outline.dispose();super.dispose();}
  Future<void> pick()async{
    if(busy){return;}
    setState((){busy=true;error=null;});
    try{
      final file=await FilePicker.platform.pickFiles(type:FileType.custom,
        allowedExtensions:widget.materialMode?materialTypes.keys.toList():['txt'],withData:true);
      if(!mounted||file==null){return;}
      final f=file.files.single,b=f.bytes;
      if(b==null||b.isEmpty){throw Exception('Arquivo vazio.');}
      if(widget.materialMode){
        final type=materialTypes[f.extension?.toLowerCase()];
        if(type==null||b.length>materialLimit||!validMaterialBytes(type,b)){throw Exception('Selecione PDF, JPG, PNG ou WEBP válido de até 15 MB.');}
        setState((){filename=f.name;mime=type;bytes=b;uploadedId=null;reviewed=false;});
      }else{
        if(b.length>1024*1024){throw Exception('O arquivo TXT deve ter até 1 MB.');}
        final content=utf8.decode(b);
        setState((){outline.text=content;filename=f.name;reviewed=false;});
      }
      if(name.text.trim().isEmpty){name.text=f.name.replaceFirst(RegExp(r'\.[^.]+$'),'');}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  void review(){
    final items=parseProgramOutline(outline.text);
    String? problem;
    if(name.text.trim().isEmpty||name.text.trim().length>160){problem='Informe o nome da programação (até 160 caracteres).';}
    else if(widget.materialMode&&bytes==null){problem='Selecione o PDF ou imagem do caderno.';}
    else if(items.isEmpty||items.length>100){problem='Informe de 1 a 100 aulas, uma por linha.';}
    else if(items.any((a)=>a['titulo']!.length>160||a['resumo']!.length>10000)){problem='Revise os temas (até 160 caracteres) e explicações (até 10.000 caracteres).';}
    setState((){error=problem;lessons=items;reviewed=problem==null;});
  }
  Future<void> save()async{
    if(busy||!reviewed){return;}
    setState((){busy=true;error=null;});
    try{
      if(widget.materialMode&&uploadedId==null){
        final saved=await widget.upload(filename!,mime!,bytes!);
        uploadedId=saved['id'];
        if(uploadedId==null){throw Exception('Não foi possível identificar o arquivo enviado.');}
      }
      if(!mounted){return;}
      final r=await widget.request('/discipulado/biblioteca/importar-programacao','POST',
        {'nome':name.text.trim(),'aulas':lessons,if(uploadedId!=null)'arquivo_id':uploadedId});
      if(mounted){Navigator.pop(context,r);}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  Widget step(String number,String label)=>Padding(padding:const EdgeInsets.only(top:12,bottom:6),
    child:Row(children:[CircleAvatar(radius:13,backgroundColor:const Color(0xFF175DA8),child:Text(number,style:const TextStyle(color:Colors.white,fontSize:13))),const SizedBox(width:8),Expanded(child:Text(label,style:const TextStyle(fontWeight:FontWeight.bold)))]));
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text(widget.materialMode?'Importar caderno de discipulado':'Importar programação de texto'),
    content:SizedBox(width:620,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      if(busy)const LinearProgressIndicator(),
      step('1','Escolha o material'),
      OutlinedButton.icon(onPressed:busy?null:pick,icon:Icon(widget.materialMode?Icons.picture_as_pdf_outlined:Icons.description_outlined),
        label:Text(widget.materialMode?'Selecionar PDF ou imagem':'Selecionar arquivo TXT (opcional)')),
      if(filename!=null)Text('Arquivo: $filename'),
      if(widget.materialMode)const Text('PDF ou imagem de até 15 MB. O caderno original ficará disponível nas aulas. A leitura automática de PDF e imagens não está habilitada: copie ou digite o sumário abaixo.'),
      step('2','Nome e organização das aulas'),
      TextField(controller:name,enabled:!busy,maxLength:160,decoration:const InputDecoration(labelText:'Nome da programação'),onChanged:(_)=>setState(()=>reviewed=false)),
      const SizedBox(height:8),
      TextField(controller:outline,enabled:!busy,minLines:5,maxLines:10,decoration:const InputDecoration(labelText:'Sumário / relação das aulas',alignLabelWithHint:true,border:OutlineInputBorder(),
        hintText:'1. Salvação pela graça\n2. Arrependimento e nova vida\n3. A Palavra de Deus'),
        onChanged:(_)=>setState(()=>reviewed=false)),
      const Text('Uma aula por linha, na ordem desejada. Opcional: tema | explicação. Você pode alterar e completar cada aula depois.'),
      step('3','Conferir antes de importar'),
      OutlinedButton.icon(onPressed:busy?null:review,icon:const Icon(Icons.fact_check_outlined),label:const Text('Conferir aulas')),
      if(reviewed)...[
        Text('Serão criadas ${lessons.length} aulas.',style:const TextStyle(color:Color(0xFF176B42),fontWeight:FontWeight.bold)),
        for(var i=0;i<lessons.length;i++)ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:CircleAvatar(radius:13,child:Text((i+1).toString())),title:Text(lessons[i]['titulo']!),subtitle:lessons[i]['resumo']!.isEmpty?null:Text(lessons[i]['resumo']!,maxLines:2,overflow:TextOverflow.ellipsis)),
      ],
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]))),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton.icon(onPressed:busy||!reviewed?null:save,icon:const Icon(Icons.save_outlined),label:Text(reviewed?'Importar ${lessons.length} aulas':'Importar'))],
  ));
}
