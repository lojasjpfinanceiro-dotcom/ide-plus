import 'package:flutter/material.dart';
import 'users.dart';

class AvisosDialog extends StatefulWidget {
  const AvisosDialog({super.key,required this.request,this.level=0,this.delegated=false,this.updates,this.inbox,this.onRead});
  final Widget? inbox;
  final VoidCallback? onRead;
  final ValueNotifier<List<Map<String,dynamic>>>? updates;
  final int level;
  final bool delegated;
  final UserRequest request;
  @override
  State<AvisosDialog> createState()=>_AvisosDialogState();
}
class _AvisosDialogState extends State<AvisosDialog>{
  Map<String,dynamic>? data;
  String? error;
  bool loading=true,onlyUnread=true,reading=false;
  List<Map<String,dynamic>> requests=[];
  String? requestError;
  bool requestBusy=false,requestLoading=false,history=false;
  bool pending(Map<String,dynamic> r)=>widget.level==1?r['situacao']=='PENDENTE':(['PENDENTE','AUTORIZADA'].contains(r['situacao'])||(r['situacao']=='RECUSADA'&&r['ciente_em']==null));
  Future<void> mark(Map<String,dynamic> r,String action)async{
    if(requestBusy)return;
    if(action=='DESISTIR'){final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Desistir da limpeza?'),content:const Text('A solicitação e sua autorização serão encerradas. Nenhum dado será apagado.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Voltar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Desistir'))]));if(!mounted||ok!=true)return;}
    setState(()=>requestBusy=true);
    try{await widget.request('/config/limpeza/solicitacoes/${r['id']}/acao','POST',{'acao':action});await loadRequests();}catch(e){if(mounted)setState(()=>requestError=e.toString());}finally{if(mounted)setState(()=>requestBusy=false);}
  }
  bool get canReview=>[1,2].contains(widget.level);
  Future<void> loadRequests()async{
    if(!canReview||requestLoading)return;
    setState((){requestError=null;requestLoading=true;});
    try{final r=await widget.request('/config/limpeza/solicitacoes','GET',null);if(mounted)setState(()=>requests=(r['solicitacoes'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList());}catch(e){if(mounted)setState(()=>requestError=e.toString());}finally{if(mounted)setState(()=>requestLoading=false);}
  }
  Future<void> decide(Map<String,dynamic> r,String decision)async{
    if(requestBusy)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(decision=='AUTORIZADA'?'Autorizar limpeza geral?':'Recusar solicitação?'),content:Text('Cidade: ${r['cidade']}. Nenhum dado será apagado por esta decisão.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
    if(!mounted||ok!=true)return;
    setState(()=>requestBusy=true);
    try{await widget.request('/config/limpeza/solicitacoes/${r['id']}','PUT',{'decisao':decision});await loadRequests();}catch(e){if(mounted)setState(()=>requestError=e.toString());}finally{if(mounted)setState(()=>requestBusy=false);}
  }
  Future<void> openRefusal(Map<String,dynamic> r)async{
    final dialog=showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Solicitação de limpeza recusada'),content:Text('${r['cidade']}\n\n${r['motivo']}'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
    if(!widget.delegated&&widget.level==2&&r['ciente_em']==null){await mark(r,'CIENTE');if(mounted)widget.onRead?.call();}
    await dialog;
  }
  Widget requestCard(Map<String,dynamic> r)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text('Limpeza geral · ${r['cidade']}',style:const TextStyle(fontWeight:FontWeight.bold)),Text('${r['pastor']} · ${r['situacao']}'),Text(r['motivo'].toString()),
    if(r['contagem'] is Map)ExpansionTile(tilePadding:EdgeInsets.zero,onExpansionChanged:(open){if(open&&!widget.delegated&&widget.level==1&&r['situacao']=='PENDENTE'&&r['visualizado_em']==null)mark(r,'VISUALIZAR');},title:Text(widget.level==1&&r['situacao']=='PENDENTE'&&r['visualizado_em']==null?'Registros previstos · Nova':'Registros previstos'),children:[for(final e in (r['contagem'] as Map).entries)Text('${e.key}: ${e.value}')]),
    if(!widget.delegated&&widget.level==1&&r['situacao']=='PENDENTE')Wrap(spacing:8,children:[OutlinedButton(onPressed:requestBusy?null:()=>decide(r,'RECUSADA'),child:const Text('Recusar')),FilledButton(onPressed:requestBusy?null:()=>decide(r,'AUTORIZADA'),child:const Text('Autorizar'))]),
    if(!widget.delegated&&widget.level==2&&r['situacao']=='AUTORIZADA')FilledButton(onPressed:requestBusy?null:()=>Navigator.pop(context,'LIMPEZA'),child:const Text('Prosseguir com a limpeza')),
    if(!widget.delegated&&widget.level==2&&['PENDENTE','AUTORIZADA'].contains(r['situacao']))TextButton(onPressed:requestBusy?null:()=>mark(r,'DESISTIR'),child:const Text('Desistir da limpeza')),
    if(widget.level==2&&r['situacao']=='RECUSADA')TextButton(onPressed:requestBusy?null:()=>openRefusal(r),child:Text(r['ciente_em']==null?'Ver decisão':'Consultar decisão')),
  ])));
  int count(String key)=>int.tryParse(data?[key]?.toString()??'')??0;
  @override
  void initState(){super.initState();if(widget.level==5)return;widget.updates?.addListener(syncRequests);load();loadRequests();}
  void syncRequests(){if(mounted&&canReview)setState(()=>requests=widget.updates!.value);}
  @override
  void dispose(){widget.updates?.removeListener(syncRequests);super.dispose();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('/acompanhamento/avisos','GET',null);if(mounted){setState(()=>data=r);}}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Map<String,dynamic>? notice(String key){
    final rows=data?['avisos'];
    if(rows is List){
      for(final row in rows.whereType<Map>()){
        if(row['categoria']==key)return Map<String,dynamic>.from(row);
      }
    }
    return null;
  }
  bool requiresAction(String key)=>notice(key)?['exige_acao']!=false;
  Future<void> markInformational()async{
    if(reading)return;
    final rows=(data?['avisos'] as List? ?? []).whereType<Map>().where((r)=>r['exige_acao']==false&&r['lido_em']==null&&r['chave']!=null).toList();
    if(rows.isEmpty)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Marcar avisos informativos como lidos?'),content:Text('Confirme se já leu os ${rows.length} avisos informativos exibidos. Nenhuma pendência de trabalho será encerrada.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
    if(!mounted||ok!=true)return;
    setState(()=>reading=true);
    try{
      for(final r in rows){await widget.request('/acompanhamento/avisos/ler','PUT',{'chave':r['chave']});}
      if(mounted){widget.onRead?.call();await load();}
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>reading=false);}
  }
  Future<void> openNotice(String key,String target)async{
    if(reading)return;
    final item=notice(key);
    if(!requiresAction(key)&&item!=null&&item['lido_em']==null&&item['chave']!=null){
      setState(()=>reading=true);
      try{
        await widget.request('/acompanhamento/avisos/ler','PUT',{'chave':item['chave']});
        if(mounted)widget.onRead?.call();
      }catch(e){
        if(mounted){setState(()=>error=e.toString());}
        return;
      }finally{if(mounted)setState(()=>reading=false);}
    }
    if(mounted)Navigator.pop(context,target);
  }
  Widget aviso(String key,String title,String description,String target,IconData icon,{bool urgent=false}){
    final n=count(key);
    final action=requiresAction(key);
    final read=!action&&notice(key)?['lido_em']!=null;
    if(n==0||(onlyUnread&&read))return const SizedBox.shrink();
    return Card(child:ListTile(
      contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
      leading:Icon(icon,color:urgent&&n>0?Theme.of(context).colorScheme.error:null),
      title:Text(title),
      subtitle:Text(action?'$description · A resolver':read?'$description · Lido':'$description · Informativo'),
      trailing:read?const Icon(Icons.check_circle_outline,color:Colors.green):Text(n.toString(),style:Theme.of(context).textTheme.titleLarge),
      onTap:loading||reading||error!=null?null:()=>openNotice(key,target),
    ));
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Central de avisos'),content:SizedBox(width:530,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
    if(widget.inbox!=null)widget.inbox!,
    if(widget.level!=5)...[
    const Text('Pendências reais permanecem até serem resolvidas. Avisos informativos saem do sino após a leitura.'),
    if(canReview)...[const SizedBox(height:10),if(widget.delegated)const Text('Autorizações reais disponíveis para consulta; a limpeza de dados continua protegida.'),Text('Autorizações de limpeza',style:Theme.of(context).textTheme.titleMedium),if(requestLoading)const LinearProgressIndicator(),if(requestError!=null)...[Text(requestError!,style:TextStyle(color:Theme.of(context).colorScheme.error)),TextButton(onPressed:loadRequests,child:const Text('Recarregar autorizações'))],Row(children:[ChoiceChip(label:const Text('Pendentes'),selected:!history,onSelected:(_)=>setState(()=>history=false)),const SizedBox(width:8),ChoiceChip(label:const Text('Histórico'),selected:history,onSelected:(_)=>setState(()=>history=true))]),if(!requestLoading&&requestError==null&&!requests.any((r)=>pending(r)!=history))Text(history?'Nenhum histórico.':'Nenhuma pendência de limpeza.'),for(final r in requests.where((r)=>pending(r)!=history))requestCard(r)],
    if(canReview)Card(child:ListTile(leading:const Icon(Icons.church_outlined),title:const Text('Autorizações de congregações'),subtitle:const Text('Consultar solicitações, decisões e histórico'),onTap:()=>Navigator.pop(context,'CONGREGACOES'))),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading&&error==null&&data!=null)...[
      const SizedBox(height:12),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Pendências e não lidos'),subtitle:const Text('Desative para incluir os informativos já lidos.'),value:onlyUnread,onChanged:reading?null:(v)=>setState(()=>onlyUnread=v)),
      if(count('pendencias')==0&&count('nao_lidos')==0)const Text('Nenhuma pendência ou informação não lida.'),
      if(count('nao_lidos')>0)TextButton.icon(onPressed:reading?null:markInformational,icon:const Icon(Icons.done_all),label:const Text('Já li os informativos exibidos')),
      Text('Pendências de trabalho: ${count('pendencias')}',style:Theme.of(context).textTheme.titleMedium),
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
    ],
  ]))),actions:[if(widget.level!=5)TextButton(onPressed:loading||requestBusy?null:(){load();loadRequests();},child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}
