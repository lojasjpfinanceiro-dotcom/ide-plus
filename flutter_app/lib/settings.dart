import 'package:flutter/material.dart';
import 'users.dart';
import 'photos.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key,required this.read,required this.request,required this.profile,this.onReset,this.auxiliary=false,this.updates});
  final ValueNotifier<List<Map<String,dynamic>>>? updates;
  final bool auxiliary;
  final Future<void> Function()? onReset;
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  @override
  State<SettingsPage> createState()=>_SettingsPageState();
}
class _SettingsPageState extends State<SettingsPage>{
  Map<String,dynamic> types={};
  List<Map<String,dynamic>> items=[];
  bool loading=true,busy=false,loaded=false;
  int loadVersion=0;
  String? error;
  int get level=>userLevel(widget.profile['nivel']);
  bool get canManage=>level==1||level==2&&(widget.profile['permissoes'] is List&&(widget.profile['permissoes'] as List).contains('config.gerenciar'));
  bool own(Map<String,dynamic> i)=>level==1?i['padrao']==true:i['padrao']!=true;
  bool active(Map<String,dynamic> i)=>i['ativo']==true&&(level==1||i['desativado_na_cidade']!=true);
  @override
  void initState(){super.initState();if(widget.auxiliary){load();}else{loading=false;}}
  Future<void> load()async{
    final version=++loadVersion;
    setState((){loading=true;error=null;});
    try{
      final result=await widget.request('/config?completo=1','GET',null);
      final rawTypes=result['tipos'],rawItems=result['itens'];
      if(rawTypes is! Map||rawItems is! List)throw Exception('Resposta incompleta dos cadastros.');
      if(mounted&&version==loadVersion)setState((){types=Map<String,dynamic>.from(rawTypes);items=rawItems.map((x)=>Map<String,dynamic>.from(x as Map)).toList();loaded=true;});
    }catch(e){if(mounted&&version==loadVersion)setState(()=>error=loaded?'Não foi possível atualizar a lista. Os dados anteriores foram mantidos.':'Não foi possível carregar os cadastros. Tente novamente.');}
    finally{if(mounted&&version==loadVersion)setState(()=>loading=false);}
  }
  Future<void> change(String path,String method,Map<String,dynamic>? body)async{
    if(busy||loading)return;
    setState((){busy=true;error=null;});
    try{
      await widget.request(path,method,body);
      if(!mounted)return;
      // A gravação já foi confirmada: não confundir falha da consulta com falha da gravação.
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Alteração salva.')));
      await load();
    }catch(e){
      if(mounted)setState(()=>error='Não foi possível confirmar a alteração. Atualize a lista antes de repetir. $e');
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> edit(String type,[Map<String,dynamic>? item])async{
    final value=await showDialog<String>(context:context,builder:(_)=>SettingNameForm(initial:item?['nome']?.toString()??'',title:item==null?'Adicionar opção':'Alterar opção'));
    if(!mounted||value==null)return;
    await change(item==null?'/config':'/config/${item['id']}',item==null?'POST':'PUT',{'tipo':type,'nome':value});
  }
  Future<void> openReset(String mode)async{
    final ok=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PresidentialReset(mode:mode,request:widget.request,level:level,updates:widget.updates));
    if(!mounted||ok!=true)return;
    if(widget.auxiliary)await load();
    if(widget.onReset!=null)await widget.onReset!();
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Limpeza concluída.')));
  }
  Future<void> removeItem(Map<String,dynamic> i)async{
    if(!canManage||i['pode_excluir']!=true||busy||loading)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Excluir opção'),content:Text('Excluir definitivamente "${i['nome']}"? Esta opção não possui registros vinculados.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Excluir'))]));
    if(mounted&&ok==true)await change('/config/${i['id']}','DELETE',null);
  }
  Future<void> toggle(Map<String,dynamic> i)async{
    if(!canManage)return;
    if(level==2&&i['padrao']==true){
      await change('/config/${i['id']}/cidade','POST',{'ativo':i['desativado_na_cidade']==true});
    }else{
      await change('/config/${i['id']}','PUT',{'ativo':i['ativo']!=true});
    }
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(widget.auxiliary?'Cadastros auxiliares':'Configurações',style:Theme.of(context).textTheme.headlineSmall),
    Text(widget.auxiliary?(level==1?'Defina as opções padrão da denominação.':'Opções da denominação e da sua cidade.'):'Administração da denominação e manutenção dos registros.'),
    const SizedBox(height:12),
    if(!widget.auxiliary&&level>=1&&level<=4&&widget.profile['delegacao']==null)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Limpeza de dados',style:Theme.of(context).textTheme.titleLarge),
      Text(level==1?'Limpeza geral da denominação ou parcial dos seus registros.':level==2?'Limpeza geral da cidade com autorização ou parcial dos seus registros.':'Somente seus próprios registros operacionais.'),
      const SizedBox(height:12),
      if(level<=2)OutlinedButton.icon(onPressed:busy?null:()=>openReset('GERAL'),icon:const Icon(Icons.delete_forever),label:const Text('Limpeza geral')),
      OutlinedButton.icon(onPressed:busy?null:()=>openReset('PARCIAL'),icon:const Icon(Icons.cleaning_services_outlined),label:const Text('Limpeza parcial — somente meus registros')),
      if(level==1)const Text('Autorizações de limpeza local: responda somente às solicitações recebidas pelo sininho.'),
    ]))),
    if(loading||busy)const Padding(padding:EdgeInsets.symmetric(vertical:6),child:LinearProgressIndicator()),
    if(loading&&!loaded&&widget.auxiliary)const Padding(padding:EdgeInsets.all(12),child:Text('Carregando cadastros…')),
    if(loading&&loaded)const Text('Atualizando a lista…'),
    if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),OutlinedButton(onPressed:busy||loading?null:load,child:const Text('Tentar novamente'))],
    if(widget.auxiliary&&loaded)for(final t in types.entries)Padding(padding:const EdgeInsets.only(bottom:8),child:Card(color:Colors.white,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12),side:const BorderSide(color:Color(0xFFE1E7EF))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),decoration:const BoxDecoration(color:Color(0xFFEDF2F9),borderRadius:BorderRadius.vertical(top:Radius.circular(12))),child:Row(children:[
        Expanded(child:Text(t.value.toString(),style:const TextStyle(fontSize:14,fontWeight:FontWeight.w700,color:Color(0xFF13294B)))),
        if(canManage)FilledButton.icon(style:FilledButton.styleFrom(visualDensity:VisualDensity.compact),onPressed:busy||loading?null:()=>edit(t.key),icon:const Icon(Icons.add,size:16),label:const Text('Adicionar')),
      ])),
      if(!items.any((i)=>i['tipo']==t.key))const Padding(padding:EdgeInsets.all(12),child:Text('Nenhuma opção cadastrada.')),
      for(final i in items.where((i)=>i['tipo']==t.key))...[
        const Divider(height:1),
        Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(i['nome']?.toString()??'',style:TextStyle(fontSize:14,fontWeight:FontWeight.w600,decoration:active(i)?null:TextDecoration.lineThrough)),
          Text('${i['padrao']==true?'Padrão da denominação':'Da cidade'} · ${active(i)?'Ativo':'Inativo'}',style:TextStyle(fontSize:12,color:active(i)?const Color(0xFF475569):Colors.grey.shade700)),
          if(canManage)Align(alignment:Alignment.centerRight,child:Wrap(spacing:4,runSpacing:0,crossAxisAlignment:WrapCrossAlignment.center,children:[
            if(own(i))IconButton(tooltip:'Alterar nome',visualDensity:VisualDensity.compact,onPressed:busy||loading?null:()=>edit(t.key,i),icon:const Icon(Icons.edit_outlined,size:19)),
            if(own(i)||i['ativo']==true)TextButton(style:TextButton.styleFrom(visualDensity:VisualDensity.compact),onPressed:busy||loading?null:()=>toggle(i),child:Text(active(i)?'Desativar':'Ativar')),
            if(i['pode_excluir']==true)IconButton(tooltip:'Excluir',visualDensity:VisualDensity.compact,color:Theme.of(context).colorScheme.error,onPressed:busy||loading?null:()=>removeItem(i),icon:const Icon(Icons.delete_outline,size:19)),
          ])),
        ])),
      ],
    ]))),
    if(widget.auxiliary)const Text('Para preservar os cadastros vinculados, opções que não são mais utilizadas podem ser desativadas.'),
  ]);
}
class SettingNameForm extends StatefulWidget{
  const SettingNameForm({super.key,required this.initial,required this.title});
  final String initial,title;
  @override
  State<SettingNameForm> createState()=>_SettingNameFormState();
}
class _SettingNameFormState extends State<SettingNameForm>{
  late final TextEditingController name;
  final form=GlobalKey<FormState>();
  @override
  void initState(){super.initState();name=TextEditingController(text:widget.initial);}
  @override
  void dispose(){name.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>AlertDialog(title:Text(widget.title),content:Form(key:form,child:TextFormField(controller:name,autofocus:true,maxLength:120,
    decoration:const InputDecoration(labelText:'Nome da opção'),validator:(v)=>(v??'').trim().isEmpty?'Informe um nome.':null)),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:(){if(form.currentState?.validate()==true)Navigator.pop(context,name.text.trim());},child:const Text('Salvar'))]);
}

