import 'course_progress.dart' show CourseGrid,CourseOverview,TaskReview;
import 'lesson_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'geo_fields.dart';
import 'quick_create.dart';
import 'people.dart';
import 'users.dart';
import 'communication.dart';
import 'materials.dart';
import 'assessments.dart';
import 'program_import.dart';

List<Map<String,dynamic>> studyRows(dynamic raw) => raw is List ? raw.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList() : [];
String studyDate(dynamic d) => d?.toString().split('T').first ?? '—';
String lessonSourceLabel(dynamic value)=>switch(value){'LIVRO'=>'Livro / caderno','TEXTO'=>'Texto do professor',_=>'Lição da biblioteca'};
Color lessonSourceColor(dynamic value)=>switch(value){'LIVRO'=>const Color(0xFF9A4C08),'TEXTO'=>const Color(0xFF175DA8),_=>const Color(0xFF6542A6)};
Widget lessonStep(String title,String subtitle,IconData icon,Color color)=>Container(
  margin:const EdgeInsets.symmetric(vertical:8),padding:const EdgeInsets.all(12),
  decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(12)),
  child:Row(children:[Icon(icon,color:color,size:26),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(title,style:TextStyle(fontWeight:FontWeight.bold,color:color,fontSize:16)),Text(subtitle),
  ]))]));
String isoDate(DateTime d) => '${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';

Future<bool> studyDelete(BuildContext context,UserRequest request,String path,String label) async {
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text('Excluir $label?'),content:const Text('Confirme a exclusão. Registros protegidos pelo histórico não serão removidos.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Excluir'))]));
  if(ok!=true||!context.mounted)return false;
  try{await request(path,'DELETE',null);return true;}
  catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));return false;}
}
Future<bool> ensureStudyTeacher(BuildContext context, UserRequest request) async {
  try {
    final current=await request('/nivel4/professor/cadastro','GET',null);
    if(current['cadastrado']==true)return true;
    if(!context.mounted)return false;
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Adesão à função de professor'),
      content:const Text('Use sua conta atual para ministrar aulas. Seu nível de acesso permanece o mesmo. O cadastro de professor é único e não substitui o vínculo com a turma.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Aderir como professor e continuar'))]));
    if(accepted!=true||!context.mounted)return false;
    await request('/nivel4/professor/cadastro','POST',<String,dynamic>{});
    final confirmed=await request('/nivel4/professor/cadastro','GET',null);
    if(confirmed['cadastrado']==true)return true;
    throw Exception('Cadastro de professor ainda não está ativo.');
  }catch(e){
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));
    return false;
  }
}

