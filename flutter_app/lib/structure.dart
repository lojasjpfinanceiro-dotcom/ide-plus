import 'package:flutter/material.dart';
import 'geo_fields.dart';
import 'quick_create.dart';
import 'users.dart';
import 'photos.dart';

List<Map<String,dynamic>> congregations(Map<String,dynamic> city) {
  final rows=city['congregacoes'];
  return rows is List ? rows.whereType<Map>().map((v)=>Map<String,dynamic>.from(v)).toList() : [];
}
class StructurePage extends StatefulWidget {
  const StructurePage({super.key,required this.read,required this.request,required this.profile,required this.onChanged});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  final VoidCallback onChanged;
  @override
  State<StructurePage> createState()=>_StructurePageState();
}
class _StructurePageState extends State<StructurePage>{
  Map<String,dynamic> denomination={};
  List<Map<String,dynamic>> cities=[],users=[];
  bool loading=true;
  String? error;
  int get level=>userLevel(widget.profile['nivel']);
  @override
  void initState(){super.initState();reload();}
  Future<void> reload()async{
    setState((){loading=true;error=null;});
    try{
      final den=await widget.request('/estrutura/denominacao','GET',null);
      final cs=await widget.read('/estrutura/cidades');
      final us=level<=2?await widget.read('/usuarios'):<Map<String,dynamic>>[];
      if(mounted){setState((){denomination=den;cities=cs;users=us;});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> open(String kind,Map<String,dynamic> initial)async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StructureForm(
      kind:kind,initial:initial,level:level,cities:cities,users:users,read:widget.read,request:widget.request,profile:widget.profile));
    if(mounted&&saved==true){widget.onChanged();await reload();}
  }
  @override
  Widget build(BuildContext context){
    final total=cities.fold<int>(0,(n,c)=>n+congregations(c).length);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:12,children:[
        Text(level==1?'Estrutura':'Congregações',style:Theme.of(context).textTheme.headlineSmall),
        if(level==1)FilledButton.icon(onPressed:loading||error!=null?null:()=>open('cidade',{'is_sede':cities.isEmpty}),
          icon:const Icon(Icons.add_location_alt_outlined),label:const Text('Nova cidade')),
      ]),
      const SizedBox(height:12),
      if(loading)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),OutlinedButton(onPressed:reload,child:const Text('Tentar novamente'))],
      if(!loading&&error==null)...[
        Card(child:ListTile(leading:PhotoAvatar(photo:denomination['logo']),title:Text(denomination['nome']?.toString()??'Denominação'),
          subtitle:Text('${cities.length} cidade(s) · $total congregação(ões)${level==1&&denomination['max_congregacoes']!=null?' / ${denomination['max_congregacoes']} permitidas':''}'),
          trailing:level==1?IconButton(tooltip:'Alterar denominação',icon:const Icon(Icons.edit_outlined),onPressed:()=>open('denominacao',denomination)):null)),
        const SizedBox(height:16),
        if(cities.isEmpty)const Text('Nenhuma cidade configurada.'),
        for(final city in cities)Padding(padding:const EdgeInsets.only(bottom:12),child:Card(child:Padding(
          padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.location_city),
              title:Text('${city['nome'] ?? ''} · ${city['estado'] ?? ''}${city['is_sede']==true?' · Sede':''}',style:const TextStyle(fontWeight:FontWeight.bold)),
              subtitle:Text('Pastor local: ${city['responsavel_nome']??'Não definido'}${city['responsavel_todas']==true?' (todas as congregações)':''}'),
              trailing:level==1?IconButton(tooltip:'Alterar cidade',onPressed:()=>open('cidade',city),icon:const Icon(Icons.edit_outlined)):null),
            const Divider(),
            if(congregations(city).isEmpty)const Padding(padding:EdgeInsets.all(8),child:Text('Nenhuma congregação nesta cidade.')),
            for(final g in congregations(city))ListTile(contentPadding:EdgeInsets.zero,
              leading:Icon(g['aguardando']==true?Icons.pending_outlined:Icons.church_outlined,color:g['aguardando']==true?Colors.orange.shade800:null),
              title:Text('${g['nome']??''}${g['is_sede']==true?' · Sede':''}'),
              subtitle:Text([g['aguardando']==true?'Aguardando responsável':'Responsável: ${g['responsavel_efetivo']??'—'}',
                'Dirigente: ${g['dirigente_nome']??'—'}','${g['pessoas']??0} pessoa(s)'].join('\n')),
              trailing:level<=2?IconButton(tooltip:level==1?'Alterar congregação':'Definir dirigente',icon:const Icon(Icons.edit_outlined),
                onPressed:()=>open('congregacao',g)):null),
            if(level==1)Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(
              onPressed:()=>open('congregacao',{'cidade_id':city['id'],if(city['is_sede']==true&&congregations(city).isEmpty)...{
                'is_sede':true,'nome':'Sede','responsavel_id':widget.profile['id']}}),
              icon:const Icon(Icons.add),label:const Text('Adicionar congregação'))),
          ]),
        ))),
      ],
    ]);
  }
}
class StructureForm extends StatefulWidget{
  const StructureForm({super.key,required this.kind,required this.initial,required this.level,required this.cities,required this.users,required this.read,required this.request,this.profile=const {}});
  final String kind;
  final Map<String,dynamic> initial;
  final int level;
  final Map<String,dynamic> profile;
  final List<Map<String,dynamic>> cities,users;
  final UserList read;
  final UserRequest request;
  @override
  State<StructureForm> createState()=>_StructureFormState();
}
class _StructureFormState extends State<StructureForm>{
  final form=GlobalKey<FormState>();
  final name=TextEditingController(),address=TextEditingController(),district=TextEditingController();
  List<Map<String,dynamic>> countries=[],states=[],geoCities=[];
  String? country,state,geoCity,city,owner,leader,error;
  late List<Map<String,dynamic>> cityRows,userRows;
  bool seat=false,all=false,loading=false,saving=false,logoBusy=false;
  String? logo;
  bool get existing=>widget.initial['id']!=null;
  bool get isCity=>widget.kind=='cidade';
  bool get isDen=>widget.kind=='denominacao';
  bool get leaderOnly=>widget.level==2&&!isCity&&!isDen;
  int seq=0;
  @override
  void initState(){
    super.initState();
    cityRows=widget.cities;userRows=widget.users;
    final p=widget.initial;
    name.text=p['nome']?.toString()??'';
    logo=p['logo']?.toString();
    address.text=p['endereco']?.toString()??'';
    district.text=p['bairro']?.toString()??'';
    city=userId(p['cidade_id']);owner=userId(p['responsavel_id']);leader=userId(p['dirigente_id']);
    seat=p['is_sede']==true;all=p['responsavel_todas']==true;
    if(isCity){initGeo();}
  }
  @override
  void dispose(){name.dispose();address.dispose();district.dispose();super.dispose();}
  Future<void> initGeo()async{
    setState(()=>loading=true);
    try{
      final rows=await widget.read('/geo/paises');
      if(!mounted)return;
      setState(()=>countries=rows);
      final original=widget.initial['geo_pais']?.toString()??'BR';
      final selected=rows.any((v)=>v['codigo']==original)?original:null;
      await selectCountry(selected,restore:true);
    }catch(e){if(mounted){setState((){loading=false;error=e.toString();});}}
  }
  Future<void> selectCountry(String? v,{bool restore=false})async{
    final current=++seq;
    setState((){country=v;state=null;geoCity=null;states=[];geoCities=[];loading=v!=null;error=null;});
    if(v==null)return;
    try{
      final rows=await widget.read('/geo/estados?${Uri(queryParameters:{'pais':v}).query}');
      if(!mounted||current!=seq)return;
      setState(()=>states=rows);
      final old=userId(widget.initial['geo_estado_id']);
      if(restore&&rows.any((x)=>userId(x['id'])==old)){
        await selectState(old,restore:true);
      }
    }catch(e){if(mounted&&current==seq){setState(()=>error=e.toString());}}
    finally{if(mounted&&current==seq){setState(()=>loading=false);}}
  }
  Future<void> selectState(String? v,{bool restore=false})async{
    final current=++seq;
    setState((){state=v;geoCity=null;geoCities=[];loading=v!=null;error=null;});
    if(v==null)return;
    try{
      final rows=await widget.read('/geo/cidades?${Uri(queryParameters:{'estado_id':v}).query}');
      if(!mounted||current!=seq)return;
      final old=userId(widget.initial['geo_cidade_id']);
      setState((){geoCities=rows;geoCity=restore&&rows.any((x)=>userId(x['id'])==old)?old:null;});
    }catch(e){if(mounted&&current==seq){setState(()=>error=e.toString());}}
    finally{if(mounted&&current==seq){setState(()=>loading=false);}}
  }
  List<Map<String,dynamic>> people(String? current)=>[
    ...userRows.where((u)=>u['ativo']!=false||userId(u['id'])==current),
    if(current!=null&&!userRows.any((u)=>userId(u['id'])==current)){'id':current,'nome':'Vínculo atual (preservar)'},
  ];
  Widget select(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?> change,{String keyName='id',bool required=false}){
    final available=rows.any((x)=>userId(x[keyName])==value)?value:null;
    return Padding(padding:const EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(
      key:ValueKey('$label-$available'),initialValue:available,isExpanded:true,decoration:InputDecoration(labelText:label),
      items:[if(!required)const DropdownMenuItem(value:'',child:Text('Sem seleção')),
        ...rows.map((r)=>DropdownMenuItem(value:userId(r[keyName]),child:Text(r['nome']?.toString()??'',overflow:TextOverflow.ellipsis)))],
      onChanged:loading||saving?null:(v)=>change(userId(v)),
      validator:required?(v)=>v==null||v.isEmpty?'Selecione uma opção.':null:null,
    ));
  }
  Future<void> addLinked(String kind)async{
    if(saving||loading)return;
    setState(()=>loading=true);
    try{
      final id=kind=='cidade'?await quickStructure(context,widget.read,widget.request,widget.profile,'cidade'):
        await quickUser(context,widget.read,widget.request,widget.profile,city:isCity?userId(widget.initial['id']):city,preferredLevel:kind=='pastor'?2:4);
      if(!mounted||id==null)return;
      final rows=await widget.read(kind=='cidade'?'/estrutura/cidades':'/usuarios');
      if(mounted){setState((){if(kind=='cidade'){cityRows=rows;city=id;owner=null;leader=null;}else{userRows=rows;if(kind=='dirigente'){leader=id;}else{owner=id;}}});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> save()async{
    if(loading||saving||logoBusy||!(form.currentState?.validate()??false))return;
    setState((){saving=true;error=null;});
    try{
      final id=widget.initial['id'];
      if(isDen){
        await widget.request('/estrutura/denominacao','PUT',{'nome':name.text.trim(),'logo':logo});
      }else if(isCity){
        await widget.request(existing?'/estrutura/cidades/$id':'/estrutura/cidades',existing?'PUT':'POST',
          {'geo_cidade_id':geoCity,'is_sede':seat,'responsavel_todas':all,'responsavel_id':owner});
      }else{
        await widget.request(existing?'/estrutura/congregacoes/$id':'/estrutura/congregacoes',existing?'PUT':'POST',
          leaderOnly?{'dirigente_id':leader}:{'nome':name.text.trim(),'cidade_id':city,'endereco':address.text.trim(),'bairro':district.text.trim(),
            'is_sede':seat,'responsavel_id':owner,if(existing)'dirigente_id':leader});
      }
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:Text(isDen?'Denominação':isCity?(existing?'Alterar cidade':'Nova cidade'):leaderOnly?'Definir dirigente':existing?'Alterar congregação':'Nova congregação'),
    content:SizedBox(width:540,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(loading||saving)const LinearProgressIndicator(),
      if(!isCity&&!leaderOnly)...[
        TextFormField(controller:name,enabled:!saving,decoration:const InputDecoration(labelText:'Nome *'),validator:(v)=>(v??'').trim().isEmpty?'Informe o nome.':null),
        const SizedBox(height:12),
      ],
      if(isDen)...[const Text('Logotipo da denominação'),PhotoEditor(photo:logo,enabled:!saving,onChanged:(v)=>setState(()=>logo=v),onBusy:(v)=>setState(()=>logoBusy=v)),const SizedBox(height:12)],
      if(isCity)...[
        SearchChoice(label:'País',value:country,rows:countries,idKey:'codigo',requiredValue:true,onChanged:loading||saving?null:selectCountry),
        SearchChoice(label:'Estado',value:state,rows:states,requiredValue:true,onChanged:loading||saving?null:selectState),
        SearchChoice(label:'Cidade',value:geoCity,rows:geoCities,requiredValue:true,onChanged:loading||saving?null:(v)=>setState(()=>geoCity=v)),
        if(existing&&widget.initial['geo_cidade_id']==null)const Padding(padding:EdgeInsets.only(bottom:12),child:Text('Selecione a localização na base geográfica para atualizar este cadastro.')),
        SearchChoice(label:'Pastor local',value:owner,rows:people(owner),clearable:true,onChanged:loading||saving?null:(v)=>setState(()=>owner=v)),
        if(existing&&canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar pastor local',loading||saving?null:()=>addLinked('pastor')),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:all,onChanged:saving?null:(v)=>setState(()=>all=v??false),title:const Text('Responsável por todas as congregações')),
      ],
      if(!isCity&&!isDen&&!leaderOnly)...[
        CityFields(cities:cityRows,value:city,onChanged:loading||saving?null:(v)=>setState((){city=v;owner=null;leader=null;})),
        if(widget.level==1)quickButton('Cadastrar cidade',loading||saving?null:()=>addLinked('cidade')),
        TextFormField(controller:district,enabled:!saving,decoration:const InputDecoration(labelText:'Bairro')),
        const SizedBox(height:12),
        TextFormField(controller:address,enabled:!saving,decoration:const InputDecoration(labelText:'Endereço')),
        const SizedBox(height:12),
        SearchChoice(label:'Responsável',value:owner,rows:people(owner),clearable:true,onChanged:loading||saving?null:(v)=>setState(()=>owner=v)),
        if(canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar responsável',loading||saving||city==null?null:()=>addLinked('responsavel')),
      ],
      if(!isCity&&!isDen&&existing)...[SearchChoice(label:'Dirigente',value:leader,rows:people(leader),clearable:true,onChanged:loading||saving?null:(v)=>setState(()=>leader=v)),if(canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar dirigente',loading||saving?null:()=>addLinked('dirigente'))],
      if(!isCity&&!isDen&&!existing)const Text('O dirigente poderá ser definido após criar a congregação.'),
      if(!isDen&&!leaderOnly)CheckboxListTile(contentPadding:EdgeInsets.zero,value:seat,onChanged:saving?null:(v)=>setState(()=>seat=v??false),title:Text(isCity?'Cidade da igreja sede':'Congregação sede')),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])))),
    actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving||loading||logoBusy?null:save,child:const Text('Salvar'))],
  ));
}
