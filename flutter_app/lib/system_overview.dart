import 'package:flutter/material.dart';
import 'users.dart';
import 'study.dart' show studyRows;

const levelNames=['Fornecedor','Pastor presidente','Pastor local','Coordenador','Líder / equipe','Aluno / discípulo'];
const levelDescriptions=['Clientes, planos e recebíveis. Conta comercial separada.','Estrutura da denominação, usuários, cargos, relatórios e planejamento.','Cidade, congregações, equipes e registro de batismo.','Organização de campanhas, turmas, responsáveis e acompanhamento.','Evangelismo, visitas, atividades e ensino conforme atribuições.','Aulas, materiais, presença, avaliações, comunicados e certificado pessoal.'];
class SystemOverview extends StatefulWidget{
 const SystemOverview({super.key,required this.request,required this.read,required this.level,this.onOpen});
 final UserRequest request;final UserList read;final int level;final ValueChanged<String>? onOpen;
 @override State<SystemOverview> createState()=>_SystemOverviewState();
}
class _SystemOverviewState extends State<SystemOverview>{
 Map<String,dynamic> data={};bool loading=false;String? error;
 @override void initState(){super.initState();if(widget.level==1){load();}}
 Future<void> load()async{
 setState((){loading=true;error=null;});
 try{final r=await widget.request('/painel/niveis','GET',null);if(mounted)setState(()=>data=r);}
 catch(e){if(mounted)setState(()=>error=e.toString());}
 finally{if(mounted)setState(()=>loading=false);}
 }
 Widget modules(int level){
 const groups=<int,Map<String,String>>{
 1:{'structure':'Estrutura','users':'Usuários','roles':'Cargos','settings':'Configurações','pastoral':'Painel estratégico e metas','reports':'Relatórios'},
 2:{'structure':'Congregações','people':'Pessoas e batismos','care':'Cuidado pastoral','reports':'Indicadores'},
 3:{'users':'Equipes','campaigns':'Campanhas','study':'Turmas e currículos','tasks':'Tarefas','agenda':'Agenda'},
 4:{'people':'Cadastro de pessoas','follow':'Acompanhamento e visitas','campaigns':'Evangelismo','study':'Aulas e avaliações','avisos':'Avisos'}
 };
 return Wrap(spacing:6,runSpacing:6,children:[for(final e in (groups[level]??{}).entries)OutlinedButton(onPressed:widget.onOpen==null?null:()=>widget.onOpen!(e.key),child:Text(e.value))]);
 }
 @override Widget build(BuildContext context){
 final rows=studyRows(data['niveis']);
 return AlertDialog(title:const Text('Organograma e visão do sistema'),content:SizedBox(width:600,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 const Text('Fornecedor: administração comercial. Níveis 1 a 5: gestão e operação da denominação. Não há troca de identidade nesta tela.'),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 for(var i=0;i<6;i++)...[
 if(i>0)const Icon(Icons.arrow_downward),
 Card(child:Padding(padding:const EdgeInsets.all(8),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 ListTile(leading:CircleAvatar(child:Text('$i')),title:Text(levelNames[i]),subtitle:Text(levelDescriptions[i]+(widget.level==1&&i>0?'\nUsuários ativos: ${rows.where((r)=>r['nivel']==i).firstOrNull?['ativos']??'—'}':''))),
 if(widget.level==1&&i>=1&&i<=4)modules(i),
 if(widget.level==1&&i==5)FilledButton.icon(onPressed:()=>showDialog<void>(context:context,builder:(_)=>StudentSupervision(request:widget.request,read:widget.read)),icon:const Icon(Icons.school_outlined),label:const Text('Supervisão de alunos')),
 ]))),
 ],
 const Divider(),const Text('Jornada: evangelismo → cadastro → acompanhamento → matrícula → aulas e frequência → avaliação → conclusão → batismo registrado pelo responsável autorizado. Cuidado pastoral e retorno quando necessário.'),

 ]))),actions:[if(widget.level==1)TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
}
class StudentSupervision extends StatefulWidget{
 const StudentSupervision({super.key,required this.request,required this.read});
 final UserRequest request;final UserList read;
 @override State<StudentSupervision> createState()=>_StudentSupervisionState();
}
class _StudentSupervisionState extends State<StudentSupervision>{
 final search=TextEditingController();List<Map<String,dynamic>> rows=[],cities=[];
 String? city,error;bool loading=true;int seq=0;
 @override void initState(){super.initState();load();loadCities();}
 @override void dispose(){search.dispose();super.dispose();}
 Future<void> loadCities()async{
 try{final r=await widget.read('/estrutura/cidades');if(mounted)setState(()=>cities=r);}
 catch(_){if(mounted)setState(()=>cities=[]);}
 }
 Future<void> load()async{
 final n=++seq;setState((){loading=true;error=null;rows=[];});
 try{final q=Uri(queryParameters:{'busca':search.text.trim(),if(city!=null)'cidade_id':city!}).query;
 final r=await widget.request('/painel/alunos-supervisao?$q','GET',null);if(mounted&&n==seq)setState(()=>rows=studyRows(r['alunos']));}
 catch(e){if(mounted&&n==seq)setState(()=>error=e.toString());}
 finally{if(mounted&&n==seq)setState(()=>loading=false);}
 }
 @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Nível 5 · Supervisão de alunos'),content:SizedBox(width:620,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 const Text('Consulta administrativa, somente leitura. Não permite responder provas ou acessar a conta de outro usuário.'),
 TextField(controller:search,onSubmitted:(_)=>load(),decoration:InputDecoration(labelText:'Aluno ou turma',suffixIcon:IconButton(onPressed:load,icon:const Icon(Icons.search)))),
 if(cities.isNotEmpty)DropdownButtonFormField<String>(key:ValueKey(city),initialValue:city??'',isExpanded:true,decoration:const InputDecoration(labelText:'Cidade'),items:[const DropdownMenuItem(value:'',child:Text('Todas')),for(final c in cities)DropdownMenuItem(value:userId(c['id']),child:Text(c['nome'].toString(),overflow:TextOverflow.ellipsis))],onChanged:(v){setState(()=>city=userId(v));load();}),
 if(loading)const LinearProgressIndicator(),if(error!=null)Text(error!),
 if(!loading&&rows.isEmpty&&error==null)const Text('Nenhuma matrícula encontrada.'),
 for(final r in rows)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text(r['aluno'].toString(),style:Theme.of(context).textTheme.titleMedium),
 Text("${r['cidade']} · ${r['turma']} · ${r['curriculo']}"),
 Text("Matrícula: ${r['status']} · Acesso: ${r['acesso_ativo']==true?'Ativo':'Não habilitado ou inativo'}"),
 Text("Presenças: ${r['presencas']}/${r['aulas']} · Nota: ${r['nota_prova']??'—'}"),
 Text("Avaliação: ${r['prova_concluida']==true?'Concluída':'Pendente'} · Certificado: ${r['certificado']==true?'Emitido':'Não emitido'}"),
 ]))),
 const Text('Até 500 matrículas. Use a busca para localizar outros registros.'),
 ]))),actions:[TextButton(onPressed:loading?null:load,child:const Text('Atualizar')),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
}