class StudyPage extends StatefulWidget {
  final int invites;
  final VoidCallback? onInboxClosed;
  const StudyPage({super.key,this.invites=0,this.onInboxClosed,required this.read,required this.request,required this.profile,required this.upload,required this.resolve});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  final MaterialUpload upload;
  final MaterialLink resolve;
  @override
  State<StudyPage> createState()=>_StudyPageState();
}
class _StudyPageState extends State<StudyPage>{
  List<Map<String,dynamic>> curricula=[],classes=[],teacherRoster=[];
  bool loading=true,canCreate=false,teacherRegistered=false,registeringTeacher=false;
  late int section=userLevel(widget.profile['nivel'])==4?5:0;
  bool get closedClassFilter=>section==4;
  List<Map<String,dynamic>> get programs=>curricula.where((c)=>c['nome']!='Biblioteca de aulas').toList();
  List<Map<String,dynamic>> get library=>curricula.where((c)=>c['nome']=='Biblioteca de aulas').toList();
  bool closed(Map<String,dynamic> c)=>['CONCLUIDA','CANCELADA'].contains(c['status']);
  Map<String,dynamic> teacherPanel={};
  String? teacherError;
  String? error;
  int get level=>userLevel(widget.profile['nivel']);
  bool get canCreateClass=>level==1||(widget.profile['permissoes'] is List&&(widget.profile['permissoes'] as List).contains('discipulado.turmas'));
  @override
  void initState(){super.initState();reload();}
  Future<void> reload()async{
    setState((){loading=true;error=null;teacherError=null;});
    try{
      final registration=await widget.request('/nivel4/professor/cadastro','GET',null);
      if(mounted)setState(()=>teacherRegistered=registration['cadastrado']==true);
      final c=await widget.request('/discipulado/curriculos','GET',null);
      final t=await widget.request('/nivel4/turmas','GET',null);
      if(mounted){setState((){curricula=studyRows(c['curriculos']);classes=studyRows(t['turmas']);teacherRoster=studyRows(t['professores']);canCreate=c['pode_criar']==true;});}
      try{final panel=await widget.request('/nivel4/professor/painel','GET',null);if(mounted)setState(()=>teacherPanel=panel);}
      catch(e){if(mounted)setState((){teacherPanel={};teacherError=e.toString();});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> registerTeacher()async{
    if(registeringTeacher)return;
    setState(()=>registeringTeacher=true);
    try{
      final confirmed=await ensureStudyTeacher(context,widget.request);
      if(mounted&&confirmed){setState(()=>teacherRegistered=true);await reload();}
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>registeringTeacher=false);}
  }
  Future<void> editCurriculum([Map<String,dynamic>? row])async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StudyFields(
      title:row==null?'Novo currículo':'Alterar currículo',
      initial:row??{'frequencia_minima':75,'nota_minima':70,'tentativas_prova':2},
      labels:const {'nome':'Nome *','descricao':'Descrição','frequencia_minima':'Frequência mínima (%)','nota_minima':'Nota mínima (%)','tentativas_prova':'Tentativas de prova'},
      requiredKeys:const {'nome'},numbers:const {'frequencia_minima','nota_minima','tentativas_prova'},
      save:(b)async{await widget.request(row==null?'/discipulado/curriculos':'/discipulado/curriculos/${row['id']}',row==null?'POST':'PUT',b);},
    ));
    if(mounted&&saved==true)await reload();
  }
  Future<void> importLessons()async{
    if(loading)return;
    final choice=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Importar programação de discipulado'),
      content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ListTile(leading:const Icon(Icons.picture_as_pdf_outlined,color:Color(0xFFB42318)),title:const Text('PDF ou caderno próprio'),subtitle:const Text('Anexar o material e conferir o sumário das aulas.'),onTap:()=>Navigator.pop(ctx,'arquivo')),
        ListTile(leading:const Icon(Icons.description_outlined,color:Color(0xFF175DA8)),title:const Text('Arquivo de texto ou sumário'),subtitle:const Text('Importar TXT ou colar a relação de aulas.'),onTap:()=>Navigator.pop(ctx,'texto')),
        ListTile(leading:const Icon(Icons.auto_stories_outlined,color:Color(0xFF176B42)),title:const Text('Modelo pronto IDE+'),subtitle:const Text('Discipulado da conversão ao batismo — 8 aulas.'),onTap:()=>Navigator.pop(ctx,'modelo')),
      ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar'))]));
    if(!mounted||choice==null)return;
    if(choice!='modelo'){
      final imported=await showDialog<Map<String,dynamic>>(context:context,barrierDismissible:false,builder:(_)=>ProgramImportDialog(request:widget.request,upload:widget.upload,materialMode:choice=='arquivo'));
      if(!mounted||imported==null)return;
      await reload();
      if(mounted){setState(()=>section=2);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text("Aulas importadas: ${imported['importadas']}")));
        if(imported['id']!=null)await openCurriculum({'id':imported['id']});
      }
      return;
    }
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Importar programação pronta'),content:const Text('Discipulado — da conversão ao batismo\n\n1. Salvação pela graça\n2. Arrependimento e nova vida\n3. A Palavra de Deus\n4. Oração\n5. Perdão\n6. Comunhão e igreja\n7. O Espírito Santo\n8. Batismo nas águas'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Importar 8 aulas'))]));
    if(!mounted||ok!=true)return;
    setState((){loading=true;error=null;});
    try{
      final r=await widget.request('/discipulado/biblioteca/importar-inicial','POST',{});
      if(!mounted)return;
      await reload();
      if(mounted){setState(()=>section=2);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(r['importadas']==0?'A programação já existe. Nenhuma duplicidade criada.':"Aulas importadas: ${r['importadas']}")));}
    }catch(e){if(mounted)setState((){error=e.toString();loading=false;});}
  }
  Future<void> newLesson()async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StudyFields(
      title:'Nova aula',initial:const {},labels:const {'titulo':'Tema *','objetivo':'Objetivo','versiculos':'Versículos','resumo':'Explicação','tarefa':'Tarefa do aluno','video_url':'Link do vídeo','slides_url':'Link dos slides'},
      requiredKeys:const {'titulo'},save:(b)async{await widget.request('/discipulado/aulas-biblioteca','POST',b);}));
    if(mounted&&saved==true)await reload();
  }
  Future<void> openCurriculum(Map<String,dynamic> c)async{
    await showDialog<void>(context:context,builder:(_)=>CurriculumDetail(id:c['id'].toString(),request:widget.request,upload:widget.upload,resolve:widget.resolve));
    if(mounted)await reload();
  }
  Future<void> openClass(Map<String,dynamic> c,{int initialTab=0})async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>ClassDetail(initialTab:initialTab,row:c,request:widget.request,read:widget.read,profile:widget.profile,upload:widget.upload,resolve:widget.resolve)));
    if(mounted)await reload();
  }
  Future<void> manageClass(Map<String,dynamic> row)async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>ClassManagement(row:row,request:widget.request));
    if(mounted&&saved==true)await reload();
  }
  Future<void> newClass()async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>NewClassForm(
      curricula:programs.where((c)=>c['ativo']!=false&&c['desativado_na_cidade']!=true).toList(),request:widget.request,read:widget.read,profile:widget.profile,canCreateCurriculum:canCreate));
    if(mounted&&saved==true)await reload();
  }
  String? congregation;
  int count(Map<String,dynamic> row,String key)=>int.tryParse('${row[key]}')??0;
  Future<void> chooseClass(List<Map<String,dynamic>> rows,int tab)async{
    final selected=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('Selecione a turma'),children:[
      if(rows.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Nenhuma turma disponível.')),
      for(final c in rows)SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,c),child:Text(c['nome'].toString())),
    ]));
    if(mounted&&selected!=null)await openClass(selected,initialTab:tab);
  }
  Future<void> showTeachers()async{
    await showDialog<void>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('Professores cadastrados'),children:[
      if(teacherRoster.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Nenhum professor cadastrado nesta área.')),
      for(final p in teacherRoster)ListTile(title:Text(p['nome']?.toString()??'Professor'),subtitle:Text("Conta #${p['id']} · Nível ${p['nivel']} · ${classes.where((c)=>!closed(c)&&(userId(c['professor_id'])==userId(p['id'])||userId(c['co_professor_id'])==userId(p['id']))).length} turma(s) aberta(s)")),
      SimpleDialogOption(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar')),
    ]));
  }
  Widget dashboard(){
    const blue=Color(0xFF175DA8),green=Color(0xFF176B42),purple=Color(0xFF6542A6),orange=Color(0xFF9A4C08),teal=Color(0xFF087C83);
    final groups={for(final c in classes)if(c['congregacao_id']!=null)c['congregacao_id'].toString():c['congregacao_nome']?.toString()??'Congregação ${c['congregacao_id']}'};
    final selected=groups.containsKey(congregation)?congregation:null;
    final scoped=classes.where((c)=>selected==null||c['congregacao_id'].toString()==selected).toList();
    final active=scoped.where((c)=>!closed(c)).toList();
    int sum(String key)=>active.fold<int>(0,(n,c)=>n+count(c,key));
    final total=sum('aulas_total'),done=sum('aulas_confirmadas');
    final progress=total==0?0.0:(done/total).clamp(0.0,1.0).toDouble();
    final agenda=active.where((c)=>c['proxima_aula'] is Map).toList()..sort((a,b)=>('${a['proxima_aula']['data']}').compareTo('${b['proxima_aula']['data']}'));
    Widget heading(String title,IconData icon,Color color)=>Container(padding:const EdgeInsets.all(12),color:color.withValues(alpha:.15),child:Row(children:[Icon(icon,color:color),const SizedBox(width:8),Expanded(child:Text(title,style:TextStyle(color:color,fontSize:18,fontWeight:FontWeight.bold)))]));
    Widget panel(String title,IconData icon,Color color,List<Widget> children)=>Card(clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[heading(title,icon,color),Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children))]));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[const Expanded(child:Text('Painel central',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold))),IconButton(onPressed:reload,icon:const Icon(Icons.refresh),tooltip:'Atualizar')]),
      if(groups.isNotEmpty)DropdownButtonFormField<String>(initialValue:selected,isExpanded:true,decoration:const InputDecoration(labelText:'Congregação'),items:[const DropdownMenuItem<String>(value:null,child:Text('Todas as congregações')),for(final g in groups.entries)DropdownMenuItem(value:g.key,child:Text(g.value))],onChanged:(v)=>setState(()=>congregation=v)),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,c){
        final columns=c.maxWidth>=650?3:2;
        return Wrap(spacing:8,runSpacing:8,children:[
          for(final m in [
            (active.length,'Turmas abertas',Icons.groups_outlined,blue,()=>setState(()=>section=3)),
            (sum('total_alunos'),'Matrículas ativas',Icons.people_outline,green,()=>chooseClass(active,1)),
            if(level<=3&&selected==null) (teacherRoster.length,'Professores cadastrados',Icons.person_outline,purple,(){showTeachers();})
            else (active.map((c)=>c['professor_id']).where((id)=>id!=null).toSet().length,'Professores titulares',Icons.person_outline,purple,()=>setState(()=>section=3)),
            (total,'Aulas agendadas',Icons.menu_book_outlined,purple,()=>chooseClass(active,2)),
            (sum('aulas_atrasadas'),'Chamadas atrasadas',Icons.schedule,orange,()=>chooseClass(active.where((c)=>count(c,'aulas_atrasadas')>0).toList(),3)),
            (scoped.fold<int>(0,(n,c)=>n+count(c,'concluidos')),'Matrículas concluídas',Icons.school_outlined,teal,()=>chooseClass(scoped.where((c)=>count(c,'concluidos')>0).toList(),5)),
          ]) SizedBox(width:(c.maxWidth-(columns-1)*8)/columns,child:Card(color:m.$4.withValues(alpha:.09),child:InkWell(onTap:m.$5,child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[Icon(m.$3,color:m.$4),Text('${m.$1}',style:TextStyle(fontSize:26,fontWeight:FontWeight.bold,color:m.$4)),Text(m.$2,textAlign:TextAlign.center)]))))),
        ]);
      }),
      panel('Progresso geral',Icons.fact_check_outlined,blue,[
        Row(children:[SizedBox(width:84,height:84,child:Stack(alignment:Alignment.center,children:[SizedBox.expand(child:CircularProgressIndicator(value:progress,strokeWidth:9,color:green,backgroundColor:Colors.grey.shade300)),Text('${(progress*100).round()}%',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold))])),const SizedBox(width:16),Expanded(child:Text(total==0?'Nenhuma aula agendada.':'$done de $total chamadas confirmadas'))]),
      ]),
      panel('Próximas aulas e chamadas',Icons.calendar_today_outlined,purple,[
        if(agenda.isEmpty)const Text('Nenhuma chamada pendente nas turmas abertas.'),
        for(final c in agenda.take(5))ListTile(contentPadding:EdgeInsets.zero,title:Text(c['proxima_aula']['titulo'].toString()),subtitle:Text("${c['nome']} · ${studyDate(c['proxima_aula']['data'])}"),trailing:const Icon(Icons.chevron_right),onTap:()=>openClass(c,initialTab:3)),
        if(agenda.length>5)TextButton(onPressed:()=>chooseClass(agenda,3),child:const Text('Ver todas as turmas com pendências')),
      ]),
      panel('Ações rápidas',Icons.bolt,blue,[
        LayoutBuilder(builder:(context,c)=>Wrap(spacing:8,runSpacing:8,children:[
          for(final action in <(String,IconData,Color,VoidCallback)>[
            if(canCreateClass)('Nova turma',Icons.add,blue,newClass),
            ('Matricular aluno',Icons.person_add_alt_1,green,()=>chooseClass(active,1)),
            ('Programações',Icons.menu_book_outlined,purple,()=>setState(()=>section=2)),
            ('Biblioteca',Icons.library_books_outlined,purple,()=>setState(()=>section=1)),
            ('Realizar chamada',Icons.fact_check_outlined,green,()=>chooseClass(active,3)),
            ('Acompanhar alunos',Icons.bar_chart,orange,()=>chooseClass(active,4)),
            ('Avaliações e conclusão',Icons.school_outlined,blue,()=>chooseClass(active,5)),
            ('Certificados e batismo',Icons.water_drop_outlined,teal,()=>chooseClass(scoped,5)),
          ]) SizedBox(width:(c.maxWidth-8)/2,child:FilledButton(style:FilledButton.styleFrom(backgroundColor:action.$3,padding:const EdgeInsets.all(12),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),onPressed:action.$4,child:Column(children:[Icon(action.$2),const SizedBox(height:6),Text(action.$1,textAlign:TextAlign.center)]))),
        ])),
      ]),
      panel('Turmas',Icons.groups_outlined,blue,[
        for(final c in active)ListTile(contentPadding:EdgeInsets.zero,title:Text(c['nome'].toString()),subtitle:Text("${c['professor_nome']??''} · ${count(c,'total_alunos')} matrículas"),trailing:const Icon(Icons.chevron_right),onTap:()=>openClass(c)),
        if(active.isEmpty)const Text('Nenhuma turma aberta.'),
        OutlinedButton(onPressed:()=>setState(()=>section=4),child:const Text('Turmas encerradas')),
        TextButton(onPressed:()=>setState(()=>section=5),child:const Text('Meu painel de professor')),
      ]),
    ]);
  }
  @override
  Widget build(BuildContext context){
    final visible=classes.where((c)=>closed(c)==closedClassFilter&&(congregation==null||c['congregacao_id'].toString()==congregation));
    final theme=Theme.of(context);
    const labels=['Visão geral','Biblioteca','Programações','Turmas abertas','Turmas encerradas','Meu painel'];

    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Gestão do discipulado',style:theme.textTheme.headlineSmall),
      OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>CourseOverview(request:widget.request))),icon:const Icon(Icons.grid_view),label:const Text('Progresso e diplomação')),
      const Text('Da conversão ao batismo • ensino e acompanhamento'),
      if(level==4||teacherRegistered||widget.invites>0)
        InvitationTile(count:widget.invites,onTap:()async{
          await showDialog<void>(context:context,builder:(_)=>LessonAccess(request:widget.request));
          if(mounted)widget.onInboxClosed?.call();
        }),
      Text("${widget.profile['nome']??''} · conta #${widget.profile['id']??'—'} · ${widget.profile['cidade']??''}",style:theme.textTheme.bodySmall),
      const SizedBox(height:16),
      if(section!=0) Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>setState(()=>section=0),icon:const Icon(Icons.arrow_back),label:const Text('Voltar à jornada'))),
      const SizedBox(height:12),
      if(loading)const LinearProgressIndicator(),
      if(!loading&&error==null&&classes.isEmpty&&section==0)const Padding(padding:EdgeInsets.only(bottom:8),child:Text('A consulta não encontrou turmas vinculadas a esta conta. Confira a identificação acima.',style:TextStyle(color:Color(0xFF9A4C08),fontWeight:FontWeight.w600))),
      if(error!=null)...[Text(error!,style:TextStyle(color:theme.colorScheme.error)),OutlinedButton(onPressed:reload,child:const Text('Tentar novamente'))],
      if(!loading&&error==null)...[
        if(section==0)...[
          Card(child:ListTile(leading:Icon(teacherRegistered?Icons.verified_user:Icons.school_outlined),title:Text(teacherRegistered?'Cadastro de professor ativo':'Cadastrar-me como professor'),subtitle:const Text('Use seu próprio login para ministrar aulas, sem criar outra conta.'),trailing:teacherRegistered?const Icon(Icons.check_circle,color:Colors.green):null,onTap:teacherRegistered||registeringTeacher?null:registerTeacher)),
          dashboard(),
          OutlinedButton.icon(onPressed:()=>showDialog<void>(context:context,builder:(_)=>CommunicationSent(request:widget.request)),icon:const Icon(Icons.outbox_outlined),label:const Text('Comunicados enviados')),
        ]else if(section==5)...[
          if(teacherError!=null)...[Text(teacherError!),OutlinedButton(onPressed:reload,child:const Text('Recarregar painel'))]
          else TeacherDashboard(data:teacherPanel,onClass:(id){final row=classes.where((c)=>userId(c['id'])==id).firstOrNull;if(row!=null)openClass(row);},onLesson:(lesson)async{final row=classes.where((c)=>userId(c['id'])==userId(lesson['turma_id'])).firstOrNull;if(row!=null)await openClass(row,initialTab:2);},onRefresh:reload,onQuick:(target)async{final active=classes.where((c)=>!closed(c)&&(userId(c['professor_id'])==userId(widget.profile['id'])||userId(c['co_professor_id'])==userId(widget.profile['id']))).toList();if(target==1){setState(()=>section=1);}else if(target==2){await chooseClass(active,2);}else if(target==3){await chooseClass(active,3);}else if(target==4){await chooseClass(active,4);}else if(target==5){await chooseClass(classes.where((c)=>userId(c['professor_id'])==userId(widget.profile['id'])||userId(c['co_professor_id'])==userId(widget.profile['id'])).toList(),5);}},onRegister:teacherRegistered?null:registerTeacher),
        ]else if(section==3||section==4)...[
          Text(labels[section],style:theme.textTheme.titleLarge),
          if(section==3&&canCreateClass)FilledButton.icon(onPressed:newClass,icon:const Icon(Icons.add),label:const Text('Nova turma')),
          if(visible.isEmpty)const Text('Nenhuma turma nesta situação.'),
          for(final c in visible)Card(child:ListTile(leading:Icon(closed(c)?Icons.archive_outlined:Icons.groups_outlined),title:Text(c['nome']?.toString()??'Turma'),
            subtitle:Text([c['curriculo_nome'],c['professor_nome'],c['status'],'${c['total_alunos']??0} aluno(s)'].where((x)=>x!=null).join(' · ')),
            trailing:canCreateClass&&level<=3?PopupMenuButton<String>(tooltip:'Ações da turma',onSelected:(v)async{if(v=='edit'){await manageClass(c);}else if(await studyDelete(context,widget.request,"/nivel4/turmas/${c['id']}",'turma')&&mounted){await reload();}},itemBuilder:(_)=>[const PopupMenuItem(value:'edit',child:Text('Alterar / reabrir')),if(c['status']=='PLANEJAMENTO')const PopupMenuItem(value:'delete',child:Text('Excluir'))]):const Icon(Icons.chevron_right),onTap:()=>openClass(c))),
        ]else...[
          Text(labels[section],style:theme.textTheme.titleLarge),
          Text(section==1?'Aulas avulsas para consulta e edição.':'Sequências de ensino utilizadas pelas turmas.'),
          if(canCreate)Wrap(spacing:8,runSpacing:8,children:[
            if(section==1)FilledButton.icon(onPressed:newLesson,icon:const Icon(Icons.add),label:const Text('Nova aula')),
            if(section==2)...[FilledButton.icon(onPressed:()=>editCurriculum(),icon:const Icon(Icons.add),label:const Text('Nova programação')),OutlinedButton.icon(onPressed:importLessons,icon:const Icon(Icons.library_add_outlined),label:const Text('Importar programação'))],
          ]),
          if((section==1?library:programs).isEmpty)const Text('Nenhum conteúdo nesta área.'),
          for(final c in (section==1?library:programs))Card(child:ListTile(leading:const Icon(Icons.menu_book_outlined),title:Text(c['nome']?.toString()??'Programação'),
            subtitle:Text("${c['licoes']??0} aulas · ${c['padrao']==true?'Padrão da denominação':'Local'}${c['ativo']==false||c['desativado_na_cidade']==true?' · Inativa':''}"),
            trailing:section==2&&c['editavel']==true?PopupMenuButton<String>(tooltip:'Ações da programação',onSelected:(v)async{if(v=='edit'){await editCurriculum(c);}else if(await studyDelete(context,widget.request,"/discipulado/curriculos/${c['id']}",'programação')&&mounted){await reload();}},itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Alterar')),PopupMenuItem(value:'delete',child:Text('Excluir'))]):const Icon(Icons.chevron_right),onTap:()=>openCurriculum(c))),
        ],
      ],
    ]);
  }
}
class StudyFields extends StatefulWidget{
  const StudyFields({super.key,required this.title,required this.initial,required this.labels,required this.requiredKeys,required this.save,this.numbers=const {},this.extra,this.submitLabel='Salvar'});
  final String title;
  final Map<String,dynamic> initial;
  final Map<String,String> labels;
  final Set<String> requiredKeys,numbers;
  final Widget? extra;
  final String submitLabel;
  final Future<void> Function(Map<String,dynamic>) save;
  @override
  State<StudyFields> createState()=>_StudyFieldsState();
}
class _StudyFieldsState extends State<StudyFields>{
  final form=GlobalKey<FormState>();
  late final Map<String,TextEditingController> fields;
  bool saving=false;
  String? error;
  @override
  void initState(){super.initState();fields={for(final k in widget.labels.keys)k:TextEditingController(text:widget.initial[k]?.toString()??'')};}
  @override
  void dispose(){for(final c in fields.values){c.dispose();}super.dispose();}
  Future<void> submit()async{
    if(saving||!(form.currentState?.validate()??false))return;
    setState((){saving=true;error=null;});
    try{
      await widget.save({for(final e in fields.entries)e.key:widget.numbers.contains(e.key)?int.tryParse(e.value.text):e.value.text.trim()});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:Text(widget.title),
    content:SizedBox(width:500,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(widget.extra!=null)widget.extra!,
      for(final e in widget.labels.entries)Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(
        controller:fields[e.key],enabled:!saving,obscureText:e.key=='senha',decoration:InputDecoration(labelText:e.value),
        keyboardType:widget.numbers.contains(e.key)?TextInputType.number:TextInputType.multiline,maxLines:widget.numbers.contains(e.key)||e.key=='nome'||e.key=='titulo'||e.key=='senha'||e.key=='email'?1:3,
        validator:(v){
          if(widget.requiredKeys.contains(e.key)&&(v??'').trim().isEmpty)return 'Campo obrigatório.';
          if(widget.numbers.contains(e.key)&&int.tryParse(v??'')==null)return 'Informe um número inteiro.';
          return null;
        })),
      if(error!=null)Text(error!),
      if(saving)const LinearProgressIndicator(),
    ])))),
    actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving?null:submit,child:Text(widget.submitLabel))],
  ));
}
class CurriculumDetail extends StatefulWidget{
  const CurriculumDetail({super.key,required this.id,required this.request,required this.upload,required this.resolve});
  final String id;
  final UserRequest request;
  final MaterialUpload upload;
  final MaterialLink resolve;
  @override
  State<CurriculumDetail> createState()=>_CurriculumDetailState();
}
class _CurriculumDetailState extends State<CurriculumDetail>{
  Map<String,dynamic> data={};
  bool loading=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('/discipulado/curriculos/${widget.id}','GET',null);if(mounted){setState(()=>data=r);}}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> editQuestions(Map<String,dynamic> l)async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>QuestionBank(lesson:l,request:widget.request));
    if(mounted&&saved==true)await load();
  }
  Future<void> edit({Map<String,dynamic>? module,Map<String,dynamic>? lesson,bool isLesson=false})async{
    final row=isLesson?lesson:module;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StudyFields(
      title:isLesson?'Lição':'Módulo',initial:row??{},
      labels:isLesson?const {'titulo':'Tema *','objetivo':'Objetivo','versiculos':'Versículos','resumo':'Explicação','tarefa':'Tarefa do aluno','video_url':'Link do vídeo','slides_url':'Link dos slides'}:const {'nome':'Nome *','descricao':'Descrição'},
      requiredKeys:isLesson?const {'titulo'}:const {'nome'},
      save:(b)async{
        final path=isLesson?(lesson==null?'/discipulado/modulos/${module!['id']}/licoes':'/discipulado/licoes/${lesson['id']}'):
          (module==null?'/discipulado/curriculos/${widget.id}/modulos':'/discipulado/modulos/${module['id']}');
        await widget.request(path,row==null?'POST':'PUT',b);
      },
    ));
    if(mounted&&saved==true)await load();
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(data['nome']?.toString()??'Currículo'),
    content:SizedBox(width:600,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      if(loading)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
      if(!loading&&error==null)...[
        Text(data['descricao']?.toString()??''),
        Text('Frequência mínima: ${data['frequencia_minima']??'—'}% · Nota mínima: ${data['nota_minima']??'—'}%'),
        if(data['editavel']==true)OutlinedButton.icon(onPressed:()=>edit(),icon:const Icon(Icons.add),label:const Text('Novo módulo')),
        for(final m in studyRows(data['modulos']))...[
          const Divider(),
          ListTile(contentPadding:EdgeInsets.zero,title:Text('${m['ordem']??''}. ${m['nome']??''}',style:const TextStyle(fontWeight:FontWeight.bold)),
            subtitle:Text(m['descricao']?.toString()??''),trailing:data['editavel']==true?PopupMenuButton<String>(tooltip:'Ações do módulo',onSelected:(v)async{if(v=='edit'){await edit(module:m);}else if(await studyDelete(context,widget.request,"/discipulado/modulos/${m['id']}",'módulo')&&mounted){await load();}},itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Alterar')),PopupMenuItem(value:'delete',child:Text('Excluir'))]):null),
          for(final l in studyRows(m['licoes']))ExpansionTile(title:Text('${l['ordem']??''}. ${l['titulo']??''}'),children:[
            Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              for(final k in ['objetivo','versiculos','resumo','tarefa'])if(l[k]!=null&&l[k].toString().isNotEmpty)...[Text(const {'objetivo':'Objetivo','versiculos':'Referências bíblicas','resumo':'Explicação','tarefa':'Tarefa do aluno'}[k]!,style:const TextStyle(fontWeight:FontWeight.bold)),SelectableText(l[k].toString()),const SizedBox(height:8)],
              LessonMaterials(key:ValueKey(l['id']),lesson:l,request:widget.request,upload:widget.upload,resolve:widget.resolve,editable:data['editavel']==true,onChanged:load),
              if(data['editavel']==true)OutlinedButton.icon(onPressed:()=>editQuestions(l),icon:const Icon(Icons.quiz_outlined),label:Text('Perguntas da lição (${studyRows(l['perguntas']).length})')),
              if(data['editavel']==true)...[OutlinedButton(onPressed:()=>edit(module:m,lesson:l,isLesson:true),child:const Text('Alterar aula')),TextButton.icon(onPressed:()async{if(await studyDelete(context,widget.request,"/discipulado/licoes/${l['id']}",'aula')&&mounted)await load();},icon:const Icon(Icons.delete_outline),label:const Text('Excluir aula'))],
            ])),
          ]),
          if(data['editavel']==true)TextButton.icon(onPressed:()=>edit(module:m,isLesson:true),icon:const Icon(Icons.add),label:const Text('Nova aula')),
        ],
      ],
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))],
  );
}
class NewClassForm extends StatefulWidget{
  const NewClassForm({super.key,required this.curricula,required this.request,required this.read,required this.profile,this.canCreateCurriculum=false});
  final List<Map<String,dynamic>> curricula;
  final bool canCreateCurriculum;
  final UserRequest request;
  final UserList read;
  final Map<String,dynamic> profile;
  @override
  State<NewClassForm> createState()=>_NewClassFormState();
}
class _NewClassFormState extends State<NewClassForm>{
  String model='CONTINUO';
  final name=TextEditingController(), minimum=TextEditingController(text:'2');
  List<Map<String,dynamic>> teachers=[],congs=[],cityRows=[];
  late List<Map<String,dynamic>> curriculumRows;
  String? curriculum,teacher,assistant,cong,error;
  DateTime start=DateTime.now();
  DateTime? end;
  bool loading=true,saving=false;
  @override
  void initState(){super.initState();curriculumRows=widget.curricula;load();}
  @override
  void dispose(){name.dispose();minimum.dispose();super.dispose();}
  Future<void> load()async{
    try{
      final city=userId(widget.profile['cidade_id']);
      if(city==null)throw Exception('Seu usuário precisa ter uma cidade de atuação.');
      final cities=await widget.read('/estrutura/cidades');
      final own=widget.profile;
      final us=userLevel(own['nivel'])<=3?studyRows((await widget.request('/nivel4/professores','GET',null))['professores']):[own];
      if(mounted){setState((){
        cityRows=cities;
        congs=studyRows(cities.where((c)=>userId(c['id'])==city).firstOrNull?['congregacoes']);
        teachers=us.where((u)=>userId(u['cidade_id'])==city&&u['ativo']!=false).toList();
        teacher=teachers.any((p)=>userId(p['id'])==userId(own['id']))?userId(own['id']):null;
      });}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Widget select(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?> change,{bool optional=false})=>Padding(
    padding:const EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(key:ValueKey('$label-$value'),initialValue:value,isExpanded:true,decoration:InputDecoration(labelText:label),
      items:[if(optional)const DropdownMenuItem(value:'',child:Text('Sem seleção')),...rows.map((x)=>DropdownMenuItem(value:userId(x['id']),child:Text(x['nome']?.toString()??'',overflow:TextOverflow.ellipsis)))],
      onChanged:saving||loading?null:(v)=>change(userId(v))));
  Future<void> addLinked(String kind)async{
    if(saving||loading)return;
    final city=userId(widget.profile['cidade_id']);
    setState(()=>loading=true);
    try{
      if(kind=='curriculo'){
        String? created;
        final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StudyFields(
          title:'Novo currículo',initial:const {'frequencia_minima':75,'nota_minima':70,'tentativas_prova':2},
          labels:const {'nome':'Nome *','descricao':'Descrição','frequencia_minima':'Frequência mínima (%)','nota_minima':'Nota mínima (%)','tentativas_prova':'Tentativas de prova'},
          requiredKeys:const {'nome'},numbers:const {'frequencia_minima','nota_minima','tentativas_prova'},
          save:(b)async{final r=await widget.request('/discipulado/curriculos','POST',b);created=userId(r['id']);}));
        if(!mounted||saved!=true||created==null)return;
        final r=await widget.request('/discipulado/curriculos','GET',null);
        if(mounted){setState((){curriculumRows=studyRows(r['curriculos']);curriculum=curriculumRows.any((x)=>userId(x['id'])==created)?created:null;});}
      }else{
        final id=await (kind=='congregacao'?quickStructure(context,widget.read,widget.request,widget.profile,'congregacao',city:city):
          quickUser(context,widget.read,widget.request,widget.profile,city:city,preferredLevel:4));
        if(!mounted||id==null)return;
        if(kind=='congregacao'){
          final rows=await widget.read('/estrutura/cidades');
          if(mounted){setState((){cityRows=rows;congs=studyRows(rows.where((x)=>userId(x['id'])==city).firstOrNull?['congregacoes']);cong=congs.any((x)=>userId(x['id'])==id)?id:null;});}
        }else{
          final rows=studyRows((await widget.request('/nivel4/professores','GET',null))['professores']);
          if(mounted){setState((){
            teachers=rows.where((x)=>userId(x['cidade_id'])==city).toList();
            if(teachers.any((x)=>userId(x['id'])==id)){if(kind=='auxiliar'){if(teacher!=id){assistant=id;}}else{teacher=id;if(assistant==id){assistant=null;}}}
          });}
        }
      }
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> save()async{
    if(saving||loading)return;
    final count=int.tryParse(minimum.text.trim());
    if(count==null||count<1||count>500||end!=null&&end!.isBefore(start)){setState(()=>error='Confira a quantidade mínima e o período da turma.');return;}
    if(name.text.trim().isEmpty||curriculum==null||teacher==null){setState(()=>error='Informe nome, currículo e professor.');return;}
    setState((){saving=true;error=null;});
    try{
      await widget.request('/nivel4/turmas','POST',{'modelo':model,'nome':name.text.trim(),'curriculo_id':curriculum,'professor_id':teacher,'co_professor_id':assistant,'congregacao_id':cong,'data_inicio':isoDate(start),'data_fim':end==null?null:isoDate(end!),'minimo_alunos':count});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:const Text('Nova turma'),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(loading)const LinearProgressIndicator(),
      DropdownButtonFormField<String>(initialValue:model,isExpanded:true,decoration:const InputDecoration(labelText:'Modelo de discipulado'),
      items:const [DropdownMenuItem(value:'CONTINUO',child:Text('Contínuo')),DropdownMenuItem(value:'CICLO',child:Text('Por ciclo'))],
      onChanged:saving?null:(v)=>setState(()=>model=v!)),
    Text(model=='CONTINUO'?'Entrada livre. Conclusão por lições e tarefas validadas.':'Conclusão com lições, tarefas, frequência e prova.'),
    TextField(controller:name,enabled:!saving,decoration:const InputDecoration(labelText:'Nome da turma *')),
      const SizedBox(height:12),
      select('Programação de aulas *',curriculum,curriculumRows.where((c)=>c['ativo']!=false&&c['desativado_na_cidade']!=true).toList(),(v)=>setState(()=>curriculum=v)),
      if(widget.canCreateCurriculum)quickButton('Cadastrar currículo',loading||saving?null:()=>addLinked('curriculo')),
      select('Professor *',teacher,teachers,(v)=>setState((){teacher=v;if(assistant==v){assistant=null;}})),
      if(userLevel(widget.profile['nivel'])==3&&canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar professor',loading||saving||widget.profile['cidade_id']==null?null:()=>addLinked('professor')),
      select('Professor auxiliar',assistant,teachers.where((u)=>userId(u['id'])!=teacher).toList(),(v)=>setState(()=>assistant=v),optional:true),
      if(userLevel(widget.profile['nivel'])==3&&canQuick(widget.profile,'usuarios.gerenciar'))quickButton('Cadastrar / localizar auxiliar',loading||saving||widget.profile['cidade_id']==null?null:()=>addLinked('auxiliar')),
      TextField(controller:minimum,enabled:!saving,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Mínimo de alunos')),
      const SizedBox(height:12),
      CityFields(cities:cityRows,value:userId(widget.profile['cidade_id']),onChanged:null),
      select('Congregação',cong,congs,(v)=>setState(()=>cong=v),optional:true),
      if(userLevel(widget.profile['nivel'])==1)quickButton('Cadastrar congregação',loading||saving||widget.profile['cidade_id']==null?null:()=>addLinked('congregacao')),
      OutlinedButton(onPressed:saving?null:()async{final d=await showDatePicker(context:context,initialDate:start,firstDate:DateTime(2000),lastDate:DateTime(2100));if(mounted&&d!=null)setState(()=>start=d);},child:Text('Início: ${isoDate(start)}')),
      OutlinedButton(onPressed:saving?null:()async{final d=await showDatePicker(context:context,initialDate:end??start,firstDate:DateTime(2000),lastDate:DateTime(2100));if(mounted&&d!=null){setState(()=>end=d);}},child:Text('Término: ${end==null?'Não definido':isoDate(end!)}')),
      if(error!=null)Text(error!),
    ]))),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving||loading||teacher==null?null:save,child:const Text('Cadastrar'))],
  ));
}

