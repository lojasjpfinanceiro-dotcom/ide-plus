import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'users.dart';
import 'communication.dart';
import 'package:printing/printing.dart';
import 'diploma_pdf.dart';
import 'assessments.dart' show ExamForm;
import 'study.dart' show studyRows,studyDate;
import 'materials.dart' show safeMaterialUrl;

class StudentArea extends StatefulWidget{
  const StudentArea({super.key,required this.request,this.embedded=false});
  final bool embedded;
  final UserRequest request;
  @override
  State<StudentArea> createState()=>_StudentAreaState();
}
class _StudentAreaState extends State<StudentArea>{
  Map<String,dynamic> data={};
  bool loading=true;
  int? unread;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;data={};});
    try{final r=await widget.request('/nivel4/aluno/me','GET',null);if(mounted)setState(()=>data=r);await refreshUnread();}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> refreshUnread()async{
    try{final r=await widget.request('/nivel4/comunicados','GET',null);if(mounted)setState(()=>unread=int.tryParse(r['nao_lidos'].toString()));}
    catch(_){if(mounted)setState(()=>unread=null);}
  }
  Future<void> entrega(Map<String,dynamic> aula) async {
    final resposta=await showDialog<String>(context:context,builder:(_)=>LessonDelivery(aula:aula));
    if(!mounted||resposta==null)return;
    try{
      await widget.request('/nivel4/aluno/me/aulas/${aula['id']}/entrega','POST',{'matricula_id':aula['matricula_id'],'resposta':resposta});
      if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Atividade enviada. Aguarde a validação do professor.')));await load();}
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  Future<void> inbox()async{
    await showDialog<void>(context:context,builder:(_)=>CommunicationInbox(request:widget.request));
    if(mounted)await refreshUnread();
  }
  Future<void> open(Uri url)async{
    try{if(!await launchUrl(url,mode:LaunchMode.externalApplication))throw Exception('Não foi possível abrir o material.');}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  String dataBr(dynamic value){
    final raw=value?.toString()??'';
    final m=RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    return m==null?studyDate(value):'${m[3]}/${m[2]}/${m[1]}';
  }
  String horaBr(dynamic value){
    final raw=value?.toString()??'';
    return raw.length>=5?raw.substring(0,5):'Horário a confirmar';
  }
  Future<void> participar(Map<String,dynamic> aula)async{
    final url=safeMaterialUrl(aula['link_live']?.toString()??'');
    if(url==null||aula['status_live']!='EM_ANDAMENTO')return;
    try{
      if(!await launchUrl(url,mode:LaunchMode.externalApplication))throw Exception('Não foi possível abrir a videochamada.');
      if(!mounted||aula['tipo_aula']!='HIBRIDA'||aula['presente']==true)return;
      final entrou=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Confirme sua participação'),
        content:const Text('Confirme somente depois de entrar efetivamente na videochamada.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Ainda não entrei')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Entrei na aula'))]));
      if(entrou!=true||!mounted)return;
      await widget.request('/nivel4/aluno/me/aulas/${aula['id']}/participar','POST',{'matricula_id':aula['matricula_id']});
      if(!mounted)return;
      setState(()=>aula['presente']=true);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Presença registrada.')));
      await load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  Future<void> notices()async{
    final selected=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>StudentNotices(request:widget.request));
    if(!mounted||selected==null)return;
    final row=studyRows(data['matriculas']).where((r)=>r['id'].toString()==selected['matricula_id'].toString()).firstOrNull;
    if(row==null){await load();return;}
    if(selected['tipo']=='CERTIFICADO'){await certificate(row);}
    else if(selected['tipo']=='AVALIACAO'||selected['tipo']=='RESULTADO'){await assessment(row);}
    else{await load();}
  }
  Future<void> assessment(Map<String,dynamic> row)async{
    await showDialog<void>(context:context,builder:(_)=>StudentDigitalExam(request:widget.request,id:row['id'].toString()));
    if(mounted)await load();
  }
  Future<void> certificate(Map<String,dynamic> row)async{
    try{final r=await widget.request('/nivel4/aluno/me/certificado/${row['id']}','GET',null);final bytes=await buildDiplomaPdf(r);if(mounted)await Printing.sharePdf(bytes:bytes,filename:'IDE-certificado.pdf');}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  @override
  Widget build(BuildContext context){
    final rows=studyRows(data['matriculas']),lessons=studyRows(data['aulas']),materials=studyRows(data['materiais']);
    final content=SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        OutlinedButton.icon(onPressed:inbox,icon:const Icon(Icons.mail_outline),label:Text(unread==null?'Comunicados':'Comunicados ($unread não lidos)')),
        OutlinedButton.icon(onPressed:loading?null:notices,icon:const Icon(Icons.notifications_outlined),label:const Text('Meus avisos')),
        if(loading)const LinearProgressIndicator(),
        if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
        if(!loading&&error==null)...[
          if(rows.isEmpty)const Text('Nenhuma matrícula vinculada ao seu usuário. Procure a coordenação.'),
          for(final r in rows)...[
            Text(r['turma']?.toString()??'Turma',style:Theme.of(context).textTheme.titleLarge),
            Text("${r['curriculo']} · ${r['status']}"),
            Text("Professor: ${r['professor']}"),
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Meu progresso', style: TextStyle(fontWeight: FontWeight.bold)),
              Text("Presenças confirmadas: ${r['presencas']}/${r['aulas_confirmadas']}"),
              Text((num.tryParse(r['aulas_confirmadas'].toString())??0)==0?'Frequência: aguardando primeira chamada':'Frequência: ${((num.tryParse(r['presencas'].toString())??0)/(num.tryParse(r['aulas_confirmadas'].toString())??1)*100).toStringAsFixed(1)}%'),
              Text("Lições disponíveis: ${materials.where((x)=>x['matricula_id'].toString()==r['id'].toString()).length}"),
              Text("Aulas com chamada pendente: ${lessons.where((x)=>x['matricula_id'].toString()==r['id'].toString()&&x['professora_confirmou']!=true).length} (inclui aulas futuras)"),
            ]))),
            if((num.tryParse(r['aulas_confirmadas'].toString())??0)>0)
              LinearProgressIndicator(value:((num.tryParse(r['presencas'].toString())??0)/(num.tryParse(r['aulas_confirmadas'].toString())??1)).clamp(0.0,1.0).toDouble()),
            Text("Nota: ${r['nota_prova']??'Não disponível'}"),
            OutlinedButton.icon(onPressed:()=>assessment(r),icon:const Icon(Icons.quiz_outlined),label:const Text('Minha avaliação digital')),
            if(r['certificado']!=null)...[SelectableText("Certificado emitido: ${r['certificado']}"),OutlinedButton.icon(onPressed:()=>certificate(r),icon:const Icon(Icons.picture_as_pdf),label:const Text('Baixar certificado'))],
            for(final a in lessons.where((x)=>x['matricula_id'].toString()==r['id'].toString()&&['INSCRITO','ATIVO'].contains(r['status'])&&['ONLINE','HIBRIDA'].contains(x['tipo_aula'])&&safeMaterialUrl(x['link_live']?.toString()??'')!=null))
              Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text(a['titulo']?.toString()??'Aula',style:const TextStyle(fontWeight:FontWeight.bold)),
                Text("${dataBr(a['data_aula'])} · ${horaBr(a['hora_inicio'])} · ${a['tipo_aula']=='HIBRIDA'?'Híbrida':'On-line'}"),
                if(a['local']!=null&&a['local'].toString().isNotEmpty)Text("Local: ${a['local']}"),
                if(a['status_live']=='EM_ANDAMENTO')FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:Colors.green.shade800,foregroundColor:Colors.white),onPressed:()=>participar(a),icon:const Icon(Icons.video_call),label:const Text('Entrar na aula ao vivo')),
                Text(switch(a['status_live']){'EM_ANDAMENTO'=>'Aula em andamento','AGENDADA'=>'Aula agendada','ENCERRADA'=>'Aula encerrada',_=>'Aula indisponível'},style:TextStyle(fontWeight:FontWeight.bold,color:a['status_live']=='EM_ANDAMENTO'?Colors.green.shade800:a['status_live']=='AGENDADA'?Colors.blue.shade800:Colors.grey.shade700)),
                if(a['presente']==true)Text('✓ Presença registrada',style:TextStyle(color:Colors.green.shade800)) else if(a['status_live']=='EM_ANDAMENTO')Text(a['tipo_aula']=='HIBRIDA'?'Confirme sua participação após ingressar na chamada.':'O professor registra a chamada.'),
              ]))),
            ExpansionTile(title:const Text('Aulas e frequência'),children:[
              for(final a in lessons.where((x)=>x['matricula_id'].toString()==r['id'].toString()))
                ListTile(contentPadding:EdgeInsets.zero,onTap: ['ONLINE','HIBRIDA'].contains(a['tipo_aula'])&&a['professora_confirmou']!=true&&['INSCRITO','ATIVO'].contains(r['status'])?()=>entrega(a):null,title:Text(a['titulo']?.toString()??'Aula'),subtitle:Text("${dataBr(a['data_aula'])} · ${a['presente']==true?'Presente':a['professora_confirmou']!=true?(a['entregue_em']!=null?'Atividade enviada — aguardando professor':['ONLINE','HIBRIDA'].contains(a['tipo_aula'])?'Toque para realizar atividade':'A confirmar'):a['presente']==true?'Presente':a['presente']==false?'Falta':'Sem registro'}")),
            ]),
            ExpansionTile(initiallyExpanded:true,title:const Text('Minhas lições e materiais'),children:[
              for(final l in materials.where((x)=>x['matricula_id'].toString()==r['id'].toString()))
                ExpansionTile(title:Text(l['titulo']?.toString()??'Lição'),children:[
                  for(final k in ['objetivo','versiculos','resumo','tarefa'])if(l[k]!=null&&l[k].toString().isNotEmpty)...[Text(const {'objetivo':'Objetivo','versiculos':'Referências bíblicas','resumo':'Explicação','tarefa':'Tarefa'}[k]!,style:const TextStyle(fontWeight:FontWeight.bold)),SelectableText(l[k].toString())],
                  for(final k in ['slides_url','video_url'])
                    if(safeMaterialUrl(l[k]?.toString()??'')!=null)TextButton.icon(onPressed:()=>open(safeMaterialUrl(l[k].toString())!),icon:const Icon(Icons.open_in_new),label:Text(k=='slides_url'?'Abrir slides':'Abrir vídeo')),
                ]),
            ]),
            const Divider(),
          ],
        ],
      ]));
    if(widget.embedded)return Padding(padding:const EdgeInsets.all(16),child:Column(children:[Align(alignment:Alignment.centerRight,child:TextButton(onPressed:loading?null:load,child:const Text('Atualizar'))),Expanded(child:content)]));
    return AlertDialog(title:const Text('Minha área de aluno'),content:SizedBox(width:600,child:content),
      actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))],
    );
  }
}

