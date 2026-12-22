import 'package:flutter/material.dart';
import 'users.dart';
import 'goals.dart';
import 'study.dart' show studyDate;

class PastoralPanel extends StatefulWidget{
 const PastoralPanel({super.key,required this.request,required this.read,required this.profile,required this.onOpen});
 final UserRequest request;final UserList read;final Map<String,dynamic> profile;final ValueChanged<String> onOpen;
 @override State<PastoralPanel> createState()=>_PastoralPanelState();
}
class _PastoralPanelState extends State<PastoralPanel>{
 Map<String,dynamic> data={};List<Map<String,dynamic>> cities=[];String? city,error;bool loading=true;int seq=0;
 @override void initState(){super.initState();load();if(userLevel(widget.profile['nivel'])==1){loadCities();}}
 Future<void> loadCities()async{
 try{final r=await widget.read('/estrutura/cidades');if(mounted)setState(()=>cities=r);}
 catch(_){if(mounted)setState(()=>cities=[]);}
 }
 Future<void> load()async{
 final n=++seq;setState((){loading=true;error=null;data={};});
 try{final r=await widget.request('/painel/estrategico${city==null?'':'?cidade_id=$city'}','GET',null);if(mounted&&n==seq)setState(()=>data=r);}
 catch(e){if(mounted&&n==seq)setState(()=>error=e.toString());}
 finally{if(mounted&&n==seq)setState(()=>loading=false);}
 }
 Map section(String k)=>data[k] is Map?data[k] as Map:{};
 Widget metrics(Map values,Map<String,String> labels,String target)=>Wrap(spacing:8,runSpacing:8,children:[
 for(final e in labels.entries)SizedBox(width:140,child:Card(child:InkWell(onTap:()=>widget.onOpen(target),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
 Text('${values[e.key]??0}',style:Theme.of(context).textTheme.headlineSmall),Text(e.value),
 ]))))),
 ]);
 Widget heading(String s)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(s,style:Theme.of(context).textTheme.titleLarge));
 @override Widget build(BuildContext context){
 final p=section('pessoas'),t=section('tarefas'),f=section('formacao');
 final done=num.tryParse(t['concluidas_mes'].toString())??0,onTime=num.tryParse(t['concluidas_no_prazo'].toString())??0;
 return AlertDialog(title:const Text('Painel estratégico pastoral'),content:SizedBox(width:650,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 if(cities.isNotEmpty)DropdownButtonFormField<String>(key:ValueKey(city),initialValue:city??'',isExpanded:true,decoration:const InputDecoration(labelText:'Cidade'),items:[const DropdownMenuItem(value:'',child:Text('Todas as cidades')),for(final c in cities)DropdownMenuItem(value:userId(c['id']),child:Text(c['nome'].toString(),overflow:TextOverflow.ellipsis))],onChanged:loading?null:(v){setState(()=>city=userId(v));load();}),
 OutlinedButton.icon(onPressed:()=>showDialog<void>(context:context,builder:(_)=>GoalsDialog(request:widget.request,city:city)),icon:const Icon(Icons.flag_outlined),label:const Text('Metas estratégicas')),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 if(!loading&&error==null)...[
 Text('Mês atual: ${studyDate(data['inicio'])} a ${studyDate(data['hoje'])}'),
 heading('Crescimento no mês'),metrics(p,{'conversoes_mes':'Conversões','batismos_mes':'Batismos','afastamentos_mes':'Afastamentos'},'RELATORIOS'),
 heading('Situação atual'),metrics(p,{'convertidos':'Pessoas cadastradas','discipulados_ativos':'Discipulados ou batizados não afastados','batizados_ativos':'Batizados não afastados','afastados':'Afastados'},'RELATORIOS'),
 heading('Formação'),metrics(f,{'turmas_ativas':'Turmas ativas','alunos_ativos':'Alunos ativos','matriculas_concluidas_mes':'Matrículas concluídas no mês'},'DISCIPULADO'),
 heading('Atividades no mês'),metrics({...section('atividades'),...section('contatos')},{'visitas':'Visitas','contatos':'Contatos','aulas':'Aulas individuais'},'RELATORIOS'),
 heading('Atenção pastoral'),metrics(p,{'sem_responsavel':'Sem responsável ativo','acoes_atrasadas':'Ações atrasadas','sem_agendamento':'Sem agendamento'},'AVISOS'),
 heading('Tarefas'),metrics(t,{'atrasadas':'Atrasadas','hoje':'Vencem hoje','concluidas_mes':'Concluídas no mês','concluidas_no_prazo':'Concluídas no prazo'},'TAREFAS'),
 Text(done==0?'Cumprimento de prazo: sem conclusões no mês':'Cumprimento de prazo: ${(100*onTime/done).toStringAsFixed(1)}%'),
 if(done>0)LinearProgressIndicator(value:(onTime/done).clamp(0.0,1.0).toDouble()),
 const Text('Os indicadores de atenção podem se sobrepor. Ao abrir um módulo, selecione novamente os filtros desejados.'),
 ],
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
