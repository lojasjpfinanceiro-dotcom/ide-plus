import 'read_notices.dart';
import 'package:flutter/material.dart';

List<Map<String,dynamic>> parseNews(dynamic raw)=>raw is List
  ? raw.whereType<Map>().map((n)=>Map<String,dynamic>.from(n)).toList()
  : [];

class NewsCenter extends StatefulWidget {
  const NewsCenter({super.key,required this.initial,required this.read,required this.acknowledge,required this.onChanged});
  final List<Map<String,dynamic>> initial;
  final Future<List<Map<String,dynamic>>> Function() read;
  final Future<void> Function(String) acknowledge;
  final ValueChanged<List<Map<String,dynamic>>> onChanged;
  @override
  State<NewsCenter> createState()=>_NewsCenterState();
}

class _NewsCenterState extends State<NewsCenter>{
  late List<Map<String,dynamic>> rows;
  bool loading=false,onlyUnread=true;
  String? saving,error;
  @override
  void initState(){super.initState();rows=List.of(widget.initial);refresh();}
  Future<void> refresh() async {
    if(loading||saving!=null)return;
    setState((){loading=true;error=null;});
    try{
      final data=await widget.read();
      if(!mounted)return;
      setState(()=>rows=data);
      widget.onChanged(data);
    }catch(_){if(mounted)setState(()=>error='Não foi possível atualizar as novidades.');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> confirm(Map<String,dynamic> row) async {
    if(loading||saving!=null)return;
    final id=row['id'].toString();
    setState((){saving=id;error=null;});
    try{
      await widget.acknowledge(id);
      if(!mounted)return;
      final data=await widget.read();
      if(!mounted)return;
      setState(()=>rows=data);
      widget.onChanged(data);
    }catch(_){if(mounted)setState(()=>error='Não foi possível confirmar. Atualize e tente novamente.');}
    finally{if(mounted)setState(()=>saving=null);}
  }
  Future<void> markDisplayed()async{
    if(loading||saving!=null)return;
    final pending=rows.where((r)=>r['ciente_em']==null).toList();
    if(pending.isEmpty||!await confirmReadNotices(context,pending.length)||!mounted)return;
    setState(()=>saving='todos');
    try{
      for(final r in pending){await widget.acknowledge(r['id'].toString());}
      final data=await widget.read();
      if(mounted){setState(()=>rows=data);widget.onChanged(data);}
    }catch(_){if(mounted)setState(()=>error='Não foi possível confirmar todas as leituras. Atualize e tente novamente.');}
    finally{if(mounted)setState(()=>saving=null);}
  }
  bool hasRoute(Map<String,dynamic> row)=>['usuarios','gestor-local','configuracoes','cadastros-auxiliares'].contains(row['rota']);
  Future<void> open(Map<String,dynamic> row)async{
    final dialog=showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(row['titulo'].toString()),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${row['modulo']} · ${row['data']}'),
        const SizedBox(height:12),Text(row['descricao'].toString()),
        const SizedBox(height:12),Text('Como usar: ${row['como_usar']}'),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Entendi')),
        if(hasRoute(row))FilledButton(onPressed:()=>Navigator.pop(ctx,row['rota'].toString()),child:const Text('Conhecer agora'))]));
    if(row['ciente_em']==null)await confirm(row);
    final route=await dialog;
    if(mounted&&route!=null)Navigator.pop(context,route);
  }
  @override
  Widget build(BuildContext context){
    final pending=rows.where((n)=>n['ciente_em']==null).length;
    final sorted=rows.where((n)=>!onlyUnread||n['ciente_em']==null).toList()..sort((a,b){
      final status=(a['ciente_em']==null?0:1).compareTo(b['ciente_em']==null?0:1);
      return status!=0?status:b['data'].toString().compareTo(a['data'].toString());
    });
    return AlertDialog(
      title:const Text('Novidades do sistema'),
      content:SizedBox(width:520,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        SwitchListTile(contentPadding:EdgeInsets.zero,title:Text('Pendentes de leitura ($pending)'),subtitle:const Text('Desative para consultar as novidades já lidas.'),value:onlyUnread,onChanged:loading||saving!=null?null:(v)=>setState(()=>onlyUnread=v)),
        if(pending>0)TextButton.icon(onPressed:loading||saving!=null?null:markDisplayed,icon:const Icon(Icons.done_all),label:const Text('Já li as novidades exibidas')),
        const SizedBox(height:8),
        if(loading)const LinearProgressIndicator(),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        Flexible(child:ListView(shrinkWrap:true,children:[
          for(final n in sorted)Card(
            color:n['ciente_em']==null?const Color(0xFFFFF1C2):null,
            child:ListTile(
              leading:Icon(n['ciente_em']==null?Icons.auto_awesome:Icons.check_circle_outline,color:n['ciente_em']==null?const Color(0xFF8A5700):Colors.green),
              title:Text(n['titulo'].toString()),subtitle:Text('${n['modulo']} · ${n['data']}${n['ciente_em']==null?'':' · Lida'}'),
              trailing:const Icon(Icons.chevron_right),onTap:loading||saving!=null?null:()=>open(n),
            ),
          ),
          if(sorted.isEmpty&&!loading)Padding(padding:const EdgeInsets.all(12),child:Text(onlyUnread?'Você está em dia com as novidades.':'Nenhuma novidade disponível.'))
        ]))
      ])),
      actions:[TextButton(onPressed:loading||saving!=null?null:refresh,child:const Text('Atualizar')),TextButton(onPressed:saving!=null?null:()=>Navigator.pop(context),child:const Text('Fechar'))]
    );
  }
}
