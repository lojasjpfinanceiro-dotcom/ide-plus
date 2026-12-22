import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

const maxPhotoBytes=350000;
Uint8List? photoBytes(dynamic value) {
  if(value is! String || !value.startsWith('data:image/') || value.length>4200000)return null;
  final separator=value.indexOf(',');
  if(separator<0 || !value.substring(0,separator).endsWith(';base64'))return null;
  try{return base64Decode(value.substring(separator+1));}catch(_){return null;}
}

String compactPhoto(Uint8List bytes){
  if(bytes.length>20*1024*1024)throw const FormatException('Escolha uma imagem de até 20 MB.');
  img.Image? decoded;
  try {
    decoded=img.decodeImage(bytes);
  } catch (_) {
    throw const FormatException('Imagem inválida ou corrompida.');
  }
  if(decoded==null)throw const FormatException('Formato não reconhecido. Use uma foto JPG ou PNG.');
  var picture=img.bakeOrientation(decoded);
  if(picture.width>800 || picture.height>800){
    picture=picture.width>=picture.height?img.copyResize(picture,width:800):img.copyResize(picture,height:800);
  }
  var encoded=img.encodeJpg(picture,quality:82);
  if(encoded.length>maxPhotoBytes){encoded=img.encodeJpg(picture,quality:65);}
  if(encoded.length>maxPhotoBytes){
    picture=picture.width>=picture.height?img.copyResize(picture,width:480):img.copyResize(picture,height:480);
    encoded=img.encodeJpg(picture,quality:65);
  }
  if(encoded.length>maxPhotoBytes)throw const FormatException('Não foi possível reduzir a foto. Escolha outra imagem.');
  return 'data:image/jpeg;base64,${base64Encode(encoded)}';
}

class PhotoAvatar extends StatelessWidget{
  const PhotoAvatar({super.key,required this.photo,this.size=44,this.fallback=Icons.person_outline});
  final dynamic photo;
  final double size;
  final IconData fallback;
  @override
  Widget build(BuildContext context){
    final bytes=photoBytes(photo);
    final placeholder=Icon(fallback,size:size*0.55);
    return SizedBox.square(dimension:size,child:ClipOval(child:ColoredBox(
      color:Theme.of(context).colorScheme.secondaryContainer,
      child:bytes==null?Center(child:placeholder):Image.memory(bytes,width:size,height:size,fit:BoxFit.cover,
        errorBuilder:(context,error,stackTrace)=>Center(child:placeholder)),
    )));
  }
}
class PhotoEditor extends StatefulWidget{
  const PhotoEditor({super.key,required this.photo,required this.onChanged,required this.onBusy,this.enabled=true,this.label='Fotografia',this.fallback=Icons.person_outline});
  final String? photo;
  final ValueChanged<String?> onChanged;
  final ValueChanged<bool> onBusy;
  final bool enabled;
  final String label;
  final IconData fallback;
  @override
  State<PhotoEditor> createState()=>_PhotoEditorState();
}
class _PhotoEditorState extends State<PhotoEditor>{
  bool busy=false;
  String? error;
  Future<void> choose(ImageSource source)async{
    if(busy||!widget.enabled)return;
    setState((){busy=true;error=null;});
    widget.onBusy(true);
    try{
      final file=await ImagePicker().pickImage(source:source,maxWidth:1000,maxHeight:1000,imageQuality:85);
      if(file==null||!mounted)return;
      if(await file.length()>20*1024*1024)throw const FormatException('Escolha uma imagem de até 20 MB.');
      final raw=await file.readAsBytes();
      final result=compactPhoto(raw);
      if(mounted)widget.onChanged(result);
    }catch(e){
      if(mounted){setState(()=>error='Não foi possível abrir a foto. ${e is FormatException?e.message:'Confira a permissão da câmera ou tente pela galeria.'}');}
    }finally{
      if(mounted){setState(()=>busy=false);widget.onBusy(false);}
    }
  }
  Future<void> remove()async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Remover imagem?'),content:const Text('A imagem será removida quando você salvar o cadastro.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remover'))]));
    if(mounted&&ok==true&&widget.enabled&&!busy){widget.onChanged(null);}
  }
  @override
  Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(bottom:16),child:Column(
    crossAxisAlignment:CrossAxisAlignment.center,children:[
      Text(widget.label,style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),
      PhotoAvatar(photo:widget.photo,size:100,fallback:widget.fallback),
      const SizedBox(height:10),
      Wrap(alignment:WrapAlignment.center,spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:widget.enabled&&!busy?()=>choose(ImageSource.camera):null,icon:const Icon(Icons.photo_camera_outlined),label:const Text('Câmera')),
        OutlinedButton.icon(onPressed:widget.enabled&&!busy?()=>choose(ImageSource.gallery):null,icon:const Icon(Icons.photo_library_outlined),label:const Text('Galeria')),
        if(widget.photo!=null&&widget.photo!.isNotEmpty)TextButton.icon(onPressed:widget.enabled&&!busy?remove:null,icon:const Icon(Icons.delete_outline),label:const Text('Remover')),
      ]),
      if(busy)const Padding(padding:EdgeInsets.all(8),child:LinearProgressIndicator()),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      const Text('A imagem é reduzida antes do envio. No navegador, a câmera depende do dispositivo.',textAlign:TextAlign.center),
    ],
  ));
}