class ClassDetail extends StatefulWidget{
  const ClassDetail({super.key,this.initialTab=0,required this.row,required this.request,required this.read,required this.profile,required this.upload,required this.resolve});
  final Map<String,dynamic> row,profile;
  final int initialTab;
  final UserRequest request;
  final UserList read;
  final MaterialUpload upload;
  final MaterialLink resolve;
  @override
  State<ClassDetail> createState()=>_ClassDetailState();
}
class _ClassDetailState extends State<ClassDetail>{
  String? expandedLesson;
  List<Map<String,dynamic>> students=[],lessons=[];
  bool loading=true;
  late int tab=widget.initialTab;
  bool get showStudents=>tab==1;
  bool get archived=>['CONCLUIDA','CANCELADA'].contains(widget.row['status']);
  String? error;
  String get path=>'/nivel4/turmas/${widget.row['id']}';
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{
      final results=await Future.wait([widget.request('$path/alunos','GET',null),widget.request('$path/aulas','GET',null)]);
      if(mounted){setState((){students=studyRows(results[0]['alunos']);lessons=studyRows(results[1]['aulas']);});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> enroll()async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>EnrollmentForm(
      read:widget.read,city:userId(widget.row['cidade_id']),turmaId:userId(widget.row['id']),request:widget.request,profile:widget.profile,save:(id)async{await widget.request('$path/alunos','POST',{'pessoa_id':id});}));
    if(mounted&&saved==true)await load();
  }
  Future<void> schedule([Map<String,dynamic>? lesson])async{
    if(!await ensureStudyTeacher(context,widget.request)||!mounted)return;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>LessonSchedule(
      request:widget.request,curriculum:widget.row['curriculo_id'].toString(),continuous:widget.row['modelo']=='CONTINUO',history:lessons,lesson:lesson,path:lesson==null?'$path/aulas':"/nivel4/aulas/${lesson['id']}/agendamento"));
    if(mounted&&saved==true)await load();
  }
  Future<void> communicate(String type,dynamic id,String name)async{
    final n=await showDialog<dynamic>(context:context,barrierDismissible:false,builder:(_)=>CommunicationCompose(request:widget.request,type:type,destination:id.toString(),name:name));
    if(mounted&&n!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Comunicado enviado a $n aluno(s).')));
  }
  Future<void> enableAccess(Map<String,dynamic> row)async{
    var person=Map<String,dynamic>.from(row);
    var edited=false;
    Map<String,dynamic>? invitation;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StudyFields(title:'Convidar aluno',submitLabel:'Gerar convite',initial:const {},labels:const {},requiredKeys:const {},extra:StatefulBuilder(builder:(ctx,refresh)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(person['nome']?.toString()??'Aluno',style:const TextStyle(fontWeight:FontWeight.bold)),
      Text('E-mail: ${person['email']??'Não informado'}'),
      Text('CPF: ${person['cpf']??'Não informado'}'),
      if(canQuick(widget.profile,'pessoas.editar',maxLevel:4)&&person['pessoa_id']!=null)
        OutlinedButton.icon(icon:const Icon(Icons.edit_outlined),label:const Text('Alterar cadastro do aluno'),onPressed:()async{
          final id=person['pessoa_id'].toString();
          try{
            final record=await widget.request('/pessoas/$id','GET',null);
            if(!ctx.mounted)return;
            final changed=await showDialog<bool>(context:ctx,barrierDismissible:false,builder:(_)=>PersonForm(read:widget.read,profile:widget.profile,initial:record,request:widget.request,save:(data)async{await widget.request('/pessoas/$id','PUT',data);}));
            if(changed==true){
              edited=true;
              final updated=await widget.request('/pessoas/$id','GET',null);
              if(ctx.mounted)refresh(()=>person={...person,...updated,'pessoa_id':id});
            }
          }catch(e){if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content:Text(e.toString())));}
        }),
      const SizedBox(height:12),
      const Text('Informe celular válido com DDD ou e-mail. O aluno poderá entrar com CPF ou e-mail cadastrado e criar sua própria senha pelo convite.'),
    ])),save:(b)async{invitation=await widget.request('/nivel4/alunos/${row['id']}/acesso','POST',b);}));
    if(mounted&&saved==true&&invitation?['codigo']!=null){
      final code=invitation!['codigo'].toString();
      final phone=(invitation!['telefone']??'').toString();
      final email=(invitation!['email']??'').toString();
      final message='Olá, ${person['nome']??'aluno'}! Você recebeu um convite para acessar o IDE+.\nAtive seu acesso diretamente: https://ide-plus.onrender.com/?convite=$code\nCódigo de acesso: $code\nVálido por 48 horas. Crie sua própria senha. Não compartilhe este código.';
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Convite gerado com sucesso!'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Código individual de acesso — válido por 48 horas. O aluno criará sua própria senha.'),
          const SizedBox(height:12),
          SelectableText(code,style:const TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:16),
          if(phone.isNotEmpty)FilledButton.icon(icon:const Icon(Icons.chat),label:const Text('Enviar pelo WhatsApp'),onPressed:()async{
            final uri=Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(message)}');
            try{
              final opened=await launchUrl(uri,mode:LaunchMode.externalApplication,webOnlyWindowName:'_blank');
              if(!opened&&ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Não foi possível abrir o WhatsApp. Copie o código.')));
            }catch(e){if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Não foi possível abrir o WhatsApp. Copie o código.')));}
          }),
          if(email.isNotEmpty)FilledButton.icon(icon:const Icon(Icons.email_outlined),label:const Text('Enviar por e-mail'),onPressed:()async{
            final uri=Uri.parse('mailto:$email?subject=${Uri.encodeComponent('Convite IDE+')}&body=${Uri.encodeComponent(message)}');
            try{
              final opened=await launchUrl(uri);
              if(!opened&&ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Não foi possível abrir o e-mail. Copie o código.')));
            }catch(e){if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Não foi possível abrir o e-mail. Copie o código.')));}
          }),
          OutlinedButton.icon(icon:const Icon(Icons.copy),label:const Text('Copiar código'),onPressed:()async{
            await Clipboard.setData(ClipboardData(text:code));
            if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Código copiado.')));
          }),
        ])),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))],
      ));
    }
    if(mounted&&edited&&saved!=true)await load();
    if(mounted&&saved==true)await load();
  }
  Future<void> assessment(Map<String,dynamic> row)async{
    final changed=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StudentAssessment(student:row,request:widget.request));
    if(mounted&&changed==true)await load();
  }
  Future<void> prepareLesson(Map<String,dynamic> row)async{
    if(!await ensureStudyTeacher(context,widget.request)||!mounted)return;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>LessonContentEditor(lesson:row,request:widget.request));
    if(mounted&&saved==true)await load();
  }
  Future<void> attendance(Map<String,dynamic> row)async{
    if(!await ensureStudyTeacher(context,widget.request)||!mounted)return;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>AttendanceForm(
      request:widget.request,lesson:row));
    if(mounted&&saved==true)await load();
  }
  Widget action(String label,IconData icon,Color color,VoidCallback callback)=>FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:color,foregroundColor:Colors.white,padding:const EdgeInsets.symmetric(vertical:14,horizontal:12)),onPressed:callback,icon:Icon(icon),label:Text(label));
  void results()=>showDialog<void>(context:context,builder:(_)=>ClassResults(path:path,request:widget.request));
  void diary()=>showDialog<void>(context:context,builder:(_)=>ClassDiary(path:path,request:widget.request));
  void materials()=>showDialog<void>(context:context,builder:(_)=>CurriculumDetail(id:widget.row['curriculo_id'].toString(),request:widget.request,upload:widget.upload,resolve:widget.resolve));
  @override
  Widget build(BuildContext context){
    const blue=Color(0xFF175DA8),purple=Color(0xFF6542A6),green=Color(0xFF176B42),orange=Color(0xFF9A4C08),teal=Color(0xFF087C83);
    final timeline=[...lessons]..sort((a,b){
      final date=studyDate(a['data_aula']).compareTo(studyDate(b['data_aula']));
      if(date!=0)return date;
      final hour=(a['hora_inicio']??'').toString().compareTo((b['hora_inicio']??'').toString());
      if(hour!=0)return hour;
      return (int.tryParse('${a['id']}')??0).compareTo(int.tryParse('${b['id']}')??0);
    });
    final done=lessons.where((l)=>l['professora_confirmou']==true).length;
    final pending=lessons.where((l)=>l['professora_confirmou']!=true).firstOrNull;
    final next=students.isEmpty?1:lessons.isEmpty?2:pending!=null?3:4;
    return Scaffold(
      appBar:AppBar(backgroundColor:const Color(0xFF142B50),foregroundColor:Colors.white,title:Text(widget.row['nome']?.toString()??'Turma'),leading:IconButton(icon:const Icon(Icons.arrow_back),onPressed:()=>Navigator.pop(context))),
      body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1000),child:Column(children:[
        Padding(padding:const EdgeInsets.all(10),child:Wrap(spacing:6,runSpacing:6,children:[
          for(final t in [(0,'Início',Icons.home_outlined,blue),(1,'Alunos',Icons.people_outline,blue),(2,'Aulas',Icons.menu_book_outlined,purple),(3,'Chamada',Icons.fact_check_outlined,green),(4,'Acompanhar',Icons.bar_chart,orange),(5,'Conclusão',Icons.school_outlined,teal)])
            ChoiceChip(avatar:Icon(t.$3,color:tab==t.$1?Colors.white:t.$4,size:18),label:Text(t.$2,style:TextStyle(color:tab==t.$1?Colors.white:t.$4)),selected:tab==t.$1,selectedColor:t.$4,showCheckmark:false,onSelected:(_)=>setState(()=>tab=t.$1)),
        ])),
        const Divider(height:1),
        Expanded(child:ListView(padding:const EdgeInsets.all(14),children:[
          if(tab==0&&!loading&&error==null)...[
            LayoutBuilder(builder:(context,limits){
              final wide=limits.maxWidth>=760;
              final ordered=[...lessons]..sort((a,b)=>(a['data_aula']??'').toString().compareTo((b['data_aula']??'').toString()));
              final last=ordered.where((l)=>l['professora_confirmou']==true).lastOrNull;
              final present=last==null?null:int.tryParse(last['presentes'].toString());
              final absent=last==null?null:int.tryParse(last['faltas'].toString());
              final ratio=lessons.isEmpty?0.0:done/lessons.length;
              Widget panel(String title,IconData icon,Color color,List<Widget> children)=>Card(clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Container(color:color.withValues(alpha:.14),padding:const EdgeInsets.all(12),child:Row(children:[Icon(icon,color:color),const SizedBox(width:8),Expanded(child:Text(title,style:TextStyle(fontWeight:FontWeight.bold,fontSize:17,color:color)))])),
                Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children)),
              ]));
              Widget metric(String label,String value,IconData icon,Color color)=>Container(padding:const EdgeInsets.all(9),decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(12)),child:Column(children:[Icon(icon,color:color),Text(value,style:TextStyle(fontSize:24,fontWeight:FontWeight.bold,color:color)),Text(label,textAlign:TextAlign.center,style:const TextStyle(fontSize:12))]));
              Widget pair(Widget left,Widget right)=>wide?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:left),const SizedBox(width:8),Expanded(child:right)]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[left,right]);
              Widget tile(String label,IconData icon,Color color,VoidCallback? callback)=>SizedBox(width:wide?112:(limits.maxWidth-48)/2,child:FilledButton(style:FilledButton.styleFrom(backgroundColor:color,foregroundColor:Colors.white,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),padding:const EdgeInsets.all(10)),onPressed:callback,child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(icon,size:27),const SizedBox(height:6),Text(label,textAlign:TextAlign.center)])));
              final progress=panel('Progresso da turma',Icons.fact_check_outlined,blue,[
                Row(children:[SizedBox(width:84,height:84,child:Stack(alignment:Alignment.center,children:[SizedBox.expand(child:CircularProgressIndicator(value:ratio,strokeWidth:9,color:green,backgroundColor:Colors.black12)),Text('${(ratio*100).round()}%',style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold))])),const SizedBox(width:12),Expanded(child:Text('$done de ${lessons.length} chamadas registradas',style:const TextStyle(fontWeight:FontWeight.w600)))]),
                const SizedBox(height:12),Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:metric('Alunos','${students.length}',Icons.people_outline,green)),const SizedBox(width:5),Expanded(child:metric('Presentes',present?.toString()??'—',Icons.check_circle_outline,blue)),const SizedBox(width:5),Expanded(child:metric('Faltas',absent?.toString()??'—',Icons.cancel_outlined,Colors.red.shade700))]),const Text('Presenças e faltas da última chamada registrada.',style:TextStyle(fontSize:11)),
              ]);
              final nextPanel=panel('Próximo passo',Icons.event_note,purple,[
                Text(archived?'Turma encerrada':next==3?(pending?['licao_titulo']?.toString()??'Aula pendente'):['','Matricular alunos','Agendar aula','Fazer chamada','Acompanhar resultados'][next],style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
                const SizedBox(height:10),
                if(!archived)action(next==3?'Abrir aula e chamada':'Continuar',Icons.play_arrow,purple,(){if(next==3&&pending!=null){attendance(pending);}else{setState(()=>tab=next);}}),
              ]);
              final steps=panel('Passo a passo da turma',Icons.format_list_numbered,blue,[
                for(final t in [(1,'Matricular alunos','Vincule os alunos à turma.',students.isNotEmpty),(2,'Programar aulas','Defina as datas.',lessons.isNotEmpty),(3,'Realizar aulas','Registre as chamadas.',lessons.isNotEmpty&&done==lessons.length),(4,'Acompanhar','Confira os resultados.',false),(5,'Concluir','Revise e encaminhe ao pastor.',widget.row['status']=='CONCLUIDA')])
                  ListTile(contentPadding:EdgeInsets.zero,leading:CircleAvatar(backgroundColor:t.$4?green:next==t.$1?blue:Colors.grey.shade600,foregroundColor:Colors.white,child:t.$4?const Icon(Icons.check):Text('${t.$1}')),title:Text(t.$2,style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text(t.$3),onTap:()=>setState(()=>tab=t.$1)),
              ]);
              final quick=panel('Ações rápidas',Icons.bolt,blue,[
                Wrap(spacing:8,runSpacing:8,children:[
                  tile('Matricular alunos',Icons.person_add_alt_1,blue,archived?null:enroll),
                  tile('Agendar aula',Icons.event_note,orange,archived?null:schedule),
                  tile('Fazer chamada',Icons.fact_check_outlined,green,archived?null:()=>setState(()=>tab=3)),
                  tile('Diário de classe',Icons.table_chart_outlined,purple,diary),
                  tile('Comunicado',Icons.mail_outline,Colors.pink.shade700,()=>communicate('TURMA',widget.row['id'],widget.row['nome'].toString())),
                  tile('Materiais',Icons.library_books_outlined,teal,materials),
                ]),
                if(userLevel(widget.profile['nivel'])<=3&&widget.row['congregacao_id']!=null)TextButton(onPressed:()=>communicate('CONGREGACAO',widget.row['congregacao_id'],'Congregação desta turma'),child:const Text('Comunicado para congregação')),
              ]);
              final schedulePanel=panel('Aulas da turma (${lessons.length})',Icons.menu_book_outlined,blue,[
                if(ordered.isEmpty)const Text('Nenhuma aula agendada.'),
                for(final l in ordered)ListTile(contentPadding:EdgeInsets.zero,leading:Icon(l['professora_confirmou']==true?Icons.check_circle:Icons.event_note,color:l['professora_confirmou']==true?green:blue),title:Text(l['licao_titulo']?.toString()??'Aula'),subtitle:Text('${studyDate(l['data_aula'])} · ${l['professora_confirmou']==true?'Chamada registrada':'Pendente'}'),trailing:const Icon(Icons.chevron_right),onTap:archived?null:()=>attendance(l)),
                TextButton(onPressed:()=>setState(()=>tab=2),child:const Text('Gerenciar aulas')),
              ]);
              return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text('${widget.row['curriculo_nome']??''} · ${widget.row['professor_nome']??''}',style:Theme.of(context).textTheme.titleMedium),
                const SizedBox(height:8),pair(progress,nextPanel),
                if(wide)Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(flex:2,child:steps),Expanded(flex:3,child:Column(children:[quick,schedulePanel]))])else ...[quick,steps,schedulePanel],
                panel('Resumo da turma',Icons.bar_chart,teal,[
                  Row(children:[Expanded(child:metric('Com nota','${students.where((s)=>s['nota_prova']!=null).length}',Icons.quiz_outlined,blue)),const SizedBox(width:8),Expanded(child:metric('Concluídos','${students.where((s)=>s['status']=='CONCLUIDO').length}',Icons.school_outlined,purple))]),
                  const SizedBox(height:8),action('Consultar frequência e avaliações',Icons.bar_chart,teal,results),
                ]),
              ]);
            }),
          ],
          if(tab==1)...[
            Text('1. Alunos matriculados (${students.length})',style:Theme.of(context).textTheme.titleLarge),
            const Text('Matricule pessoas existentes. Toque no aluno sem acesso para habilitá-lo, quando permitido.'),
            if(!archived&&!loading&&error==null)action('Matricular aluno',Icons.person_add_alt_1,blue,enroll),
          ],
          if(tab==2)...[
            if(!loading&&error==null)...[
              Text('${lessons.length} ${lessons.length==1?'aula':'aulas'} · $done com chamada',
                style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700,color:Color(0xff142b50))),
              const SizedBox(height:8),
              Row(children:[
                if(!archived)Expanded(child:action('Agendar aula',Icons.add,purple,schedule)),
                if(!archived)const SizedBox(width:8),
                Expanded(child:OutlinedButton.icon(onPressed:materials,icon:const Icon(Icons.menu_book_outlined,size:18),label:const Text('Materiais'))),
              ]),
            ],
          ],
          if(tab==3)...[
            Text('3. Registro de frequência',style:Theme.of(context).textTheme.titleLarge),
            lessonStep('Frequência da turma','Na modalidade híbrida, a entrada pelo IDE+ registra a presença. Confira os demais alunos e salve a chamada.',Icons.fact_check_outlined,green),
            if(!archived&&!loading&&error==null&&pending!=null)action('Abrir chamada pendente',Icons.fact_check_outlined,green,()=>attendance(pending)),
          ],
          if(tab==4||tab==5)...[
            Text(tab==4?'4. Acompanhamento':'5. Conclusão do discipulado',style:Theme.of(context).textTheme.titleLarge),
            Text(tab==4?'Confira frequência, notas e histórico dos alunos.':'Revise os resultados individuais antes do encerramento. O registro do batismo cabe ao pastor responsável.'),
            action('Frequência e desempenho',Icons.bar_chart,orange,results),
            OutlinedButton.icon(onPressed:diary,icon:const Icon(Icons.table_chart_outlined),label:const Text('Diário de classe')),
            if(tab==5)OutlinedButton.icon(onPressed:()=>setState(()=>tab=1),icon:const Icon(Icons.quiz_outlined),label:const Text('Revisar avaliações dos alunos')),
          ],
          const SizedBox(height:10),
      if(loading)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
      if(!loading&&error==null&&(tab==1||tab==2||tab==3))...[
        if(showStudents)...[
          if(students.isEmpty)const Text('Nenhum aluno matriculado.'),
          for(final s in students)Card(child:Column(children:[ListTile(contentPadding:EdgeInsets.symmetric(horizontal:8),leading:const Icon(Icons.person_outline),title:Text(s['nome']?.toString()??'Aluno'),
            trailing:Wrap(spacing:0,children:[if(s['acesso_vinculado']==true)IconButton(tooltip:'Enviar comunicado',onPressed:()=>communicate('ALUNO',s['id'],s['nome'].toString()),icon:const Icon(Icons.mail_outline)),IconButton(tooltip:'Avaliação do aluno',onPressed:()=>assessment(s),icon:const Icon(Icons.quiz_outlined))]),onTap:userLevel(widget.profile['nivel'])<=4&&s['acesso_vinculado']!=true?()=>enableAccess(s):null),
            Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:CourseGrid(student:s)),
          ])),
        ]else...[
          if(lessons.isEmpty)const Text('Nenhuma aula cadastrada.'),
          for(final (index,l) in timeline.indexed.toList().reversed)
            LessonSummary(
              key:ValueKey(l['id']),number:index+1,lesson:l,
              expanded:expandedLesson==userId(l['id']),
              toggle:()=>setState(()=>expandedLesson=expandedLesson==userId(l['id'])?null:userId(l['id'])),
              menu:PopupMenuButton<String>(tooltip:'Ações da aula',enabled:!archived,onSelected:(v)async{if(v=='edit'){await schedule(l);}else if(v=='attendance'){await attendance(l);}else if(await studyDelete(context,widget.request,"/nivel4/aulas/${l['id']}${v=='call'?'/chamada':''}",v=='call'?'chamada':'aula agendada')&&mounted){await load();}},itemBuilder:(_)=>[const PopupMenuItem(value:'edit',child:Text('Alterar aula')),PopupMenuItem(value:'attendance',child:Text(l['professora_confirmou']==true?'Alterar chamada':'Registrar chamada')),if(l['professora_confirmou']==true||(int.tryParse(l['presencas'].toString())??0)>0)const PopupMenuItem(value:'call',child:Text('Excluir chamada')),const PopupMenuItem(value:'delete',child:Text('Excluir aula'))]),
            details:(_)=>Padding(padding:const EdgeInsets.fromLTRB(12,0,12,12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              lessonStep(lessonSourceLabel(l['fonte_conteudo']),l['conteudo_aula']?.toString()??'Consulte o conteúdo e os materiais da lição.',Icons.menu_book_outlined,lessonSourceColor(l['fonte_conteudo'])),
              if(!archived&&(userId(widget.profile['id'])==userId(widget.row['professor_id'])||userLevel(widget.profile['nivel'])<=3))
                OutlinedButton.icon(onPressed:()=>showDialog<void>(context:context,builder:(_)=>LessonAccess(request:widget.request,lesson:l)),
                  icon:const Icon(Icons.person_add_alt),label:const Text('Convidar ou indicar substituto')),
              if(!archived&&l['tem_tarefa']==true&&l['professora_confirmou']==true&&[widget.row['professor_id'],widget.row['co_professor_id']].any((id)=>userId(id)==userId(widget.profile['id'])))
                OutlinedButton.icon(onPressed:()async{
                  await showDialog<void>(context:context,builder:(_)=>TaskReview(request:widget.request,lesson:l));
                  if(mounted)await load();
                },icon:const Icon(Icons.assignment_turned_in_outlined),label:const Text('Validar tarefas')),
              if(!archived)OutlinedButton.icon(onPressed:()=>prepareLesson(l),icon:const Icon(Icons.edit_note),label:const Text('Preparar / alterar conteúdo')),
              if(!archived)FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:green,foregroundColor:Colors.white),onPressed:()=>attendance(l),icon:const Icon(Icons.fact_check_outlined),label:Text(l['professora_confirmou']==true?'Alterar chamada':'Fazer chamada')),
              OutlinedButton.icon(onPressed:results,icon:const Icon(Icons.bar_chart),label:const Text('Acompanhar frequência')),
            ])),
          ),
        ],
      ],
    ])),
      ])))),
    );
  }
}
class EnrollmentForm extends StatefulWidget{
  const EnrollmentForm({super.key,required this.read,required this.city,required this.save,this.turmaId,this.request,this.profile=const {}});
  final UserList read;
  final String? city,turmaId;
  final Future<void> Function(String) save;
  final UserRequest? request;
  final Map<String,dynamic> profile;
  @override
  State<EnrollmentForm> createState()=>_EnrollmentFormState();
}
class _EnrollmentFormState extends State<EnrollmentForm>{
  final search=TextEditingController();
  List<Map<String,dynamic>> rows=[];
  bool loading=true,saving=false,onlyConverted=false;
  int sequence=0;
  String? error;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<void> load()async{
    final current=++sequence;
    setState((){loading=true;error=null;});
    try{
      final q=Uri(queryParameters:{'busca':search.text.trim(),if(widget.city!=null)'cidade_id':widget.city!,'filtro':onlyConverted?'CONVERTIDOS':'TODOS'}).query;
      final data=widget.request!=null&&widget.turmaId!=null?studyRows((await widget.request!('/nivel4/turmas/${widget.turmaId}/candidatos?$q','GET',null))['candidatos']):await widget.read('/pessoas?$q');
      if(mounted&&sequence==current){setState(()=>rows=data);}
    }catch(e){if(mounted&&sequence==current){setState(()=>error=e.toString());}}
    finally{if(mounted&&sequence==current){setState(()=>loading=false);}}
  }
  Future<void> createPerson()async{
    final send=widget.request;
    if(send==null||widget.city==null||saving)return;
    String? id;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PersonForm(
      read:widget.read,request:send,profile:{...widget.profile,'cidade_id':widget.city},
      save:(body)async{
        if(userId(body['cidade_id'])!=widget.city)throw Exception('O aluno deve pertencer à cidade da turma.');
        final r=await send('/pessoas','POST',body);id=userId(r['id']);
      }));
    if(!mounted||saved!=true||id==null)return;
    search.clear();await load();
    if(!mounted)return;
    final person=rows.where((p)=>userId(p['pessoa_id']??p['id'])==id).firstOrNull;
    if(person!=null){await enroll(person);}
  }
  List<Map<String,dynamic>> matriculas(Map<String,dynamic> p) => (p['matriculas'] is List ? p['matriculas'] as List : const []).whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList();
  bool ativa(Map<String,dynamic> m)=>['INSCRITO','ATIVO'].contains(m['status']) && m['turma_status']!='CANCELADA';
  bool mesmaTurma(Map<String,dynamic> p)=>widget.turmaId!=null&&matriculas(p).any((m)=>userId(m['turma_id'])==widget.turmaId);
  String situacao(Map<String,dynamic> m)=>ativa(m)?'Matriculado': m['turma_status']=='CANCELADA'?'Turma cancelada':const {'CONCLUIDO':'Concluído','DESISTENTE':'Desistente','TRANSFERIDO':'Transferido'}[m['status']]??'Inativa';
  Widget pessoaTile(Map<String,dynamic> p){
    final ms=matriculas(p), ja=mesmaTurma(p), matriculado=ms.any(ativa), blocked=p['ambigua']==true||p['status']=='AFASTADO';
    return ListTile(contentPadding:EdgeInsets.zero,title:Text(p['nome']?.toString()??'Pessoa'),subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(p['congregacao']!=null)Text(p['congregacao'].toString()),
      Text(p['usuario_id']!=null?'Conta existente · Nível ${p['nivel']}${p['ativo']==false?' · Inativa':''}':p['status']=='CONVERTIDO'?'Novo convertido':'Pessoa cadastrada',style:const TextStyle(color:Color(0xFF175DA8))),
      if(p['ambigua']==true)const Text('Vínculo precisa ser revisado pelo gestor.',style:TextStyle(color:Colors.orange)),
      if(p['status']=='AFASTADO')const Text('Registre o retorno para matricular.',style:TextStyle(color:Colors.orange)),
      Text(matriculado?'Matriculado':'Sem matrícula ativa',style:TextStyle(fontWeight:FontWeight.bold,color:matriculado?const Color(0xFF26733C):Theme.of(context).colorScheme.onSurfaceVariant)),
      for(final m in ms)Text('Turma: ${m['turma']} · ${situacao(m)}'),
      if(ja)const Text('Já possui matrícula nesta turma',style:TextStyle(fontWeight:FontWeight.bold)),
    ]),trailing:ja?const Icon(Icons.check_circle,color:Color(0xFF26733C)):null,onTap:saving||ja||blocked?null:()=>enroll(p));
  }
  Future<void> enroll(Map<String,dynamic> p)async{
    if(mesmaTurma(p))return;
    final ms=matriculas(p).where(ativa).map((m)=>m['turma'].toString()).join(', ');
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmar matrícula'),content:Text('Matricular ${p['nome']} nesta turma?${ms.isEmpty?'':'\n\nJá matriculado em: $ms. Confirme se deseja outra matrícula.'}'),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Matricular'))]));
    if(!mounted||ok!=true||saving)return;
    setState((){saving=true;error=null;});
    try{
      if(widget.turmaId!=null&&widget.request!=null){await widget.request!('/nivel4/turmas/${widget.turmaId}/alunos','POST',{'pessoa_id':p['pessoa_id']??p['id'],'usuario_id':p['usuario_id']});}
      else {await widget.save((p['pessoa_id']??p['id']).toString());}
      if(mounted)Navigator.pop(context,true);
    }
    catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:const Text('Matricular pessoas e usuários'),
    content:SizedBox(width:500,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Wrap(spacing:8,children:[ChoiceChip(label:const Text('Todos'),selected:!onlyConverted,onSelected:saving?null:(_){setState(()=>onlyConverted=false);load();}),ChoiceChip(label:const Text('Somente novos convertidos'),selected:onlyConverted,onSelected:saving?null:(_){setState(()=>onlyConverted=true);load();})]),
      TextField(controller:search,enabled:!saving,onSubmitted:(_)=>load(),decoration:InputDecoration(labelText:'Nome, CPF ou telefone',suffixIcon:IconButton(onPressed:saving?null:load,icon:const Icon(Icons.search)))),
      if(widget.request!=null&&canQuick(widget.profile,'pessoas.cadastrar',maxLevel:4))quickButton('Cadastrar novo aluno / convertido',saving||loading?null:createPerson),
      if(loading||saving)const LinearProgressIndicator(),
      if(error!=null)Text(error!),
      Flexible(child:SizedBox(height:300,child:ListView(children:[
        if(!loading&&rows.isEmpty)const Text('Nenhuma pessoa encontrada.'),
        for(final p in rows)...[pessoaTile(p),const Divider(height:12)],
      ]))),
    ])),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Fechar'))],
  ));
}
class LessonSchedule extends StatefulWidget{
  const LessonSchedule({super.key,required this.request,required this.curriculum,required this.path,this.lesson,this.history=const [],this.continuous=false});
  final bool continuous;
  final List<Map<String,dynamic>> history;
  final Map<String,dynamic>? lesson;
  final UserRequest request;
  final String curriculum,path;
  @override
  State<LessonSchedule> createState()=>_LessonScheduleState();
}
class _LessonScheduleState extends State<LessonSchedule> with WidgetsBindingObserver{
  bool repeat=false;
  final subtitle=TextEditingController();
  Iterable<Map<String,dynamic>> get previous=>widget.history.where((a)=>selected!=null&&userId(a['licao_id'])==selected);
  bool get pending=>previous.any((a)=>a['professora_confirmou']!=true);
  int get nextPart{
    if(previous.isEmpty)return 1;
    final last=previous.reduce((x,y)=>(int.tryParse('${x['id']}')??0)>(int.tryParse('${y['id']}')??0)?x:y);
    return (int.tryParse('${last['parte']}')??1)+1;
  }
  final pasteKey=GlobalKey();
  bool returningFromMeet=false;
  void revealPaste(){
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted)return;
      final target=pasteKey.currentContext;
      if(target!=null)Scrollable.ensureVisible(target,alignment:0.35);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed&&returningFromMeet){
      returningFromMeet=false;
      if(mounted){setState((){});revealPaste();}
    }
  }
  List<Map<String,dynamic>> options=[];
  String? selected,error;
  final local=TextEditingController(),link=TextEditingController(),content=TextEditingController();
  String source='BIBLIOTECA';
  DateTime? date;
  String type='PRESENCIAL';
  TimeOfDay? startTime,endTime;
  String clock(TimeOfDay t)=>'${t.hour.toString().padLeft(2,'0')}:${t.minute.toString().padLeft(2,'0')}';
  bool loading=true,saving=false;
  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lesson=widget.lesson;
    if(lesson==null){
      load();
    }else{
      loading=false;
      date=DateTime.tryParse(lesson['data_aula'].toString());
      type=lesson['tipo_aula'];
      local.text=lesson['local']??'';
      link.text=lesson['link_live']??'';
      startTime=parseTime(lesson['hora_inicio']);
      endTime=parseTime(lesson['hora_fim']);
    }
    for(final c in [local,link,content,subtitle]){c.addListener(updateForm);}
  }
  void updateForm()=>setState((){error=null;});
  TimeOfDay? parseTime(dynamic value){
    if(value==null)return null;
    final parts=value.toString().split(':');
    return TimeOfDay(hour:int.parse(parts[0]),minute:int.parse(parts[1]));
  }
  @override
  void dispose(){WidgetsBinding.instance.removeObserver(this);subtitle.dispose();local.dispose();link.dispose();content.dispose();super.dispose();}
  Future<void> load()async{
    try{
      final r=await widget.request('/discipulado/curriculos/${widget.curriculum}','GET',null);
      final list=<Map<String,dynamic>>[for(final m in studyRows(r['modulos']))for(final l in studyRows(m['licoes'])){...l,'modulo_id':m['id'],'label':'${m['nome']} · ${l['titulo']}'}];
      if(mounted){setState(()=>options=list);}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  String? get missing {
    if(widget.lesson==null){
      if(selected==null)return 'Escolha a lição.';
      if(pending)return 'Lição já ativa. Use Alterar aula ou registre a chamada para continuar.';
      if(!repeat&&previous.isNotEmpty&&subtitle.text.trim().isEmpty)return 'Informe o subtítulo da continuação.';
      if(source!='BIBLIOTECA'&&(content.text.trim().isEmpty||content.text.trim().length>10000))return 'Informe o conteúdo ou a referência (até 10.000 caracteres).';
    }
    if(type!='ONLINE'&&local.text.trim().isEmpty)return 'Informe o local da aula.';
    if(local.text.trim().length>200)return 'Use até 200 caracteres no local.';
    if(type!='PRESENCIAL'){
      final uri=Uri.tryParse(link.text.trim());
      if(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty||link.text.trim().length>1000)return 'Informe um link HTTPS válido.';
    }
    if(date==null)return 'Selecione a data da aula.';
    if(startTime==null||endTime==null)return 'Informe início e fim da aula.';
    if(clock(endTime!).compareTo(clock(startTime!))<=0)return 'O fim deve ser depois do início.';
    return null;
  }
  Future<void> save()async{
    if(saving||loading||missing!=null)return;
    final l=options.where((x)=>userId(x['id'])==selected).firstOrNull;
    if(widget.lesson==null&&l==null)return;
    setState((){saving=true;error=null;});
    try{
      await widget.request(widget.path,widget.lesson==null?'POST':'PUT',{
        if(repeat)'nova_rodada':true,
        if(!repeat&&l!=null&&previous.isNotEmpty)'subtitulo':subtitle.text.trim(),
        if(l!=null)...{'licao_id':l['id'],'modulo_id':l['modulo_id'],'fonte_conteudo':source,'conteudo_aula':content.text.trim()},
        'data_aula':isoDate(date!),'tipo_aula':type,'local':local.text.trim(),
        'hora_inicio':clock(startTime!),'hora_fim':clock(endTime!),'link_live':type=='PRESENCIAL'?null:link.text.trim(),
      });
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:Text(widget.lesson==null?'Preparar e agendar aula':'Alterar aula'),content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(loading)const LinearProgressIndicator(),
      if(widget.lesson==null)...[
      lessonStep('1. Escolha a lição','Tema previsto na programação da turma.',Icons.menu_book_outlined,const Color(0xFF6542A6)),
      DropdownButtonFormField<String>(initialValue:selected,isExpanded:true,decoration:const InputDecoration(labelText:'Lição'),items:options.map((l)=>DropdownMenuItem(value:userId(l['id']),child:Text(l['label'].toString(),overflow:TextOverflow.ellipsis))).toList(),
        onChanged:saving||loading?null:(v){subtitle.clear();setState((){selected=v;repeat=false;error=null;});}),
      if(widget.continuous&&previous.isNotEmpty&&!pending)
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Nova rodada da mesma lição'),subtitle:const Text('Repetir para quem ainda precisa concluir.'),value:repeat,onChanged:(v)=>setState(()=>repeat=v)),
      if(!repeat&&previous.isNotEmpty&&!pending)TextField(controller:subtitle,enabled:!saving,maxLength:140,
        decoration:InputDecoration(labelText:'Parte $nextPart · Subtítulo obrigatório')),
      const SizedBox(height:12),
      lessonStep('2. Prepare o conteúdo','Use a biblioteca, indique o livro ou escreva sua própria lição.',Icons.edit_note,const Color(0xFF175DA8)),
      LessonContentFields(source:source,controller:content,enabled:!saving,onChanged:(v)=>setState(()=>source=v)),
      ]else Text(widget.lesson!['licao_titulo'].toString()),
      lessonStep(widget.lesson==null?'3. Programe o encontro':'Programe o encontro','Defina modalidade, dia e horário. Na híbrida, a presença será registrada quando o aluno entrar pelo IDE+.',Icons.event_note,const Color(0xFF176B42)),
      DropdownButtonFormField<String>(initialValue:type,isExpanded:true,decoration:const InputDecoration(labelText:'Modalidade'),items:[const DropdownMenuItem(value:'PRESENCIAL',child:Text('Presencial')),if(widget.lesson?['tipo_aula']=='ONLINE')const DropdownMenuItem(value:'ONLINE',child:Text('Online (anterior)')),const DropdownMenuItem(value:'HIBRIDA',child:Text('Híbrida'))],onChanged:saving?null:(v)=>setState(()=>type=v!)),
      const SizedBox(height:12),
      if(type!='ONLINE')TextField(controller:local,enabled:!saving,decoration:const InputDecoration(labelText:'Local')),
      if(type!='PRESENCIAL')...[
        const SizedBox(height:8),
        const Text('Crie uma reunião no Google Meet, copie o link e cole abaixo. O aluno poderá entrar diretamente pelo IDE+.'),
        OutlinedButton.icon(onPressed:saving?null:()async{
          FocusScope.of(context).unfocus();
          returningFromMeet=true;
          try{
            if(!await launchUrl(Uri.parse('https://meet.google.com/'),mode:LaunchMode.platformDefault,webOnlyWindowName:'_blank'))throw Exception('Não foi possível abrir o Google Meet.');
            if(mounted)revealPaste();
          }catch(e){returningFromMeet=false;if(mounted)setState(()=>error=e.toString());}
        },icon:const Icon(Icons.video_call),label:const Text('Criar reunião no Google Meet')),
        const SizedBox(height:12),
        FilledButton.icon(
          key:pasteKey,
          onPressed:saving?null:()async{
            try{
              final data=await Clipboard.getData(Clipboard.kTextPlain);
              if(!mounted)return;
              final raw=data?.text?.trim()??'';
              final match=RegExp(r'https://[^\s<>]+').firstMatch(raw);
              final value=match?.group(0)??'';
              final uri=Uri.tryParse(value);
              if(uri==null||uri.scheme!='https'||uri.host.isEmpty||uri.userInfo.isNotEmpty){
                setState(()=>error='Copie o link da reunião no Google Meet e toque novamente em Colar link.');
                return;
              }
              if(!context.mounted)return;
              FocusScope.of(context).unfocus();
              setState((){link.text=value;error=null;});
            }catch(e){if(mounted)setState(()=>error='Não foi possível ler a área de transferência. Cole o link manualmente no campo abaixo.');}
          },
          icon:const Icon(Icons.content_paste),
          label:const Text('Colar link da reunião'),
        ),
        const SizedBox(height:8),
        TextField(controller:link,enabled:!saving,keyboardType:TextInputType.url,scrollPadding:const EdgeInsets.all(24),decoration:const InputDecoration(labelText:'Link HTTPS da aula',hintText:'https://meet.google.com/...')),
        const Text('Ao voltar do Meet, toque em Colar link da reunião. Se o celular pedir permissão para colar, autorize.'),
      ],
      Wrap(spacing:8,children:[
        OutlinedButton(onPressed:saving?null:()async{final t=await showTimePicker(context:context,initialTime:startTime??const TimeOfDay(hour:19,minute:0));if(mounted&&t!=null){setState(()=>startTime=t);}},child:Text('Início: ${startTime==null?'Selecionar':clock(startTime!)}')),
        OutlinedButton(onPressed:saving?null:()async{final t=await showTimePicker(context:context,initialTime:endTime??const TimeOfDay(hour:20,minute:0));if(mounted&&t!=null){setState(()=>endTime=t);}},child:Text('Fim: ${endTime==null?'Selecionar':clock(endTime!)}')),
      ]),
      OutlinedButton(onPressed:saving?null:()async{final d=await showDatePicker(context:context,initialDate:date??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));if(mounted&&d!=null)setState(()=>date=d);},child:Text(date==null?'Selecionar data':'Data: ${isoDate(date!)}')),

    ]))),actions:[
      if(error!=null||missing!=null)Text(missing??error!),
      TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving||loading||missing!=null?null:save,child:const Text('Salvar'))],
  ));
}
class LessonContentFields extends StatelessWidget{
  const LessonContentFields({super.key,required this.source,required this.controller,required this.enabled,required this.onChanged});
  final String source;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    for(final item in ['BIBLIOTECA','LIVRO','TEXTO'])Padding(padding:const EdgeInsets.only(bottom:6),child:ChoiceChip(
      label:Text(lessonSourceLabel(item)),avatar:Icon(item=='TEXTO'?Icons.edit_note:Icons.menu_book_outlined,color:source==item?Colors.white:lessonSourceColor(item)),
      selected:source==item,selectedColor:lessonSourceColor(item),labelStyle:TextStyle(color:source==item?Colors.white:lessonSourceColor(item)),showCheckmark:false,
      onSelected:enabled?(_)=>onChanged(item):null)),
    if(source=='BIBLIOTECA')const Text('O aluno terá acesso à lição e aos materiais autorizados disponíveis na biblioteca.'),
    if(source!='BIBLIOTECA')TextField(controller:controller,enabled:enabled,minLines:source=='TEXTO'?5:2,maxLines:10,maxLength:10000,
      decoration:InputDecoration(labelText:source=='LIVRO'?'Livro, capítulo, páginas e orientação':'Texto da lição',alignLabelWithHint:true)),
  ]);
}
class LessonContentEditor extends StatefulWidget{
  const LessonContentEditor({super.key,required this.lesson,required this.request});
  final Map<String,dynamic> lesson;
  final UserRequest request;
  @override
  State<LessonContentEditor> createState()=>_LessonContentEditorState();
}
class _LessonContentEditorState extends State<LessonContentEditor>{
  late String source=widget.lesson['fonte_conteudo']?.toString()??'BIBLIOTECA';
  late final TextEditingController content=TextEditingController(text:widget.lesson['conteudo_aula']?.toString()??'');
  bool saving=false;
  String? error;
  @override
  void dispose(){content.dispose();super.dispose();}
  Future<void> save()async{
    if(saving)return;
    if(source!='BIBLIOTECA'&&content.text.trim().isEmpty){setState(()=>error='Informe o conteúdo ou a referência.');return;}
    setState(()=>saving=true);
    try{
      await widget.request("/nivel4/aulas/${widget.lesson['id']}/conteudo",'PUT',{'fonte_conteudo':source,'conteudo_aula':content.text.trim()});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState((){saving=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:Text('Preparar — ${widget.lesson['licao_titulo']??'Aula'}'),
    content:SizedBox(width:500,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      LessonContentFields(source:source,controller:content,enabled:!saving,onChanged:(v)=>setState(()=>source=v)),
      if(saving)const LinearProgressIndicator(),if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ]))),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving?null:save,child:const Text('Salvar conteúdo'))],
  ));
}
class AttendanceForm extends StatefulWidget{
  const AttendanceForm({super.key,required this.request,required this.lesson});
  final UserRequest request;
  final Map<String,dynamic> lesson;
  @override
  State<AttendanceForm> createState()=>_AttendanceFormState();
}
class _AttendanceFormState extends State<AttendanceForm>{
  List<Map<String,dynamic>> students=[];
  Map<String,bool> present={};
  final Set<String> changedPresence={};

