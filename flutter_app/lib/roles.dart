import 'package:flutter/material.dart';
import 'users.dart';

class RolesPage extends StatefulWidget {
  const RolesPage({super.key,required this.read,required this.request,required this.profile});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  @override
  State<RolesPage> createState() => _RolesPageState();
}
class _RolesPageState extends State<RolesPage> {
  List<Map<String,dynamic>> roles=[], permissions=[];
  bool loading=true;
  String? error;
  String search='';
  int get level => userLevel(widget.profile['nivel']);
  bool get manage => level == 1 || (widget.profile['permissoes'] is List && (widget.profile['permissoes'] as List).contains('cargos.gerenciar'));
  @override
  void initState(){super.initState(); reload();}
  Future<void> reload() async {
    setState((){loading=true;error=null;});
    try {
      final rows=await Future.wait([widget.read('/cargos'),widget.read('/cargos/permissoes')]);
      if(mounted) setState((){roles=rows[0];permissions=rows[1];});
    } catch(e){if(mounted) setState((){error=e.toString();});}
    finally{if(mounted) setState((){loading=false;});}
  }
  bool editable(Map<String,dynamic> r) => manage && (level == 1 || (userLevel(r['nivel']) > level &&
    (r['cidade_id'] == null || userId(r['cidade_id']) == userId(widget.profile['cidade_id']))));
  Future<void> open([Map<String,dynamic>? row]) async {
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_) => RoleForm(
      initial:row,level:level,permissions:permissions,request:widget.request,editable:row == null ? manage : editable(row)));
    if(mounted && saved==true) await reload();
  }
  @override
  Widget build(BuildContext context){
    final rows=roles.where((r)=>r['nome'].toString().toLowerCase().contains(search.toLowerCase())).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,runSpacing:10,spacing:10,children:[
        Text('Cargos e funções',style:Theme.of(context).textTheme.headlineSmall),
        if(manage) FilledButton.icon(onPressed:loading || error!=null ? null : ()=>open(),icon:const Icon(Icons.add),label:const Text('Novo cargo')),
      ]),
      const SizedBox(height:8),
      const Text('Defina as atribuições de professores, coordenadores e demais funções.'),
      const SizedBox(height:16),
      TextField(onChanged:(v)=>setState((){search=v;}),decoration:const InputDecoration(labelText:'Pesquisar cargo',prefixIcon:Icon(Icons.search))),
      const SizedBox(height:12),
      if(loading) const LinearProgressIndicator(),
      if(error!=null) ...[Text(error!),OutlinedButton(onPressed:reload,child:const Text('Tentar novamente'))],
      if(!loading && error==null) ...[
        Text('${rows.length} cargo(s)'),
        const SizedBox(height:8),
        ...rows.map((r)=>Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:ListTile(
          leading:const CircleAvatar(child:Icon(Icons.badge_outlined)),
          title:Text(r['nome']?.toString() ?? 'Cargo'),
          subtitle:Text([ 'Nível ${r['nivel']}',r['cidade_id']==null?'Padrão da denominação':'Cargo local',
            if(r['personalizado']==true)'Personalizado',if(r['ativo']==false)'Inativo','${r['usuarios'] ?? 0} usuário(s)'].join(' · ')),
          trailing:Icon(editable(r)?Icons.edit_outlined:Icons.visibility_outlined),onTap:()=>open(r),
        )))),
      ],
    ]);
  }
}
class RoleForm extends StatefulWidget {
  const RoleForm({super.key,required this.initial,required this.level,required this.permissions,required this.request,required this.editable,this.preferredLevel});
  final Map<String,dynamic>? initial;
  final int level;
  final List<Map<String,dynamic>> permissions;
  final UserRequest request;
  final bool editable;
  final int? preferredLevel;
  @override
  State<RoleForm> createState()=>_RoleFormState();
}
class _RoleFormState extends State<RoleForm>{
  final name=TextEditingController();
  final form=GlobalKey<FormState>();
  Set<String> selected={};
  late int level;
  bool active=true,saving=false;
  String? error;
  bool get existing=>widget.initial!=null;
  bool get localOverride=>existing && widget.level>1 && widget.initial!['cidade_id']==null;
  bool get allowName=>widget.editable && !localOverride;
  List<int> get levels=>[1,2,3,4].where((n)=>widget.level==1 || n>widget.level).toList();
  @override
  void initState(){
    super.initState();
    name.text=widget.initial?['nome']?.toString() ?? '';
    level=existing?userLevel(widget.initial!['nivel']):widget.preferredLevel??levels.last;
    active=widget.initial?['ativo']!=false;
    final p=widget.initial?['permissoes'];
    if(p is List) selected=p.map((v)=>v.toString()).toSet();
  }
  @override
  void dispose(){name.dispose();super.dispose();}
  Future<void> save({bool restore=false}) async{
    if(saving || !widget.editable || !(form.currentState?.validate() ?? false))return;
    setState((){saving=true;error=null;});
    try{
      final body=<String,dynamic>{
        if(!localOverride)'nome':name.text.trim(),
        if(!localOverride)'nivel':level,
        if(existing)'ativo':active,
        if(restore)'restaurar':true else 'permissoes':selected.toList(),
      };
      await widget.request(existing?'/cargos/${widget.initial!['id']}':'/cargos',existing?'PUT':'POST',body);
      if(mounted) Navigator.pop(context,true);
    }catch(e){if(mounted)setState((){saving=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context){
    final groups=<String,List<Map<String,dynamic>>>{};
    for(final p in widget.permissions){groups.putIfAbsent(p['modulo']?.toString()??'Outros',()=>[]).add(p);}
    return PopScope(canPop:!saving,child:AlertDialog(
      title:Text(existing?'Cargo e permissões':'Novo cargo'),
      content:SizedBox(width:560,child:SingleChildScrollView(child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        if(localOverride)const Padding(padding:EdgeInsets.only(bottom:12),child:Text('Ajuste local: as alterações valem somente para sua cidade.')),
        TextFormField(controller:name,enabled:allowName&&!saving,decoration:const InputDecoration(labelText:'Nome do cargo'),validator:(v)=>(v??'').trim().isEmpty?'Informe o nome.':null),
        const SizedBox(height:12),
        DropdownButtonFormField<int>(initialValue:level,isExpanded:true,decoration:const InputDecoration(labelText:'Nível de acesso'),
          items:{...levels,level}.map((n)=>DropdownMenuItem(value:n,child:Text(n>=1&&n<=4?'$n — ${userRoles[n]}':'Nível $n'))).toList(),
          onChanged:saving||!allowName||widget.preferredLevel!=null||(existing&&widget.level!=1)?null:(v){if(v!=null)setState((){level=v;});}),
        if(existing) CheckboxListTile(contentPadding:EdgeInsets.zero,value:active,onChanged:widget.editable&&!saving?(v)=>setState((){active=v??true;}):null,title:const Text('Cargo ativo')),
        const SizedBox(height:12),
        const Text('Permissões adicionais do cargo. As permissões naturais do nível continuam válidas.'),
        for(final g in groups.entries)...[
          const Divider(),
          Text(g.key,style:Theme.of(context).textTheme.titleSmall),
          for(final p in g.value) CheckboxListTile(contentPadding:EdgeInsets.zero,value:selected.contains(p['codigo'].toString()),
            title:Text(p['descricao']?.toString()??p['codigo'].toString()),
            onChanged:widget.editable&&!saving?(v)=>setState((){if(v==true){selected.add(p['codigo'].toString());}else{selected.remove(p['codigo'].toString());}}):null),
        ],
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(saving)const LinearProgressIndicator(),
      ])))),
      actions:[
        TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Fechar')),
        if(localOverride&&widget.editable)TextButton(onPressed:saving?null:()=>save(restore:true),child:const Text('Restaurar padrão')),
        if(widget.editable)FilledButton(onPressed:saving?null:()=>save(),child:const Text('Salvar')),
      ],
    ));
  }
}
