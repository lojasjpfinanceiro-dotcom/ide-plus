import 'package:flutter/material.dart';
import 'geo_fields.dart';
import 'quick_create.dart';
import 'users.dart';
import 'evangelism_panel.dart';
import 'people.dart' show PersonForm;
import 'study.dart' show studyRows, studyDate, isoDate;

const campaignStatuses={'':'Todas','PLANEJADA':'Planejada','EM_ANDAMENTO':'Em andamento','CONCLUIDA':'Concluída','CANCELADA':'Cancelada'};
const campaignPeriods={'UNICA':'Única','SEMANAL':'Semanal','QUINZENAL':'Quinzenal','MENSAL':'Mensal'};
const resultLabels={'alcancadas':'Alcançadas','contatadas':'Contatadas','discipulados':'Discipulados','batizados':'Batizados','sem_responsavel':'Sem responsável'};

class CampaignsPage extends StatefulWidget {
  const CampaignsPage({super.key,required this.read,required this.request,required this.profile});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  @override
  State<CampaignsPage> createState()=>_CampaignsPageState();
}
class _CampaignsPageState extends State<CampaignsPage>{
  final search=TextEditingController();
  List<Map<String,dynamic>> rows=[];
  String status='';
  bool loading=true,canCreate=false;
  String? error;
  int seq=0;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<void> load()async{
    final current=++seq;
    setState((){loading=true;error=null;});
    try{
      final q=Uri(queryParameters:{'busca':search.text.trim(),if(status.isNotEmpty)'status':status}).query;
      final r=await widget.request('/campanhas?$q','GET',null);
      if(mounted&&current==seq){setState((){rows=studyRows(r['campanhas']);canCreate=r['pode_criar']==true;});}
    }catch(e){if(mounted&&current==seq){setState(()=>error=e.toString());}}
    finally{if(mounted&&current==seq){setState(()=>loading=false);}}
  }
  Future<void> create()async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>CampaignForm(
      request:widget.request,profile:widget.profile,initial:const {},read:widget.read));
    if(mounted&&saved==true)await load();
  }
  Future<void> detail(Map<String,dynamic> row)async{
    await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>CampaignDetail(
      id:row['id'].toString(),request:widget.request,read:widget.read,profile:widget.profile));
    if(mounted)await load();
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:10,children:[
      Text('Campanhas de evangelismo',style:Theme.of(context).textTheme.headlineSmall),
      OutlinedButton.icon(onPressed:()async{
        final selected=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>EvangelismPanel(request:widget.request,profile:widget.profile,onCampaign:(r)=>Navigator.pop(ctx,r)));
        if(mounted&&selected!=null)await detail(selected);
      },icon:const Icon(Icons.insights),label:const Text('Visão do evangelismo')),
      if(canCreate)FilledButton.icon(onPressed:loading?null:create,icon:const Icon(Icons.add),label:const Text('Nova campanha')),
    ]),
    const SizedBox(height:8),
    const Text('Organize as equipes e acompanhe os resultados das ações de evangelismo.'),
    const SizedBox(height:12),
    TextField(controller:search,onSubmitted:(_)=>load(),decoration:InputDecoration(labelText:'Pesquisar campanha',prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(onPressed:load,icon:const Icon(Icons.arrow_forward)))),
    const SizedBox(height:12),
    Wrap(spacing:8,runSpacing:8,children:[for(final s in campaignStatuses.entries)ChoiceChip(label:Text(s.value),selected:status==s.key,onSelected:(_){setState(()=>status=s.key);load();})]),
    const SizedBox(height:12),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!),OutlinedButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading&&error==null)...[
      if(rows.isEmpty)const Text('Nenhuma campanha encontrada.'),
      for(final c in rows)Padding(padding:const EdgeInsets.only(bottom:10),child:Card(child:InkWell(
        borderRadius:BorderRadius.circular(12),onTap:()=>detail(c),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(c['nome']?.toString()??'Campanha',style:Theme.of(context).textTheme.titleMedium),
          Text([c['cidade'],campaignStatuses[c['status']]??c['status'],studyDate(c['inicio'])].where((v)=>v!=null).join(' · ')),
          Text('Responsável: ${c['responsavel_nome']??'—'} · Equipe: ${c['total_equipe']??0}'),
          const SizedBox(height:10),
          ResultMetrics(data:c),
        ])),
      ))),
    ],
  ]);
}
class ResultMetrics extends StatelessWidget{
  const ResultMetrics({super.key,required this.data});
  final Map data;
  @override
  Widget build(BuildContext context)=>Wrap(spacing:10,runSpacing:8,children:[
    for(final e in resultLabels.entries)Container(constraints:const BoxConstraints(minWidth:90),padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),
      decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(8)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        Text('${data[e.key]??0}',style:Theme.of(context).textTheme.titleLarge),Text(e.value,style:Theme.of(context).textTheme.bodySmall),
      ])),
  ]);
}
class CampaignDetail extends StatefulWidget{
  const CampaignDetail({super.key,required this.id,required this.request,required this.read,required this.profile});
  final String id;
  final UserRequest request;
  final UserList read;
  final Map<String,dynamic> profile;
  @override
  State<CampaignDetail> createState()=>_CampaignDetailState();
}
class _CampaignDetailState extends State<CampaignDetail>{
  Map<String,dynamic> data={};
  bool loading=true;
  String? error;
  String get path=>'/campanhas/${widget.id}';
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request(path,'GET',null);if(mounted){setState(()=>data=r);}}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> edit()async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>CampaignForm(request:widget.request,profile:widget.profile,initial:data,read:widget.read));
    if(mounted&&saved==true)await load();
  }
  Future<void> registerPerson()async{
    final city=userId(data['cidade_id']);
    if(city==null)return;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PersonForm(
      profile:{...widget.profile,'cidade_id':city},read:widget.read,request:widget.request,
      save:(body)async{
        if(userId(body['cidade_id'])!=city)throw Exception('A pessoa deve pertencer à cidade desta campanha.');
        await widget.request('/pessoas','POST',{...body,'campanha_id':widget.id});
      }));
    if(mounted&&saved==true)await load();
  }
  Future<void> link()async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>CampaignPeoplePicker(
      read:widget.read,city:userId(data['cidade_id']),linked:studyRows(data['pessoas']).map((p)=>p['id'].toString()).toSet(),
      save:(id)async{await widget.request('$path/pessoas','POST',{'pessoa_id':id});}));
    if(mounted&&saved==true)await load();
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(data['nome']?.toString()??'Campanha'),
    content:SizedBox(width:600,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      if(loading)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
      if(!loading&&error==null)...[
        Text('${campaignStatuses[data['status']]??data['status']} · ${campaignPeriods[data['recorrencia']]??'—'}'),
        Text('Local: ${data['local']??'—'}'),
        Text('Período: ${studyDate(data['inicio'])} a ${studyDate(data['fim'])}'),
        if(data['descricao']!=null)Text(data['descricao'].toString()),
        const SizedBox(height:12),
        ResultMetrics(data:data['resultados'] is Map?data['resultados'] as Map:const {}),
        const Divider(),
        Text('Equipe',style:Theme.of(context).textTheme.titleMedium),
      if(widget.read!=null&&canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar integrante',loading||saving||city==null?null:()=>addLinked('equipe')),
        for(final u in studyRows(data['equipe']))ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.person_outline),title:Text(u['nome']?.toString()??''),subtitle:userId(u['id'])==userId(data['responsavel_id'])?const Text('Responsável'):null),
        const Divider(),
        Text('Congregações',style:Theme.of(context).textTheme.titleMedium),
        for(final g in studyRows(data['congregacoes']))ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.church_outlined),title:Text(g['nome']?.toString()??'')),
        const Divider(),
        Text('Pessoas alcançadas',style:Theme.of(context).textTheme.titleMedium),
        if(data['pode_vincular']==true)Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton.icon(onPressed:link,icon:const Icon(Icons.person_search_outlined),label:const Text('Vincular pessoa existente')),
          FilledButton.icon(onPressed:registerPerson,icon:const Icon(Icons.person_add_alt),label:const Text('Cadastrar convertido')),
        ]),
        if(studyRows(data['pessoas']).isEmpty)const Text('Nenhuma pessoa vinculada.'),
        for(final p in studyRows(data['pessoas']))ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.person_outline),title:Text(p['nome']?.toString()??'Pessoa'),
          subtitle:Text([p['status'],p['congregacao'],'Responsável: ${p['responsavel_nome']??'Não definido'}',if(p['proxima_acao']!=null)'Próxima ação: ${p['proxima_acao']}'].where((v)=>v!=null).join('\n'))),
      ],
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar')),if(!loading&&error==null&&data['pode_editar']==true)FilledButton(onPressed:edit,child:const Text('Alterar campanha'))],
  );
}
class CampaignPeoplePicker extends StatefulWidget{
  const CampaignPeoplePicker({super.key,required this.read,required this.city,required this.linked,required this.save});
  final UserList read;
  final String? city;
  final Set<String> linked;
  final Future<void> Function(String) save;
  @override
  State<CampaignPeoplePicker> createState()=>_CampaignPeoplePickerState();
}
class _CampaignPeoplePickerState extends State<CampaignPeoplePicker>{
  final search=TextEditingController();
  List<Map<String,dynamic>> rows=[];
  bool loading=true,saving=false;
  String? error;
  int seq=0;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<void> load()async{
    final n=++seq;
    setState((){loading=true;error=null;});
    try{
      final q=Uri(queryParameters:{'busca':search.text.trim(),if(widget.city!=null)'cidade_id':widget.city!}).query;
      final r=await widget.read('/pessoas?$q');
      if(mounted&&n==seq){setState(()=>rows=r);}
    }catch(e){if(mounted&&n==seq){setState(()=>error=e.toString());}}
    finally{if(mounted&&n==seq){setState(()=>loading=false);}}
  }
  Future<void> link(Map<String,dynamic> p)async{
    if(saving)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmar vínculo'),content:Text('Vincular ${p['nome']} a esta campanha?'),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Vincular'))]));
    if(!mounted||ok!=true||saving)return;
    setState((){saving=true;error=null;});
    try{await widget.save(p['id'].toString());if(mounted)Navigator.pop(context,true);}
    catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(title:const Text('Vincular pessoa existente'),
    content:SizedBox(width:500,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:search,enabled:!saving,onSubmitted:(_)=>load(),decoration:InputDecoration(labelText:'Nome, CPF ou telefone',suffixIcon:IconButton(onPressed:saving?null:load,icon:const Icon(Icons.search)))),
      if(loading||saving)const LinearProgressIndicator(),
      if(error!=null)Text(error!),
      Flexible(child:SizedBox(height:300,child:ListView(children:[
        if(!loading&&rows.isEmpty)const Text('Nenhuma pessoa encontrada.'),
        for(final p in rows)ListTile(title:Text(p['nome']?.toString()??''),subtitle:Text(widget.linked.contains(p['id'].toString())?'Já vinculada':p['congregacao']?.toString()??''),
          trailing:Icon(widget.linked.contains(p['id'].toString())?Icons.check_circle_outline:Icons.add_circle_outline),onTap:saving||widget.linked.contains(p['id'].toString())?null:()=>link(p)),
      ]))),
    ])),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Fechar'))]));
}
class CampaignForm extends StatefulWidget{
  const CampaignForm({super.key,required this.request,required this.profile,required this.initial,this.read});
  final UserRequest request;
  final Map<String,dynamic> profile,initial;
  final UserList? read;
  @override
  State<CampaignForm> createState()=>_CampaignFormState();
}
class _CampaignFormState extends State<CampaignForm>{
  final form=GlobalKey<FormState>();
  final name=TextEditingController(),place=TextEditingController(),description=TextEditingController();
  List<Map<String,dynamic>> cities=[],people=[],congs=[],types=[];
  Set<String> team={},selectedCongs={};
  String? city,owner,type,error;
  String status='PLANEJADA',period='UNICA';
  DateTime start=DateTime.now();
  DateTime? end;
  bool loading=true,saving=false,optionsReady=false;
  int seq=0;
  bool get existing=>widget.initial['id']!=null;
  int get level=>userLevel(widget.profile['nivel']);
  @override
  void initState(){
    super.initState();
    final p=widget.initial;
    name.text=p['nome']?.toString()??'';place.text=p['local']?.toString()??'';description.text=p['descricao']?.toString()??'';
    status=campaignStatuses.containsKey(p['status'])&&p['status']!=''?p['status'].toString():'PLANEJADA';
    period=campaignPeriods.containsKey(p['recorrencia'])?p['recorrencia'].toString():'UNICA';
    start=DateTime.tryParse(studyDate(p['inicio']))??DateTime.now();end=DateTime.tryParse(studyDate(p['fim']));
    city=userId(p['cidade_id']??widget.profile['cidade_id']);
    load(city,restore:true);
  }
  @override
  void dispose(){name.dispose();place.dispose();description.dispose();super.dispose();}
  Future<void> load(String? v,{bool restore=false})async{
    final n=++seq;
    setState((){city=v;loading=true;optionsReady=false;error=null;owner=null;type=null;team={};selectedCongs={};});
    try{
      final q=Uri(queryParameters:{if(v!=null)'cidade_id':v}).query;
      final r=await widget.request('/campanhas/opcoes?$q','GET',null);
      if(!mounted||n!=seq)return;
      final p=widget.initial;
      setState((){
        cities=studyRows(r['cidades']);people=studyRows(r['equipe']);congs=studyRows(r['congregacoes']);types=studyRows(r['tipos']);
        city=userId(r['cidade_id']);optionsReady=true;
        final old=userId(restore?p['responsavel_id']:null)??userId(widget.profile['id']);
        owner=people.any((x)=>userId(x['id'])==old)?old:null;
        final oldType=userId(restore?p['tipo_trabalho_id']:null);
        type=types.any((x)=>userId(x['id'])==oldType)?oldType:null;
        if(restore&&existing){
          team=studyRows(p['equipe']).map((x)=>x['id'].toString()).toSet();
          selectedCongs=studyRows(p['congregacoes']).map((x)=>x['id'].toString()).toSet();
          if(p['responsavel_id']!=null&&owner==null){error='O responsável anterior não está disponível. Selecione um responsável ativo.';}
          if(oldType!=null&&type==null){error='O tipo anterior não está disponível. Confira o tipo antes de salvar.';}
        }
      });
    }catch(e){if(mounted&&n==seq){setState(()=>error=e.toString());}}
    finally{if(mounted&&n==seq){setState(()=>loading=false);}}
  }
  Widget select(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?>? change,{bool optional=false})=>Padding(
    padding:const EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(key:ValueKey('$label-$value'),initialValue:rows.any((x)=>userId(x['id'])==value)?value:null,isExpanded:true,decoration:InputDecoration(labelText:label),
      items:[if(optional)const DropdownMenuItem(value:'',child:Text('Sem seleção')),...rows.map((x)=>DropdownMenuItem(value:userId(x['id']),child:Text(x['nome']?.toString()??'',overflow:TextOverflow.ellipsis)))],
      onChanged:loading||saving||change==null?null:(v)=>change(userId(v))));
  Future<void> addLinked(String kind)async{
    final read=widget.read;
    if(read==null||saving||loading)return;
    final current=city;
    setState(()=>loading=true);
    try{
      final id=kind=='cidade'?await quickStructure(context,read,widget.request,widget.profile,'cidade'):
        kind=='congregacao'?await quickStructure(context,read,widget.request,widget.profile,'congregacao',city:current):
        kind=='tipo'?await quickConfig(context,widget.request,'TIPO_TRABALHO','Cadastrar tipo de trabalho'):
        await quickUser(context,read,widget.request,widget.profile,city:current,preferredLevel:4);
      if(!mounted||id==null)return;
      if(kind=='cidade'){await load(id);return;}
      final q=Uri(queryParameters:{'cidade_id':current!}).query;
      final r=await widget.request('/campanhas/opcoes?$q','GET',null);
      if(!mounted)return;
      setState((){
        cities=studyRows(r['cidades']);people=studyRows(r['equipe']);congs=studyRows(r['congregacoes']);types=studyRows(r['tipos']);
        if(kind=='congregacao'&&congs.any((x)=>userId(x['id'])==id)){selectedCongs.add(id);}
        if(kind=='tipo'&&types.any((x)=>userId(x['id'])==id)){type=id;}
        if(kind=='responsavel'&&people.any((x)=>userId(x['id'])==id)){owner=id;}
        if(kind=='equipe'&&people.any((x)=>userId(x['id'])==id)){team.add(id);}
      });
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> pick(bool isEnd)async{
    final d=await showDatePicker(context:context,initialDate:isEnd?end??start:start,firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(mounted&&d!=null){setState((){if(isEnd){end=d;}else{start=d;}});}
  }
  Future<void> save()async{
    if(saving||loading||!optionsReady||!(form.currentState?.validate()??false))return;
    if(city==null||owner==null){setState(()=>error='Selecione cidade e responsável.');return;}
    if(end!=null&&DateUtils.dateOnly(end!).isBefore(DateUtils.dateOnly(start))){setState(()=>error='A data final não pode anteceder o início.');return;}
    if(team.any((id)=>!people.any((p)=>userId(p['id'])==id))||selectedCongs.any((id)=>!congs.any((p)=>userId(p['id'])==id))){
      setState(()=>error='Há vínculos indisponíveis na equipe ou nas congregações. Revise os vínculos antes de salvar.');return;
    }
    setState((){saving=true;error=null;});
    try{
      await widget.request(existing?'/campanhas/${widget.initial['id']}':'/campanhas',existing?'PUT':'POST',{
        'nome':name.text.trim(),'local':place.text.trim(),'descricao':description.text.trim(),'cidade_id':city,'responsavel_id':owner,'tipo_trabalho_id':type,
        'status':status,'recorrencia':period,'inicio':isoDate(start),'fim':end==null?null:isoDate(end!),'equipe_ids':team.toList(),'congregacao_ids':selectedCongs.toList(),
      });
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  Widget field(TextEditingController c,String label,{bool required=false,int lines=1})=>Padding(padding:const EdgeInsets.only(bottom:12),
    child:TextFormField(controller:c,enabled:!saving,maxLines:lines,decoration:InputDecoration(labelText:label),validator:required?(v)=>(v??'').trim().isEmpty?'Campo obrigatório.':null:null));
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:Text(existing?'Alterar campanha':'Nova campanha'),
    content:SizedBox(width:540,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(loading||saving)const LinearProgressIndicator(),
      field(name,'Nome da campanha *',required:true),field(place,'Local *',required:true),field(description,'Descrição',lines:3),
      CityFields(cities:cities,value:city,onChanged:existing||level!=1||loading||saving?null:(v){if(v==null){seq++;setState((){city=null;owner=null;type=null;team={};selectedCongs={};people=[];congs=[];types=[];optionsReady=false;});}else{load(v);}}),
      if(!existing&&level==1&&widget.read!=null)quickButton('Cadastrar cidade',loading||saving?null:()=>addLinked('cidade')),
      select('Responsável',owner,people,level==4?null:(v)=>setState(()=>owner=v)),
      if(widget.read!=null&&canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar responsável',loading||saving||city==null?null:()=>addLinked('responsavel')),
      select('Tipo de trabalho',type,types,(v)=>setState(()=>type=v),optional:true),
      if(widget.read!=null&&canQuick(widget.profile,'config.gerenciar',maxLevel:2))quickButton('Cadastrar tipo de trabalho',loading||saving||city==null?null:()=>addLinked('tipo')),
      DropdownButtonFormField<String>(initialValue:status,decoration:const InputDecoration(labelText:'Situação'),items:campaignStatuses.entries.where((e)=>e.key.isNotEmpty).map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:saving?null:(v){if(v!=null)setState(()=>status=v);}),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:period,decoration:const InputDecoration(labelText:'Recorrência'),items:campaignPeriods.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:saving?null:(v){if(v!=null)setState(()=>period=v);}),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton(onPressed:saving?null:()=>pick(false),child:Text('Início: ${isoDate(start)}')),
        OutlinedButton(onPressed:saving?null:()=>pick(true),child:Text(end==null?'Data final (opcional)':isoDate(end!))),
        if(end!=null)TextButton(onPressed:saving?null:()=>setState(()=>end=null),child:const Text('Limpar data final')),
      ]),
      const Divider(),
      Text('Equipe',style:Theme.of(context).textTheme.titleMedium),
      const Text('O responsável também será incluído automaticamente.'),
      for(final u in people)CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(u['nome']?.toString()??''),value:team.contains(u['id'].toString())||userId(u['id'])==owner,
        onChanged:saving||loading||userId(u['id'])==owner?null:(v)=>setState((){if(v==true){team.add(u['id'].toString());}else{team.remove(u['id'].toString());}})),
      for(final id in team.where((id)=>!people.any((p)=>userId(p['id'])==id)).toList())CheckboxListTile(title:Text('Vínculo indisponível (ID $id)'),value:true,onChanged:saving?null:(_)=>setState(()=>team.remove(id))),
      const Divider(),
      Text('Congregações participantes',style:Theme.of(context).textTheme.titleMedium),
      if(level==1&&widget.read!=null)quickButton('Cadastrar congregação',loading||saving||city==null?null:()=>addLinked('congregacao')),
      for(final g in congs)CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(g['nome']?.toString()??''),value:selectedCongs.contains(g['id'].toString()),
        onChanged:saving||loading?null:(v)=>setState((){if(v==true){selectedCongs.add(g['id'].toString());}else{selectedCongs.remove(g['id'].toString());}})),
      for(final id in selectedCongs.where((id)=>!congs.any((g)=>userId(g['id'])==id)).toList())CheckboxListTile(title:Text('Vínculo indisponível (ID $id)'),value:true,onChanged:saving?null:(_)=>setState(()=>selectedCongs.remove(id))),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(!loading&&!optionsReady)OutlinedButton(onPressed:()=>load(city,restore:existing),child:const Text('Recarregar opções')),
    ])))),
    actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving||loading||!optionsReady?null:save,child:const Text('Salvar'))],
  ));
}
