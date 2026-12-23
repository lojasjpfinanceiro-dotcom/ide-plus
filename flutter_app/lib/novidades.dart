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
  bool loading=false;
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
  @override
  Widget build(BuildContext context){
    final pending=rows.where((n)=>n['ciente_em']==null).length;
    final sorted=List<Map<String,dynamic>>.of(rows)..sort((a,b){
      final status=(a['ciente_em']==null?0:1).compareTo(b['ciente_em']==null?0:1);
      return status!=0?status:b['data'].toString().compareTo(a['data'].toString());
    });
    return AlertDialog(
      title:const Text('Novidades do sistema'),
      content:SizedBox(width:520,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(pending==0?'Você está em dia com as novidades.':'$pending novidade(s) aguardando sua confirmação.'),
        const SizedBox(height:8),
        if(loading)const LinearProgressIndicator(),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        Flexible(child:ListView(shrinkWrap:true,children:[
          for(final n in sorted) Card(
            color:n['ciente_em']==null?const Color(0xFFFFF1C2):null,
            child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[Icon(n['ciente_em']==null?Icons.auto_awesome:Icons.check_circle_outline,color:n['ciente_em']==null?const Color(0xFF8A5700):Colors.green),const SizedBox(width:8),Expanded(child:Text(n['ciente_em']==null?'NOVIDADE':'CONHECIDA',style:const TextStyle(fontWeight:FontWeight.bold)))]),
              const SizedBox(height:6),
              Text(n['titulo'].toString(),style:Theme.of(context).textTheme.titleMedium),
              Text('${n['modulo']} · ${n['data']}',style:Theme.of(context).textTheme.bodySmall),
              const SizedBox(height:8),
              Text(n['descricao'].toString()),
              const SizedBox(height:8),
              Text('Como usar: ${n['como_usar']}'),
              const SizedBox(height:8),
              Wrap(spacing:8,runSpacing:4,children:[
                if(n['rota']=='usuarios'||n['rota']=='gestor-local'||n['rota']=='configuracoes'||n['rota']=='cadastros-auxiliares')OutlinedButton(onPressed:loading||saving!=null?null:()=>Navigator.pop(context,n['rota'].toString()),child:const Text('Conhecer agora')),
                if(n['ciente_em']==null)FilledButton(onPressed:loading||saving!=null?null:()=>confirm(n),child:Text(saving==n['id']?'Confirmando…':'Entendi'))
              ])
            ]))
          ),
          if(sorted.isEmpty&&!loading)const Padding(padding:EdgeInsets.all(12),child:Text('Nenhuma novidade disponível.'))
        ]))
      ])),
      actions:[TextButton(onPressed:loading||saving!=null?null:refresh,child:const Text('Atualizar')),TextButton(onPressed:saving!=null?null:()=>Navigator.pop(context),child:const Text('Fechar'))]
    );
  }
}
