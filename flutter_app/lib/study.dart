import 'package:flutter/material.dart';
import 'users.dart';

List<Map<String,dynamic>> studyRows(dynamic raw) => raw is List ? raw.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList() : [];
String studyDate(dynamic d) => d?.toString().split('T').first ?? '—';
String isoDate(DateTime d) => '${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';

class StudyPage extends StatefulWidget {
  const StudyPage({super.key,required this.read,required this.request,required this.profile});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  @override
  State<StudyPage> createState()=>_StudyPageState();
}
class _StudyPageState extends State<StudyPage>{
  List<Map<String,dynamic>> curricula=[],classes=[];
  bool loading=true,canCreate=false,showClasses=true;
  String? error;
  int get level=>userLevel(widget.profile['nivel']);
  bool get canCreateClass=>level==1||(widget.profile['permissoes'] is List&&(widget.profile['permissoes'] as List).contains('discipulado.turmas'));
  @override
  void initState(){super.initState();reload();}
  Future<void> reload()async{
    setState((){loading=true;error=null;});
    try{
      final c=await widget.request('/discipulado/curriculos','GET',null);
      final t=await widget.request('/nivel4/turmas','GET',null);
      if(mounted){setState((){curricula=studyRows(c['curriculos']);classes=studyRows(t['turmas']);canCreate=c['pode_criar']==true;});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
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
  Future<void> openCurriculum(Map<String,dynamic> c)async{
    await showDialog<void>(context:context,builder:(_)=>CurriculumDetail(id:c['id'].toString(),request:widget.request));
    if(mounted)await reload();
  }
  Future<void> openClass(Map<String,dynamic> c)async{
    await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>ClassDetail(row:c,request:widget.request,read:widget.read,profile:widget.profile));
    if(mounted)await reload();
  }
  Future<void> newClass()async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>NewClassForm(
      curricula:curricula,request:widget.request,read:widget.read,profile:widget.profile));
    if(mounted&&saved==true)await reload();
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Discipulado',style:Theme.of(context).textTheme.headlineSmall),
    const SizedBox(height:8),
    const Text('Currículos, turmas, alunos, aulas e frequência. As turmas seguem a cidade de atuação do usuário.'),
    const SizedBox(height:16),
    Wrap(spacing:8,runSpacing:8,children:[
      ChoiceChip(label:const Text('Turmas'),selected:showClasses,onSelected:(_)=>setState(()=>showClasses=true)),
      ChoiceChip(label:const Text('Currículos'),selected:!showClasses,onSelected:(_)=>setState(()=>showClasses=false)),
      if(showClasses&&canCreateClass)FilledButton.icon(onPressed:loading||error!=null?null:newClass,icon:const Icon(Icons.add),label:const Text('Nova turma')),
      if(!showClasses&&canCreate)FilledButton.icon(onPressed:loading||error!=null?null:()=>editCurriculum(),icon:const Icon(Icons.add),label:const Text('Novo currículo')),
    ]),
    const SizedBox(height:12),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!),OutlinedButton(onPressed:reload,child:const Text('Tentar novamente'))],
    if(!loading&&error==null)...[
      if(showClasses)...[
        if(classes.isEmpty)const Text('Nenhuma turma disponível na sua cidade.'),
        ...classes.map((c)=>Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:ListTile(
          leading:const Icon(Icons.groups_outlined),title:Text(c['nome']?.toString()??'Turma'),
          subtitle:Text([c['curriculo_nome'],c['professor_nome'],c['status'],'${c['total_alunos']??0} aluno(s)'].where((x)=>x!=null).join(' · ')),
          trailing:const Icon(Icons.chevron_right),onTap:()=>openClass(c),
        )))),
      ]else...[
        if(curricula.isEmpty)const Text('Nenhum currículo disponível.'),
        ...curricula.map((c)=>Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:ListTile(
          leading:const Icon(Icons.menu_book_outlined),title:Text(c['nome']?.toString()??'Currículo'),
          subtitle:Text('${c['modulos']??0} módulos · ${c['licoes']??0} lições${c['ativo']==false||c['desativado_na_cidade']==true?' · Inativo':''}'),
          trailing:c['editavel']==true?IconButton(tooltip:'Alterar currículo',onPressed:()=>editCurriculum(c),icon:const Icon(Icons.edit_outlined)):const Icon(Icons.chevron_right),
          onTap:()=>openCurriculum(c),
        )))),
      ],
    ],
  ]);
}
class StudyFields extends StatefulWidget{
  const StudyFields({super.key,required this.title,required this.initial,required this.labels,required this.requiredKeys,required this.save,this.numbers=const {}});
  final String title;
  final Map<String,dynamic> initial;
  final Map<String,String> labels;
  final Set<String> requiredKeys,numbers;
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
      for(final e in widget.labels.entries)Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(
        controller:fields[e.key],enabled:!saving,decoration:InputDecoration(labelText:e.value),
        keyboardType:widget.numbers.contains(e.key)?TextInputType.number:TextInputType.multiline,maxLines:widget.numbers.contains(e.key)||e.key=='nome'||e.key=='titulo'?1:3,
        validator:(v){
          if(widget.requiredKeys.contains(e.key)&&(v??'').trim().isEmpty)return 'Campo obrigatório.';
          if(widget.numbers.contains(e.key)&&int.tryParse(v??'')==null)return 'Informe um número inteiro.';
          return null;
        })),
      if(error!=null)Text(error!),
      if(saving)const LinearProgressIndicator(),
    ])))),
    actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving?null:submit,child:const Text('Salvar'))],
  ));
}
class CurriculumDetail extends StatefulWidget{
  const CurriculumDetail({super.key,required this.id,required this.request});
  final String id;
  final UserRequest request;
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
  Future<void> edit({Map<String,dynamic>? module,Map<String,dynamic>? lesson,bool isLesson=false})async{
    final row=isLesson?lesson:module;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>StudyFields(
      title:isLesson?'Lição':'Módulo',initial:row??{},
      labels:isLesson?const {'titulo':'Tema *','objetivo':'Objetivo','versiculos':'Versículos','resumo':'Resumo','video_url':'Link do vídeo','slides_url':'Link dos slides'}:const {'nome':'Nome *','descricao':'Descrição'},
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
            subtitle:Text(m['descricao']?.toString()??''),trailing:data['editavel']==true?IconButton(onPressed:()=>edit(module:m),icon:const Icon(Icons.edit_outlined)):null),
          for(final l in studyRows(m['licoes']))ExpansionTile(title:Text('${l['ordem']??''}. ${l['titulo']??''}'),children:[
            Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              for(final k in ['objetivo','versiculos','resumo','video_url','slides_url'])if(l[k]!=null&&l[k].toString().isNotEmpty)SelectableText(l[k].toString()),
              if(data['editavel']==true)OutlinedButton(onPressed:()=>edit(module:m,lesson:l,isLesson:true),child:const Text('Alterar lição')),
            ])),
          ]),
          if(data['editavel']==true)TextButton.icon(onPressed:()=>edit(module:m,isLesson:true),icon:const Icon(Icons.add),label:const Text('Nova lição')),
        ],
      ],
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))],
  );
}
class NewClassForm extends StatefulWidget{
  const NewClassForm({super.key,required this.curricula,required this.request,required this.read,required this.profile});
  final List<Map<String,dynamic>> curricula;
  final UserRequest request;
  final UserList read;
  final Map<String,dynamic> profile;
  @override
  State<NewClassForm> createState()=>_NewClassFormState();
}
class _NewClassFormState extends State<NewClassForm>{
  final name=TextEditingController();
  List<Map<String,dynamic>> teachers=[],congs=[];
  String? curriculum,teacher,cong,error;
  DateTime start=DateTime.now();
  bool loading=true,saving=false;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){name.dispose();super.dispose();}
  Future<void> load()async{
    try{
      final city=userId(widget.profile['cidade_id']);
      if(city==null)throw Exception('Seu usuário precisa ter uma cidade de atuação.');
      final cities=await widget.read('/estrutura/cidades');
      final us=userLevel(widget.profile['nivel'])<=3?await widget.read('/usuarios'):<Map<String,dynamic>>[];
      final own=widget.profile;
      if(mounted){setState((){
        congs=studyRows(cities.where((c)=>userId(c['id'])==city).firstOrNull?['congregacoes']);
        teachers=us.where((u)=>userId(u['cidade_id'])==city&&u['ativo']!=false&&userId(u['id'])!=userId(own['id'])).toList();
        teachers.insert(0,own);teacher=userId(own['id']);
      });}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  Widget select(String label,String? value,List<Map<String,dynamic>> rows,ValueChanged<String?> change,{bool optional=false})=>Padding(
    padding:const EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(initialValue:value,isExpanded:true,decoration:InputDecoration(labelText:label),
      items:[if(optional)const DropdownMenuItem(value:'',child:Text('Sem seleção')),...rows.map((x)=>DropdownMenuItem(value:userId(x['id']),child:Text(x['nome']?.toString()??'',overflow:TextOverflow.ellipsis)))],
      onChanged:saving||loading?null:(v)=>change(userId(v))));
  Future<void> save()async{
    if(saving||loading)return;
    if(name.text.trim().isEmpty||curriculum==null||teacher==null){setState(()=>error='Informe nome, currículo e professor.');return;}
    setState((){saving=true;error=null;});
    try{
      await widget.request('/nivel4/turmas','POST',{'nome':name.text.trim(),'curriculo_id':curriculum,'professor_id':teacher,'congregacao_id':cong,'data_inicio':isoDate(start)});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){saving=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:const Text('Nova turma'),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(loading)const LinearProgressIndicator(),
      TextField(controller:name,enabled:!saving,decoration:const InputDecoration(labelText:'Nome da turma *')),
      const SizedBox(height:12),
      select('Currículo *',curriculum,widget.curricula.where((c)=>c['ativo']!=false&&c['desativado_na_cidade']!=true).toList(),(v)=>setState(()=>curriculum=v)),
      select('Professor *',teacher,teachers,(v)=>setState(()=>teacher=v)),
      select('Congregação',cong,congs,(v)=>setState(()=>cong=v),optional:true),
      OutlinedButton(onPressed:saving?null:()async{final d=await showDatePicker(context:context,initialDate:start,firstDate:DateTime(2000),lastDate:DateTime(2100));if(mounted&&d!=null)setState(()=>start=d);},child:Text('Início: ${isoDate(start)}')),
      if(error!=null)Text(error!),
    ]))),actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:saving||loading||teacher==null?null:save,child:const Text('Cadastrar'))],
  ));
}