class ProfilePage extends StatefulWidget{
  const ProfilePage({super.key,required this.profile,required this.request,required this.onSaved});
  final Map<String,dynamic> profile;
  final UserRequest request;
  final Future<void> Function() onSaved;
  @override
  State<ProfilePage> createState()=>_ProfilePageState();
}
class _ProfilePageState extends State<ProfilePage>{
  final fields=<String,TextEditingController>{};
  final current=TextEditingController(),password=TextEditingController(),confirmation=TextEditingController();
  final form=GlobalKey<FormState>();
  final initial=<String,String>{};
  String? photo,originalPhoto,error,notice;
  bool busy=false,photoBusy=false,outside=false,originalOutside=false;
  bool get linked=>widget.profile['pessoa_perfil'] is Map;
  bool get loginChanged=>fields['cpf']!.text.trim()!=initial['cpf']||fields['email']!.text.trim()!=initial['email']||outside!=originalOutside;
  @override
  void initState(){
    super.initState();
    final person=widget.profile['pessoa_perfil'];
    for(final k in ['nome','cpf','email','nascimento','telefone',if(linked)...['endereco','numero','bairro']]){
      final v=k=='cpf'?widget.profile['cpf_proprio']:['endereco','numero','bairro'].contains(k)&&person is Map?person[k]:widget.profile[k];
      initial[k]=v?.toString()??'';
      fields[k]=TextEditingController(text:initial[k]);
    }
    outside=originalOutside=widget.profile['fora_do_brasil']==true;
    photo=originalPhoto=widget.profile['foto']?.toString();
  }
  @override
  void dispose(){for(final f in fields.values){f.dispose();}current.dispose();password.dispose();confirmation.dispose();super.dispose();}
  Future<void> save()async{
    if(busy||photoBusy||!(form.currentState?.validate()??false))return;
    setState((){busy=true;error=null;notice=null;});
    try{
      final data=<String,dynamic>{for(final e in fields.entries) if(e.value.text.trim()!=initial[e.key])e.key:e.value.text.trim(),if(photo!=originalPhoto)'foto':photo,
        if(outside!=originalOutside)'fora_do_brasil':outside,
        if(loginChanged||password.text.isNotEmpty)'senha_atual':current.text,
        if(password.text.isNotEmpty)'senha_nova':password.text};
      if(data.isEmpty){if(mounted)setState(()=>notice='Nenhuma alteração para salvar.');return;}
      await widget.request('/auth/me','PUT',data);
      for(final e in fields.entries){initial[e.key]=e.value.text.trim();}
      originalOutside=outside;originalPhoto=photo;
      current.clear();password.clear();confirmation.clear();
      await widget.onSaved();
      if(mounted)setState(()=>notice='Perfil salvo com sucesso.');
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget input(String key,String label,{TextInputType? type,String? Function(String?)? validator})=>Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(controller:fields[key],enabled:!busy,keyboardType:type,onChanged:(_)=>setState((){}),decoration:InputDecoration(labelText:label),validator:validator));
  Future<void> birthPicker()async{
    final now=DateTime.now(),old=DateTime.tryParse(fields['nascimento']!.text);
    final d=await showDatePicker(context:context,initialDate:old!=null&&old.year>=1900&&!old.isAfter(now)?old:DateTime(now.year-30),firstDate:DateTime(1900),lastDate:now);
    if(mounted&&d!=null)setState(()=>fields['nascimento']!.text=d.toIso8601String().substring(0,10));
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Meu perfil',style:Theme.of(context).textTheme.headlineSmall),
    const SizedBox(height:12),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      PhotoEditor(photo:photo,enabled:!busy,onChanged:(v)=>setState(()=>photo=v),onBusy:(v)=>setState(()=>photoBusy=v)),
      Text([widget.profile['cargo'],widget.profile['cidade'],widget.profile['denominacao']].where((x)=>x!=null).join(' · '),textAlign:TextAlign.center),
      const SizedBox(height:8),
      if(widget.profile['denominacao_id']!=null) SelectableText('Código da denominação: ${widget.profile['denominacao_id']}',style:const TextStyle(color:Color(0xFF175DA8),fontWeight:FontWeight.bold)),
      const Text('Nível, cargo, cidade de atuação e permissões são definidos pela gestão.',style:TextStyle(color:Color(0xFF536477))),
      const Divider(),
      Text('Dados pessoais',style:Theme.of(context).textTheme.titleMedium?.copyWith(color:const Color(0xFF175DA8))),
      const SizedBox(height:12),
      input('nome','Nome completo *',validator:(v)=>(v??'').trim().isEmpty?'Informe o nome.':null),
      input('cpf','CPF / login',type:TextInputType.number,validator:(v)=>(v??'').trim().isNotEmpty&&!RegExp(r'^\d{11}$').hasMatch(v!.replaceAll(RegExp(r'\D'),''))?'Informe 11 dígitos.':null),
      input('email','E-mail / login',type:TextInputType.emailAddress,validator:(v)=>(v??'').trim().isNotEmpty&&!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v!.trim())?'Informe um e-mail válido.':null),
      const Text('Você pode retirar o e-mail se mantiver um CPF válido como login.',style:TextStyle(fontSize:12)),
      CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('Moro fora do Brasil'),value:outside,onChanged:busy?null:(v)=>setState(()=>outside=v??false)),
      Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(controller:fields['nascimento'],readOnly:true,enabled:!busy,decoration:InputDecoration(labelText:'Data de nascimento',suffixIcon:IconButton(tooltip:'Limpar data',onPressed:busy?null:()=>setState(()=>fields['nascimento']!.clear()),icon:const Icon(Icons.clear))),onTap:birthPicker)),
      input('telefone','Telefone / WhatsApp',type:TextInputType.phone),
      if(linked)...[
        const Divider(),
        Text('Endereço residencial',style:Theme.of(context).textTheme.titleMedium?.copyWith(color:const Color(0xFF175DA8))),
        const SizedBox(height:12),
        input('endereco','Rua / endereço'),input('numero','Número'),input('bairro','Bairro'),
      ],
      const Divider(),
      Text('Segurança e senha',style:Theme.of(context).textTheme.titleMedium?.copyWith(color:const Color(0xFF175DA8))),
      const Text('Para mudar CPF, e-mail de login ou senha, informe a sua senha atual.'),
      const SizedBox(height:8),
      TextFormField(controller:current,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Senha atual'),validator:(v)=>(loginChanged||password.text.isNotEmpty)&&(v??'').isEmpty?'Informe a senha atual.':null),
      const SizedBox(height:10),
      TextFormField(controller:password,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Nova senha (opcional)'),validator:(v)=>(v??'').isNotEmpty&&v!.length<(userLevel(widget.profile['nivel'])==0?12:6)?'Senha muito curta.':null),
      const SizedBox(height:10),
      TextFormField(controller:confirmation,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Confirmar nova senha'),validator:(v)=>v!=password.text?'As senhas não conferem.':null),
      const SizedBox(height:16),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(notice!=null)Text(notice!,style:TextStyle(color:Colors.green.shade800)),
      if(busy)const LinearProgressIndicator(),
      FilledButton(onPressed:busy||photoBusy?null:save,child:Text(busy?'Salvando…':'Salvar perfil')),
    ])))),
  ]);
}

