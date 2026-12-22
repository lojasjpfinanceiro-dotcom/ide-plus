import 'package:flutter/material.dart';
import 'users.dart';

class SetupGuide extends StatefulWidget{
  const SetupGuide({super.key,required this.request});
  final UserRequest request;
  @override
  State<SetupGuide> createState()=>_SetupGuideState();
}
class _SetupGuideState extends State<SetupGuide>{
  Map<String,dynamic>? data;
  bool loading=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('/painel/passos','GET',null);if(mounted)setState(()=>data=r);}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override
  Widget build(BuildContext context){
    final raw=data?['passos'];
    final steps=raw is List?raw.whereType<Map>().toList():<Map>[];
    final done=steps.where((s)=>s['feito']==true).length;
    final required=steps.where((s)=>s['opcional']!=true).length;
    final requiredDone=steps.where((s)=>s['opcional']!=true&&s['feito']==true).length;
    return AlertDialog(title:const Text('Primeiros passos do IDE+'),content:SizedBox(width:550,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(loading)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
      if(data!=null&&!loading)...[
        Text('$requiredDone de $required etapas obrigatórias concluídas',style:const TextStyle(fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        LinearProgressIndicator(value:required==0?1:requiredDone/required),
        const SizedBox(height:8),Text('$done de ${steps.length} etapas no total'),
        if(data?['concluido']==true)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Configuração essencial concluída.')),
        for(final s in steps)Builder(builder:(context){
          final prerequisite=s['depende'];
          final locked=prerequisite!=null&&steps.any((p)=>p['id']==prerequisite&&p['feito']!=true);
          return Padding(padding:const EdgeInsets.only(top:12),child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[Icon(s['feito']==true?Icons.check_circle_outline:locked?Icons.lock_outline:Icons.radio_button_unchecked,color:s['feito']==true?Colors.green.shade700:null),const SizedBox(width:8),Expanded(child:Text(s['titulo'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)))]),
            if(s['opcional']==true)const Text('Opcional'),
            const SizedBox(height:6),Text(s['texto']?.toString()??''),
            if(locked&&s['feito']!=true)const Text('Conclua a etapa anterior primeiro.'),
            Align(alignment:Alignment.centerRight,child:TextButton(onPressed:locked&&s['feito']!=true?null:()=>Navigator.pop(context,s['rota'].toString()),child:Text(s['feito']==true?'Revisar':'Abrir etapa'))),
          ]))));
        }),
      ],
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
  }
}
