import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows,studyDate;

class CommunicationInbox extends StatefulWidget{
  const CommunicationInbox({super.key,required this.request});
  final UserRequest request;
  @override
  State<CommunicationInbox> createState()=>_CommunicationInboxState();
}
class _CommunicationInboxState extends State<CommunicationInbox>{
  List<Map<String,dynamic>> rows=[];
  bool loading=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('/nivel4/comunicados','GET',null);if(mounted)setState(()=>rows=studyRows(r['comunicados']));}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> open(Map<String,dynamic> r)async{
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(r['titulo'].toString()),content:SingleChildScrollView(child:SelectableText(r['mensagem'].toString())),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
    if(!mounted||r['lido_em']!=null)return;
    try{await widget.request('/nivel4/comunicados/${r['id']}/ler','PUT',{});if(mounted)await load();}
    catch(e){if(mounted)setState(()=>error=e.toString());}
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Comunicados'),content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text(error!),
    if(!loading&&rows.isEmpty&&error==null)const Text('Nenhum comunicado recebido.'),
    for(final r in rows)ListTile(leading:Icon(r['lido_em']==null?Icons.mark_email_unread_outlined:Icons.drafts_outlined),title:Text(r['titulo'].toString()),subtitle:Text("${r['autor']} · ${studyDate(r['criado_em'])}"),onTap:loading?null:()=>open(r)),
  ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}
class CommunicationCompose extends StatefulWidget{
  const CommunicationCompose({super.key,required this.request,required this.type,required this.destination,required this.name});
  final UserRequest request;
  final String type,destination,name;
  @override
  State<CommunicationCompose> createState()=>_CommunicationComposeState();
}
class _CommunicationComposeState extends State<CommunicationCompose>{
  final title=TextEditingController(),message=TextEditingController();
  final form=GlobalKey<FormState>();
  bool busy=false;
  String? error;
  @override
  void dispose(){title.dispose();message.dispose();super.dispose();}
  Future<void> send()async{
    if(busy||!(form.currentState?.validate()??false))return;
    setState((){busy=true;error=null;});
    try{final r=await widget.request('/nivel4/comunicados','POST',{'tipo':widget.type,'destino_id':widget.destination,'titulo':title.text.trim(),'mensagem':message.text.trim()});
      if(mounted)Navigator.pop(context,r['destinatarios']);}
    catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Enviar comunicado'),content:SizedBox(width:500,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('Destino: ${widget.name}'),
    TextFormField(controller:title,enabled:!busy,maxLength:160,decoration:const InputDecoration(labelText:'Título'),validator:(v)=>(v??'').trim().isEmpty?'Informe o título':null),
    TextFormField(controller:message,enabled:!busy,maxLength:4000,minLines:3,maxLines:7,decoration:const InputDecoration(labelText:'Mensagem'),validator:(v)=>(v??'').trim().isEmpty?'Informe a mensagem':null),
    if(error!=null)Text(error!),
  ])))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy?null:send,child:Text(busy?'Enviando…':'Enviar'))]));
}