class StudentDigitalExam extends StatefulWidget{
  const StudentDigitalExam({super.key,required this.request,required this.id});
  final UserRequest request;
  final String id;
  @override
  State<StudentDigitalExam> createState()=>_StudentDigitalExamState();
}
class _StudentDigitalExamState extends State<StudentDigitalExam>{
  Map<String,dynamic> data={};
  bool loading=true;
  String? error;
  String get path=>'/nivel4/aluno/me/avaliacao/${widget.id}';
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;data={};});
    try{final r=await widget.request(path,'GET',null);if(mounted)setState(()=>data=r);}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> start()async{
    await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>ExamForm(data:data,save:(b)=>widget.request(path,'POST',b)));
    if(mounted)await load();
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Minha avaliação digital'),content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading&&error==null)...[
      Text(data['aprovado']==true?'Avaliação aprovada':data['liberada']==true?'Avaliação liberada pelo professor':'Aguardando liberação do professor'),
      Text("Melhor nota: ${data['nota']??'—'} · Mínima: ${data['nota_minima']}"),
      Text("Tentativas: ${data['tentativas']} de ${data['limite']}"),
      Text("Frequência: ${data['frequencia']}% · Mínima: ${data['frequencia_minima']}%"),
      Text("Lições ministradas: ${data['licoes_ministradas']} de ${data['total_licoes']}"),
      if(data['pode_aplicar']==true)FilledButton.icon(onPressed:start,icon:const Icon(Icons.play_arrow),label:const Text('Iniciar avaliação'))
      else if(data['aprovado']!=true)const Text('Confira a liberação, frequência, lições ministradas e tentativas disponíveis.'),
      for(final h in studyRows(data['historico']))ListTile(contentPadding:EdgeInsets.zero,title:Text("Tentativa ${h['numero_tentativa']}: ${h['percentual']}%"),subtitle:Text(h['aprovado']==true?'Aprovado':'Não aprovado')),
    ],
  ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}