  bool loading=true,saving=false;
  String? error;
  String get path=>'/nivel4/aulas/${widget.lesson['id']}';
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('$path/presencas','GET',null);final rows=studyRows(r['alunos']);
      if(mounted){setState((){students=rows;changedPresence.clear();present={for(final s in rows)s['inscricao_id'].toString():s['presente']==true};});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> save()async{
    if(saving||loading||students.isEmpty)return;
    setState((){saving=true;error=null;});
    try{await widget.request('$path/chamada','POST',{'presencas':[for(final e in present.entries){'inscricao_id':e.key,'presente':e.value,'presenca_alterada':changedPresence.contains(e.key)}]});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:Text('Chamada — ${widget.lesson['licao_titulo']??'Aula'}'),
    content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      lessonStep('Chamada da aula','${studyDate(widget.lesson['data_aula'])} · ${present.values.where((x)=>x).length} presentes · ${present.values.where((x)=>!x).length} a confirmar',Icons.fact_check_outlined,const Color(0xFF176B42)),
      if(widget.lesson['tipo_aula']=='HIBRIDA')...[
        const Text('A presença registrada pelo aluno aparece marcada. Atualize antes de marcar os alunos presenciais e salvar.'),
        OutlinedButton.icon(onPressed:saving||loading?null:load,icon:const Icon(Icons.refresh),label:const Text('Atualizar (descarta alterações não salvas)')),
      ],
      if(!loading&&students.isNotEmpty)Wrap(spacing:8,children:[OutlinedButton(onPressed:saving?null:()=>setState((){changedPresence.addAll(present.keys);present.updateAll((k,v)=>true);}),child:const Text('Todos presentes')),OutlinedButton(onPressed:saving?null:()=>setState((){changedPresence.addAll(present.keys);present.updateAll((k,v)=>false);}),child:const Text('Todos ausentes'))]),
      if(loading||saving)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),if(students.isEmpty)TextButton(onPressed:load,child:const Text('Tentar novamente'))],
      if(!loading&&students.isEmpty)const Text('Nenhum aluno ativo ou inscrito.'),

      for(final s in students)...[CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(s['nome']?.toString()??'Aluno'),
        subtitle:s['presenca_automatica']==true&&!changedPresence.contains(s['inscricao_id'].toString())?const Text('✓ Presença automática pelo IDE+',style:TextStyle(color:Color(0xFF176B42))):null,
        value:present[s['inscricao_id'].toString()]??false,onChanged:saving?null:(v)=>setState((){final k=s['inscricao_id'].toString();changedPresence.add(k);present[k]=v??false;})),
      ],
    ]))),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),
      FilledButton(onPressed:saving||loading||students.isEmpty?null:save,child:const Text('Salvar chamada'))],
  ));
}

