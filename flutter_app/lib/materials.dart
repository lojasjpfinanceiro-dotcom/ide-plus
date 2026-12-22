import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'users.dart';

typedef MaterialUpload = Future<Map<String,dynamic>> Function(String name,String type,Uint8List bytes);
typedef MaterialLink = Uri Function(String path);

const materialTypes={'pdf':'application/pdf','jpg':'image/jpeg','jpeg':'image/jpeg','png':'image/png','webp':'image/webp'};
const materialLimit=15*1024*1024;

Uri? safeMaterialUrl(String value){
  final uri=Uri.tryParse(value.trim());
  return uri!=null&&uri.scheme=='https'&&uri.host.isNotEmpty&&uri.userInfo.isEmpty?uri:null;
}
bool validMaterialBytes(String type,Uint8List b){
  bool starts(List<int> prefix)=>b.length>=prefix.length&&List.generate(prefix.length,(i)=>b[i]==prefix[i]).every((v)=>v);
  switch(type){
    case 'application/pdf': return starts([37,80,68,70,45]);
    case 'image/jpeg': return starts([255,216,255]);
    case 'image/png': return starts([137,80,78,71,13,10,26,10]);
    case 'image/webp': return starts([82,73,70,70])&&b.length>=12&&b[8]==87&&b[9]==69&&b[10]==66&&b[11]==80;
    default: return false;
  }
}

class LessonMaterials extends StatefulWidget{
  const LessonMaterials({super.key,required this.lesson,required this.request,required this.upload,required this.resolve,required this.editable,required this.onChanged});
  final Map<String,dynamic> lesson;
  final UserRequest request;
  final MaterialUpload upload;
  final MaterialLink resolve;
  final bool editable;
  final Future<void> Function() onChanged;
  @override
  State<LessonMaterials> createState()=>_LessonMaterialsState();
}
class _LessonMaterialsState extends State<LessonMaterials>{
  bool busy=false;
  String? error;
  Uri? prepared;
  String? preparedId;
  String get lessonPath=>'/discipulado/licoes/${widget.lesson['id']}';
  @override
  void didUpdateWidget(covariant LessonMaterials oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.lesson['slides_arquivo_id']!=widget.lesson['slides_arquivo_id']){
      prepared=null;preparedId=null;
    }
  }
  Future<void> open(Uri uri)async{
    try{
      if(!await launchUrl(uri,mode:LaunchMode.externalApplication,webOnlyWindowName:'_blank')){
        throw Exception('O navegador não permitiu abrir o material.');
      }
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
  }
  Future<void> prepare()async{
    final id=widget.lesson['slides_arquivo_id']?.toString();
    if(busy||id==null)return;
    setState((){busy=true;error=null;prepared=null;preparedId=null;});
    try{
      final r=await widget.request('/discipulado/arquivos/$id/link','GET',null);
      final p=r['url']?.toString()??'';
      if(!p.startsWith('/api/discipulado/arquivos/$id/ver?'))throw Exception('Link de arquivo inválido.');
      final uri=widget.resolve(p);
      if(mounted){setState((){prepared=uri;preparedId=id;});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  Future<void> attach()async{
    if(busy||!widget.editable)return;
    setState((){busy=true;error=null;});
    try{
      final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:materialTypes.keys.toList(),withData:true);
      if(result==null||!mounted)return;
      final f=result.files.single;
      final type=materialTypes[f.extension?.toLowerCase()];
      final bytes=f.bytes;
      if(type==null||bytes==null||bytes.isEmpty||f.size>materialLimit||bytes.length>materialLimit)throw Exception('Selecione um PDF, JPG, PNG ou WEBP de até 15 MB.');
      if(!validMaterialBytes(type,bytes))throw Exception('O conteúdo não corresponde ao formato do arquivo.');
      final saved=await widget.upload(f.name,type,bytes);
      if(saved['id']==null)throw Exception('O servidor não retornou o identificador do arquivo.');
      await widget.request(lessonPath,'PUT',{'slides_arquivo_id':saved['id']});
      if(mounted)await widget.onChanged();
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  Future<void> remove()async{
    if(busy||!widget.editable)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Desvincular material?'),content:const Text('O arquivo deixará de aparecer nesta lição. Outros vínculos serão preservados.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Desvincular'))]));
    if(!mounted||ok!=true||busy)return;
    setState((){busy=true;error=null;});
    try{await widget.request(lessonPath,'PUT',{'slides_arquivo_id':null});if(mounted)await widget.onChanged();}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  @override
  Widget build(BuildContext context){
    final id=widget.lesson['slides_arquivo_id']?.toString();
    final video=safeMaterialUrl(widget.lesson['video_url']?.toString()??'');
    final slides=safeMaterialUrl(widget.lesson['slides_url']?.toString()??'');
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const SizedBox(height:8),
      Text('Materiais didáticos',style:Theme.of(context).textTheme.titleSmall),
      if(id!=null)Text(widget.lesson['slides_nome']?.toString()??'Arquivo da lição'),
      Wrap(spacing:8,runSpacing:8,children:[
        if(video!=null)OutlinedButton.icon(onPressed:()=>open(video),icon:const Icon(Icons.play_circle_outline),label:const Text('Abrir vídeo')),
        if(slides!=null)OutlinedButton.icon(onPressed:()=>open(slides),icon:const Icon(Icons.slideshow_outlined),label:const Text('Abrir apresentação')),
        if(id!=null)OutlinedButton.icon(onPressed:busy?null:prepare,icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Preparar arquivo')),
        if(prepared!=null&&preparedId==id)FilledButton.icon(onPressed:busy?null:()=>open(prepared!),icon:const Icon(Icons.open_in_new),label:const Text('Abrir no navegador')),
        if(widget.editable)OutlinedButton.icon(onPressed:busy?null:attach,icon:const Icon(Icons.attach_file),label:Text(id==null?'Anexar PDF ou imagem':'Substituir anexo')),
        if(widget.editable&&id!=null)TextButton.icon(onPressed:busy?null:remove,icon:const Icon(Icons.link_off),label:const Text('Desvincular')),
      ]),
      if(prepared!=null)const Text('O link de abertura é temporário. Se expirar, prepare o arquivo novamente.'),
      if(widget.editable)const Text('PDF, JPG, PNG ou WEBP, até 15 MB. Para PowerPoint, exporte em PDF ou use um link HTTPS.'),
      if(busy)const LinearProgressIndicator(),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]);
  }
}