class StudentNotices extends StatefulWidget{
  const StudentNotices({super.key,required this.request});
  final UserRequest request;
  @override
  State<StudentNotices> createState()=>_StudentNoticesState();
}
class _StudentNoticesState extends State<StudentNotices>{
  List<Map<String,dynamic>> rows=[];
  bool loading=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;rows=[];});
    try{final r=await widget.request('/nivel4/aluno/me/avisos','GET',null);if(mounted)setState(()=>rows=studyRows(r['avisos']));}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  IconData icon(String type)=>switch(type){'AULA'=>Icons.event_outlined,'AVALIACAO'=>Icons.quiz_outlined,'RESULTADO'=>Icons.fact_check_outlined,_=>Icons.workspace_premium_outlined};
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Meus avisos'),content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('Avisos atuais de suas matrículas. A avaliação liberada ainda depende dos requisitos de frequência e lições.'),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading&&error==null&&rows.isEmpty)const Text('Nenhum aviso disponível.'),
    for(final r in rows)Card(child:ListTile(leading:Icon(icon(r['tipo'].toString())),title:Text(r['titulo']?.toString()??'Aviso'),subtitle:Text([r['turma'],r['data'],r['detalhe']].where((x)=>x!=null).join(' · ')),
      onTap:r['tipo']=='AULA'?null:()=>Navigator.pop(context,r),trailing:r['tipo']=='AULA'?null:const Icon(Icons.chevron_right))),
  ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}

class LessonDelivery extends StatefulWidget {
  const LessonDelivery({super.key,required this.aula});
  final Map<String,dynamic> aula;
  @override
  State<LessonDelivery> createState()=>_LessonDeliveryState();
}
class _LessonDeliveryState extends State<LessonDelivery>{
  late final TextEditingController resposta=TextEditingController(text:widget.aula['entrega_resposta']?.toString()??'');
  @override
  void dispose(){resposta.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.aula['titulo']?.toString()??'Atividade da aula'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.aula['tarefa']?.toString()??'Escreva um resumo do que aprendeu nesta aula.'),
      if(widget.aula['entregue_em']!=null)const Text('Atividade já enviada. Você pode corrigir antes da confirmação da chamada.'),
      TextField(controller:resposta,maxLength:10000,minLines:4,maxLines:8,decoration:const InputDecoration(labelText:'Minha resposta'),onChanged:(_)=>setState((){})),
      const Text('A entrega não confirma automaticamente sua presença.'),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:resposta.text.trim().isEmpty?null:()=>Navigator.pop(context,resposta.text.trim()),child:const Text('Enviar atividade'))],
  );
}
