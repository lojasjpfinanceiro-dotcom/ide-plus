import 'package:flutter/material.dart';
import 'people.dart';
import 'users.dart';
import 'study.dart' show studyRows;

const followFilters={'PENDENTES':'Pendências','ATRASADOS':'Atrasados','HOJE':'Hoje','SEM_RESPONSAVEL':'Sem responsável','PRIMEIRO_CONTATO':'Primeiro contato','AGENDADOS':'Agendados','TODOS':'Todos'};
String followDate(dynamic v){
  final d=v?.toString().split('T').first??'';
  final p=d.split('-');
  return p.length==3?'${p[2]}/${p[1]}/${p[0]}':'—';
}

class FollowUpPage extends StatefulWidget{
  const FollowUpPage({super.key,required this.read,required this.request,required this.profile,required this.onChanged,this.initialFilter='PENDENTES'});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  final VoidCallback onChanged;
  final String initialFilter;
  @override
  State<FollowUpPage> createState()=>_FollowUpPageState();
}
class _FollowUpPageState extends State<FollowUpPage>{
  final search=TextEditingController();
  List<Map<String,dynamic>> rows=[],cities=[],responsibles=[];
  Map<String,dynamic> totals={};
  String filter='PENDENTES';
  String? city,cong,responsible,error,optionsError;
  int sequence=0,total=0;
  bool loading=true;
  int get level=>userLevel(widget.profile['nivel']);
  bool get manage=>level==1||level<=3&&(widget.profile['permissoes'] is List&&(widget.profile['permissoes'] as List).contains('discipulado.gerenciar'));
  bool get configure=>level==1||level==2&&(widget.profile['permissoes'] is List&&(widget.profile['permissoes'] as List).contains('config.gerenciar'));
  @override
  void initState(){super.initState();filter=followFilters.containsKey(widget.initialFilter)?widget.initialFilter:'PENDENTES';if(level!=1)city=userId(widget.profile['cidade_id']);loadCities();load();}
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<void> loadCities()async{
    try{
      final r=await widget.read('/estrutura/cidades');
      if(mounted){setState((){cities=r;optionsError=null;});}
    }catch(e){if(mounted){setState(()=>optionsError=e.toString());}}
  }
  Future<void> load()async{
    final n=++sequence;
    setState((){loading=true;error=null;});
    try{
      final q=Uri(queryParameters:{'filtro':filter,'busca':search.text.trim(),if(city!=null)'cidade_id':city!,if(cong!=null)'congregacao_id':cong!,if(responsible!=null)'responsavel_id':responsible!}).query;
      final oq=Uri(queryParameters:{if(city!=null)'cidade_id':city!,if(cong!=null)'congregacao_id':cong!}).query;
      final result=await Future.wait([widget.request('/acompanhamento?$q','GET',null),widget.request('/acompanhamento/responsaveis?$oq','GET',null)]);
      final r=result[0];
      if(mounted&&sequence==n){setState((){rows=studyRows(r['pessoas']);responsibles=studyRows(result[1]['responsaveis']);totals=r['resumo'] is Map?Map<String,dynamic>.from(r['resumo'] as Map):{};total=int.tryParse(r['total'].toString())??rows.length;});}
    }catch(e){if(mounted&&sequence==n){setState(()=>error=e.toString());}}
    finally{if(mounted&&sequence==n){setState(()=>loading=false);}}
  }
  List<Map<String,dynamic>> get congregations=>[
    for(final c in cities.where((c)=>city==null||userId(c['id'])==city))
      for(final g in studyRows(c['congregacoes'])){...g,'label':city==null?'${c['nome']} · ${g['nome']}':g['nome']},
  ];
  Widget choice(String label,String? value,List<Map<String,dynamic>> options,ValueChanged<String?> changed)=>DropdownButtonFormField<String>(
    key:ValueKey('$label-$value'),initialValue:value!=null&&options.any((o)=>userId(o['id'])==value)?value:'',isExpanded:true,decoration:InputDecoration(labelText:label),
    items:[const DropdownMenuItem(value:'',child:Text('Todas')),for(final r in options)DropdownMenuItem(value:userId(r['id']),child:Text((r['label']??r['nome']).toString(),overflow:TextOverflow.ellipsis))],
    onChanged:loading?null:(v)=>changed(userId(v)));
  Future<void> openPerson(Map<String,dynamic> p)async{
    final id=p['id'].toString();
    final changed=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PersonDetail(
      load:()=>widget.request('/acompanhamento/pessoas/$id','GET',null),
      deletionPreview:()=>widget.request('/pessoas/$id/exclusao','GET',null),
      deletePerson:(body)async{await widget.request('/pessoas/$id','DELETE',body);},
      action:(kind,data)async{await widget.request(kind=='status'?'/pessoas/$id/status':'/acompanhamento/pessoas/$id/$kind',kind=='plano'?'PUT':'POST',data);},
      assign:manage?()async{
        final data=await widget.request('/acompanhamento/pessoas/$id','GET',null);
        final people=await widget.request('/acompanhamento/pessoas/$id/responsaveis','GET',null);
        if(!mounted||data['pode_encaminhar']!=true)return false;
        final current=data['pessoa'] is Map?Map<String,dynamic>.from(data['pessoa'] as Map):p;
        return await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>AssignFollowUp(person:current,options:studyRows(people['responsaveis']),
          save:(body)async{await widget.request('/acompanhamento/pessoas/$id/responsavel','PUT',body);}))==true;
      }:null,
    ));
    if(mounted&&changed==true){widget.onChanged();await load();}
  }
  Future<void> deadline()async{
    final selected=cities.where((c)=>userId(c['id'])==city).firstOrNull;
    if(selected==null)return;
    final days=await showDialog<int>(context:context,builder:(_)=>DeadlineForm(initial:int.tryParse(selected['prazo_contato_dias'].toString())??7));
    if(!mounted||days==null)return;
    try{await widget.request('/acompanhamento/prazo','PUT',{'cidade_id':city,'dias':days});await loadCities();if(mounted)await load();}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Central de acompanhamento',style:Theme.of(context).textTheme.headlineSmall),
    const Text('Organize contatos, visitas e próximas ações. Os filtros respeitam sua área de acesso.'),
    const SizedBox(height:14),
    TextField(controller:search,textInputAction:TextInputAction.search,onSubmitted:(_)=>load(),decoration:InputDecoration(labelText:'Buscar por nome',prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(onPressed:load,icon:const Icon(Icons.refresh),tooltip:'Buscar / atualizar'))),
    if(optionsError!=null)...[Text(optionsError!),TextButton(onPressed:loadCities,child:const Text('Recarregar cidades'))],
    if(level==1&&cities.isNotEmpty)...[const SizedBox(height:10),choice('Cidade',city,cities,(v){setState((){city=v;cong=null;responsible=null;});load();})],
    if(congregations.isNotEmpty)...[const SizedBox(height:10),choice('Congregação',cong,congregations,(v){setState((){cong=v;responsible=null;});load();})],
    if(responsibles.isNotEmpty)...[const SizedBox(height:10),choice('Responsável',responsible,responsibles,(v){setState(()=>responsible=v);load();})],
    if(configure&&city!=null&&cities.any((c)=>userId(c['id'])==city))Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:loading?null:deadline,icon:const Icon(Icons.timer_outlined),label:const Text('Prazo do primeiro contato'))),
    const SizedBox(height:12),
    Wrap(spacing:8,runSpacing:8,children:[
      for(final e in followFilters.entries)ChoiceChip(label:Text('${e.value}${totals.containsKey(e.key.toLowerCase())?' · ${totals[e.key.toLowerCase()]}':''}'),
        selected:filter==e.key,onSelected:(_){setState(()=>filter=e.key);load();}),
    ]),
    const SizedBox(height:12),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading&&error==null)...[
      Text('${rows.length} de $total pessoas nesta seleção'),
      if(total>rows.length)const Text('Até 500 resultados por consulta. Restrinja os filtros para encontrar os demais registros.'),
      if(rows.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('Nenhuma pessoa neste filtro.')),
      for(final p in rows)Padding(padding:const EdgeInsets.only(top:8),child:Card(child:InkWell(onTap:()=>openPerson(p),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[Expanded(child:Text(p['nome']?.toString()??'Pessoa',style:Theme.of(context).textTheme.titleMedium)),const Icon(Icons.chevron_right)]),
        Text([p['cidade'],p['congregacao'],personStatuses[p['status']]??p['status']].where((v)=>v!=null).join(' · ')),
        const SizedBox(height:8),
        Wrap(spacing:6,runSpacing:6,children:[
          if(p['acao_atrasada']==true||p['contato_atrasado']==true)const Chip(backgroundColor:Color(0xFFFEE2E2),avatar:Icon(Icons.warning_amber,size:17,color:Color(0xFFB91C1C)),label:Text('Atrasado',style:TextStyle(color:Color(0xFFB91C1C),fontWeight:FontWeight.bold))),
          if(p['sem_responsavel']==true)const Chip(backgroundColor:Color(0xFFFFEDD5),avatar:Icon(Icons.warning_amber,size:17,color:Color(0xFFC2410C)),label:Text('Sem responsável ativo',style:TextStyle(color:Color(0xFFC2410C),fontWeight:FontWeight.bold))),
          if(p['aguardando_contato']==true)const Chip(backgroundColor:Color(0xFFFFEDD5),label:Text('Primeiro contato',style:TextStyle(color:Color(0xFFC2410C),fontWeight:FontWeight.bold))),
        ]),
        Text('Responsável: ${p['responsavel_nome']??'Não atribuído'}',style:p['sem_responsavel']==true?const TextStyle(color:Color(0xFFC2410C),fontWeight:FontWeight.w600):null),
        Text('Último contato: ${followDate(p['ultimo_contato'])}'),
        Text('Próxima ação: ${p['proxima_acao']??'Não agendada'}',style:p['acao_atrasada']==true?const TextStyle(color:Color(0xFFB91C1C),fontWeight:FontWeight.w600):p['proxima_acao_data']==null?const TextStyle(color:Color(0xFFC2410C),fontWeight:FontWeight.w600):null),
        if(p['proxima_acao_data']!=null)Text('Data: ${followDate(p['proxima_acao_data'])}'),
      ]))))),
    ],
  ]);
}
class AssignFollowUp extends StatefulWidget{
  const AssignFollowUp({super.key,required this.person,required this.options,required this.save});
  final Map<String,dynamic> person;
  final List<Map<String,dynamic>> options;
  final SavePerson save;
  @override
  State<AssignFollowUp> createState()=>_AssignFollowUpState();
}
class _AssignFollowUpState extends State<AssignFollowUp>{
  String? selected,error;
  bool busy=false;
  @override
  void initState(){super.initState();selected=userId(widget.person['responsavel_id']);}
  Future<void> submit()async{
    if(busy)return;
    setState(()=>busy=true);
    try{await widget.save({'responsavel_id':selected});
      if(mounted)Navigator.pop(context,true);}
    catch(e){if(mounted){setState((){busy=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Encaminhar pessoa'),
    content:SizedBox(width:460,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text(widget.person['nome']?.toString()??''),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(initialValue:selected??'',isExpanded:true,decoration:const InputDecoration(labelText:'Responsável'),
        items:[const DropdownMenuItem(value:'',child:Text('Sem responsável')),
          if(selected!=null&&!widget.options.any((x)=>userId(x['id'])==selected))DropdownMenuItem(value:selected,enabled:false,child:const Text('Responsável atual indisponível')),
          for(final u in widget.options)DropdownMenuItem(value:userId(u['id']),child:Text(u['nome'].toString(),overflow:TextOverflow.ellipsis))],
        onChanged:busy?null:(v)=>setState(()=>selected=userId(v))),
      const Text('O agendamento atual será mantido.'),
      if(error!=null)Text(error!),
    ])),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),
      FilledButton(onPressed:busy||selected!=null&&!widget.options.any((x)=>userId(x['id'])==selected)?null:submit,child:Text(busy?'Salvando…':'Confirmar'))]));
}
class DeadlineForm extends StatefulWidget{
  const DeadlineForm({super.key,required this.initial});
  final int initial;
  @override
  State<DeadlineForm> createState()=>_DeadlineFormState();
}
class _DeadlineFormState extends State<DeadlineForm>{
  late double days;
  @override
  void initState(){super.initState();days=widget.initial.clamp(1,90).toDouble();}
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Prazo do primeiro contato'),content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('${days.round()} dias após a conversão'),
    Slider(value:days,min:1,max:90,divisions:89,label:'${days.round()} dias',onChanged:(v)=>setState(()=>days=v)),
  ]),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(context,days.round()),child:const Text('Salvar'))]);
}