class ClassManagement extends StatefulWidget{
  const ClassManagement({super.key,required this.row,required this.request});
  final Map<String,dynamic> row;
  final UserRequest request;
  @override
  State<ClassManagement> createState()=>_ClassManagementState();
}
class _ClassManagementState extends State<ClassManagement>{
  late String model=widget.row['modelo']??'CICLO';
  late final TextEditingController name,minimum;
  String? teacher,assistant,error;
  late String status;
  DateTime? end;
  bool loading=true,saving=false;
  List<Map<String,dynamic>> teachers=[];
  String get path=>'/nivel4/turmas/${widget.row['id']}';
  @override
  void initState(){super.initState();name=TextEditingController(text:widget.row['nome'].toString());minimum=TextEditingController(text:(widget.row['minimo_alunos']??2).toString());teacher=userId(widget.row['professor_id']);assistant=userId(widget.row['co_professor_id']);status=widget.row['status'].toString();end=DateTime.tryParse(studyDate(widget.row['data_fim']));load();}
  @override
  void dispose(){name.dispose();minimum.dispose();super.dispose();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('$path/professores','GET',null);if(mounted){setState(()=>teachers=studyRows(r['professores']));}}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Widget select(String label,String? value,ValueChanged<String?> change,{bool optional=false})=>DropdownButtonFormField<String>(
    key:ValueKey('$label-$value'),initialValue:value??'',isExpanded:true,decoration:InputDecoration(labelText:label),
    items:[if(optional)const DropdownMenuItem(value:'',child:Text('Sem auxiliar')),
      if(value!=null&&!teachers.any((t)=>userId(t['id'])==value))DropdownMenuItem(value:value,enabled:false,child:const Text('Docente atual indisponível')),
      for(final t in teachers.where((t)=>!optional||userId(t['id'])!=teacher))DropdownMenuItem(value:userId(t['id']),child:Text(t['nome'].toString(),overflow:TextOverflow.ellipsis))],
    onChanged:loading||saving?null:(v)=>change(userId(v)));
  Future<void> save()async{
    final n=int.tryParse(minimum.text.trim());
    if(name.text.trim().isEmpty||n==null||n<1||n>500||teacher==null||teacher==assistant){setState(()=>error='Confira nome, docentes e mínimo de alunos.');return;}
    if(saving||loading)return;
    setState((){saving=true;error=null;});
    try{await widget.request(path,'PUT',{'modelo':model,'nome':name.text.trim(),'minimo_alunos':n,'status':status,'data_fim':end==null?null:isoDate(end!),if(teacher!=userId(widget.row['professor_id']))'professor_id':teacher,if(assistant!=userId(widget.row['co_professor_id']))'co_professor_id':assistant});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(title:const Text('Gerenciar turma'),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
    if(loading||saving)const LinearProgressIndicator(),
    DropdownButtonFormField<String>(initialValue:model,isExpanded:true,decoration:const InputDecoration(labelText:'Modelo de discipulado'),
      items:const [DropdownMenuItem(value:'CONTINUO',child:Text('Contínuo')),DropdownMenuItem(value:'CICLO',child:Text('Por ciclo'))],
      onChanged:saving?null:(v)=>setState(()=>model=v!)),
    Text(model=='CONTINUO'?'Entrada livre. Conclusão por lições e tarefas validadas.':'Conclusão com lições, tarefas, frequência e prova.'),
    TextField(controller:name,enabled:!saving,decoration:const InputDecoration(labelText:'Nome da turma')),
    const SizedBox(height:12),
    select('Professor titular',teacher,(v)=>setState((){teacher=v;if(assistant==v){assistant=null;}})),
    const SizedBox(height:12),
    select('Professor auxiliar',assistant,(v)=>setState(()=>assistant=v),optional:true),
    const SizedBox(height:12),
    DropdownButtonFormField<String>(initialValue:status,isExpanded:true,decoration:const InputDecoration(labelText:'Situação'),items:[for(final s in ['PLANEJAMENTO','ATIVA','PAUSADA','CONCLUIDA','CANCELADA'])DropdownMenuItem(value:s,child:Text(s))],onChanged:saving?null:(v)=>setState(()=>status=v!)),
    TextField(controller:minimum,enabled:!saving,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Mínimo de alunos')),
    OutlinedButton(onPressed:saving?null:()async{final d=await showDatePicker(context:context,initialDate:end??DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));if(mounted&&d!=null){setState(()=>end=d);}},child:Text('Término: ${end==null?'Não definido':isoDate(end!)}')),
    if(end!=null)TextButton(onPressed:saving?null:()=>setState(()=>end=null),child:const Text('Remover previsão de término')),
    const Text('A substituição mantém matrículas, aulas, presenças e provas.'),
    if(error!=null)...[Text(error!),if(teachers.isEmpty)TextButton(onPressed:load,child:const Text('Recarregar docentes'))],
  ]))),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving||loading||teachers.isEmpty?null:save,child:const Text('Salvar'))]));
}

