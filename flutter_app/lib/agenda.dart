import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows,isoDate,ClassDetail;
import 'people.dart';
import 'campaigns.dart';
import 'materials.dart';
import 'tasks.dart';

const eventCategories={'CULTO':'Culto','REUNIAO':'Reunião','CONGRESSO':'Congresso','EVENTO':'Evento especial','ADMINISTRATIVO':'Administrativo'};
const agendaTypes={'ACAO':'Acompanhamento','CAMPANHA':'Campanha','AULA':'Aula','TAREFA':'Tarefa',...eventCategories};
const agendaWeek=['D','S','T','Q','Q','S','S'];
const agendaMonths=['Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho','Agosto','Setembro','Outubro','Novembro','Dezembro'];
class AgendaPage extends StatefulWidget{
  const AgendaPage({super.key,required this.read,required this.request,required this.profile,required this.upload,required this.resolve,this.todayOnly=false,this.initialType='TODOS'});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  final MaterialUpload upload;
  final MaterialLink resolve;
  final bool todayOnly;
  final String initialType;
  @override
  State<AgendaPage> createState()=>_AgendaPageState();
}
class _AgendaPageState extends State<AgendaPage>{
  DateTime month=DateTime(DateTime.now().year,DateTime.now().month);
  DateTime? selected;
  DateTime anchor=DateUtils.dateOnly(DateTime.now());
  String view='MES';
  DateTime get weekStart=>DateTime(anchor.year,anchor.month,anchor.day-anchor.weekday+1);
  DateTime get rangeStart=>view=='DIA'?anchor:view=='SEMANA'?weekStart:month;
  DateTime get rangeEnd=>view=='DIA'?anchor:view=='SEMANA'?DateTime(weekStart.year,weekStart.month,weekStart.day+6):DateTime(month.year,month.month+1,0);
  List<Map<String,dynamic>> events=[],cities=[];
  String? city,error,optionsError;
  String type='TODOS';
  bool loading=true,opening=false;
  int sequence=0,total=0;
  bool get canManage=>userLevel(widget.profile['nivel'])==1||(userLevel(widget.profile['nivel'])<=3&&(widget.profile['permissoes'] as List? ?? []).contains('agenda.gerenciar'));
  Future<void> editEvent([Map<String,dynamic>? row])async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>AgendaEventForm(request:widget.request,cities:cities,city:city??userId(widget.profile['cidade_id']),date:anchor,initial:row));
    if(mounted&&saved==true)await load();
  }
  @override
  void initState(){super.initState();if(widget.todayOnly){selected=anchor;view='DIA';}type=agendaTypes.containsKey(widget.initialType)?widget.initialType:'TODOS';load();if(userLevel(widget.profile['nivel'])==1){loadCities();}}
  Future<void> loadCities()async{
    try{final r=await widget.read('/estrutura/cidades');if(mounted){setState((){cities=r;optionsError=null;});}}
    catch(e){if(mounted){setState(()=>optionsError=e.toString());}}
  }
  Future<void> load()async{
    final n=++sequence;
    setState((){loading=true;error=null;events=[];total=0;});
    try{
      final q=Uri(queryParameters:{'inicio':isoDate(rangeStart),'fim':isoDate(rangeEnd),if(city!=null)'cidade_id':city!}).query;
      final r=await widget.request('/acompanhamento/agenda?$q','GET',null);
      if(mounted&&sequence==n){setState((){events=studyRows(r['eventos']);total=int.tryParse(r['total'].toString())??events.length;});}
    }catch(e){if(mounted&&sequence==n){setState(()=>error=e.toString());}}
    finally{if(mounted&&sequence==n){setState(()=>loading=false);}}
  }
  void move(int delta){
    setState((){
      if(view=='MES'){month=DateTime(month.year,month.month+delta);anchor=month;}
      else{anchor=DateTime(anchor.year,anchor.month,anchor.day+delta*(view=='SEMANA'?7:1));month=DateTime(anchor.year,anchor.month);}
      selected=null;
    });load();
  }
  void changeView(String next){
    if(next==view)return;
    setState((){anchor=selected??anchor;view=next;month=DateTime(anchor.year,anchor.month);selected=null;});load();
  }
  void today(){
    setState((){anchor=DateUtils.dateOnly(DateTime.now());month=DateTime(anchor.year,anchor.month);selected=null;view='DIA';});load();
  }
  Future<void> chooseDate()async{
    final d=await showDatePicker(context:context,initialDate:anchor,firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(!mounted||d==null)return;
    setState((){anchor=d;month=DateTime(d.year,d.month);selected=null;});load();
  }
  Widget eventTile(Map<String,dynamic> e)=>Card(child:ListTile(
    leading:Icon(e['tipo']=='AULA'?Icons.menu_book:e['tipo']=='CAMPANHA'?Icons.campaign:Icons.assignment,color:eventColor(e['tipo'])),
    title:Text(e['titulo']?.toString()??'Compromisso'),
    subtitle:Text([agendaTypes[e['tipo']],e['detalhe'],e['inicio']==e['fim']?dateLabel(e['inicio']):'${dateLabel(e['inicio'])} a ${dateLabel(e['fim'])}',if(e['hora_inicio']!=null)e['hora_inicio'].toString(),e['cidade'],e['congregacao'],e['responsavel'],e['local'],e['situacao']].where((v)=>v!=null&&v.toString().isNotEmpty).join(' · ')),
    trailing:const Icon(Icons.chevron_right),onTap:opening?null:()=>open(e)));

  List<Map<String,dynamic>> get filtered=>events.where((e)=>type=='TODOS'||e['tipo']==type).toList();
  bool containsDay(Map<String,dynamic> e,DateTime day){
    final s=isoDate(day);
    return e['inicio'].toString().compareTo(s)<=0&&e['fim'].toString().compareTo(s)>=0;
  }
  String dateLabel(dynamic v){
    final d=DateTime.tryParse(v?.toString()??'');
    return d==null?'—':'${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}';
  }
  Color eventColor(dynamic type)=>type=='AULA'?Colors.indigo:type=='CAMPANHA'?Colors.orange.shade800:eventCategories.containsKey(type)?Colors.purple:Colors.teal;
  Future<void> open(Map<String,dynamic> e)async{
    if(opening)return;
    setState(()=>opening=true);
    try{
      final id=e['referencia'].toString();
      if(e['tipo']=='TAREFA'){
        await showDialog<void>(context:context,builder:(_)=>TaskDetail(request:widget.request,id:id));
      }else if(eventCategories.containsKey(e['tipo'])){
        final result=await widget.request('/acompanhamento/agenda/eventos/$id','GET',null);
        if(!mounted)return;
        final row=Map<String,dynamic>.from(result['evento'] as Map);
        if(result['pode_editar']==true){await editEvent(row);}else{await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(row['titulo'].toString()),content:SingleChildScrollView(child:Text([row['descricao'],row['local'],row['inicio'],row['status']].where((x)=>x!=null).join('\n'))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));}
      }else if(e['tipo']=='CAMPANHA'){
        await showDialog<void>(context:context,builder:(_)=>CampaignDetail(id:id,request:widget.request,read:widget.read,profile:widget.profile));
      }else if(e['tipo']=='ACAO'){
        await showDialog<bool>(context:context,builder:(_)=>PersonDetail(load:()=>widget.request('/acompanhamento/pessoas/$id','GET',null),action:(kind,data)async{await widget.request(kind=='status'?'/pessoas/$id/status':'/acompanhamento/pessoas/$id/$kind',kind=='plano'?'PUT':'POST',data);}));
      }else{
        final r=await widget.request('/nivel4/turmas','GET',null);
        final row=studyRows(r['turmas']).where((t)=>userId(t['id'])==id).firstOrNull;
        if(row==null)throw Exception('Turma indisponível para este usuário.');
        if(!mounted)return;
        await showDialog<void>(context:context,builder:(_)=>ClassDetail(row:row,request:widget.request,read:widget.read,profile:widget.profile,upload:widget.upload,resolve:widget.resolve));
      }
      if(mounted)await load();
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>opening=false);}}
  }
  @override
  Widget build(BuildContext context){
    final first=month.weekday%7;
    final days=DateTime(month.year,month.month+1,0).day;
    final list=selected==null?filtered:filtered.where((e)=>containsDay(e,selected!)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Agenda da igreja',style:Theme.of(context).textTheme.headlineSmall),
      const Text('Campanhas, aulas, eventos e próximas ações registradas.'),
      if(canManage)FilledButton.icon(onPressed:opening?null:()=>editEvent(),icon:const Icon(Icons.add),label:const Text('Novo evento')),
      const SizedBox(height:12),
      if(cities.isNotEmpty)DropdownButtonFormField<String>(key:ValueKey(city),initialValue:city??'',isExpanded:true,decoration:const InputDecoration(labelText:'Cidade'),items:[const DropdownMenuItem(value:'',child:Text('Todas as cidades')),for(final c in cities)DropdownMenuItem(value:userId(c['id']),child:Text(c['nome'].toString(),overflow:TextOverflow.ellipsis))],onChanged:(v){setState(()=>city=userId(v));load();}),
      if(optionsError!=null)TextButton(onPressed:loadCities,child:const Text('Recarregar cidades')),
      const SizedBox(height:8),
      Wrap(spacing:6,runSpacing:6,children:[for(final t in {'TODOS':'Todos',...agendaTypes}.entries)ChoiceChip(label:Text(t.value),selected:type==t.key,onSelected:(_)=>setState(()=>type=t.key))]),
      const SizedBox(height:12),
      Wrap(spacing:6,runSpacing:6,children:[
        for(final v in {'DIA':'Dia','SEMANA':'Semana','MES':'Mês'}.entries)
          ChoiceChip(label:Text(v.value),selected:view==v.key,onSelected:(_)=>changeView(v.key)),
        TextButton.icon(onPressed:today,icon:const Icon(Icons.today),label:const Text('Hoje')),
        IconButton(tooltip:'Escolher data',onPressed:chooseDate,icon:const Icon(Icons.calendar_month)),
        IconButton(tooltip:'Atualizar agenda',onPressed:load,icon:const Icon(Icons.refresh)),
      ]),
      Card(child:Padding(padding:const EdgeInsets.all(8),child:Column(children:[
        Row(children:[IconButton(tooltip:'Período anterior',onPressed:()=>move(-1),icon:const Icon(Icons.chevron_left)),Expanded(child:Text(view=='MES'?'${agendaMonths[month.month-1]} ${month.year}':view=='DIA'?'Dia ${dateLabel(anchor)} / ${anchor.year}':'${dateLabel(rangeStart)} a ${dateLabel(rangeEnd)} / ${rangeEnd.year}',textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleMedium)),IconButton(tooltip:'Próximo período',onPressed:()=>move(1),icon:const Icon(Icons.chevron_right))]),
        if(view=='MES')...[
        Row(children:[for(final d in agendaWeek)Expanded(child:Text(d,textAlign:TextAlign.center))]),
        GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:7,mainAxisExtent:52),itemCount:((first+days+6)~/7)*7,itemBuilder:(context,i){
          final n=i-first+1;
          if(n<1||n>days)return const SizedBox.shrink();
          final d=DateTime(month.year,month.month,n);
          final count=filtered.where((e)=>containsDay(e,d)).length;
          final active=selected!=null&&isoDate(selected!)==isoDate(d);
          return Semantics(button:true,label:'Dia $n, $count compromisso(s)',child:InkWell(onTap:()=>setState((){selected=d;anchor=d;}),borderRadius:BorderRadius.circular(8),child:Container(decoration:BoxDecoration(color:active?Theme.of(context).colorScheme.primaryContainer:null,borderRadius:BorderRadius.circular(8)),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
            Text('$n',style:TextStyle(fontWeight:isoDate(d)==isoDate(DateTime.now())?FontWeight.bold:FontWeight.normal)),
            if(count>0)Text('$count',style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.bold)),
          ]))));
        }),
        TextButton(onPressed:()=>setState(()=>selected=null),child:const Text('Mês inteiro')),
        ],
      ]))),
      if(loading||opening)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
      if(!loading&&error==null)...[
        Text(view=='SEMANA'?'Compromissos da semana (${list.length})':view=='DIA'?'Compromissos do dia (${list.length})':selected==null?'Compromissos do mês (${list.length})':'Dia ${dateLabel(selected)} (${list.length})',style:Theme.of(context).textTheme.titleMedium),
        if(total>events.length)const Text('Até 1.000 registros por período. Selecione uma cidade ou período menor.'),
        if(view=='SEMANA')...[
          for(var offset=0;offset<7;offset++)...[
            Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text('${['Segunda','Terça','Quarta','Quinta','Sexta','Sábado','Domingo'][offset]} · ${dateLabel(DateTime(weekStart.year,weekStart.month,weekStart.day+offset))}',style:Theme.of(context).textTheme.titleMedium)),
            if(!list.any((e)=>containsDay(e,DateTime(weekStart.year,weekStart.month,weekStart.day+offset))))const Text('Sem compromissos'),
            for(final e in list.where((e)=>containsDay(e,DateTime(weekStart.year,weekStart.month,weekStart.day+offset))))eventTile(e),
          ],
        ]else...[
          if(list.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Nenhum compromisso nesta seleção.')),
          for(final e in list)eventTile(e),
        ],
      ],
      const SizedBox(height:12),
      const Text('A agenda utiliza as datas cadastradas nos módulos. Campanhas recorrentes não geram ocorrências adicionais automaticamente.'),
    ]);
  }
}

