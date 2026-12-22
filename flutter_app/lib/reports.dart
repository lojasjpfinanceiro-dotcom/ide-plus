import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'report_pdf.dart';
import 'task_performance.dart';
import 'users.dart';
import 'study.dart' show studyRows, isoDate;

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key,required this.read,required this.request,required this.profile});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  @override
  State<ReportsPage> createState()=>_ReportsPageState();
}
class _ReportsPageState extends State<ReportsPage>{
  List<Map<String,dynamic>> cities=[];
  String? city,cong,pastor,responsible,error;
  late DateTime start,end;
  Map<String,dynamic>? report;
  List<Map<String,dynamic>> options=[];
  bool loading=true,ready=false,exporting=false;
  int seq=0;
  int get level=>userLevel(widget.profile['nivel']);
  @override
  void initState(){
    super.initState();
    end=DateUtils.dateOnly(DateTime.now());
    start=DateTime(end.year,end.month-5,1);
    if(level!=1)city=userId(widget.profile['cidade_id']);
    init();
  }
  Future<void> init()async{
    setState((){loading=true;error=null;});
    try{
      final rows=await widget.read('/estrutura/cidades');
      if(!mounted)return;
      setState((){cities=rows;ready=true;});
      await load();
    }catch(e){if(mounted){setState((){error=e.toString();loading=false;});}}
  }
  Future<void> load()async{
    final n=++seq;
    setState((){loading=true;error=null;report=null;});
    try{
      final q=Uri(queryParameters:{'inicio':isoDate(start),'fim':isoDate(end),if(city!=null)'cidade_id':city!,if(cong!=null)'congregacao_id':cong!,if(pastor!=null)'pastor_id':pastor!,if(responsible!=null)'responsavel_id':responsible!}).query;
      final r=await widget.request('/painel/relatorio?$q','GET',null);
      if(mounted&&n==seq){setState((){report=r;options=studyRows(r['opcoes']);});}
    }catch(e){if(mounted&&n==seq){setState(()=>error=e.toString());}}
    finally{if(mounted&&n==seq){setState(()=>loading=false);}}
  }
  List<Map<String,dynamic>> get congregations=>[
    for(final c in cities.where((c)=>city==null||userId(c['id'])==city))
      for(final g in studyRows(c['congregacoes'])){...g,'label':city==null?'${c['nome']} · ${g['nome']}':g['nome']},
  ];
  List<Map<String,dynamic>> filterOptions(String key,String name){
    final unique=<String,Map<String,dynamic>>{};
    for(final row in options){final id=userId(row[key]);if(id!=null&&row[name]!=null)unique[id]={'id':id,'nome':row[name]};}
    return unique.values.toList()..sort((a,b)=>a['nome'].toString().compareTo(b['nome'].toString()));
  }
  Future<void> exportPdf()async{
    final data=report;
    if(data==null||loading||exporting)return;
    final cityName=city==null?'Todas as cidades autorizadas':cities.where((c)=>userId(c['id'])==city).firstOrNull?['nome']?.toString()??'Cidade de atuação';
    final congregationName=cong==null?'Todas':congregations.where((g)=>userId(g['id'])==cong).firstOrNull?['label']?.toString()??'Congregação selecionada';
    setState(()=>exporting=true);
    try{
      final bytes=await buildReportPdf(report:data,denomination:widget.profile['denominacao']?.toString()??'Denominação',
        city:cityName,congregation:congregationName,pastor:filterOptions('pastor_id','pastor').where((r)=>r['id']==pastor).firstOrNull?['nome']?.toString()??'Todos',responsible:filterOptions('responsavel_id','responsavel').where((r)=>r['id']==responsible).firstOrNull?['nome']?.toString()??'Todos',user:widget.profile['nome']?.toString()??'Usuário');
      if(!mounted)return;
      await Printing.sharePdf(bytes:bytes,filename:'IDE-relatorio-${data['inicio']}-${data['fim']}.pdf');
    }catch(e){
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Não foi possível exportar o PDF: $e')));}
    }finally{if(mounted){setState(()=>exporting=false);}}
  }
  Future<void> pick(bool initial)async{
    final d=await showDatePicker(context:context,initialDate:initial?start:end,firstDate:DateTime(2000),lastDate:DateTime.now());
    if(!mounted||d==null)return;
    setState((){
      if(initial){start=d;if(end.isBefore(start))end=start;}
      else{end=d;if(start.isAfter(end))start=end;}
    });
    await load();
  }
  void preset(int months){
    setState((){end=DateUtils.dateOnly(DateTime.now());start=DateTime(end.year,end.month-months+1,1);});
    load();
  }
  Widget select(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?> onChange)=>DropdownButtonFormField<String>(
    key:ValueKey('$label-$value'),initialValue:rows.any((x)=>userId(x['id'])==value)?value:null,isExpanded:true,
    decoration:InputDecoration(labelText:label),items:[
      const DropdownMenuItem(value:'',child:Text('Todas')),
      for(final r in rows)DropdownMenuItem(value:userId(r['id']),child:Text((r['label']??r['nome']??'').toString(),overflow:TextOverflow.ellipsis)),
    ],onChanged:loading?null:(v)=>onChange(userId(v)));
  @override
  Widget build(BuildContext context){
    final totals=report?['totais'] is Map?report!['totais'] as Map:const {};
    final months=studyRows(report?['mensal']);
    final groups=studyRows(report?['grupos']);
    final team=studyRows(report?['equipe']);
    final productivity=report?['produtividade'];
    final pending=report?['pendencias'];
    final authors=studyRows(report?['produtividade_equipe']);
    final activityMonths=studyRows(report?['produtividade_mensal']);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:8,children:[
        Text('Painel gerencial',style:Theme.of(context).textTheme.headlineSmall),
        OutlinedButton.icon(onPressed:()=>showDialog<void>(context:context,builder:(_)=>TaskPerformance(request:widget.request,start:start,end:end,city:city,responsible:responsible)),icon:const Icon(Icons.task_alt),label:const Text('Desempenho de tarefas')),
        FilledButton.icon(onPressed:loading||exporting||report==null||error!=null?null:exportPdf,icon:const Icon(Icons.picture_as_pdf_outlined),label:Text(exporting?'Gerando PDF…':'Exportar PDF')),
      ]),
      const SizedBox(height:8),
      const Text('Acompanhe os resultados da sua área de atuação por cidade, congregação e período.'),
      const SizedBox(height:16),
      if(ready)Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,runSpacing:8,children:[
          for(final p in [1,3,6,12])OutlinedButton(onPressed:loading?null:()=>preset(p),child:Text(p==1?'Este mês':'$p meses')),
          OutlinedButton.icon(onPressed:loading?null:load,icon:const Icon(Icons.refresh),label:const Text('Atualizar')),
        ]),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton.icon(onPressed:loading?null:()=>pick(true),icon:const Icon(Icons.calendar_today),label:Text('De ${isoDate(start)}')),
          OutlinedButton.icon(onPressed:loading?null:()=>pick(false),icon:const Icon(Icons.event),label:Text('Até ${isoDate(end)}')),
        ]),
        const SizedBox(height:12),
        if(level==1)...[select('Cidade',city,cities,(v){setState((){city=v;cong=null;pastor=null;responsible=null;});load();}),const SizedBox(height:12)],
        select('Congregação',cong,congregations,(v){setState((){cong=v;pastor=null;responsible=null;});load();}),
        const SizedBox(height:12),
        select('Pastor local',pastor,filterOptions('pastor_id','pastor'),(v){setState(()=>pastor=v);load();}),
        const SizedBox(height:12),
        select('Responsável',responsible,filterOptions('responsavel_id','responsavel'),(v){setState(()=>responsible=v);load();}),
      ]))),
      const SizedBox(height:12),
      if(loading)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),OutlinedButton(onPressed:ready?load:init,child:const Text('Tentar novamente'))],
      if(report!=null&&!loading&&error==null)...[
        Text('Eventos no período',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        MetricWrap(data:totals,labels:const {'conversoes_periodo':'Conversões','batismos_periodo':'Batismos','afastamentos_periodo':'Afastamentos'}),
        const SizedBox(height:16),
        Card(child:Padding(padding:const EdgeInsets.all(14),child:MonthlyBars(rows:months))),
        const SizedBox(height:16),
        Text('Situação acumulada atual',style:Theme.of(context).textTheme.titleLarge),
        const Text('Considera todos os cadastros da área selecionada, independentemente do período. Discipulados e batizados incluem etapas já alcançadas por afastados.'),
        const SizedBox(height:8),
        MetricWrap(data:totals,labels:const {'convertidos':'Convertidos','discipulados':'Discipulados','batizados':'Batizados','afastados':'Afastados'}),
        const SizedBox(height:16),
        Text('Resultados por congregação',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        if(groups.isEmpty)const Text('Nenhum cadastro encontrado neste escopo.'),
        for(final g in groups)Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(g['congregacao']?.toString()??'Congregação',style:Theme.of(context).textTheme.titleMedium),
          Text(g['cidade']?.toString()??''),
          const SizedBox(height:8),
          Text('No período: ${g['conversoes_periodo']} conversões · ${g['batismos_periodo']} batismos · ${g['afastamentos_periodo']} afastamentos'),
          Text('Acumulado: ${g['convertidos']} convertidos · ${g['discipulados']} discipulados · ${g['batizados']} batizados · ${g['afastados']} afastados'),
        ])))),
        const SizedBox(height:16),
        if(productivity is Map)...[
          Text('Produtividade no período',style:Theme.of(context).textTheme.titleLarge),
          const Text('Registros realizados com as pessoas selecionadas. Cada pessoa é contada uma única vez no total; os autores podem acompanhar a mesma pessoa.'),
          MetricWrap(data:productivity,labels:const {'visitas':'Visitas','contatos':'Contatos','aulas':'Aulas registradas','pessoas_acompanhadas':'Pessoas acompanhadas'}),
          const SizedBox(height:12),
          Card(child:Padding(padding:const EdgeInsets.all(14),child:ProductivityComparison(rows:activityMonths,title:'Evolução mensal das atividades',nameKey:'mes'))),
          const SizedBox(height:12),
          Card(child:Padding(padding:const EdgeInsets.all(14),child:ProductivityComparison(rows:authors,title:'Comparativo por autor',nameKey:'nome'))),
          const SizedBox(height:12),
          Text('Atividades por autor do registro',style:Theme.of(context).textTheme.titleMedium),
          if(authors.isEmpty)const Text('Nenhuma atividade registrada neste período.'),
          for(final a in authors)Card(child:ListTile(title:Text(a['nome']?.toString()??'Sem autor identificado'),subtitle:Text('Visitas: ${a['visitas']} · Contatos: ${a['contatos']} · Aulas: ${a['aulas']} · Pessoas: ${a['pessoas_acompanhadas']}'),trailing:Text('${a['atividades']}'))),
        ],
        if(pending is Map)...[
          const SizedBox(height:16),
          Text('Pendências atuais',style:Theme.of(context).textTheme.titleLarge),
          const Text('Independentemente do período. Uma pessoa pode aparecer em mais de uma categoria.'),
          MetricWrap(data:pending,labels:const {'atrasadas':'Ações atrasadas','hoje':'Ações para hoje','sem_agendamento':'Sem agendamento','sem_responsavel':'Sem responsável'}),
          const SizedBox(height:16),
        ],
        Text('Resultados por responsável',style:Theme.of(context).textTheme.titleLarge),
        if(team.isEmpty)const Text('Nenhum cadastro neste escopo.'),
        for(final r in team)Card(child:ListTile(title:Text(r['nome']?.toString()??'Sem responsável'),subtitle:Text('Conversões: ${r['conversoes_periodo']} · Batismos: ${r['batismos_periodo']} · Afastamentos: ${r['afastamentos_periodo']}'),trailing:Text('${r['convertidos']} total'))),
      ],
    ]);
  }
}
class MetricWrap extends StatelessWidget{
  const MetricWrap({super.key,required this.data,required this.labels});
  final Map data;
  final Map<String,String> labels;
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,c){
    final cols=c.maxWidth>=720?labels.length:c.maxWidth>=320?2:1;
    final width=(c.maxWidth-(cols-1)*10)/cols;
    return Wrap(spacing:10,runSpacing:10,children:[
      for(final e in labels.entries)SizedBox(width:width,child:Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${data[e.key]??0}',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold)),
        Text(e.value),
      ])))),
    ]);
  });
}
class MonthlyBars extends StatefulWidget{
  const MonthlyBars({super.key,required this.rows});
  final List<Map<String,dynamic>> rows;
  @override
  State<MonthlyBars> createState()=>_MonthlyBarsState();
}
class _MonthlyBarsState extends State<MonthlyBars>{
  static const labels={'convertidos':'Conversões','batizados':'Batismos','afastados':'Afastamentos'};
  static const colors={'convertidos':Color(0xFF13294B),'batizados':Color(0xFF16835B),'afastados':Color(0xFFB45309)};
  Set<String> visible=labels.keys.toSet();
  int? selected;
  double number(dynamic v)=>double.tryParse(v.toString())??0;
  @override
  Widget build(BuildContext context){
    final rows=widget.rows;
    final maxValue=rows.fold<double>(1,(m,r)=>visible.fold<double>(m,(n,k)=>math.max(n,number(r[k]))));
    final index=selected!=null&&selected!<rows.length?selected!:rows.length-1;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Evolução mensal',style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:8,children:[
        for(final e in labels.entries)FilterChip(label:Text(e.value),avatar:CircleAvatar(backgroundColor:colors[e.key],radius:5),
          selected:visible.contains(e.key),onSelected:(v){setState((){if(v){visible.add(e.key);}else if(visible.length>1){visible.remove(e.key);}});}),
      ]),
      const SizedBox(height:14),
      if(rows.isEmpty)const Text('Sem dados neste período.'),
      if(rows.isNotEmpty)...[
        LayoutBuilder(builder:(context,c){
          final columnWidth=math.max(50.0,c.maxWidth/rows.length);
          return SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
            for(var i=0;i<rows.length;i++)SizedBox(width:columnWidth,child:InkWell(onTap:()=>setState(()=>selected=i),child:Column(children:[
              Container(height:150,padding:const EdgeInsets.symmetric(horizontal:4),decoration:BoxDecoration(
                color:index==i?Theme.of(context).colorScheme.surfaceContainerHighest:Colors.transparent,borderRadius:BorderRadius.circular(5)),
                child:Row(crossAxisAlignment:CrossAxisAlignment.end,mainAxisAlignment:MainAxisAlignment.center,children:[
                  for(final k in labels.keys.where(visible.contains))Flexible(child:Padding(padding:const EdgeInsets.symmetric(horizontal:1),child:Tooltip(
                    message:'${rows[i]['mes']} · ${labels[k]}: ${rows[i][k]}',
                    child:Container(width:18,height:math.max(1.0,number(rows[i][k])/maxValue*142),decoration:BoxDecoration(color:colors[k],borderRadius:const BorderRadius.vertical(top:Radius.circular(3)))),
                  ))),
                ])),
              const SizedBox(height:4),
              Text(rows[i]['mes'].toString().substring(2),style:Theme.of(context).textTheme.labelSmall),
            ]))),
          ]));
        }),
        const SizedBox(height:12),
        Text('Mês selecionado: ${rows[index]['mes']}',style:const TextStyle(fontWeight:FontWeight.bold)),
        Text(labels.entries.map((e)=>'${e.value}: ${rows[index][e.key]}').join(' · ')),
      ],
    ]);
  }
}


