import 'package:flutter/material.dart';
import 'users.dart';
import 'photos.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key,required this.read,required this.request,required this.profile});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  @override
  State<SettingsPage> createState()=>_SettingsPageState();
}
class _SettingsPageState extends State<SettingsPage>{
  Map<String,dynamic> types={};
  List<Map<String,dynamic>> items=[];
  bool loading=true,busy=false;
  String? error;
  int get level=>userLevel(widget.profile['nivel']);
  bool get canManage=>level==1||level==2&&(widget.profile['permissoes'] is List&&(widget.profile['permissoes'] as List).contains('config.gerenciar'));
  bool own(Map<String,dynamic> i)=>level==1?i['padrao']==true:i['padrao']!=true;
  bool active(Map<String,dynamic> i)=>i['ativo']==true&&(level==1||i['desativado_na_cidade']!=true);
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{
      final t=await widget.request('/config/tipos','GET',null);
      final r=await widget.read('/config');
      if(mounted){setState((){types=t;items=r;});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> change(String path,String method,Map<String,dynamic>? body)async{
    if(busy)return;
    setState((){busy=true;error=null;});
    try{await widget.request(path,method,body);if(mounted)await load();}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  Future<void> edit(String type,[Map<String,dynamic>? item])async{
    final value=await showDialog<String>(context:context,builder:(_)=>SettingNameForm(initial:item?['nome']?.toString()??'',title:item==null?'Adicionar opção':'Alterar opção'));
    if(!mounted||value==null)return;
    await change(item==null?'/config':'/config/${item['id']}',item==null?'POST':'PUT',{'tipo':type,'nome':value});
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
    Text('Configurações',style:Theme.of(context).textTheme.headlineSmall),
    Text(level==1?'Defina as opções padrão da denominação.':'Opções da denominação e da sua cidade.'),
    const SizedBox(height:12),
    if(loading||busy)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),OutlinedButton(onPressed:busy||loading?null:load,child:const Text('Tentar novamente'))],
    if(!loading)for(final t in types.entries)Padding(padding:const EdgeInsets.only(bottom:12),child:Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(spacing:8,runSpacing:8,alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
        Text(t.value.toString(),style:Theme.of(context).textTheme.titleMedium),
        if(canManage)OutlinedButton.icon(onPressed:busy?null:()=>edit(t.key),icon:const Icon(Icons.add),label:const Text('Adicionar')),
      ]),
      if(!items.any((i)=>i['tipo']==t.key))const Text('Nenhuma opção cadastrada.'),
      for(final i in items.where((i)=>i['tipo']==t.key))Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Divider(),
        ListTile(contentPadding:EdgeInsets.zero,title:Text(i['nome']?.toString()??'',style:TextStyle(decoration:active(i)?null:TextDecoration.lineThrough)),
          subtitle:Text('${i['padrao']==true?'Padrão da denominação':'Da cidade'} · ${active(i)?'Ativo':'Inativo'}'),
          trailing:canManage&&own(i)?IconButton(tooltip:'Alterar nome',onPressed:busy?null:()=>edit(t.key,i),icon:const Icon(Icons.edit_outlined)):null),
        if(canManage&&(own(i)||i['ativo']==true))Align(alignment:Alignment.centerRight,child:TextButton(onPressed:busy?null:()=>toggle(i),child:Text(active(i)?'Desativar':'Ativar'))),
      ]),
    ])))),
    const Text('Para preservar os cadastros vinculados, opções que não são mais utilizadas podem ser desativadas.'),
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
  late final TextEditingController phone;
  final current=TextEditingController(),password=TextEditingController(),confirmation=TextEditingController();
  final form=GlobalKey<FormState>();
  String? photo,error,notice;
  bool busy=false,photoBusy=false;
  @override
  void initState(){super.initState();phone=TextEditingController(text:widget.profile['telefone']?.toString()??'');photo=widget.profile['foto']?.toString();}
  @override
  void dispose(){phone.dispose();current.dispose();password.dispose();confirmation.dispose();super.dispose();}
  Future<void> save()async{
    if(busy||photoBusy||!(form.currentState?.validate()??false))return;
    setState((){busy=true;error=null;notice=null;});
    try{
      await widget.request('/auth/me','PUT',{'foto':photo??'','telefone':phone.text.trim(),if(password.text.isNotEmpty)'senha_atual':current.text,if(password.text.isNotEmpty)'senha_nova':password.text});
      current.clear();password.clear();confirmation.clear();
      await widget.onSaved();
      if(mounted){setState(()=>notice='Perfil salvo com sucesso.');}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Meu perfil',style:Theme.of(context).textTheme.headlineSmall),
    const SizedBox(height:12),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      PhotoEditor(photo:photo,enabled:!busy,onChanged:(v)=>setState(()=>photo=v),onBusy:(v)=>setState(()=>photoBusy=v)),
      Text(widget.profile['nome']?.toString()??'',style:Theme.of(context).textTheme.titleLarge,textAlign:TextAlign.center),
      Text([widget.profile['cargo'],widget.profile['cidade'],widget.profile['denominacao']].where((x)=>x!=null).join(' · '),textAlign:TextAlign.center),
      const SizedBox(height:12),
      Text('Login: ${widget.profile['cpf']??widget.profile['email']??'—'}'),
      const SizedBox(height:12),
      TextFormField(controller:phone,enabled:!busy,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Telefone / WhatsApp')),
      const SizedBox(height:16),
      Text('Alterar senha (opcional)',style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),
      TextFormField(controller:current,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Senha atual'),validator:(v)=>password.text.isNotEmpty&&(v??'').isEmpty?'Informe a senha atual.':null),
      const SizedBox(height:10),
      TextFormField(controller:password,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Nova senha'),validator:(v)=>(v??'').isNotEmpty&&v!.length<6?'Mínimo de 6 caracteres.':null),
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
