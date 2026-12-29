import 'course_progress.dart' show CourseGrid;
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'diploma_pdf.dart';
import 'users.dart';

List<Map<String,dynamic>> _rows(dynamic v)=>v is List?v.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList():[];
class QuestionBank extends StatefulWidget{
  const QuestionBank({super.key,required this.lesson,required this.request});
  final Map<String,dynamic> lesson;
  final UserRequest request;
  @override
  State<QuestionBank> createState()=>_QuestionBankState();
}
class _QuestionBankState extends State<QuestionBank>{
  late List<Map<String,dynamic>> questions;
  bool saving=false;
  String? error;
  @override
  void initState(){super.initState();questions=_rows(widget.lesson['perguntas']);}
  Future<void> edit([int? index])async{
    final q=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>QuestionForm(initial:index==null?null:questions[index]));
    if(!mounted||q==null)return;
    setState((){if(index==null){questions.add(q);}else{questions[index]=q;}});
  }
  Future<void> remove(int index)async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Remover pergunta?'),
      content:const Text('A pergunta será removida do currículo ao salvar. Provas já respondidas não serão alteradas.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remover'))]));
    if(mounted&&ok==true){setState(()=>questions.removeAt(index));}
  }
  Future<void> save()async{
    if(saving)return;
    setState((){saving=true;error=null;});
    try{
      await widget.request('/discipulado/licoes/${widget.lesson['id']}','PUT',{'perguntas':questions});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:Text('Perguntas — ${widget.lesson['titulo']??'Lição'}'),
    content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Cadastre as perguntas e marque a alternativa correta.'),
      const SizedBox(height:8),
      if(questions.isEmpty)const Text('Nenhuma pergunta cadastrada.'),
      for(var i=0;i<questions.length;i++)ListTile(contentPadding:EdgeInsets.zero,title:Text('${i+1}. ${questions[i]['pergunta']??''}'),
        subtitle:Text('${(questions[i]['opcoes'] as List?)?.length??0} alternativas'),
        onTap:saving?null:()=>edit(i),trailing:IconButton(onPressed:saving?null:()=>remove(i),icon:const Icon(Icons.delete_outline))),
      OutlinedButton.icon(onPressed:saving?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('Nova pergunta')),
      if(error!=null)Text(error!),
      if(saving)const LinearProgressIndicator(),
    ]))),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving?null:save,child:const Text('Salvar perguntas'))],
  ));
}
class QuestionForm extends StatefulWidget{
  const QuestionForm({super.key,this.initial});
  final Map<String,dynamic>? initial;
  @override
  State<QuestionForm> createState()=>_QuestionFormState();
}
class _QuestionFormState extends State<QuestionForm>{
  final form=GlobalKey<FormState>();
  late TextEditingController question;
  late List<TextEditingController> options;
  int correct=0;
  @override
  void initState(){
    super.initState();
    final raw=widget.initial?['opcoes'];
    question=TextEditingController(text:widget.initial?['pergunta']?.toString()??'');
    options=(raw is List&&raw.length>=2?raw:List.filled(4,'')).map((x)=>TextEditingController(text:x.toString())).toList();
    correct=int.tryParse(widget.initial?['correta']?.toString()??'')??0;
    if(correct<0||correct>=options.length){correct=0;}
  }
  @override
  void dispose(){question.dispose();for(final c in options){c.dispose();}super.dispose();}
  void submit(){
    if(!(form.currentState?.validate()??false))return;
    Navigator.pop(context,{'pergunta':question.text.trim(),'opcoes':options.map((c)=>c.text.trim()).toList(),'correta':correct});
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('Questão de múltipla escolha'),
    content:SizedBox(width:500,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:question,maxLength:500,maxLines:3,decoration:const InputDecoration(labelText:'Pergunta *'),validator:(v)=>(v??'').trim().isEmpty?'Informe a pergunta.':null),
      const Text('Marque a opção correta.'),
      for(var i=0;i<options.length;i++)Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[
        IconButton(tooltip:correct==i?'Alternativa correta':'Marcar como correta',onPressed:()=>setState(()=>correct=i),icon:Icon(correct==i?Icons.radio_button_checked:Icons.radio_button_unchecked)),
        Expanded(child:TextFormField(controller:options[i],maxLength:300,decoration:InputDecoration(labelText:'Alternativa ${String.fromCharCode(65+i)}'),validator:(v)=>(v??'').trim().isEmpty?'Preencha a alternativa.':null)),
      ])),
      Wrap(spacing:8,children:[
        if(options.length<6)TextButton(onPressed:()=>setState(()=>options.add(TextEditingController())),child:const Text('Adicionar alternativa')),
        if(options.length>2)TextButton(onPressed:(){setState((){options.removeLast().dispose();if(correct>=options.length){correct=0;}});},child:const Text('Remover última')),
      ]),
    ])))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:submit,child:const Text('Confirmar'))]);
}
class StudentAssessment extends StatefulWidget{
  const StudentAssessment({super.key,required this.student,required this.request});
  final Map<String,dynamic> student;
  final UserRequest request;
  @override
  State<StudentAssessment> createState()=>_StudentAssessmentState();
}
class _StudentAssessmentState extends State<StudentAssessment>{
  Map<String,dynamic> data={};
  bool loading=true,busy=false,changed=false;
  String? error;
  String get path=>'/nivel4/alunos/${widget.student['id']}';
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final r=await widget.request('$path/avaliacao','GET',null);if(mounted){setState(()=>data=r);}}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Future<void> digital(bool enabled)async{
    if(busy||loading)return;
    setState((){busy=true;error=null;});
    try{await widget.request('$path/avaliacao-digital','PUT',{'liberada':enabled});if(mounted){changed=true;await load();}}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> apply()async{
    final done=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>ExamForm(data:data,save:(body)=>widget.request('$path/avaliacao','POST',body)));
    if(mounted&&done==true){changed=true;await load();}
  }
  Future<void> diploma()async{
    if(busy||loading)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Emitir certificado de conclusão'),
      content:const Text('O certificado ficará registrado com um número permanente. Se já foi emitido, será utilizada a mesma identificação.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Emitir PDF'))]));
    if(!mounted||ok!=true)return;
    setState((){busy=true;error=null;});
    try{
      final d=await widget.request('$path/diploma','POST',{});
      final bytes=await buildDiplomaPdf(d);
      if(!mounted)return;
      await Printing.sharePdf(bytes:bytes,filename:'${d['numero']}.pdf');
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  Future<void> conclude()async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Concluir discipulado?'),
      content:const Text('Confirme a conclusão desta matrícula. Os critérios serão verificados novamente pelo servidor. O discípulo em discipulado ficará disponível na lista de preparação para o batismo.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Concluir'))]));
    if(!mounted||ok!=true||busy)return;
    setState((){busy=true;error=null;});
    try{await widget.request('$path/concluir','POST',{});if(mounted){changed=true;await load();}}
    catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:false,child:AlertDialog(
    title:Text('Avaliação — ${widget.student['nome']??'Aluno'}'),
    content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(loading||busy)const LinearProgressIndicator(),
      if(error!=null)...[Text(error!),TextButton(onPressed:loading||busy?null:load,child:const Text('Atualizar'))],
      if(data.isNotEmpty)...[
        CourseGrid(student:data),
        if(data['continuo']==true)const Text('Contínuo · A prova é opcional. Conclua todas as lições e tarefas.') else
        Text('Situação: ${data['status']??''}'),
        Text('Melhor nota: ${data['nota']??'—'} / 100 · mínima: ${data['nota_minima']}'),
        Text('Frequência: ${data['frequencia']}% · mínima: ${data['frequencia_minima']}%'),
        if(data['continuo']!=true)Text('Presenças: ${data['presencas']} de ${data['aulas_confirmadas']} aulas confirmadas'),
        if(data['continuo']!=true)Text('Lições ministradas: ${data['licoes_ministradas']} de ${data['total_licoes']}'),
        Text('Tentativas: ${data['tentativas']} de ${data['limite']}'),
        Text(data['aprovado']==true?'Prova aprovada':'Prova ainda não aprovada',style:TextStyle(fontWeight:FontWeight.bold,color:data['aprovado']==true?Colors.green.shade800:null)),
        const Divider(),
        const Text('Histórico de avaliações'),
        for(final h in _rows(data['historico']))ListTile(contentPadding:EdgeInsets.zero,title:Text('Tentativa ${h['numero_tentativa']}: ${h['percentual']}%'),
          subtitle:Text(h['aprovado']==true?'Aprovado':'Não aprovado')),
        if(['INSCRITO','ATIVO'].contains(data['status']))SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Liberar prova digital ao aluno'),subtitle:const Text('Exige todas as lições ministradas e frequência mínima.'),value:data['avaliacao_digital_liberada']==true,onChanged:busy||loading?null:digital),
        if(data['pode_aplicar']==true)FilledButton.icon(onPressed:busy||loading?null:apply,icon:const Icon(Icons.quiz_outlined),label:const Text('Aplicar prova')),
        if(data['status']=='CONCLUIDO')const Text('Discipulado concluído. A avaliação pastoral e o batismo são acompanhados em Pessoas → Preparação para batismo.'),
        if(data['status']=='CONCLUIDO')FilledButton.icon(onPressed:busy||loading?null:diploma,icon:const Icon(Icons.workspace_premium_outlined),label:const Text('Emitir ou reemitir certificado')),
        if(data['pode_concluir']==true)FilledButton.icon(onPressed:busy||loading?null:conclude,icon:const Icon(Icons.check_circle_outline),label:const Text('Concluir discipulado')),
        if(_rows(data['perguntas']).isEmpty&&data['aprovado']!=true)const Text('Não há questões disponíveis. Confira o banco de perguntas do currículo.'),
      ],
    ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,changed),child:const Text('Fechar'))]));
}
class ExamForm extends StatefulWidget{
  const ExamForm({super.key,required this.data,required this.save});
  final Map<String,dynamic> data;
  final Future<Map<String,dynamic>> Function(Map<String,dynamic>) save;
  @override
  State<ExamForm> createState()=>_ExamFormState();
}
class _ExamFormState extends State<ExamForm>{
  final answers=<int,int>{};
  bool saving=false;
  String? error;
  Map<String,dynamic>? result;
  List<Map<String,dynamic>> get questions=>_rows(widget.data['perguntas']);
  Future<void> submit()async{
    if(saving||result!=null||answers.length!=questions.length)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Entregar avaliação?'),
      content:const Text('O envio contará como uma tentativa. Confira todas as respostas.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Revisar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Entregar'))]));
    if(!mounted||ok!=true)return;
    setState((){saving=true;error=null;});
    try{
      final r=await widget.save({'versao':widget.data['versao'],'respostas':[for(var i=0;i<questions.length;i++)answers[i]!]});
      if(mounted){setState(()=>result=r);}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>saving=false);}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving&&result==null,child:AlertDialog(
    title:Text(result==null?'Avaliação final':'Resultado da avaliação'),
    content:SizedBox(width:560,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(result!=null)...[
        Text('${result!['nota']}%',style:Theme.of(context).textTheme.headlineLarge),
        Text(result!['aprovado']==true?'Aprovado na prova':'Não aprovado nesta tentativa'),
        Text('Acertos: ${result!['pontos']} de ${questions.length}'),
      ]else...[
        Text('${answers.length} de ${questions.length} questões respondidas'),
        for(var i=0;i<questions.length;i++)...[
          const Divider(),
          Text('${i+1}. ${questions[i]['pergunta']}',style:const TextStyle(fontWeight:FontWeight.bold)),
          for(var j=0;j<(questions[i]['opcoes'] as List).length;j++)ListTile(
            contentPadding:EdgeInsets.zero,leading:Icon(answers[i]==j?Icons.radio_button_checked:Icons.radio_button_unchecked),
            title:Text((questions[i]['opcoes'] as List)[j].toString()),onTap:saving?null:()=>setState(()=>answers[i]=j)),
        ],
      ],
      if(error!=null)Text(error!),
      if(saving)const LinearProgressIndicator(),
    ]))),actions:[
      if(result==null)TextButton(onPressed:saving?null:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
      FilledButton(onPressed:result!=null?()=>Navigator.pop(context,true):saving||answers.length!=questions.length||questions.isEmpty?null:submit,
        child:Text(result==null?'Entregar prova':'Fechar resultado')),
    ]));
}