class ProductivityComparison extends StatefulWidget {
  const ProductivityComparison({super.key,required this.rows,required this.title,required this.nameKey});
  final List<Map<String,dynamic>> rows;
  final String title,nameKey;
  @override
  State<ProductivityComparison> createState()=>_ProductivityComparisonState();
}
class _ProductivityComparisonState extends State<ProductivityComparison>{
  static const labels={'atividades':'Atividades','visitas':'Visitas','contatos':'Contatos','aulas':'Aulas','pessoas_acompanhadas':'Pessoas'};
  String metric='atividades';
  bool expanded=false;
  int n(dynamic v)=>int.tryParse(v.toString())??0;
  @override
  Widget build(BuildContext context){
    final rows=widget.rows.toList();
    if(widget.nameKey=='nome')rows.sort((a,b)=>n(b[metric]).compareTo(n(a[metric])));
    final max=rows.fold<int>(1,(m,r)=>math.max(m,n(r[metric])));
    final limit=expanded?rows.length:math.min(8,rows.length);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.title,style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),
      Wrap(spacing:6,runSpacing:4,children:[
        for(final e in labels.entries)ChoiceChip(label:Text(e.value),selected:metric==e.key,onSelected:(_)=>setState(()=>metric=e.key)),
      ]),
      const SizedBox(height:8),
      if(rows.isEmpty)const Text('Nenhuma atividade registrada neste período.'),
      for(final r in rows.take(limit))InkWell(
        onTap:()=>showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
          title:Text(r[widget.nameKey]?.toString()??'Sem autor identificado'),
          content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            for(final e in labels.entries)Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Text('${e.value}: ${n(r[e.key])}')),
          ])),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))],
        )),
        child:Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[Expanded(child:Text(r[widget.nameKey]?.toString()??'Sem autor identificado')),const SizedBox(width:8),Text('${n(r[metric])}',style:const TextStyle(fontWeight:FontWeight.bold))]),
          const SizedBox(height:5),
          LinearProgressIndicator(value:(n(r[metric])/max).clamp(0.0,1.0).toDouble(),minHeight:9,borderRadius:BorderRadius.circular(5)),
        ])),
      ),
      if(rows.length>8)TextButton(onPressed:()=>setState(()=>expanded=!expanded),child:Text(expanded?'Mostrar menos':'Mostrar todos (${rows.length})')),
      const Text('Toque em uma barra para ver os indicadores.',style:TextStyle(fontSize:12)),
    ]);
  }
}
