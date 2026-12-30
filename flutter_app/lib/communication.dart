import 'read_notices.dart';
import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows,studyDate;

class CommunicationInbox extends StatefulWidget{
  const CommunicationInbox({super.key,required this.request,this.onRead});
  final UserRequest request;
  final VoidCallback? onRead;
  @override
  State<CommunicationInbox> createState()=>_CommunicationInboxState();
}
class _CommunicationInboxState extends State<CommunicationInbox>{
  List<Map<String,dynamic>> rows=[];
  bool loading=true,onlyUnread=true,marking=false;
  int unread=0;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('/nivel4/comunicados','GET',null);if(mounted)setState((){rows=studyRows(r['comunicados']);unread=int.tryParse(r['nao_lidos'].toString())??0;});}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> markDisplayed()async{
    if(loading||marking)return;
    final pending=rows.where((r)=>r['lido_em']==null).toList();
    if(pending.isEmpty||!await confirmReadNotices(context,pending.length)||!mounted)return;
    setState(()=>marking=true);
    try{
      for(final r in pending){await widget.request('/nivel4/comunicados/${r['id']}/ler','PUT',{});}
      if(mounted){widget.onRead?.call();await load();}
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>marking=false);}
  }
  Future<void> open(Map<String,dynamic> r)async{
    final dialog=showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(r['titulo'].toString()),content:SingleChildScrollView(child:SelectableText(r['mensagem'].toString())),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
    if(r['lido_em']==null){
      try{
        await widget.request('/nivel4/comunicados/${r['id']}/ler','PUT',{});
        if(mounted){widget.onRead?.call();await load();}
      }catch(e){if(mounted)setState(()=>error=e.toString());}
    }
    await dialog;
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Comunicados'),content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text(error!),
    if(!loading&&rows.isEmpty&&error==null)const Text('Nenhum comunicado recebido.'),
    if(!loading)SwitchListTile(contentPadding:EdgeInsets.zero,title:Text('Pendentes de leitura ($unread)'),subtitle:const Text('Desative para consultar o histórico de comunicados.'),value:onlyUnread,onChanged:(v)=>setState(()=>onlyUnread=v)),
    if(!loading&&rows.any((r)=>r['lido_em']==null))TextButton.icon(onPressed:marking?null:markDisplayed,icon:const Icon(Icons.done_all),label:const Text('Já li os comunicados exibidos')),
    if(!loading&&onlyUnread&&rows.every((r)=>r['lido_em']!=null))const Text('Nenhum não lido entre os 200 mais recentes.'),
    for(final r in rows.where((r)=>!onlyUnread||r['lido_em']==null))ListTile(leading:Icon(r['lido_em']==null?Icons.mark_email_unread_outlined:Icons.drafts_outlined),title:Text(r['titulo'].toString()),subtitle:Text("${r['autor']} · ${studyDate(r['criado_em'])}"),onTap:loading||marking?null:()=>open(r)),
  ]))),actions:[TextButton(onPressed:loading||marking?null:load,child:const Text('Atualizar')),TextButton(onPressed:marking?null:()=>Navigator.pop(context),child:const Text('Fechar'))]);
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

class CommunicationSent extends StatefulWidget{
  const CommunicationSent({super.key,required this.request});
  final UserRequest request;
  @override
  State<CommunicationSent> createState()=>_CommunicationSentState();
}
class _CommunicationSentState extends State<CommunicationSent>{
  List<Map<String,dynamic>> rows=[];
  String? next,error;
  bool loading=true;
  @override
  void initState(){super.initState();load();}
  Future<void> load({bool more=false})async{
    setState((){loading=true;error=null;if(!more){rows=[];next=null;}});
    try{final r=await widget.request('/nivel4/comunicados/enviados${more&&next!=null?'?antes=$next':''}','GET',null);
      if(mounted)setState((){rows.addAll(studyRows(r['comunicados']));next=r['proximo']?.toString();});}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Comunicados enviados'),content:SizedBox(width:560,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('Histórico dos comunicados enviados por você. Leitura significa abertura no aplicativo, não confirmação de compreensão.'),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text(error!),
    if(!loading&&rows.isEmpty&&error==null)const Text('Nenhum comunicado enviado.'),
    for(final r in rows)Card(child:InkWell(onTap:()=>showDialog<void>(context:context,builder:(_)=>CommunicationReceipt(request:widget.request,id:r['id'].toString())),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(r['titulo'].toString(),style:Theme.of(context).textTheme.titleMedium),
      Text(studyDate(r['criado_em'])),
      const SizedBox(height:8),
      LinearProgressIndicator(value:((num.tryParse(r['lidos'].toString())??0)/(num.tryParse(r['destinatarios'].toString())??1).clamp(1,999999999)).clamp(0.0,1.0).toDouble()),
      Text("${r['destinatarios']} destinatários · ${r['lidos']} lidos · ${r['nao_lidos']} não lidos"),
    ])))),
    if(next!=null)TextButton(onPressed:loading?null:()=>load(more:true),child:const Text('Carregar mais')),
  ]))),actions:[TextButton(onPressed:loading?null:()=>load(),child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}
class CommunicationReceipt extends StatefulWidget{
  const CommunicationReceipt({super.key,required this.request,required this.id});
  final UserRequest request;
  final String id;
  @override
  State<CommunicationReceipt> createState()=>_CommunicationReceiptState();
}
class _CommunicationReceiptState extends State<CommunicationReceipt>{
  List<Map<String,dynamic>> rows=[];
  Map<String,dynamic> message={};
  bool loading=true,onlyUnread=false;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('/nivel4/comunicados/enviados/${widget.id}','GET',null);
      if(mounted)setState((){rows=studyRows(r['destinatarios']);message=Map<String,dynamic>.from(r['comunicado'] as Map);});}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:Text(message['titulo']?.toString()??'Leituras'),content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text(error!),
    if(message.isNotEmpty)SelectableText(message['mensagem'].toString()),
    if(!loading&&error==null)...[
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Somente não lidos'),value:onlyUnread,onChanged:(v)=>setState(()=>onlyUnread=v)),
      const Text('Destinatários atualmente dentro da sua área de acesso.'),
      for(final r in rows.where((r)=>!onlyUnread||r['lido_em']==null))ListTile(contentPadding:EdgeInsets.zero,leading:Icon(r['lido_em']==null?Icons.schedule:Icons.check_circle_outline),title:Text(r['nome'].toString()),subtitle:Text(r['lido_em']==null?'Não lido':'Lido em ${studyDate(r['lido_em'])}')),
    ],
  ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}
