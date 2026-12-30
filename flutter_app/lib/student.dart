import 'read_notices.dart';
import 'course_progress.dart' show CourseGrid;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'users.dart';
import 'communication.dart';
import 'package:printing/printing.dart';
import 'diploma_pdf.dart';
import 'assessments.dart' show ExamForm;
import 'study.dart' show studyRows,studyDate,lessonStep,lessonSourceLabel,lessonSourceColor;
import 'materials.dart' show safeMaterialUrl,MaterialLink;

class StudentArea extends StatefulWidget{
  const StudentArea({super.key,required this.request,this.resolve,this.embedded=false,this.onInboxClosed});
  final MaterialLink? resolve;
  final bool embedded;
  final VoidCallback? onInboxClosed;
  final UserRequest request;
  @override
  State<StudentArea> createState()=>StudentAreaState();
}
class StudentAreaState extends State<StudentArea>{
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
    await showDialog<void>(context:context,builder:(_)=>CommunicationInbox(request:widget.request,onRead:widget.onInboxClosed));
    if(mounted){await refreshUnread();widget.onInboxClosed?.call();}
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
  final Set<String> joining={};
  Future<void> participar(Map<String,dynamic> aula)async{
    final url=safeMaterialUrl(aula['link_live']?.toString()??'');
    final key='${aula['matricula_id']}-${aula['id']}';
    if(url==null||aula['status_live']!='EM_ANDAMENTO'||joining.contains(key))return;
    setState(()=>joining.add(key));
    try{
      if(!await launchUrl(url,mode:LaunchMode.externalApplication))throw Exception('Não foi possível abrir a videochamada.');
      if(!mounted||aula['tipo_aula']!='HIBRIDA'||aula['presente']==true)return;
      await widget.request('/nivel4/aluno/me/aulas/${aula['id']}/participar','POST',{'matricula_id':aula['matricula_id']});
      if(!mounted)return;
      setState(()=>aula['presente']=true);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Presença registrada.')));
      await load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Não foi possível concluir a entrada ou registrar a presença: $e')));}
    finally{if(mounted)setState(()=>joining.remove(key));}
  }
  Future<void> notices()async{
    final selected=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>StudentNotices(request:widget.request,onRead:widget.onInboxClosed));
    if(!mounted)return;
    widget.onInboxClosed?.call();
    if(selected==null)return;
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
  Future<void> showMaterial(Map<String,dynamic> material)async{
    final id=material['slides_arquivo_id']?.toString();
    if(id==null||widget.resolve==null)return;
    try{
      final r=await widget.request('/discipulado/arquivos/$id/link','GET',null);
      final p=r['url']?.toString()??'';
      if(!p.startsWith('/api/discipulado/arquivos/$id/ver?'))throw Exception('Link de material inválido.');
      final uri=widget.resolve!(p);
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Material da lição'),content:const Text('Abra o arquivo para ler ou salvar pelo navegador.'),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar')),
        FilledButton.icon(onPressed:()=>open(uri),icon:const Icon(Icons.download_outlined),label:const Text('Abrir / baixar')),
      ]));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  Widget materialContent(Map<String,dynamic> l)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    for(final k in ['objetivo','versiculos','resumo','tarefa'])if(l[k]!=null&&l[k].toString().isNotEmpty)...[
      Text(const {'objetivo':'Objetivo','versiculos':'Referências bíblicas','resumo':'Explicação','tarefa':'Tarefa'}[k]!,style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF6542A6))),
      SelectableText(l[k].toString()),const SizedBox(height:8),
    ],
    if(l['slides_arquivo_id']!=null&&widget.resolve!=null)OutlinedButton.icon(onPressed:()=>showMaterial(l),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Ler / baixar material')),
    for(final k in ['slides_url','video_url'])if(safeMaterialUrl(l[k]?.toString()??'')!=null)TextButton.icon(onPressed:()=>open(safeMaterialUrl(l[k].toString())!),icon:const Icon(Icons.open_in_new),label:Text(k=='slides_url'?'Abrir slides':'Abrir vídeo')),
  ]);
  Widget lessonCard(Map<String,dynamic> a,Map<String,dynamic> r,List<Map<String,dynamic>> materials){
    final active=['INSCRITO','ATIVO'].contains(r['status']),hybrid=a['tipo_aula']=='HIBRIDA';
    final remote=hybrid||a['tipo_aula']=='ONLINE';
    final status=a['status_live'];
    final confirmed=a['professora_confirmou']==true,present=a['presente']==true;
    final available=active&&remote&&status=='EM_ANDAMENTO'&&safeMaterialUrl(a['link_live']?.toString()??'')!=null;
    final key='${a['matricula_id']}-${a['id']}';
    final attendanceColor=present?const Color(0xFF176B42):confirmed?Colors.red.shade700:const Color(0xFF9A4C08);
    final material=materials.where((l)=>l['matricula_id'].toString()==r['id'].toString()&&l['id'].toString()==a['licao_id'].toString()).firstOrNull;
    final date=dataBr(a['data_aula']);
    final source=a['fonte_conteudo'];
    return Card(clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(color:const Color(0xFF6542A6).withValues(alpha:.11),padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(a['titulo']?.toString()??'Aula',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18,color:Color(0xFF6542A6))),
        Text('$date · ${horaBr(a['hora_inicio'])} · ${hybrid?'Híbrida':remote?'On-line':'Presencial'}'),
        Text(switch(status){'EM_ANDAMENTO'=>'Em andamento','AGENDADA'=>'Agendada','ENCERRADA'=>'Encerrada',_=>'Indisponível'},style:TextStyle(fontWeight:FontWeight.bold,color:status=='EM_ANDAMENTO'?const Color(0xFF175DA8):Colors.grey.shade700)),
      ])),
      Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        lessonStep('1. Estude a lição',lessonSourceLabel(source),Icons.menu_book_outlined,lessonSourceColor(source)),
        if(a['conteudo_aula']!=null)SelectableText(a['conteudo_aula'].toString()),
        if(material!=null)ExpansionTile(tilePadding:EdgeInsets.zero,title:const Text('Conteúdo e materiais da lição'),children:[materialContent(material)]),
        lessonStep('2. Participe da aula',a['local']?.toString().isNotEmpty==true?'Local: ${a['local']}':remote?'Acompanhe pelo aplicativo.':'Compareça no horário combinado.',Icons.event_available,const Color(0xFF175DA8)),
        if(available)FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:const Color(0xFF175DA8),foregroundColor:Colors.white),onPressed:joining.contains(key)?null:()=>participar(a),icon:const Icon(Icons.video_call),label:Text(hybrid&&!present?'Entrar e registrar presença':'Entrar na aula ao vivo')),
        lessonStep('3. Frequência',present?'Presença registrada':confirmed?(a['presente']==false?'Falta registrada':'Sem registro'):hybrid?'Entrada pelo IDE+ registra a presença. O professor confere a chamada.':'Aguardando chamada do professor.',present?Icons.check_circle_outline:Icons.fact_check_outlined,attendanceColor),
        if(a['tarefa_concluida']==true)const Text('Tarefa validada') else if(a['entregue_em']!=null)const Text('Atividade enviada — aguardando conferência.'),
        if(active&&((remote&&!confirmed&&status!='AGENDADA')||(confirmed&&present&&a['tarefa_concluida']!=true&&(a['tarefa']??'').toString().trim().isNotEmpty)))OutlinedButton.icon(onPressed:()=>entrega(a),icon:const Icon(Icons.assignment_outlined),label:Text(a['entregue_em']!=null?'Revisar atividade':'Realizar atividade')),
      ])),
    ]));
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
              const Text('Meu progresso',style:TextStyle(fontWeight:FontWeight.bold)),
              CourseGrid(student:r),
              const Text('Verde: concluída · Branco: pendente. Toque para ver as lições.'),
            ]))),
            lessonStep('Minhas aulas','Abra cada aula para estudar, participar e conferir a presença.',Icons.menu_book_outlined,const Color(0xFF6542A6)),
            if(!lessons.any((a)=>a['matricula_id'].toString()==r['id'].toString()))const Text('Nenhuma aula agendada.'),
            for(final a in (lessons.where((x)=>x['matricula_id'].toString()==r['id'].toString()).toList()..sort((a,b){
              final rankA=a['status_live']=='EM_ANDAMENTO'?0:a['status_live']=='AGENDADA'?1:2;
              final rankB=b['status_live']=='EM_ANDAMENTO'?0:b['status_live']=='AGENDADA'?1:2;
              if(rankA!=rankB)return rankA.compareTo(rankB);
              return (a['data_aula']??'').toString().compareTo((b['data_aula']??'').toString());
            })))lessonCard(a,r,materials),
            ExpansionTile(title:const Text('Biblioteca de lições'),children:[
              for(final l in materials.where((x)=>x['matricula_id'].toString()==r['id'].toString()))
                ExpansionTile(title:Text(l['titulo']?.toString()??'Lição'),children:[materialContent(l)]),
            ]),
            lessonStep('Avaliação e conclusão','Nota: ${r['nota_prova']??'Não disponível'}',Icons.quiz_outlined,const Color(0xFF176B42)),
            OutlinedButton.icon(onPressed:()=>assessment(r),icon:const Icon(Icons.quiz_outlined),label:const Text('Minha avaliação digital')),
            if(r['certificado']!=null)...[SelectableText("Certificado emitido: ${r['certificado']}"),OutlinedButton.icon(onPressed:()=>certificate(r),icon:const Icon(Icons.picture_as_pdf),label:const Text('Baixar certificado'))],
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
  const StudentNotices({super.key,required this.request,this.onRead});
  final UserRequest request;
  final VoidCallback? onRead;
  @override
  State<StudentNotices> createState()=>_StudentNoticesState();
}
class _StudentNoticesState extends State<StudentNotices>{
  List<Map<String,dynamic>> rows=[];
  bool loading=true,onlyUnread=true,marking=false;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;rows=[];});
    try{final r=await widget.request('/nivel4/aluno/me/avisos','GET',null);if(mounted)setState(()=>rows=studyRows(r['avisos']));}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> markDisplayed()async{
    if(loading||marking)return;
    final pending=rows.where((r)=>r['lido_em']==null&&r['chave']!=null).toList();
    if(pending.isEmpty||!await confirmReadNotices(context,pending.length)||!mounted)return;
    setState(()=>marking=true);
    try{
      for(final r in pending){await widget.request('/nivel4/aluno/me/avisos/ler','PUT',{'chave':r['chave']});}
      if(mounted){widget.onRead?.call();await load();}
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>marking=false);}
  }
  Future<void> open(Map<String,dynamic> r)async{
    final dialog=showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(r['titulo']?.toString()??'Aviso'),
      content:Text([r['turma'],r['data'],r['detalhe']].where((x)=>x!=null).join('\n\n')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Fechar')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(r['tipo']=='AULA'?'Minhas aulas':'Abrir'))]));
    if(r['lido_em']==null&&r['chave']!=null){
      try{
        await widget.request('/nivel4/aluno/me/avisos/ler','PUT',{'chave':r['chave']});
        if(mounted){widget.onRead?.call();await load();}
      }catch(e){if(mounted)setState(()=>error=e.toString());}
    }
    final selected=await dialog;
    if(mounted&&selected==true)Navigator.pop(context,r);
  }
  IconData icon(String type)=>switch(type){'AULA'=>Icons.event_outlined,'AVALIACAO'=>Icons.quiz_outlined,'RESULTADO'=>Icons.fact_check_outlined,_=>Icons.workspace_premium_outlined};
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Meus avisos'),content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('Avisos atuais de suas matrículas. A avaliação liberada ainda depende dos requisitos de frequência e lições.'),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading)SwitchListTile(contentPadding:EdgeInsets.zero,title:Text('Pendentes de leitura (${rows.where((r)=>r['lido_em']==null).length})'),subtitle:const Text('Desative para consultar avisos já lidos.'),value:onlyUnread,onChanged:(v)=>setState(()=>onlyUnread=v)),
    if(!loading&&rows.any((r)=>r['lido_em']==null&&r['chave']!=null))TextButton.icon(onPressed:marking?null:markDisplayed,icon:const Icon(Icons.done_all),label:const Text('Já li os avisos exibidos')),
    if(!loading&&error==null&&rows.where((r)=>!onlyUnread||r['lido_em']==null).isEmpty)Text(onlyUnread?'Nenhum aviso pendente de leitura.':'Nenhum aviso disponível.'),
    for(final r in rows.where((r)=>!onlyUnread||r['lido_em']==null))Card(child:ListTile(leading:Icon(icon(r['tipo'].toString())),title:Text(r['titulo']?.toString()??'Aviso'),subtitle:Text([r['turma'],r['data'],r['detalhe'],if(r['lido_em']!=null)'Lido'].where((x)=>x!=null).join(' · ')),
      onTap:loading||marking?null:()=>open(r),trailing:Icon(r['lido_em']==null?Icons.chevron_right:Icons.check_circle_outline))),
  ]))),actions:[TextButton(onPressed:loading||marking?null:load,child:const Text('Atualizar')),TextButton(onPressed:marking?null:()=>Navigator.pop(context),child:const Text('Fechar'))]);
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