class AgendaEventForm extends StatefulWidget{
 const AgendaEventForm({super.key,required this.request,required this.cities,required this.city,required this.date,this.initial});
 final UserRequest request;
 final List<Map<String,dynamic>> cities;
 final String? city;
 final DateTime date;
 final Map<String,dynamic>? initial;
 @override
 State<AgendaEventForm> createState()=>_AgendaEventFormState();
}
class _AgendaEventFormState extends State<AgendaEventForm>{
 final form=GlobalKey<FormState>();
 late final Map<String,TextEditingController> fields;
 String? city,congregation,responsible,error;
 String category='EVENTO',status='PLANEJADO';
 List<Map<String,dynamic>> congregations=[],responsibles=[];
 bool busy=false,loading=false;
 int seq=0;
 @override
 void initState(){
  super.initState();final r=widget.initial??{};
  city=userId(r['cidade_id'])??widget.city;
  congregation=userId(r['congregacao_id']);responsible=userId(r['responsavel_id']);
  category=r['categoria']?.toString()??'EVENTO';status=r['status']?.toString()??'PLANEJADO';
  fields={for(final k in ['titulo','descricao','inicio','fim','hora_inicio','hora_fim','local'])k:TextEditingController(text:k=='inicio'||k=='fim'?(r[k]?.toString().split('T').first??isoDate(widget.date)):k.startsWith('hora_')?(r[k]?.toString().split(':').take(2).join(':')??''):(r[k]?.toString()??''))};
  if(city!=null)options();
 }
 @override
 void dispose(){for(final f in fields.values){f.dispose();}super.dispose();}
 Future<void> options()async{
  final n=++seq;setState((){loading=true;error=null;});
  try{final r=await widget.request('/acompanhamento/agenda/opcoes?cidade_id=$city','GET',null);
   if(mounted&&n==seq)setState((){congregations=studyRows(r['congregacoes']);responsibles=studyRows(r['responsaveis']);if(!congregations.any((x)=>userId(x['id'])==congregation))congregation=null;if(!responsibles.any((x)=>userId(x['id'])==responsible))responsible=null;});
  }catch(e){if(mounted&&n==seq)setState(()=>error=e.toString());}
  finally{if(mounted&&n==seq)setState(()=>loading=false);}
 }
 Future<void> pick(String k)async{
  final d=await showDatePicker(context:context,initialDate:DateTime.tryParse(fields[k]!.text)??widget.date,firstDate:DateTime(2000),lastDate:DateTime(2100));
  if(mounted&&d!=null)setState(()=>fields[k]!.text=isoDate(d));
 }
 Future<void> save()async{
  if(busy||loading||city==null||!(form.currentState?.validate()??false))return;
  setState((){busy=true;error=null;});
  try{await widget.request('/acompanhamento/agenda/eventos${widget.initial==null?'':'/${widget.initial!['id']}'}',widget.initial==null?'POST':'PUT',{'cidade_id':city,'congregacao_id':congregation,'responsavel_id':responsible,'categoria':category,'status':status,for(final e in fields.entries)e.key:e.value.text.trim()});
   if(mounted)Navigator.pop(context,true);
  }catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
 }
 Widget dropdown(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?> onChange)=>DropdownButtonFormField<String>(key:ValueKey('$label-$value-${rows.length}'),initialValue:value??'',isExpanded:true,decoration:InputDecoration(labelText:label),items:[const DropdownMenuItem(value:'',child:Text('Não definido')),for(final r in rows)DropdownMenuItem(value:userId(r['id']),child:Text(r['nome'].toString(),overflow:TextOverflow.ellipsis))],onChanged:busy||loading?null:(v)=>onChange(userId(v)));
 @override
 Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:Text(widget.initial==null?'Novo evento':'Editar evento'),content:SizedBox(width:520,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  if(widget.cities.isNotEmpty)dropdown('Cidade',city,widget.cities,(v){setState((){city=v;congregation=null;responsible=null;congregations=[];responsibles=[];});if(v!=null)options();}),
  if(city==null)const Text('Selecione uma cidade para continuar.'),
  if(city!=null&&loading)const LinearProgressIndicator(),
  if(city!=null&&!loading)...[dropdown('Congregação',congregation,congregations,(v)=>setState(()=>congregation=v)),dropdown('Responsável',responsible,responsibles,(v)=>setState(()=>responsible=v))],
  DropdownButtonFormField<String>(initialValue:category,isExpanded:true,decoration:const InputDecoration(labelText:'Tipo de evento'),items:[for(final e in eventCategories.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v)=>setState(()=>category=v!)),
  TextFormField(controller:fields['titulo'],enabled:!busy,maxLength:160,decoration:const InputDecoration(labelText:'Título *'),validator:(v)=>(v??'').trim().isEmpty?'Informe o título.':null),
  TextFormField(controller:fields['descricao'],enabled:!busy,maxLines:3,maxLength:4000,decoration:const InputDecoration(labelText:'Descrição')),
  for(final k in ['inicio','fim'])TextFormField(controller:fields[k],readOnly:true,onTap:busy?null:()=>pick(k),decoration:InputDecoration(labelText:k=='inicio'?'Data inicial':'Data final',suffixIcon:const Icon(Icons.calendar_today))),
  for(final k in ['hora_inicio','hora_fim'])TextFormField(controller:fields[k],enabled:!busy,decoration:InputDecoration(labelText:k=='hora_inicio'?'Hora inicial (HH:MM)':'Hora final (HH:MM)')),
  TextFormField(controller:fields['local'],enabled:!busy,maxLength:200,decoration:const InputDecoration(labelText:'Local')),
  DropdownButtonFormField<String>(initialValue:status,isExpanded:true,decoration:const InputDecoration(labelText:'Situação'),items:[for(final k in ['PLANEJADO','CONFIRMADO','REALIZADO','CANCELADO'])DropdownMenuItem(value:k,child:Text(k))],onChanged:busy?null:(v)=>setState(()=>status=v!)),
  if(error!=null)Text(error!),
 ])))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Fechar')),FilledButton(onPressed:busy||loading||city==null?null:save,child:Text(busy?'Salvando…':'Salvar'))]));
}