class ClassResults extends StatefulWidget{
  const ClassResults({super.key,required this.path,required this.request});
  final String path;
  final UserRequest request;
  @override
  State<ClassResults> createState()=>_ClassResultsState();
}
class _ClassResultsState extends State<ClassResults>{
  List<Map<String,dynamic>> presence=[],scores=[];
  Map<String,dynamic> summary={};
  bool loading=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{
      final r=await Future.wait([for(final p in ['resumo','relatorio/presenca','relatorio/desempenho'])widget.request('${widget.path}/$p','GET',null)]);
      if(mounted){setState((){summary=Map<String,dynamic>.from(r[0]['resumo'] as Map);presence=studyRows(r[1]['presenca']);scores=studyRows(r[2]['desempenho']);});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Resultados da turma'),content:SizedBox(width:550,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
    if(!loading&&error==null)...[
      Text('Aulas ministradas: ${summary['aulas_ministradas']??0}/${summary['total_aulas_planejadas']??0}'),
      Text('Alunos concluídos: ${summary['alunos_concluidos']??0}'),
      Text('Média de notas: ${summary['media_notas']??'—'}'),
      const Divider(),
      const Text('Frequência individual',style:TextStyle(fontWeight:FontWeight.bold)),
      if(presence.isEmpty)const Text('Nenhum aluno.'),
      for(final p in presence)ListTile(contentPadding:EdgeInsets.zero,title:Text(p['nome'].toString()),subtitle:Text('${p['total_presencas']} de ${p['total_aulas']} aulas confirmadas · ${p['status']}'),trailing:Text(p['percentual_presenca']==null?'—':'${p['percentual_presenca']}%')),
      const Divider(),
      const Text('Desempenho nas provas',style:TextStyle(fontWeight:FontWeight.bold)),
      if(scores.isEmpty)const Text('Nenhum resultado.'),
      for(final s in scores)ListTile(contentPadding:EdgeInsets.zero,title:Text(s['nome'].toString()),subtitle:Text('${s['total_tentativas']} tentativa(s)'),trailing:Text(s['melhor_nota']?.toString()??'—')),
    ],
  ]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}


class TeacherDashboard extends StatelessWidget{
  const TeacherDashboard({super.key,required this.data,required this.onClass,required this.onLesson,required this.onRefresh,required this.onQuick,this.onRegister});
  final Map<String,dynamic> data;
  final ValueChanged<String> onClass;
  final ValueChanged<Map<String,dynamic>> onLesson;
  final VoidCallback onRefresh;
  final ValueChanged<int> onQuick;
  final VoidCallback? onRegister;
  @override
  Widget build(BuildContext context){
    final summary=data['resumo'] is Map?data['resumo'] as Map:const {};
    final classes=studyRows(data['turmas']),lessons=studyRows(data['aulas']);

    const blue=Color(0xFF175DA8),green=Color(0xFF176B42),purple=Color(0xFF6542A6),orange=Color(0xFF9A4C08);
    final ordered=[...lessons]..sort((a,b)=>(a['data_aula']??'').toString().compareTo((b['data_aula']??'').toString()));
    final next=ordered.where((a)=>a['situacao']!='ATRASADA').firstOrNull;
    final metrics=[('aulas_hoje','Aulas hoje',Icons.today,blue),('aulas_proximas','Próximos 7 dias',Icons.calendar_month,purple),('alunos','Matrículas ativas',Icons.people_outline,green),('aulas_atrasadas','Chamadas pendentes',Icons.schedule,orange),('turmas_ativas','Turmas abertas',Icons.groups_outlined,blue),('avaliacoes_pendentes','Avaliações pendentes',Icons.quiz_outlined,orange)];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Card(color:const Color(0xFF13294B),child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Icon(Icons.menu_book,color:Color(0xFFD9A441),size:32),const SizedBox(width:12),const Expanded(child:Text('Central do professor',style:TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.bold))),IconButton(onPressed:onRefresh,icon:const Icon(Icons.refresh,color:Colors.white),tooltip:'Atualizar')]),
        const Text('Ensinar, acompanhar e fazer discípulos.',style:TextStyle(color:Colors.white70)),
      ]))),
      if(onRegister!=null)OutlinedButton.icon(onPressed:onRegister,icon:const Icon(Icons.school_outlined),label:const Text('Cadastrar-me como professor')),
      LayoutBuilder(builder:(context,c){
        final columns=c.maxWidth>=720?3:c.maxWidth>=300?2:1;
        return Wrap(spacing:8,runSpacing:8,children:[
          for(final m in metrics)SizedBox(width:(c.maxWidth-(columns-1)*8)/columns,child:Card(color:m.$4.withValues(alpha:.09),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(m.$3,color:m.$4),Text('${summary[m.$1]??0}',style:TextStyle(fontSize:26,fontWeight:FontWeight.bold,color:m.$4)),Text(m.$2)])))),
        ]);
      }),
      const SizedBox(height:12),
      Text('Próxima aula',style:Theme.of(context).textTheme.titleLarge),
      if(next==null)const Card(child:ListTile(title:Text('Nenhuma próxima aula nos próximos sete dias.')))
      else Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(next['licao_titulo']?.toString()??'Aula',style:Theme.of(context).textTheme.titleLarge),
        Text("${next['turma']} · ${studyDate(next['data_aula'])}"),
        const SizedBox(height:10),FilledButton.icon(onPressed:()=>onLesson(next),icon:const Icon(Icons.play_arrow),label:const Text('Abrir aula e conteúdo')),
      ]))),
      const SizedBox(height:12),
      Text('Acesso rápido',style:Theme.of(context).textTheme.titleLarge),
      LayoutBuilder(builder:(context,c)=>Wrap(spacing:8,runSpacing:8,children:[
        for(final a in [(2,'Programar aula',Icons.calendar_month,blue),(1,'Biblioteca',Icons.library_books,purple),(3,'Frequência',Icons.fact_check_outlined,green),(4,'Acompanhamento',Icons.bar_chart,orange),(5,'Resultados e histórico',Icons.history,blue)])
          SizedBox(width:(c.maxWidth-8)/2,child:OutlinedButton.icon(onPressed:()=>onQuick(a.$1),icon:Icon(a.$3,color:a.$4),label:Text(a.$2,textAlign:TextAlign.center))),
      ])),
      const SizedBox(height:16),
      Text('Agenda e chamadas pendentes',style:Theme.of(context).textTheme.titleMedium),
      if(ordered.isEmpty)const Text('Nenhuma aula pendente ou próxima nos sete dias.'),
      for(final a in ordered)Card(child:ListTile(leading:Icon(a['situacao']=='ATRASADA'?Icons.schedule:Icons.event_note,color:a['situacao']=='ATRASADA'?orange:blue),title:Text(a['licao_titulo']?.toString()??'Aula'),subtitle:Text("${a['turma']} · ${studyDate(a['data_aula'])} · ${a['situacao']=='ATRASADA'?'A confirmar':a['situacao']=='HOJE'?'Hoje':'Próxima'}"),trailing:const Icon(Icons.chevron_right),onTap:()=>onLesson(a))),
      const SizedBox(height:16),
      Text('Minhas turmas',style:Theme.of(context).textTheme.titleMedium),
      if(classes.isEmpty)const Text('Nenhuma turma atribuída ao seu usuário.'),
      for(final t in classes)Card(child:ListTile(leading:const Icon(Icons.groups_outlined),title:Text(t['nome']?.toString()??'Turma'),subtitle:Text("${t['status']} · ${t['alunos']} matrículas ativas · ${t['concluidos']} concluídas"),trailing:const Icon(Icons.chevron_right),onTap:()=>onClass(t['id'].toString()))),
    ]);
  }
}

