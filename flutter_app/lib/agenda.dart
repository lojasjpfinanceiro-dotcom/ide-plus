import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows,isoDate,ClassDetail;
import 'people.dart';
import 'campaigns.dart';
import 'materials.dart';

const agendaTypes={'ACAO':'Acompanhamento','CAMPANHA':'Campanha','AULA':'Aula'};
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
  Color eventColor(dynamic type)=>type=='AULA'?Colors.indigo:type=='CAMPANHA'?Colors.orange.shade800:Colors.teal;
  Future<void> open(Map<String,dynamic> e)async{
    if(opening)return;
    setState(()=>opening=true);
    try{
      final id=e['referencia'].toString();
      if(e['tipo']=='CAMPANHA'){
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
      const Text('Campanhas, aulas e próximas ações registradas.'),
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
