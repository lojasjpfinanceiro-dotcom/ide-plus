import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows,isoDate;

class TerritoryPanel extends StatefulWidget{
 const TerritoryPanel({super.key,required this.request,required this.start,required this.end,this.city});
 final UserRequest request;final DateTime start,end;final String? city;
 @override State<TerritoryPanel> createState()=>_TerritoryPanelState();
}
class _TerritoryPanelState extends State<TerritoryPanel>{
 Map<String,dynamic> data={};bool loading=true;String? error,selected;
 String metric='campanhas';
 @override void initState(){super.initState();load();}
 Future<void> load()async{
 setState((){loading=true;error=null;});
 try{final q=Uri(queryParameters:{'inicio':isoDate(widget.start),'fim':isoDate(widget.end),if(widget.city!=null)'cidade_id':widget.city!}).query;
 final r=await widget.request('/campanhas/territorio?$q','GET',null);if(mounted)setState(()=>data=r);}
 catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>loading=false);}
 }
 int n(dynamic v)=>int.tryParse(v.toString())??0;
 @override Widget build(BuildContext context){
 final cities=studyRows(data['cidades']);
 final sorted=[...cities]..sort((a,b)=>n(b[metric]).compareTo(n(a[metric])));
 final maximum=sorted.isEmpty?0:n(sorted.first[metric]);
 final neighborhoods=studyRows(data['bairros']).where((r)=>selected==null||userId(r['cidade_id'])==selected);
 return AlertDialog(title:const Text('Visão territorial'),content:SizedBox(width:630,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text('Campanhas e conversões: ${isoDate(widget.start)} a ${isoDate(widget.end)}. Demais indicadores: situação atual.'),
 const Text('Cidades cadastradas na estrutura. Não representa cobertura populacional nem localização de pessoas.'),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 if(!loading&&error==null)...[
 Wrap(spacing:6,runSpacing:6,children:[for(final e in {'campanhas':'Campanhas','congregacoes':'Congregações','conversoes':'Conversões','sem_responsavel':'Sem responsável','atrasadas':'Ações atrasadas'}.entries)ChoiceChip(label:Text(e.value),selected:metric==e.key,onSelected:(_)=>setState(()=>metric=e.key))]),
 if(cities.isEmpty)const Text('Nenhuma cidade cadastrada neste escopo.'),
 for(final c in sorted)Card(child:InkWell(onTap:()=>setState(()=>selected=selected==userId(c['id'])?null:userId(c['id'])),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Row(children:[Expanded(child:Text("${c['nome']} · ${c['estado']}",style:Theme.of(context).textTheme.titleMedium)),Text('${c[metric]}')]),
 const SizedBox(height:6),LinearProgressIndicator(value:maximum==0?0:n(c[metric])/maximum),
 Text("${c['congregacoes']} congregações · ${c['campanhas']} campanhas · ${c['conversoes']} conversões"),
 Text("${c['sem_responsavel']} sem responsável ativo · ${c['atrasadas']} ações atrasadas"),
 if(n(c['campanhas'])==0)const Text('Sem campanha registrada no período',style:TextStyle(fontWeight:FontWeight.w600)),
 ])))),
 const SizedBox(height:12),
 Row(children:[const Expanded(child:Text('Bairros cadastrados')),if(selected!=null)TextButton(onPressed:()=>setState(()=>selected=null),child:const Text('Todos'))]),
 const Text('Somente grupos com cinco ou mais cadastros. Até 500 grupos; sem endereços individuais.'),
 for(final r in neighborhoods)ListTile(title:Text(r['bairro'].toString()),subtitle:Text("${r['cidade']} · ${r['conversoes']} conversões no período"),trailing:Text('${r['pessoas']}')),
 if(neighborhoods.isEmpty)const Text('Nenhum grupo de bairros disponível.'),
 ],
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