class ClassDiary extends StatefulWidget {
  const ClassDiary({super.key,required this.path,required this.request});
  final String path;
  final UserRequest request;
  @override
  State<ClassDiary> createState()=>_ClassDiaryState();
}
class _ClassDiaryState extends State<ClassDiary>{
  Map<String,dynamic> data={};
  bool loading=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async {
    setState((){loading=true;error=null;});
    try{final r=await widget.request('${widget.path}/diario','GET',null);if(mounted)setState(()=>data=r);}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override
  Widget build(BuildContext context){
    final alunos=studyRows(data['alunos']),aulas=studyRows(data['aulas']),chamadas=studyRows(data['chamadas']);
    final registros={for(final c in chamadas) "${c['inscricao_id']}:${c['aula_id']}":c['presente']};
    return AlertDialog(title:const Text('Diário de classe'),content:SizedBox(width:720,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(loading)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),TextButton(onPressed:load,child:const Text('Tentar novamente'))],
      if(!loading&&error==null)...[
        Text('${alunos.length} alunos · ${aulas.length} aulas'),
        const Text('P = presente · F = falta · — = sem registro ou aula não confirmada'),
        if(alunos.isEmpty)const Text('Nenhum aluno matriculado.'),
        if(aulas.isEmpty)const Text('Nenhuma aula agendada.'),
        if(alunos.isNotEmpty&&aulas.isNotEmpty)SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(columns:[
          const DataColumn(label:Text('Aluno')),
          for(final a in aulas)DataColumn(label:Tooltip(message:a['titulo'].toString(),child:Text(studyDate(a['data_aula'])))),
          const DataColumn(label:Text('Frequência')),
        ],rows:[
          for(final aluno in alunos)DataRow(cells:[
            DataCell(Text(aluno['nome'].toString())),
            for(final a in aulas)DataCell(Text(a['professora_confirmou']!=true?'—':registros["${aluno['id']}:${a['id']}"]==true?'P':registros["${aluno['id']}:${a['id']}"]==false?'F':'—')),
            DataCell(Text(frequencia(aluno,aulas,registros))),
          ]),
        ])),
      ],
    ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
  }
  String frequencia(Map<String,dynamic> aluno,List<Map<String,dynamic>> aulas,Map<String,dynamic> registros){
    final confirmadas=aulas.where((a)=>a['professora_confirmou']==true).toList();
    if(confirmadas.isEmpty)return '—';
    final presentes=confirmadas.where((a)=>registros["${aluno['id']}:${a['id']}"]==true).length;
    return '${(100*presentes/confirmadas.length).toStringAsFixed(1)}%';
  }
}

