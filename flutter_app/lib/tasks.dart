import 'package:flutter/material.dart';
import 'geo_fields.dart';
import 'quick_create.dart';
import 'users.dart';
import 'study.dart' show studyRows,studyDate,isoDate;

class TasksDialog extends StatefulWidget{
 const TasksDialog({super.key,required this.request,required this.read,required this.profile});
 final UserRequest request;final UserList read;final Map<String,dynamic> profile;
 @override State<TasksDialog> createState()=>_TasksDialogState();
}
class _TasksDialogState extends State<TasksDialog>{
 Map<String,dynamic> data={};bool loading=true;String? error;String filter='TODOS';
 @override void initState(){super.initState();load();}
 Future<void> load()async{
 setState((){loading=true;error=null;});
 try{final r=await widget.request('/acompanhamento/tarefas','GET',null);if(mounted)setState(()=>data=r);}
 catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>loading=false);}
 }
 Future<void> create()async{
 await showDialog<bool>(context:context,builder:(_)=>TaskForm(request:widget.request,read:widget.read,profile:widget.profile));if(mounted)await load();
 }
 @override Widget build(BuildContext context){
 final rows=studyRows(data['tarefas']);final summary=data['resumo'] is Map?data['resumo'] as Map:{};
 return AlertDialog(title:const Text('Tarefas e responsabilidades'),content:SizedBox(width:570,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 Wrap(spacing:6,runSpacing:6,children:[for(final e in {'TODOS':'Todas','PENDENTE':'Pendentes (${summary['pendentes']??0})','ANDAMENTO':'Em andamento (${summary['andamento']??0})','ATRASADA':'Atrasadas (${summary['atrasadas']??0})','CONCLUIDA':'Concluídas (${summary['concluidas']??0})'}.entries)ChoiceChip(label:Text(e.value),selected:filter==e.key,onSelected:(_)=>setState(()=>filter=e.key))]),
 if(data['pode_gerenciar']==true)FilledButton.icon(onPressed:loading?null:create,icon:const Icon(Icons.add),label:const Text('Delegar tarefa')),
 if(!loading&&rows.isEmpty)const Text('Nenhuma tarefa cadastrada.'),
 for(final r in rows.where((r)=>filter=='TODOS'||(filter=='ATRASADA'?r['atrasada']==true:r['status']==filter&&r['atrasada']!=true)))Card(child:ListTile(title:Text(r['titulo'].toString()),subtitle:Text("${r['responsavel']??'Sem responsável'} · ${studyDate(r['prazo'])} · ${r['prioridade']} · ${r['atrasada']==true?'ATRASADA':r['status']}"),leading:Icon(r['atrasada']==true?Icons.warning_amber:Icons.task_alt),onTap:()async{await showDialog<void>(context:context,builder:(_)=>TaskDetail(request:widget.request,id:r['id'].toString()));if(mounted)await load();})),
 const Text('Lista de até 500 tarefas; indicadores abrangem todo o seu escopo.'),
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
class TaskForm extends StatefulWidget{
 const TaskForm({super.key,required this.request,required this.read,required this.profile});
 final UserRequest request;final UserList read;final Map<String,dynamic> profile;
 @override State<TaskForm> createState()=>_TaskFormState();
}
class _TaskFormState extends State<TaskForm>{
 final title=TextEditingController(),description=TextEditingController();
 DateTime due=DateTime.now();String? city,responsible,error;String priority='NORMAL';
 List<Map<String,dynamic>> cities=[],people=[];bool busy=false,loading=true;int seq=0;
 @override void initState(){super.initState();city=userId(widget.profile['cidade_id']);init();}
 @override void dispose(){title.dispose();description.dispose();super.dispose();}
 Future<void> init()async{
 try{{final r=await widget.read('/estrutura/cidades');if(mounted)setState(()=>cities=r);}if(city!=null){await options();}else if(mounted){setState(()=>loading=false);}}
 catch(e){if(mounted)setState((){error=e.toString();loading=false;});}
 }
 Future<void> options()async{
 final n=++seq;setState((){loading=true;error=null;people=[];responsible=null;});
 try{final r=await widget.request('/acompanhamento/agenda/opcoes?cidade_id=$city','GET',null);if(mounted&&n==seq)setState(()=>people=studyRows(r['responsaveis']));}
 catch(e){if(mounted&&n==seq)setState(()=>error=e.toString());}
 finally{if(mounted&&n==seq)setState(()=>loading=false);}
 }
 Future<void> addLinked(bool isCity)async{
 if(loading||busy)return;
 setState(()=>loading=true);
 try{
 final id=isCity?await quickStructure(context,widget.read,widget.request,widget.profile,'cidade'):await quickUser(context,widget.read,widget.request,widget.profile,city:city,preferredLevel:4);
 if(!mounted||id==null)return;
 if(isCity){final r=await widget.read('/estrutura/cidades');if(!mounted)return;setState((){cities=r;city=id;});}
 await options();
 if(mounted&&!isCity){setState(()=>responsible=people.any((r)=>userId(r['id'])==id)?id:null);}
 }catch(e){if(mounted){setState(()=>error=e.toString());}}
 finally{if(mounted){setState(()=>loading=false);}}
 }
 Future<void> save()async{
 if(busy||loading||city==null||responsible==null||title.text.trim().isEmpty)return;
 setState((){busy=true;error=null;});
 try{await widget.request('/acompanhamento/tarefas','POST',{'cidade_id':city,'responsavel_id':responsible,'titulo':title.text.trim(),'descricao':description.text.trim(),'prazo':isoDate(due),'prioridade':priority});if(mounted)Navigator.pop(context,true);}
 catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
 }
 Widget select(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?> change)=>DropdownButtonFormField<String>(key:ValueKey('$label-$value'),initialValue:rows.any((r)=>userId(r['id'])==value)?value:null,isExpanded:true,decoration:InputDecoration(labelText:label),items:[for(final r in rows)DropdownMenuItem(value:userId(r['id']),child:Text(r['nome'].toString(),overflow:TextOverflow.ellipsis))],onChanged:busy?null:change);
 @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Delegar tarefa'),content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
 CityFields(cities:cities,value:city,onChanged:userLevel(widget.profile['nivel'])==1&&!busy&&!loading?(v){setState((){city=v;responsible=null;people=[];});if(v!=null){options();}}:null),
 if(loading)const LinearProgressIndicator(),
 if(userLevel(widget.profile['nivel'])==1)quickButton('Cadastrar cidade',busy||loading?null:()=>addLinked(true)),
 select('Responsável',responsible,people,(v)=>setState(()=>responsible=v)),
 if(canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar responsável',busy||loading||city==null?null:()=>addLinked(false)),
 TextField(controller:title,enabled:!busy,maxLength:160,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Título')),
 TextField(controller:description,enabled:!busy,maxLength:4000,maxLines:3,decoration:const InputDecoration(labelText:'Descrição')),
 TextButton.icon(onPressed:busy?null:()async{final d=await showDatePicker(context:context,initialDate:due,firstDate:DateTime(2000),lastDate:DateTime(2100));if(mounted&&d!=null)setState(()=>due=d);},icon:const Icon(Icons.calendar_today),label:Text('Prazo: ${isoDate(due)}')),
 DropdownButtonFormField<String>(initialValue:priority,decoration:const InputDecoration(labelText:'Prioridade'),items:[for(final p in ['BAIXA','NORMAL','ALTA'])DropdownMenuItem(value:p,child:Text(p))],onChanged:busy?null:(v)=>setState(()=>priority=v!)),
 if(error!=null)Text(error!),
 ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy||loading||city==null||responsible==null||title.text.trim().isEmpty?null:save,child:const Text('Delegar'))]));
}
class TaskDetail extends StatefulWidget{
 const TaskDetail({super.key,required this.request,required this.id});final UserRequest request;final String id;
 @override State<TaskDetail> createState()=>_TaskDetailState();
}
class _TaskDetailState extends State<TaskDetail>{
 Map<String,dynamic> data={};bool busy=true;String? error;final note=TextEditingController();
 @override void initState(){super.initState();load();}
 @override void dispose(){note.dispose();super.dispose();}
 Future<void> load()async{
 setState(()=>busy=true);
 try{final r=await widget.request('/acompanhamento/tarefas/${widget.id}','GET',null);if(mounted)setState((){data=r;error=null;});}
 catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> change(String status)async{
 setState(()=>busy=true);
 try{await widget.request('/acompanhamento/tarefas/${widget.id}/status','PUT',{'status':status,'observacao':note.text});note.clear();if(mounted)await load();}
 catch(e){if(mounted)setState((){error=e.toString();busy=false;});}
 }
 @override Widget build(BuildContext context){
 final r=data['tarefa'] is Map?data['tarefa'] as Map:{};final can=data['pode_gerenciar']==true||data['pode_executar']==true;
 return AlertDialog(title:Text(r['titulo']?.toString()??'Tarefa'),content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
 if(r.isNotEmpty)...[Text("${r['status']} · Prazo: ${studyDate(r['prazo'])}"),Text(r['descricao']?.toString()??''),
 if(can&&['PENDENTE','ANDAMENTO'].contains(r['status']))...[
 TextField(controller:note,enabled:!busy,maxLength:4000,decoration:const InputDecoration(labelText:'Observação da execução')),
 FilledButton(onPressed:busy?null:()=>change(r['status']=='PENDENTE'?'ANDAMENTO':'CONCLUIDA'),child:Text(r['status']=='PENDENTE'?'Iniciar':'Concluir')),
 if(data['pode_gerenciar']==true)TextButton(onPressed:busy?null:()=>change('CANCELADA'),child:const Text('Cancelar tarefa')),
 ],
 const Text('Histórico'),for(final h in studyRows(data['historico']))ListTile(title:Text(h['status'].toString()),subtitle:Text([h['autor'],studyDate(h['criado_em']),h['observacao']].where((v)=>v!=null).join(' · ')))],
 ]))),actions:[TextButton(onPressed:busy?null:load,child:const Text('Atualizar')),TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
