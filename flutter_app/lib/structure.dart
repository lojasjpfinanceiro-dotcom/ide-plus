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
  List<Map<String,dynamic>> cities=[],users=[],solicitacoes=[];
  bool deciding=false;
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
      final us=level<=2?await widget.read('/estrutura/responsaveis'):<Map<String,dynamic>>[];
      final ss=level<=2?await widget.read('/estrutura/solicitacoes-congregacoes'):<Map<String,dynamic>>[];
      if(mounted){setState((){denomination=den;cities=cs;users=us;solicitacoes=ss;});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> open(String kind,Map<String,dynamic> initial)async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StructureForm(
      kind:kind,initial:initial,level:level,cities:cities,users:users,read:widget.read,request:widget.request,profile:widget.profile));
    if(mounted&&saved==true){widget.onChanged();await reload();}
  }
  Future<void> decide(Map<String,dynamic> s,String action)async{
    if(deciding)return;
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(action=='APROVAR'?'Autorizar cadastro?':action=='RECUSAR'?'Recusar solicitação?':action=='CANCELAR'?'Desistir da solicitação?':'Confirmar ciência?'),
      content:Text('${s['nome']} · ${s['cidade']}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Voltar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
    if(!mounted||confirm!=true)return;
    setState(()=>deciding=true);
    try{await widget.request('/estrutura/solicitacoes-congregacoes/${s['id']}','PUT',{'acao':action});
      if(mounted){await reload();widget.onChanged();}
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>deciding=false);}
  }
  Future<void> openDecision(Map<String,dynamic> s)async{
    final dialog=showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(s['estado']=='APROVADA'?'Congregação autorizada':'Solicitação recusada'),
      content:Text("${s['nome']} · ${s['cidade']}\n\n${s['motivo']??''}"),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
    if(level==2&&widget.profile['delegacao']==null&&s['ciente_em']==null&&!deciding){
      setState(()=>deciding=true);
      try{
        await widget.request('/estrutura/solicitacoes-congregacoes/${s['id']}','PUT',{'acao':'CIENTE'});
        if(mounted){await reload();if(mounted)widget.onChanged();}
      }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
      finally{if(mounted)setState(()=>deciding=false);}
    }
    await dialog;
  }
  Widget solicitacao(Map<String,dynamic> s){
    final estado=s['estado'];
    final pending=estado=='PENDENTE';
    return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Icon(pending?Icons.hourglass_top:estado=='APROVADA'?Icons.check_circle:Icons.info_outline,color:pending?Colors.orange.shade800:estado=='APROVADA'?Colors.green:Colors.grey),const SizedBox(width:8),Expanded(child:Text('${s['nome']} · ${s['cidade']}',style:const TextStyle(fontWeight:FontWeight.bold)))]),
      Text('Solicitante: ${s['pastor']} · ${pending?'Aguardando autorização':estado}'),
      Text([s['bairro'],s['endereco'],s['responsavel_nome']].where((v)=>v!=null&&v.toString().isNotEmpty).join(' · ')),
      Wrap(spacing:8,children:[
        if(level==1&&pending)...[FilledButton(onPressed:deciding?null:()=>decide(s,'APROVAR'),child:const Text('Autorizar e cadastrar')),OutlinedButton(onPressed:deciding?null:()=>decide(s,'RECUSAR'),child:const Text('Recusar'))],
        if(level==2&&widget.profile['delegacao']==null&&pending)OutlinedButton(onPressed:deciding?null:()=>decide(s,'CANCELAR'),child:const Text('Desistir')),
        if(level==2&&['APROVADA','RECUSADA'].contains(estado))TextButton(onPressed:deciding?null:()=>openDecision(s),child:Text(s['ciente_em']==null?'Ver decisão':'Consultar decisão')),
      ]),
    ])));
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
        if(level<=2)...[
          Card(child:ListTile(leading:const Icon(Icons.fact_check_outlined),title:Text(level==1?'Autorizações de congregações':'Solicitações de congregações'),subtitle:Text('${solicitacoes.where((s)=>s['estado']=='PENDENTE').length} aguardando autorização'),trailing:IconButton(onPressed:reload,icon:const Icon(Icons.refresh),tooltip:'Atualizar solicitações'))),
          for(final s in solicitacoes.where((s)=>s['estado']=='PENDENTE'||(level==2&&s['ciente_em']==null&&['APROVADA','RECUSADA'].contains(s['estado']))))solicitacao(s),
          if(solicitacoes.any((s)=>s['estado']!='PENDENTE'))ExpansionTile(title:const Text('Histórico de solicitações'),children:[for(final s in solicitacoes.where((s)=>s['estado']!='PENDENTE'))solicitacao(s)]),
        ],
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
            if(level==1||(level==2&&widget.profile['delegacao']==null))Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(
              onPressed:()=>open('congregacao',{'cidade_id':city['id'],if(level==1&&city['is_sede']==true&&congregations(city).isEmpty)...{
                'is_sede':true,'nome':'Sede','responsavel_id':widget.profile['id']}}),
              icon:const Icon(Icons.add),label:Text(level==2?'Solicitar nova congregação':'Adicionar congregação'))),
          ]),
        ))),
      ],
    ]);
  }
}
class StructureForm extends StatefulWidget{
  const StructureForm({super.key,required this.kind,required this.initial,required this.level,required this.cities,required this.users,required this.read,required this.request,this.profile=const {},this.fixedCity});
  final String kind;
  final Map<String,dynamic> initial;
  final int level;
  final Map<String,dynamic> profile;
  final String? fixedCity;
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
  bool seat=false,all=false,loading=false,saving=false,logoBusy=false,linking=false;
  String? logo;
  bool get existing=>widget.initial['id']!=null;
  bool get isCity=>widget.kind=='cidade';
  bool get isDen=>widget.kind=='denominacao';
  bool get leaderOnly=>widget.level==2&&existing&&!isCity&&!isDen;
  bool get requesting=>widget.level==2&&!existing&&!isCity&&!isDen;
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
    ...userRows.where((u)=>(userId(u['id'])==current)||(u['ativo']!=false&&userLevel(u['nivel'])>=1&&userLevel(u['nivel'])<=4&&(isCity||city==null||userId(u['cidade_id'])==city))),
    if(current!=null&&!userRows.any((u)=>userId(u['id'])==current)){'id':current,'nome':'Vínculo atual (preservar)'},
  ];
  Future<void> addLinked(String kind)async{
    if(saving||loading||linking)return;
    setState(()=>linking=true);
    try{
      final id=await (kind=='cidade'?quickStructure(context,widget.read,widget.request,widget.profile,'cidade'):
        quickUser(context,widget.read,widget.request,widget.profile,city:isCity?userId(widget.initial['id']):city,preferredLevel:widget.level==1?2:widget.level+1,forStructure:true,manualLabel:kind=='responsavel'?'Cadastrar novo responsável':'Cadastrar novo usuário'));
      if(!mounted||id==null)return;
      final rows=await widget.read(kind=='cidade'?'/estrutura/cidades':'/estrutura/responsaveis');
      if(mounted){setState((){if(kind=='cidade'){cityRows=rows;city=id;owner=null;leader=null;}else{userRows=rows;if(kind=='dirigente'){leader=id;}else{owner=id;}}});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>linking=false);}}
  }
  Future<void> save()async{
    if(loading||saving||linking||logoBusy||!(form.currentState?.validate()??false))return;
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
        if(existing&&canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar pastor local',loading||saving||linking?null:()=>addLinked('pastor')),
        CheckboxListTile(contentPadding:EdgeInsets.zero,value:all,onChanged:saving?null:(v)=>setState(()=>all=v??false),title:const Text('Responsável por todas as congregações')),
      ],
      if(!isCity&&!isDen&&!leaderOnly)...[
        CityFields(cities:cityRows,value:city,onChanged:loading||saving||widget.fixedCity!=null||requesting?null:(v)=>setState((){city=v;owner=null;leader=null;})),
        if(widget.level==1&&widget.fixedCity==null)quickButton('Cadastrar cidade',loading||saving||linking?null:()=>addLinked('cidade')),
        TextFormField(controller:district,enabled:!saving,decoration:const InputDecoration(labelText:'Bairro')),
        const SizedBox(height:12),
        TextFormField(controller:address,enabled:!saving,decoration:const InputDecoration(labelText:'Endereço')),
        const SizedBox(height:12),
        SearchChoice(label:'Responsável',value:owner,rows:people(owner),clearable:true,onChanged:loading||saving?null:(v)=>setState(()=>owner=v)),
        if(widget.level==1||canQuick(widget.profile,'usuarios.gerenciar'))Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:loading||saving||linking||city==null?null:()=>addLinked('responsavel'),icon:const Icon(Icons.person_add_alt_1),label:const Text('Cadastrar responsável'))),
      ],
      if(!isCity&&!isDen&&existing)...[SearchChoice(label:'Dirigente',value:leader,rows:people(leader),clearable:true,onChanged:loading||saving?null:(v)=>setState(()=>leader=v)),if(canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar dirigente',loading||saving||linking?null:()=>addLinked('dirigente'))],
      if(!isCity&&!isDen&&!existing)const Text('O dirigente poderá ser definido após criar a congregação.'),
      if(requesting)const Padding(padding:EdgeInsets.all(8),child:Text('O pastor presidente receberá a solicitação. A congregação só será cadastrada após autorização.')),
      if(!isDen&&!leaderOnly&&!requesting)CheckboxListTile(contentPadding:EdgeInsets.zero,value:seat,onChanged:saving?null:(v)=>setState(()=>seat=v??false),title:Text(isCity?'Cidade da igreja sede':'Congregação sede')),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])))),
    actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving||loading||linking||logoBusy?null:save,child:Text(requesting?'Enviar para autorização':'Salvar'))],
  ));
}
