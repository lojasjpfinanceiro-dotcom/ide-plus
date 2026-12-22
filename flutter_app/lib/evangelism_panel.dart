import 'package:flutter/material.dart';
import 'users.dart';
import 'territory_panel.dart';
import 'study.dart' show studyRows,isoDate;

class EvangelismPanel extends StatefulWidget{
 const EvangelismPanel({super.key,required this.request,required this.profile,required this.onCampaign});
 final UserRequest request;final Map<String,dynamic> profile;final ValueChanged<Map<String,dynamic>> onCampaign;
 @override State<EvangelismPanel> createState()=>_EvangelismPanelState();
}
class _EvangelismPanelState extends State<EvangelismPanel>{
 Map<String,dynamic> data={};List<Map<String,dynamic>> cities=[],congs=[];
 String? city,cong,error,optionsError;bool loading=true,optionsLoading=false;int seq=0,optSeq=0;
 late DateTime start,end;String group='CAMPANHAS';
 @override void initState(){super.initState();end=DateUtils.dateOnly(DateTime.now());start=DateTime(end.year,end.month);if(userLevel(widget.profile['nivel'])!=1){city=userId(widget.profile['cidade_id']);}load();options();}
 Future<void> options()async{
 final n=++optSeq;setState((){optionsLoading=true;optionsError=null;});
 try{final q=Uri(queryParameters:{if(city!=null)'cidade_id':city!}).query;
 final r=await widget.request('/campanhas/opcoes?$q','GET',null);
 if(mounted&&n==optSeq)setState((){cities=studyRows(r['cidades']);congs=city==null?[]:studyRows(r['congregacoes']);});}
 catch(e){if(mounted&&n==optSeq)setState(()=>optionsError=e.toString());}
 finally{if(mounted&&n==optSeq)setState(()=>optionsLoading=false);}
 }
 Future<void> load()async{
 final n=++seq;setState((){loading=true;error=null;data={};});
 try{final q=Uri(queryParameters:{'inicio':isoDate(start),'fim':isoDate(end),if(city!=null)'cidade_id':city!,if(cong!=null)'congregacao_id':cong!}).query;
 final r=await widget.request('/campanhas/indicadores?$q','GET',null);if(mounted&&n==seq)setState(()=>data=r);}
 catch(e){if(mounted&&n==seq)setState(()=>error=e.toString());}
 finally{if(mounted&&n==seq)setState(()=>loading=false);}
 }
 void preset(int months){setState((){end=DateUtils.dateOnly(DateTime.now());start=DateTime(end.year,end.month-months+1);});load();}
 Widget select(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?> onChange)=>DropdownButtonFormField<String>(key:ValueKey('$label-$value-${rows.length}'),initialValue:rows.any((r)=>userId(r['id'])==value)?value:'',isExpanded:true,decoration:InputDecoration(labelText:label),items:[const DropdownMenuItem(value:'',child:Text('Todas')),for(final r in rows)DropdownMenuItem(value:userId(r['id']),child:Text(r['nome'].toString(),overflow:TextOverflow.ellipsis))],onChanged:loading||optionsLoading?null:(v)=>onChange(userId(v)));
 @override Widget build(BuildContext context){
 final m=data['resumo'] is Map?data['resumo'] as Map:{};
 final total=num.tryParse(m['pessoas_vinculadas'].toString())??0,done=num.tryParse(m['acompanhadas'].toString())??0;
 final rows=studyRows(data[group=='CAMPANHAS'?'por_campanha':group=='BAIRROS'?'bairros':'origens']);
 return AlertDialog(title:const Text('Visão do evangelismo'),content:SizedBox(width:620,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Wrap(spacing:6,children:[for(final e in {1:'Este mês',3:'3 meses',6:'6 meses',12:'12 meses'}.entries)OutlinedButton(onPressed:loading?null:()=>preset(e.key),child:Text(e.value))]),
 Text('Campanhas no período: ${isoDate(start)} a ${isoDate(end)}'),
 if(userLevel(widget.profile['nivel'])<=3)OutlinedButton.icon(onPressed:()=>showDialog<void>(context:context,builder:(_)=>TerritoryPanel(request:widget.request,start:start,end:end,city:city)),icon:const Icon(Icons.map_outlined),label:const Text('Visão territorial')),
 if(cong!=null)const Text('A visão territorial utiliza cidade e período, sem filtro de congregação.'),
 if(userLevel(widget.profile['nivel'])==1&&cities.isNotEmpty)select('Cidade',city,cities,(v){setState((){city=v;cong=null;congs=[];});options();load();}),
 if(city!=null&&congs.isNotEmpty)select('Congregação participante',cong,congs,(v){setState(()=>cong=v);load();}),
 if(optionsError!=null)TextButton(onPressed:options,child:const Text('Recarregar filtros')),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 if(!loading&&error==null)...[
 Wrap(spacing:8,runSpacing:8,children:[for(final e in {'campanhas':'Campanhas','colaboradores':'Colaboradores distintos','pessoas_vinculadas':'Pessoas vinculadas','conversoes_periodo':'Conversões no período','acompanhadas':'Com acompanhamento','sem_acompanhamento':'Sem acompanhamento','sem_responsavel':'Sem responsável ativo','discipulados':'Discipulados','batizados':'Batizados'}.entries)SizedBox(width:125,child:Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[Text('${data[e.key]??m[e.key]??0}',style:Theme.of(context).textTheme.headlineSmall),Text(e.value,textAlign:TextAlign.center)]))))]),
 if(total>0)...[Text('Acompanhamento após vínculo: ${(100*done/total).toStringAsFixed(1)}%'),LinearProgressIndicator(value:(done/total).clamp(0.0,1.0).toDouble())],
 const Text('Pessoas únicas no total. Os vínculos por campanha podem se sobrepor. Conversões são datas cadastradas, não atribuição causal à campanha. Bairros e origens referem-se ao cadastro das pessoas. Acompanhamento considera registros a partir do dia do vínculo.'),
 Wrap(spacing:6,children:[for(final e in {'CAMPANHAS':'Campanhas','BAIRROS':'Bairros','ORIGENS':'Origens'}.entries)ChoiceChip(label:Text(e.value),selected:group==e.key,onSelected:(_)=>setState(()=>group=e.key))]),
 if(rows.isEmpty)const Text('Sem registros nesta seleção.'),
 for(final r in rows)Card(child:ListTile(title:Text((r['nome']??r['bairro']??r['origem']).toString()),subtitle:group=='CAMPANHAS'?Text("${r['cidade']} · ${r['vinculadas']} vinculadas · ${r['acompanhadas']} acompanhadas · ${r['sem_acompanhamento']} sem acompanhamento"):null,trailing:group=='CAMPANHAS'?const Icon(Icons.chevron_right):Text('${r['pessoas']}'),onTap:group=='CAMPANHAS'?()=>widget.onCampaign(r):null)),
 ],
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
