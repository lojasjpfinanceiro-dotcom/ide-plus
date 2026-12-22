import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows,isoDate;

class TaskPerformance extends StatefulWidget{
 const TaskPerformance({super.key,required this.request,required this.start,required this.end,this.city,this.responsible});
 final UserRequest request;final DateTime start,end;final String? city,responsible;
 @override State<TaskPerformance> createState()=>_TaskPerformanceState();
}
class _TaskPerformanceState extends State<TaskPerformance>{
 Map<String,dynamic> data={};bool loading=true;String? error;
 String group='CIDADE';
 @override void initState(){super.initState();load();}
 Future<void> load()async{
 setState((){loading=true;error=null;});
 try{final query=Uri(queryParameters:{'inicio':isoDate(widget.start),'fim':isoDate(widget.end),if(widget.city!=null)'cidade_id':widget.city!,if(widget.responsible!=null)'responsavel_id':widget.responsible!}).query;
 final r=await widget.request('/acompanhamento/tarefas/desempenho?$query','GET',null);if(mounted)setState(()=>data=r);}
 catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>loading=false);}
 }
 String pct(dynamic x)=>x==null?'—':'$x%';
 double ratio(dynamic x)=>(double.tryParse(x.toString())??0).clamp(0,100).toDouble()/100;
 Widget line(Map r,String key,String label)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text('$label: ${pct(r[key])}'),LinearProgressIndicator(value:ratio(r[key])),
 ]);
 @override Widget build(BuildContext context){
 final total=data['resumo'] is Map?data['resumo'] as Map:{};
 final rows=studyRows(data[group=='CIDADE'?'cidades':'responsaveis']);
 return AlertDialog(title:const Text('Desempenho de tarefas'),content:SizedBox(width:580,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text('Vencimentos: ${isoDate(widget.start)} a ${isoDate(widget.end)}'),
 const Text('Considera o prazo da tarefa e a situação atual; canceladas são excluídas. A taxa de prazo utiliza somente tarefas concluídas. Os filtros de cidade e responsável são aplicados; congregação e pastor não se aplicam a tarefas.'),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 if(!loading&&error==null)...[
 Wrap(spacing:12,runSpacing:12,children:[for(final e in {'total':'Total','concluidas':'Concluídas','atrasadas':'Atrasadas','no_prazo':'No prazo','pendentes':'Pendentes','andamento':'Em andamento'}.entries)SizedBox(width:120,child:Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[Text('${total[e.key]??0}',style:Theme.of(context).textTheme.headlineSmall),Text(e.value)]))))]),
 const SizedBox(height:10),line(total,'taxa_conclusao','Conclusão'),const SizedBox(height:8),line(total,'taxa_prazo','Cumprimento de prazo'),
 Wrap(spacing:8,children:[for(final e in {'CIDADE':'Por cidade','RESPONSAVEL':'Por responsável'}.entries)ChoiceChip(label:Text(e.value),selected:group==e.key,onSelected:(_)=>setState(()=>group=e.key))]),
 if(rows.isEmpty)const Text('Nenhuma tarefa no período.'),
 for(final r in rows)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text((group=='CIDADE'?r['cidade']:r['responsavel']).toString(),style:Theme.of(context).textTheme.titleMedium),
 if(group=='RESPONSAVEL')Text(r['cidade'].toString()),
 Text("${r['concluidas']}/${r['total']} concluídas · ${r['atrasadas']} atrasadas"),
 line(r,'taxa_conclusao','Conclusão'),const SizedBox(height:6),line(r,'taxa_prazo','Prazo'),
 ]))),
 ],
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