class InvitationTile extends StatelessWidget{
  const InvitationTile({super.key,required this.count,required this.onTap});
  final int count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context)=>Card(
    color:count>0?const Color(0xFFFFE3A3):null,
    child:ListTile(
      leading:Icon(count>0?Icons.notifications_active:Icons.inbox_outlined,color:const Color(0xff824200)),
      title:const Text('Convites e substituições',style:TextStyle(fontWeight:FontWeight.bold)),
      subtitle:count>0?Text(count==1?'Você recebeu uma nova atribuição':'Você recebeu $count novas atribuições'):null,
      trailing:const Icon(Icons.chevron_right),onTap:onTap));
}

class LessonAccess extends StatefulWidget {
  const LessonAccess({super.key,required this.request,this.lesson});
  final UserRequest request;
  final Map<String,dynamic>? lesson;
  @override
  State<LessonAccess> createState()=>_LessonAccessState();
}

class _LessonAccessState extends State<LessonAccess>{
  bool busy=true;
  String? error;
  Map<String,dynamic> data={};
  String get path=>widget.lesson==null?'/nivel4/professor/compartilhadas':"/nivel4/aulas/${widget.lesson!['id']}/acessos";

  @override
  void initState(){super.initState();refresh();}

  String? feedback;
  Future<void> revoke(Map<String,dynamic> entry)async{
    await refresh(entry['professor_id'],'REVOGAR',entry['atribuido_em']);
    if(!mounted||error!=null)return;
    final stillActive=studyRows(data['acessos']).any((a)=>a['professor_id']==entry['professor_id']&&a['situacao']!='CANCELADO');
    setState(()=>feedback=stillActive?'Confira o convite atual antes de tentar novamente.':"Convite de ${entry['nome']} cancelado. Acesso por convite removido.");
  }

  Future<void> refresh([dynamic professor,String? tipo,String? version])async{
    setState((){busy=true;error=null;feedback=null;});
    try{
      if(tipo!=null)await widget.request(path,'POST',{'professor_id':professor,'tipo':tipo,if(version!=null)'atribuido_em':version});
      final result=await widget.request(path,'GET',null);
      if(mounted)setState(()=>data=result);
    }catch(e){
      if(mounted)setState((){error=e.toString();data={};});
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }

  String label(dynamic tipo)=>tipo=='CONVITE'?'Convite':'Substituição';

  Future<void> markSeen(Map<String,dynamic> l)async{
    if(l['visto_em']!=null||l['atribuido_em']==null)return;
    try{
      final r=await widget.request("/nivel4/professor/compartilhadas/${l['id']}/ver",'PUT',{'atribuido_em':l['atribuido_em']});
      if(mounted&&r['ok']==true){setState((){
        for(final item in data['aulas'] as List){
          if(item['id']==l['id']&&item['atribuido_em']==l['atribuido_em'])item['visto_em']=true;
        }
      });}
    }catch(e){if(mounted)setState(()=>error=e.toString());}
  }

  bool active(dynamic status)=>['ACEITO','ANTERIOR',null].contains(status);

  Widget status(dynamic value){
    final (name,color)=switch(value){
      'PENDENTE'=>('Pendente',const Color(0xff824200)),
      'ACEITO'=>('Aceito',const Color(0xff176b42)),
      'RECUSADO'=>('Recusado',const Color(0xffa32020)),
      'CANCELADO'=>('Cancelado',Colors.blueGrey),
      _=>('Acesso anterior',const Color(0xff176b42)),
    };
    return Text(name,style:TextStyle(fontWeight:FontWeight.bold,color:color));
  }

  Future<void> respond(Map<String,dynamic> l,bool accept)async{
    if(busy)return;
    String reason='';
    if(!accept){
      final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Recusar convite?'),
        content:SingleChildScrollView(child:TextField(maxLength:500,maxLines:3,
          decoration:const InputDecoration(labelText:'Justificativa opcional',helperText:'Enviada ao titular e a quem convidou.',helperMaxLines:2),
          onChanged:(v)=>reason=v.trim())),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Voltar')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar recusa')),
        ]));
      if(!mounted||confirmed!=true)return;
    }
    setState((){busy=true;error=null;});
    try{
      await widget.request("/nivel4/professor/compartilhadas/${l['id']}/responder",'PUT',{
        'situacao':accept?'ACEITO':'RECUSADO','atribuido_em':l['atribuido_em'],
        if(reason.isNotEmpty)'justificativa':reason,
      });
      if(mounted)await refresh();
    }catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
  }

  Future<void> withdraw(Map<String,dynamic> lesson)async{
    if(busy)return;
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Desistir desta aula?'),
      content:SingleChildScrollView(child:Text(
        "${lesson['licao_titulo']} · ${lesson['turma']} · ${studyDate(lesson['data_aula'])}\n\n"
        'O convite sairá da sua lista e o acesso por ele será encerrado. O titular e quem convidou receberão um aviso. A aula e a chamada serão preservadas.')),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Voltar')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar desistência')),
      ]));
    if(!mounted||confirmed!=true||busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.request("/nivel4/professor/compartilhadas/${lesson['id']}/responder",'PUT',{
        'situacao':'DESISTIR','atribuido_em':lesson['atribuido_em'],
      });
      if(!mounted)return;
      setState((){
        data={...data,'aulas':studyRows(data['aulas']).where((a)=>a['id']!=lesson['id']).toList()};
        feedback='Desistência registrada. Convite removido.';
        busy=false;
      });
    }catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
  }

  Widget shared(Map<String,dynamic> l){
    final pending=l['situacao']=='PENDENTE';
    final highlight=pending||(active(l['situacao'])&&l['visto_em']==null);
    final hours=[l['hora_inicio'],l['hora_fim']].whereType<String>().map((h)=>h.length>=5?h.substring(0,5):h).join('–');
    return Card(key:ValueKey(l['id']),
      color:highlight?const Color(0xFFFFE3A3):null,
      child:ExpansionTile(
      onExpansionChanged:(open){if(open&&active(l['situacao']))markSeen(l);},
      title:Text("${l['licao_titulo']} · ${label(l['tipo'])}"),
      subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        status(l['situacao']),
        Text("${l['autor']??'A coordenação'} ${l['tipo']=='CONVITE'?'convidou você':'indicou você para substituir'}\n${l['turma']} · ${studyDate(l['data_aula'])} $hours"),
        if(pending||active(l['situacao']))
          if(data['pode_responder']==false)
            const Text('Para desistir, entre com sua própria conta.')
          else
            Padding(padding:const EdgeInsets.only(top:6),child:OutlinedButton(
              onPressed:()=>withdraw(l),
              style:OutlinedButton.styleFrom(foregroundColor:const Color(0xff9c2020),
                backgroundColor:const Color(0xfffff4f4),side:const BorderSide(color:Color(0xffdd9999)),
                padding:const EdgeInsets.symmetric(horizontal:10,vertical:8)),
              child:const Text('Desistir e remover',textAlign:TextAlign.center))),
      ]),
      childrenPadding:const EdgeInsets.all(12),
      expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
      children:[
        if(pending)...[
          Text([l['tipo_aula'],l['local']].whereType<String>().join(' · ')),
          if(data['pode_responder']==false)const Text('Para responder, entre com sua própria conta.')
          else Wrap(spacing:8,children:[
            FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:const Color(0xff176b42)),onPressed:()=>respond(l,true),icon:const Icon(Icons.check),label:const Text('Aceitar')),
            OutlinedButton.icon(style:OutlinedButton.styleFrom(foregroundColor:const Color(0xffa32020)),onPressed:()=>respond(l,false),icon:const Icon(Icons.close),label:const Text('Recusar')),
          ]),
        ]else if(!active(l['situacao']))const Text('Este convite não dá acesso à aula.')
        else...[
      for(final k in ['local','objetivo','conteudo_aula','resumo','tarefa'])
        if((l[k]??'').toString().trim().isNotEmpty)SelectableText("${k=='tarefa'?'Tarefa: ':''}${l[k]}\n"),
      for(final k in ['link_live','slides_url'])
        if(['https','http'].contains(Uri.tryParse('${l[k]}')?.scheme))
          TextButton.icon(icon:const Icon(Icons.open_in_new),label:Text(k=='link_live'?'Entrar na aula':'Abrir slides'),
            onPressed:()=>launchUrl(Uri.parse('${l[k]}'),webOnlyWindowName:'_blank')),
      if(l['tipo']=='SUBSTITUICAO')FilledButton(onPressed:()async{
        final saved=await showDialog<bool>(context:context,barrierDismissible:false,
          builder:(_)=>AttendanceForm(request:widget.request,lesson:l));
        if(mounted&&saved==true)await refresh();
      },child:Text(l['professora_confirmou']==true?'Alterar chamada':'Fazer chamada')),
        ],
    ]));
  }

  @override
  Widget build(BuildContext context){
    final aulas=studyRows(data['aulas']),professores=studyRows(data['professores']),acessos=studyRows(data['acessos']);
    return AlertDialog(
      title:Text(widget.lesson==null?'Convites e substituições':"Compartilhar · ${widget.lesson!['licao_titulo']}"),
      content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(busy)const LinearProgressIndicator()
        else if(error!=null)Text(error!)
        else if(widget.lesson==null)...[
          if(feedback!=null)Text(feedback!) else if(aulas.isEmpty)const Text('Nenhum convite disponível.'),
          for(final l in aulas)shared(l),
        ]else...[
          const Text('O acesso começa após o aceite. Substitutos com permissão também podem fazer a chamada.'),
          if(feedback!=null)Text(feedback!,style:const TextStyle(fontWeight:FontWeight.w600)),
          for(final a in acessos)if(a['situacao']!='CANCELADO')ListTile(title:Text("${a['nome']} · ${label(a['tipo'])}"),
            subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              status(a['situacao']),
              if(a['justificativa']!=null)Text(a['justificativa'].toString()),
              if(!['RECUSADO','CANCELADO'].contains(a['situacao']))
                TextButton(onPressed:()=>revoke(a),child:Text(a['situacao']=='PENDENTE'?'Cancelar convite':'Revogar acesso')),
            ])),
          const Divider(),
          if(professores.isEmpty)const Text('Nenhum outro professor disponível nesta cidade.')
          else const Text('Professores disponíveis para novo convite',style:TextStyle(fontWeight:FontWeight.bold)),
          for(final p in professores)if(!acessos.any((a)=>a['professor_id']==p['id']&&!['RECUSADO','CANCELADO'].contains(a['situacao'])))ListTile(title:Text("${p['nome']} #${p['id']}"),
            trailing:PopupMenuButton<String>(tooltip:'Definir acesso',icon:const Icon(Icons.person_add_alt),
              onSelected:(tipo)=>refresh(p['id'],tipo),itemBuilder:(_)=>const [
                PopupMenuItem(value:'CONVITE',child:Text('Convidar')),
                PopupMenuItem(value:'SUBSTITUICAO',child:Text('Indicar substituto')),
              ])),
        ],
      ]))),
      actions:[TextButton(onPressed:busy?null:()=>refresh(),child:const Text('Atualizar')),
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
  }
}
