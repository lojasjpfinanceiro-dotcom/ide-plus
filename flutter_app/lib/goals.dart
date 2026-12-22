import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows,studyDate,isoDate;

const goalLabels={'CONVERSOES':'Conversões','BATISMOS':'Batismos','DISCIPULADO_CONCLUIDO':'Pessoas com discipulado concluído','VISITAS':'Visitas','CONTATOS':'Contatos','TAREFAS_CONCLUIDAS':'Tarefas concluídas','REINTEGRACOES':'Pessoas reintegradas (registros novos)'};
class GoalsDialog extends StatefulWidget{
 const GoalsDialog({super.key,required this.request,required this.city});
 final UserRequest request;final String? city;
 @override State<GoalsDialog> createState()=>_GoalsDialogState();
}
class _GoalsDialogState extends State<GoalsDialog>{
 List<Map<String,dynamic>> rows=[];bool loading=true;String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
 setState((){loading=true;error=null;});
 try{final r=await widget.request('/painel/metas${widget.city==null?'':'?cidade_id=${widget.city}'}','GET',null);if(mounted)setState(()=>rows=studyRows(r['metas']));}
 catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>loading=false);}
 }
 Future<void> edit([Map<String,dynamic>? row])async{
 await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>GoalForm(request:widget.request,city:widget.city,initial:row));
 if(mounted)await load();
 }
 @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Metas estratégicas'),content:SizedBox(width:580,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 const Text('Metas de planejamento, sem cobrança individual. O realizado vem dos registros até hoje. Metas gerais e locais não são somadas.'),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 FilledButton.icon(onPressed:loading?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('Definir meta')),
 if(!loading&&rows.isEmpty&&error==null)const Text('Nenhuma meta cadastrada.'),
 for(final r in rows)Card(child:InkWell(onTap:()=>edit(r),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text(goalLabels[r['indicador']]??'Indicador',style:Theme.of(context).textTheme.titleMedium),
 Text('${studyDate(r['inicio'])} a ${studyDate(r['fim'])}'),
 Text("Realizado: ${r['realizado']} · Meta: ${r['meta']}"),
 LinearProgressIndicator(value:((num.tryParse(r['realizado'].toString())??0)/(num.tryParse(r['meta'].toString())??1).clamp(1,1000000)).clamp(0.0,1.0).toDouble()),
 Text('${(100*(num.tryParse(r['realizado'].toString())??0)/(num.tryParse(r['meta'].toString())??1).clamp(1,1000000)).toStringAsFixed(1)}% alcançado'),
 ])))),
 const Text('Até 200 metas mais recentes.'),
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}
class GoalForm extends StatefulWidget{
 const GoalForm({super.key,required this.request,required this.city,this.initial});
 final UserRequest request;final String? city;final Map<String,dynamic>? initial;
 @override State<GoalForm> createState()=>_GoalFormState();
}
class _GoalFormState extends State<GoalForm>{
 final value=TextEditingController();final form=GlobalKey<FormState>();
 late DateTime start,end;String indicator='CONVERSOES';bool busy=false;String? error;
 @override void initState(){
 super.initState();final r=widget.initial;
 final now=DateTime.now();start=DateTime(now.year,now.month);end=DateTime(now.year,now.month+1,0);
 if(r!=null){start=DateTime.parse(r['inicio'].toString());end=DateTime.parse(r['fim'].toString());indicator=r['indicador'].toString();value.text=r['meta'].toString();}
 }
 @override void dispose(){value.dispose();super.dispose();}
 void preset(int months){final now=DateTime.now();final month=((now.month-1)~/months)*months+1;setState((){start=DateTime(now.year,month);end=DateTime(now.year,month+months,0);});}
 Future<void> save()async{
 if(busy||!(form.currentState?.validate()??false))return;
 setState((){busy=true;error=null;});
 try{await widget.request('/painel/metas','PUT',{'cidade_id':widget.city,'indicador':indicator,'inicio':isoDate(start),'fim':isoDate(end),'meta':int.parse(value.text.trim())});if(mounted)Navigator.pop(context,true);}
 catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
 }
 @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:Text(widget.initial==null?'Definir meta':'Alterar meta'),content:SizedBox(width:480,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 DropdownButtonFormField<String>(initialValue:indicator,isExpanded:true,decoration:const InputDecoration(labelText:'Indicador'),items:[for(final e in goalLabels.entries)DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],onChanged:busy||widget.initial!=null?null:(v)=>setState(()=>indicator=v!)),
 if(widget.initial==null)Wrap(spacing:6,children:[for(final e in {1:'Mensal',3:'Trimestral',6:'Semestral',12:'Anual'}.entries)OutlinedButton(onPressed:busy?null:()=>preset(e.key),child:Text(e.value))]),
 Text('Período: ${isoDate(start)} a ${isoDate(end)}'),
 TextFormField(controller:value,enabled:!busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Quantidade desejada'),validator:(v){final n=int.tryParse(v?.trim()??'');return n==null||n<1||n>1000000?'Informe uma quantidade válida.':null;}),
 if(error!=null)Text(error!),
 ])))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy?null:save,child:const Text('Salvar'))]));
}
