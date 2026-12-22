import 'package:flutter/material.dart';
import 'users.dart';

class AvisosDialog extends StatefulWidget {
  const AvisosDialog({super.key,required this.request});
  final UserRequest request;
  @override
  State<AvisosDialog> createState()=>_AvisosDialogState();
}
class _AvisosDialogState extends State<AvisosDialog>{
  Map<String,dynamic>? data;
  String? error;
  bool loading=true;
  int count(String key)=>int.tryParse(data?[key]?.toString()??'')??0;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('/acompanhamento/avisos','GET',null);if(mounted){setState(()=>data=r);}}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Widget aviso(String key,String title,String description,String target,IconData icon,{bool urgent=false}){
    final n=count(key);
    return Card(child:ListTile(
      contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
      leading:Icon(icon,color:urgent&&n>0?Theme.of(context).colorScheme.error:null),
      title:Text(title),
      subtitle:Text(description),
      trailing:Text(n.toString(),style:Theme.of(context).textTheme.titleLarge),
      onTap:loading||error!=null?null:()=>Navigator.pop(context,target),
    ));
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Central de avisos'),content:SizedBox(width:530,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
    const Text('Pendências e compromissos calculados com os registros atuais da sua área de acesso.'),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading&&error==null&&data!=null)...[
      const SizedBox(height:12),
      Text('Hoje',style:Theme.of(context).textTheme.titleMedium),
      aviso('acoes_hoje','Acompanhamentos de hoje','Contatos, visitas e ações previstas para hoje.','HOJE',Icons.today_outlined),
      aviso('aulas_hoje','Aulas de hoje','Aulas programadas que ainda não foram confirmadas.','AGENDA_HOJE_AULA',Icons.menu_book_outlined),
      aviso('campanhas_hoje','Campanhas de hoje','Campanhas planejadas ou em andamento nesta data.','AGENDA_HOJE_CAMPANHA',Icons.campaign_outlined),
      const SizedBox(height:8),
      Text('Precisam de atenção',style:Theme.of(context).textTheme.titleMedium),
      aviso('atrasados','Acompanhamentos atrasados','Ações vencidas ou primeiro contato fora do prazo.','ATRASADOS',Icons.warning_amber_outlined,urgent:true),
      aviso('sem_responsavel','Sem responsável ativo','Pessoas sem responsável ou com responsável inativo.','SEM_RESPONSAVEL',Icons.person_search_outlined),
      aviso('primeiro_contato','Aguardando primeiro contato','Pessoas ainda sem contato, visita ou aula registrada.','PRIMEIRO_CONTATO',Icons.contact_phone_outlined),
      aviso('aulas_atrasadas','Aulas sem confirmação','Aulas de datas anteriores ainda não confirmadas.','TURMAS',Icons.event_busy_outlined,urgent:true),
      const SizedBox(height:8),
      aviso('aulas_proximas','Aulas dos próximos 7 dias','Aulas futuras já agendadas.','TURMAS',Icons.date_range_outlined),
      const Padding(padding:EdgeInsets.only(top:8),child:Text('Uma pessoa pode aparecer em mais de uma categoria. Os números não devem ser somados como pessoas únicas.')),
    ],
  ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}