class PresidentialReset extends StatefulWidget{
 const PresidentialReset({super.key,required this.mode,required this.request,this.level=1,this.updates});
 final ValueNotifier<List<Map<String,dynamic>>>? updates;
 final int level;
 final String mode;
 final UserRequest request;
 @override
 State<PresidentialReset> createState()=>_PresidentialResetState();
}
class _PresidentialResetState extends State<PresidentialReset>{
 final senha=TextEditingController(),confirmacao=TextEditingController(),motivo=TextEditingController();
 String? notice,requestId,status;
 @override
 void initState(){super.initState();widget.updates?.addListener(syncStatus);syncStatus();}
 void syncStatus(){if(!mounted||widget.level!=2||!geral)return;final rows=widget.updates?.value??[];final match=rows.where((r)=>requestId!=null?r['id']==requestId:['PENDENTE','AUTORIZADA'].contains(r['situacao'])).firstOrNull;if(match==null)return;setState((){requestId=match['id'].toString();status=match['situacao'].toString();if(status!='AUTORIZADA')preview=null;notice=status=='AUTORIZADA'?'Autorizado pelo pastor presidente.':status=='RECUSADA'?'Solicitação recusada pelo pastor presidente.':status=='PENDENTE'?'Aguardando autorização do pastor presidente.':'Autorização encerrada.';});}
 Map<String,dynamic>? preview;
 bool busy=false;
 String? error;
 bool get geral=>widget.mode=='GERAL';
 @override
 void dispose(){widget.updates?.removeListener(syncStatus);senha.dispose();confirmacao.dispose();motivo.dispose();super.dispose();}
 Future<void> desistir()async{
  if(busy||requestId==null)return;
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Desistir da limpeza?'),content:const Text('A autorização será encerrada e nenhum registro será excluído.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Voltar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Desistir'))]));
  if(!mounted||ok!=true)return;
  setState(()=>busy=true);
  try{await widget.request('/config/limpeza/solicitacoes/$requestId/acao','POST',{'acao':'DESISTIR'});if(mounted)setState((){status='CANCELADA';notice='Solicitação cancelada.';preview=null;senha.clear();confirmacao.clear();});}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> solicitar()async{
  if(busy||motivo.text.trim().length<5)return;
  setState((){busy=true;error=null;notice=null;});
  try{final r=await widget.request('/config/limpeza/solicitacoes','POST',{'motivo':motivo.text.trim()});if(r['ok']!=true||r['id']==null||r['estado']!='PENDENTE')throw Exception('Envio não confirmado pelo servidor.');if(mounted){setState((){requestId=r['id'].toString();status='PENDENTE';notice='Solicitação enviada ao sininho do pastor presidente. Aguarde a autorização.';});syncStatus();}}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> loadPreview()async{
  setState((){busy=true;error=null;});
  try{final r=await widget.request('/config/limpeza/previa','POST',{'modalidade':widget.mode});if(mounted)setState(()=>preview=r);}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> execute()async{
  if(busy||preview==null||confirmacao.text!=preview!['frase']||senha.text.isEmpty)return;
  setState((){busy=true;error=null;});
  try{await widget.request('/config/limpeza/executar','POST',{'modalidade':widget.mode,'chave':preview!['chave'],'confirmacao':confirmacao.text,'senha':senha.text});if(mounted)Navigator.pop(context,true);}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override
 Widget build(BuildContext context){
 final counts=preview?['contagem'];
 return PopScope(canPop:!busy,child:AlertDialog(title:Text(geral?'Limpeza geral':'Limpeza parcial'),
 content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text(geral?(widget.level==1?'Apaga a estrutura e os registros da denominação. Mantém seu acesso e a denominação.':'Apaga a estrutura e os registros da sua cidade mediante autorização. Mantém sua conta e a cidade.'):'Apaga somente seus registros operacionais não compartilhados. Não apaga trabalhos de subordinados, pessoas, turmas, campanhas ou cadastros vinculados.'),
 const Text('A operação é definitiva. Verifique se possui uma cópia de segurança.'),
 if(geral&&widget.level==2&&preview==null)...[
 const SizedBox(height:12),TextField(controller:motivo,maxLength:500,maxLines:2,enabled:!busy,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Motivo da solicitação')),
 OutlinedButton.icon(onPressed:busy||status=='PENDENTE'||status=='AUTORIZADA'||motivo.text.trim().length<5?null:solicitar,icon:const Icon(Icons.send_outlined),label:const Text('Solicitar autorização')),
 if(notice!=null)Text(notice!,style:TextStyle(fontWeight:FontWeight.bold,color:status=='AUTORIZADA'?Colors.green:status=='RECUSADA'?Theme.of(context).colorScheme.error:Colors.orange.shade800)),
 const Text('Após a aprovação, toque em Revisar registros para concluir com sua senha.'),
 ],
 if(counts is Map)...[
 const Divider(),
 for(final e in counts.entries)Text('${e.key}: ${e.value}'),
 const SizedBox(height:12),
 Text('Digite exatamente: ${preview!['frase']}'),
 TextField(controller:confirmacao,enabled:!busy,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Confirmação escrita')),
 TextField(controller:senha,enabled:!busy,obscureText:true,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Sua senha atual')),
 ],
 if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
 if(busy)const LinearProgressIndicator(),
 ]))),
 actions:[
 TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Fechar')),
 if(geral&&widget.level==2&&['PENDENTE','AUTORIZADA'].contains(status))TextButton(onPressed:busy?null:desistir,child:const Text('Desistir da limpeza')),
 if(preview==null)FilledButton(onPressed:busy||(geral&&widget.level==2&&status!='AUTORIZADA')?null:loadPreview,child:const Text('Revisar registros')),
 if(preview!=null)TextButton(onPressed:busy?null:loadPreview,child:const Text('Atualizar prévia')),
 if(preview!=null)FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:busy||confirmacao.text!=preview!['frase']||senha.text.isEmpty?null:execute,child:const Text('Excluir definitivamente'))
 ]));
 }
}
