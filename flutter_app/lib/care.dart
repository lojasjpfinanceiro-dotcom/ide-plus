import 'package:flutter/material.dart';
import 'users.dart';
import 'people.dart';
import 'study.dart' show studyRows,studyDate;

class CareDialog extends StatefulWidget{
 const CareDialog({super.key,required this.request});
 final UserRequest request;
 @override State<CareDialog> createState()=>_CareDialogState();
}
class _CareDialogState extends State<CareDialog>{
 Map<String,dynamic> data={};bool loading=true;String? error;String filter='TODOS';
 @override void initState(){super.initState();load();}
 Future<void> load()async{
 setState((){loading=true;error=null;});
 try{final r=await widget.request('/acompanhamento/cuidado','GET',null);if(mounted)setState(()=>data=r);}
 catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>loading=false);}
 }
 Future<void> open(Map<String,dynamic> row)async{
 final id=row['id'].toString();
 await showDialog<bool>(context:context,builder:(_)=>PersonDetail(load:()=>widget.request('/acompanhamento/pessoas/$id','GET',null),action:(kind,body)async{
 await widget.request(kind=='status'?'/pessoas/$id/status':'/acompanhamento/pessoas/$id/$kind',kind=='plano'?'PUT':'POST',body);
 }));
 if(mounted)await load();
 }
 @override Widget build(BuildContext context){
 final rows=studyRows(data['pessoas']);final m=data['resumo'] is Map?data['resumo'] as Map:{};
 final list=rows.where((r)=>filter=='TODOS'||(filter=='SEM_CONTATO'&&r['ultimo_contato']==null)||(filter=='SEM_RESP'&&r['responsavel_ativo']!=true)||(filter=='ATRASADOS'&&r['proxima_acao_data']!=null&&r['proxima_acao_data'].toString().compareTo(r['hoje'].toString())<0)).toList();
 return AlertDialog(title:const Text('Central de cuidado pastoral'),content:SizedBox(width:580,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 const Text('Acompanhe com acolhimento, respeitando a vontade de cada pessoa. Informações restritas à sua área de atuação.'),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 Wrap(spacing:6,runSpacing:6,children:[for(final e in {'TODOS':'Em acompanhamento (${m['afastados']??0})','SEM_CONTATO':'Sem contato desde afastamento (${m['sem_contato']??0})','SEM_RESP':'Sem responsável ativo (${m['sem_responsavel']??0})','ATRASADOS':'Ações atrasadas (${m['atrasados']??0})'}.entries)ChoiceChip(label:Text(e.value),selected:filter==e.key,onSelected:(_)=>setState(()=>filter=e.key))]),
 if(!loading&&list.isEmpty&&error==null)const Text('Nenhum registro nesta seleção.'),
 for(final r in list)Card(child:ListTile(leading:const Icon(Icons.favorite_border),title:Text(r['nome'].toString()),subtitle:Text([
 r['cidade'],r['congregacao'],'Responsável: ${r['responsavel']??'Não definido'}','Afastamento: ${studyDate(r['data_afastamento'])}','Último contato desde afastamento: ${studyDate(r['ultimo_contato'])}',if(r['dias_sem_contato']!=null)'${r['dias_sem_contato']} dias sem contato registrado','Próxima ação: ${r['proxima_acao']??'Não definida'}',if(r['proxima_acao_data']!=null)studyDate(r['proxima_acao_data'])
 ].where((x)=>x!=null).join(' · ')),trailing:const Icon(Icons.chevron_right),onTap:()=>open(r))),
 const Text('Até 500 pessoas na lista; contadores abrangem toda a área autorizada.'),
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
