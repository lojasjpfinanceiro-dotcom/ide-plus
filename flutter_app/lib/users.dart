import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'geo_fields.dart';
import 'quick_create.dart';
import 'photos.dart';

typedef UserList = Future<List<Map<String,dynamic>>> Function(String path);
typedef UserRequest = Future<Map<String,dynamic>> Function(String path, String method, Map<String,dynamic>? body);
const userRoles = ['Fornecedor','Pastor Presidente','Pastor Local','Coordenador','Professor','Aluno'];
int userLevel(dynamic v) => int.tryParse(v.toString()) ?? -1;
String? userId(dynamic v) => v == null || v.toString().isEmpty ? null : v.toString();

/// Abre a conversa do WhatsApp com o link público, sem enviar senha ou convite privado.
String? ideWhatsAppNumber(dynamic raw){
  final value=raw?.toString().trim()??'';
  var digits=value.replaceAll(RegExp(r'[^0-9]'),'');
  if(value.startsWith('+'))return digits.length>=8&&digits.length<=15&&!digits.startsWith('0')?digits:null;
  if(digits.startsWith('00')){digits=digits.substring(2);return digits.length>=8&&digits.length<=15&&!digits.startsWith('0')?digits:null;}
  if(digits.length==10||digits.length==11)digits='55$digits';
  if((digits.length==12||digits.length==13)&&digits.startsWith('55'))return digits;
  return null;
}
Uri? ideWhatsAppLink(dynamic phone,{dynamic denominacaoId}){
  final n=ideWhatsAppNumber(phone);
  if(n==null)return null;
  final code=denominacaoId?.toString()??'';
  final link=Uri.https('ide-plus.onrender.com','/',RegExp(r'^[1-9][0-9]*$').hasMatch(code)?{'denominacao':code}:null);
  return Uri.https('wa.me','/$n',{'text':'Olá! Acesse o IDE+ • Fazendo discípulos em todo lugar: $link'});
}
Future<void> shareIdeWhatsApp(BuildContext context,dynamic phone,{dynamic denominacaoId})async{
  final uri=ideWhatsAppLink(phone,denominacaoId:denominacaoId);
  if(uri==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Informe um telefone válido com DDD ou código do país.')));return;}
  try{if(!await launchUrl(uri,mode:LaunchMode.externalApplication,webOnlyWindowName:'_blank'))throw Exception('Não foi possível abrir o WhatsApp.');}
  catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
}
dynamic userWhatsApp(Map<String,dynamic> u)=>ideWhatsAppNumber(u['telefone'])!=null?u['telefone']:u['whatsapp'];
bool canPurgeUser(Map<String,dynamic> profile,Map<String,dynamic> u){
  final manager=userLevel(profile['nivel']), target=userLevel(u['nivel']);
  return userId(profile['id'])!=userId(u['id'])&&target>=1&&target<=5&&(manager==1||manager>=2&&manager<=4&&target>manager);
}

Map<String,dynamic> normalizeUnassigned(Map<String,dynamic> p)=>{...p,'pessoa_id':p['id'],'id':null,'nivel':null,'sem_nivel':true,'ativo':null};

class UsersPage extends StatefulWidget {
  const UsersPage({super.key,required this.read,required this.request,required this.profile,this.onPastoral,this.onNewPerson,this.onEditPerson});
  final UserList read;
  final UserRequest request;
  final Map<String,dynamic> profile;
  final VoidCallback? onPastoral,onNewPerson;
  final Future<bool> Function(String)? onEditPerson;
  @override
  State<UsersPage> createState() => _UsersPageState();
}
class _UsersPageState extends State<UsersPage> {
  List<Map<String,dynamic>> users = [], cities = [], cargos = [], unassigned=[];
  final search = TextEditingController();
  bool loading = true;
  String? error;
  int? filterLevel;
  bool geral = false;
  int get level => userLevel(widget.profile['nivel']);
  bool get canManage => level == 1 || (widget.profile['permissoes'] is List && (widget.profile['permissoes'] as List).contains('usuarios.gerenciar'));
  @override
  void initState() { super.initState(); geral=level==1; reload(); }
  @override
  void dispose() { search.dispose(); super.dispose(); }
  Future<void> reload() async {
    setState(() { loading = true; error = null; });
    try {
      final data = await Future.wait([widget.read('/usuarios'),level==4?Future.value(<Map<String,dynamic>>[]):widget.read('/cargos'),widget.read('/estrutura/cidades'),widget.onPastoral==null?Future.value(<Map<String,dynamic>>[]):widget.read('/usuarios/pessoas-sem-nivel')]);
      if (!mounted) return;
      setState(() { users = data[0]; cargos = data[1]; cities = data[2]; unassigned=data[3].map((p)=>normalizeUnassigned(p)).toList(); });
    } catch(e) { if(mounted) setState(() { error = e.toString(); }); }
    finally { if(mounted) setState(() { loading = false; }); }
  }
  Future<void> openForm(Map<String,dynamic> user) async {
    if (!canManage || user['gerenciavel']==false) return;
    final saved = await showDialog<bool>(context:context,barrierDismissible:false,builder:(_) => UserForm(
      initial:user, profile:widget.profile, cities:cities, cargos:cargos, request:widget.request,read:widget.read,
    ));
    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Usuário salvo.')));
    await reload();
  }
  Future<void> choosePerson() async {
    final picked = await showDialog<Map<String,dynamic>>(context:context,barrierDismissible:false,
      builder:(_) => ExistingPersonPicker(read:widget.read,request:widget.request,users:users));
    if (mounted && picked != null) {
      if(picked['gerenciavel']==false){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Professor já cadastrado. Use a seleção da turma para vinculá-lo.')));return;}
      await openForm(picked);
    }
  }
  Future<void> openPermissions(Map<String,dynamic> u) async {
    if(!canManage || u['gerenciavel']==false || userLevel(u['nivel']) <= 1 || userLevel(u['nivel'])>=5 || userId(u['id']) == userId(widget.profile['id']))return;
    await showDialog<bool>(context:context,barrierDismissible:false,builder:(_) => IndividualPermissions(user:u,request:widget.request));
  }
  Future<void> accountAction(String action,Map<String,dynamic> u)async{
    if(action=='define'){
      final done=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>DefinePersonAccessDialog(personId:u['pessoa_id'].toString(),request:widget.request,read:widget.read,profile:widget.profile));
      if(mounted&&done==true)await reload();return;
    }
    if(action=='personEdit'&&widget.onEditPerson!=null){if(await widget.onEditPerson!(u['pessoa_id'].toString())&&mounted)await reload();return;}
    if(action=='share'){await shareIdeWhatsApp(context,userWhatsApp(u),denominacaoId:widget.profile['denominacao_id']);return;}
    if(action=='edit'){await openForm(u);return;}
    if(action=='permissions'){await openPermissions(u);return;}
    if(action=='purge'){
      final deleted=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>UserPurgeDialog(user:u,request:widget.request));
      if(mounted&&deleted==true){await reload();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Usuário e histórico selecionado excluídos definitivamente.')));}
      return;
    }
    if(action=='deactivate'){
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Desativar acesso'),content:const Text('O usuário deixará de entrar, mas seu histórico será preservado.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Desativar'))]));
      if(!mounted||yes!=true)return;
      try{await widget.request('/usuarios/${u['id']}','DELETE',null);if(mounted)await reload();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    }
  }
  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    final results = [...users,...unassigned].where((u) => (filterLevel == null || userLevel(u['nivel']) == filterLevel) &&
      [u['nome'],u['cidade'],u['cargo'],u['telefone'],u['cpf'],u['cpf_mascarado'],u['email']].any((v) => v != null && v.toString().toLowerCase().contains(q))).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:12,children:[
        Text(widget.onPastoral!=null?'Cadastro de pessoas':level == 1 ? 'Todos os usuários' : level == 4 ? 'Meus alunos' : level == 3 ? 'Professores e alunos' : 'Usuários e equipes',style:Theme.of(context).textTheme.headlineSmall),
        if(canManage && level<4) FilledButton.icon(onPressed:loading || error != null ? null : choosePerson,icon:const Icon(Icons.person_add_alt),label:Text(widget.onPastoral!=null?'Cadastrar com nível de acesso':level==3?'Cadastrar professor':'Novo usuário')),
      ]),
      if(widget.onNewPerson!=null||widget.onPastoral!=null)Wrap(spacing:8,children:[if(widget.onNewPerson!=null)OutlinedButton.icon(onPressed:widget.onNewPerson,icon:const Icon(Icons.person_add),label:const Text('Novo convertido sem nível')),if(widget.onPastoral!=null)OutlinedButton.icon(onPressed:widget.onPastoral,icon:const Icon(Icons.favorite_outline),label:const Text('Acompanhamento pastoral'))]),
      if(canManage&&widget.onPastoral==null)OutlinedButton.icon(onPressed:loading?null:()async{
        final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>UnassignedPeopleDialog(read:widget.read,request:widget.request,profile:widget.profile));
        if(mounted&&saved==true)await reload();
      },icon:const Icon(Icons.person_add_alt_1,color:Colors.green),label:const Text('Pessoas sem nível • Definir acesso')),
      if(level == 1) ...[
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          ChoiceChip(label:const Text('Cadastro geral • Todos'),selected:geral,onSelected:(_)=>setState(()=>geral=true)),
          ChoiceChip(label:const Text('Lista de cartões'),selected:!geral,onSelected:(_)=>setState(()=>geral=false)),
        ]),
      ],
      if((level==1 && geral)||level==2) DenominationDirectory(read:widget.read, request:widget.request, profile:widget.profile, managed:users, onEdit:openForm, onPermissions:openPermissions, onChanged:reload,includePeople:widget.onPastoral!=null,onEditPerson:widget.onEditPerson) else ...[
      const SizedBox(height:12),
      Text(level==4?'Gerencie os alunos vinculados às suas turmas.':level==3?'Gerencie os professores e alunos da sua cidade.':level==2?'Gerencie os níveis 3 a 5 da sua cidade.':'Gerencie os níveis 1 a 5 da denominação.'),
      const SizedBox(height:16),
      TextField(controller:search,onChanged:(_) => setState(() {}),decoration:const InputDecoration(labelText:'Pesquisar nome, cargo, cidade ou documento',prefixIcon:Icon(Icons.search))),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        ChoiceChip(label:const Text('Todos'),selected:filterLevel == null,onSelected:(_) => setState(() { filterLevel = null; })),
        if(widget.onPastoral!=null)ChoiceChip(label:const Text('Sem nível / sem acesso'),selected:filterLevel == -1,onSelected:(_)=>setState(()=>filterLevel=-1)),
        for(final n in [1,2,3,4,5].where((n) => level == 1 || n>level))
          ChoiceChip(label:Text(level==3 && n==4 ? 'Professores · Nível 4' : level==3 && n==5 ? 'Alunos · Nível 5' : userRoles[n]),selected:filterLevel == n,onSelected:(_) => setState(() { filterLevel = n; })),
      ]),
      const SizedBox(height:12),
      if(loading) const LinearProgressIndicator(),
      if(error != null) ...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),OutlinedButton(onPressed:reload,child:const Text('Tentar novamente'))],
      if(!loading && error == null) ...[
        Text('${results.length} usuário(s)'),
        const SizedBox(height:8),
        if(results.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('Nenhum usuário encontrado.'))),
        ...results.map((u) {
          final n = userLevel(u['nivel']);
          final sem=u['sem_nivel']==true;
          final editable=canManage && u['gerenciavel']!=false;
          return Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:ListTile(
            leading:PhotoAvatar(photo:u['foto'],fallback:u['ativo'] == false ? Icons.person_off_outlined : Icons.person_outline),
            title:Text(u['nome']?.toString() ?? 'Usuário'),
            subtitle:Text([if(sem) 'Sem nível / sem acesso',if(n >= 1 && n <= 5) userRoles[n],if(!editable) 'Consulta',u['cargo'],u['cidade'],if(u['ativo'] == false) 'Inativo',if(u['trocar_senha'] == true) 'Senha provisória',u['cpf_mascarado'] ?? u['email']].where((x) => x != null && x.toString().isNotEmpty).join(' · ')),
            trailing:sem?PopupMenuButton<String>(tooltip:'Ações da pessoa',icon:const Icon(Icons.more_vert,color:Colors.blue),onSelected:(action)=>accountAction(action,u),itemBuilder:(_)=>[const PopupMenuItem(value:'define',child:Text('Definir nível e acesso')),if(widget.onEditPerson!=null)const PopupMenuItem(value:'personEdit',child:Text('Alterar pessoa')),const PopupMenuItem(value:'share',child:Text('Enviar link IDE+ pelo WhatsApp'))]):editable ? PopupMenuButton<String>(tooltip:'Ações do usuário',icon:const Icon(Icons.more_vert,color:Colors.blue),onSelected:(action)=>accountAction(action,u),itemBuilder:(_)=>[
              const PopupMenuItem(value:'edit',child:Text('Alterar dados / reativar')),
              if(n>1&&n<5&&userId(u['id'])!=userId(widget.profile['id']))const PopupMenuItem(value:'permissions',child:Text('Alterar permissões')),
              if(u['ativo']==true&&userId(u['id'])!=userId(widget.profile['id']))const PopupMenuItem(value:'deactivate',child:Text('Desativar acesso')),
              const PopupMenuItem(value:'share',child:Text('Enviar link IDE+ pelo WhatsApp')),
              if(canPurgeUser(widget.profile,u))const PopupMenuItem(value:'purge',child:Text('Excluir definitivamente',style:TextStyle(color:Colors.red))),
            ]) : null,
            onTap:sem?()=>accountAction('define',u):editable ? () => openForm(u) : null,
          )));
        }),
      ],
      ],
    ]);
  }
}

class ExistingPersonPicker extends StatefulWidget {
  const ExistingPersonPicker({super.key,required this.read,required this.request,required this.users,this.manualLabel='Cadastro manual'});
  final UserList read;
  final UserRequest request;
  final List<Map<String,dynamic>> users;
  final String manualLabel;
  @override
  State<ExistingPersonPicker> createState() => _ExistingPersonPickerState();
}
class _ExistingPersonPickerState extends State<ExistingPersonPicker> {
  final search = TextEditingController();
  List<Map<String,dynamic>> results = [];
  bool loading = true, choosing = false, accountsOnly = false;
  String? error;
  int seq = 0;
  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() { search.dispose(); super.dispose(); }
  Future<void> load() async {
    final current = ++seq;
    setState(() { loading = true; error = null; });
    try {
      final q = Uri(queryParameters:{'busca':search.text.trim()}).query;
      final rows = await widget.read('/usuarios/pessoas-existentes?$q');
      if(mounted && current == seq) setState(() { results = rows; });
    } catch(e) { if(mounted && current == seq) setState(() { error = e.toString(); results = []; }); }
    finally { if(mounted && current == seq) setState(() { loading = false; }); }
  }
  Future<void> choose(Map<String,dynamic> row) async {
    if(choosing) return;
    setState(() { choosing = true; error = null; });
    try {
      final p = await widget.request('/usuarios/pessoas-existentes/${row['id']}','GET',null);
      if(!mounted) return;
      if(p['tem_usuario'] == true) {
        final account = widget.users.where((u) => userId(u['id']) == userId(p['usuario_id'])).firstOrNull;
        if(account == null) throw Exception('Esta pessoa já possui usuário fora da sua área de gestão.');
        Navigator.pop(context,account);
      } else {
        Navigator.pop(context,{'pessoa_id':p['id'],for(final k in ['nome','cpf','telefone','foto','cidade_id','nascimento']) k:p[k]});
      }
    } catch(e) { if(mounted) setState(() { error = e.toString(); choosing = false; }); }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop:!choosing,child:AlertDialog(
    title:const Text('Aproveitar cadastro existente'),
    content:SizedBox(width:540,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Wrap(spacing:8,runSpacing:6,children:[
        ChoiceChip(label:const Text('Pessoas'),selected:!accountsOnly,onSelected:choosing?null:(_)=>setState(()=>accountsOnly=false)),
        ChoiceChip(label:const Text('Usuários existentes'),selected:accountsOnly,onSelected:choosing?null:(_)=>setState(()=>accountsOnly=true)),
      ]),
      const SizedBox(height:8),
      TextField(controller:search,enabled:!choosing,onChanged:(_){if(accountsOnly)setState((){});},onSubmitted:(_) {if(!accountsOnly)load();},decoration:InputDecoration(labelText:'Nome, CPF ou telefone',prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(onPressed:choosing ? null : (){if(accountsOnly){setState((){});}else{load();}},icon:const Icon(Icons.arrow_forward)))),
      const SizedBox(height:8),
      if(loading || choosing) const LinearProgressIndicator(),
      if(error != null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      Flexible(child:SizedBox(height:320,child:ListView(children:[
        if(accountsOnly)...[
          const Padding(padding:EdgeInsets.all(8),child:Text('Selecione uma conta para alterar o cargo ou nível sem criar outro login.')),
          for(final u in widget.users.where((u)=>['nome','cpf','cpf_mascarado','telefone','email','cargo'].any((k)=>(u[k]?.toString()??'').toLowerCase().contains(search.text.trim().toLowerCase()))))
            ListTile(title:Text(u['nome']?.toString()??'Usuário'),subtitle:Text([u['cargo'],u['cidade'],if(u['ativo']==false)'Inativo'].where((v)=>v!=null).join(' · ')),trailing:const Icon(Icons.edit_outlined),onTap:choosing?null:()=>Navigator.pop(context,u)),
        ]else...[
        if(!loading && results.isEmpty) const Padding(padding:EdgeInsets.all(12),child:Text('Nenhuma pessoa encontrada.')),
        ...results.map((p) => ListTile(title:Text(p['nome']?.toString() ?? 'Pessoa'),
          subtitle:Text([p['cidade'],p['telefone'],if(p['tem_usuario'] == true) 'Já possui usuário'].where((x) => x != null).join(' · ')),
          trailing:const Icon(Icons.chevron_right),onTap:choosing ? null : () => choose(p))),
        ],
      ]))),
    ])),
    actions:[TextButton(onPressed:choosing ? null : () => Navigator.pop(context),child:const Text('Cancelar')),
      FilledButton(onPressed:choosing ? null : () => Navigator.pop(context,<String,dynamic>{}),child:Text(widget.manualLabel))],
  ));
}

class UserForm extends StatefulWidget {
  const UserForm({super.key,required this.initial,required this.profile,required this.cities,required this.cargos,required this.request,this.read,this.fixedCity});
  final Map<String,dynamic> initial,profile;
  final List<Map<String,dynamic>> cities,cargos;
  final UserRequest request;
  final UserList? read;
  final String? fixedCity;
  @override
  State<UserForm> createState() => _UserFormState();
}
class _UserFormState extends State<UserForm> {
  final form = GlobalKey<FormState>();
  final fields = {for(final k in ['nome','cpf','email','telefone','senha','nascimento']) k:TextEditingController()};
  late Map<String,dynamic> account;
  late List<Map<String,dynamic>> cityRows,roleRows;
  late int selectedLevel;
  String? city,cargo,error,notice;
  bool outside = false,active = true,saving = false,checking = false,obscure = true,photoBusy = false;
  int get manager => userLevel(widget.profile['nivel']);
  bool get editing => account['id'] != null;
  bool get own => editing && userId(account['id']) == userId(widget.profile['id']);
  List<int> get levels => editing ? (own?[userLevel(account['nivel'])]:[1,2,3,4,5].where((n)=>manager==1||n>manager).toList()) : [1,2,3,4].where((n) => manager == 1 ? n <= 2 : n == manager + 1).toList();
  List<Map<String,dynamic>> get availableCargos => roleRows.where((c) =>
    (userLevel(c['nivel']) == selectedLevel && (c['cidade_id'] == null || userId(c['cidade_id']) == city) && c['ativo'] != false) ||
    (editing && userId(c['id']) == cargo && userId(c['id']) == userId(account['cargo_id']) &&
      selectedLevel == userLevel(account['nivel']) && city == userId(account['cidade_id']))).toList();
  @override
  void initState() { super.initState();cityRows=widget.cities;roleRows=widget.cargos;fill(widget.initial); }
  void fill(Map<String,dynamic> value) {
    account = Map<String,dynamic>.from(value);
    for(final k in fields.keys) { fields[k]!.text = k == 'senha' ? '' : value[k]?.toString() ?? ''; }
    final n = userLevel(value['nivel']);
    selectedLevel = levels.contains(n) ? n : manager == 1 ? 2 : manager+1;
    city = manager == 1 ? userId(editing ? value['cidade_id'] : value['cidade_id'] ?? widget.profile['cidade_id']) : userId(widget.profile['cidade_id']);
    if(!cityRows.any((c) => userId(c['id']) == city)) city = null;
    if(widget.fixedCity!=null&&!editing){city=widget.fixedCity;}
    cargo = userId(value['cargo_id']);
    if(!availableCargos.any((c) => userId(c['id']) == cargo)) cargo = null;
    outside = value['fora_do_brasil'] == true;
    active = value['ativo'] != false;
    error = null;
  }
  @override
  void dispose() { for(final c in fields.values) { c.dispose(); } super.dispose(); }
  Future<bool> checkCpf() async {
    final cpf = fields['cpf']!.text.trim();
    if(editing || cpf.isEmpty) return true;
    if(!RegExp(r'^\d{11}$').hasMatch(cpf.replaceAll(RegExp(r'\D'),'')))throw Exception('Informe os 11 dígitos do CPF.');
    final r = await widget.request('/usuarios/localizar-cpf','POST',{'cpf':cpf});
    if(!mounted) return false;
    if(r['indisponivel'] == true) throw Exception('Este CPF pertence a uma conta fora da sua área de gestão.');
    if(r['encontrado'] == true && r['usuario'] is Map) {
      final existing=Map<String,dynamic>.from(r['usuario'] as Map);
      if(!levels.contains(userLevel(existing['nivel'])))throw Exception('Esta conta pertence a outro nível de responsabilidade.');
      setState(() { fill(existing); notice = 'Conta existente localizada. Confira os dados e o cargo antes de salvar a alteração.'; });
      return false;
    }
    setState(() { notice = 'Não foi encontrada uma conta com este CPF.'; });
    return true;
  }
  Future<void> lookup() async {
    if(checking || saving || photoBusy) return;
    setState(() { checking = true; error = null; notice = null; });
    try { await checkCpf(); } catch(e) { if(mounted) setState(() { error = e.toString(); }); }
    finally { if(mounted) setState(() { checking = false; }); }
  }
  Future<void> submit() async {
    if(saving || checking || photoBusy) return;
    if(editing&&selectedLevel!=userLevel(account['nivel'])){
      final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Alterar nível de acesso?'),content:Text("Mudar ${account['nome']} de nível ${account['nivel']} para nível $selectedLevel — ${userRoles[selectedLevel]}. Login, pessoa e histórico serão preservados; as permissões passam a seguir o novo nível e cargo."),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar mudança'))]));
      if(!mounted||accepted!=true)return;
    }
    setState(() { saving = true; error = null; });
    try {
      if(!await checkCpf() || !mounted) return;
      if(editing&&!levels.contains(userLevel(account['nivel'])))throw Exception('Esta conta pertence a outro nível de responsabilidade.');
      if(!(form.currentState?.validate() ?? false)) return;
      if(widget.fixedCity!=null&&city!=widget.fixedCity)throw Exception('A conta deve pertencer à cidade selecionada no cadastro anterior.');
      if(selectedLevel >= 2 && city == null) throw Exception('Selecione a cidade de atuação.');
      final body = <String,dynamic>{
        for(final e in fields.entries) if(e.key != 'senha' || e.value.text.isNotEmpty) e.key:e.key == 'senha' ? e.value.text : e.value.text.trim(),
        'nivel':selectedLevel,'cidade_id':city,'cargo_id':selectedLevel==5?null:cargo,if(!editing&&account['pessoa_id']!=null)'pessoa_id':account['pessoa_id'],'foto':account['foto'],'fora_do_brasil':outside,'ativo':active,
      };
      await widget.request(editing ? '/usuarios/${account['id']}' : '/usuarios',editing ? 'PUT' : 'POST',body);
      if(mounted) Navigator.pop(context,true);
    } catch(e) {
      if(mounted) setState(() { error = e.toString(); });
    } finally { if(mounted) setState(() { saving = false; }); }
  }
  Future<void> addLinked(bool isCity)async{
    final read=widget.read;
    if(read==null||saving||checking)return;
    setState(()=>checking=true);
    try{
      final id=await (isCity?quickStructure(context,read,widget.request,widget.profile,'cidade'):quickRole(context,read,widget.request,widget.profile,selectedLevel));
      if(!mounted||id==null)return;
      final rows=await read(isCity?'/estrutura/cidades':'/cargos');
      if(mounted){setState((){if(isCity){cityRows=rows;city=id;cargo=null;}else{roleRows=rows;cargo=availableCargos.any((r)=>userId(r['id'])==id)?id:null;}});}
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>checking=false);}}
  }
  Widget field(String k,String label,{String? Function(String?)? validate}) => Padding(padding:const EdgeInsets.only(bottom:12),
    child:TextFormField(controller:fields[k],enabled:!saving && !checking,keyboardType:k=='email'?TextInputType.emailAddress:k=='cpf'||k=='telefone'?TextInputType.phone:TextInputType.text,decoration:InputDecoration(labelText:label),validator:validate));
  Widget select(String label,String? value,List<Map<String,dynamic>> options,ValueChanged<String?> change) => Padding(
    padding:const EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(
      key:ValueKey('$label-$value'),initialValue:value,isExpanded:true,decoration:InputDecoration(labelText:label),
      items:[const DropdownMenuItem(value:'',child:Text('Sem seleção')), ...options.map((o) => DropdownMenuItem(value:userId(o['id']),child:Text(o['nome']?.toString() ?? '',overflow:TextOverflow.ellipsis)))],
      onChanged:saving || checking ? null : (v) => change(userId(v)),
    ));
  @override
  Widget build(BuildContext context) => PopScope(canPop:!saving && !checking && !photoBusy,child:AlertDialog(
    title:Text(editing ? 'Alterar usuário' : 'Novo usuário'),
    content:SizedBox(width:540,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(notice != null) Padding(padding:const EdgeInsets.only(bottom:12),child:Text(notice!)),
      PhotoEditor(key:ValueKey(account['id']?.toString()??'novo'),photo:account['foto']?.toString(),enabled:!saving&&!checking,
        onChanged:(v)=>setState(()=>account['foto']=v),onBusy:(v)=>setState(()=>photoBusy=v)),
      field('nome','Nome completo *',validate:(v) => (v ?? '').trim().isEmpty ? 'Informe o nome.' : null),
      field('cpf',editing && account['tem_cpf'] == true && account['cpf'] == null ? 'CPF (em branco mantém o atual)' : 'CPF (login)',validate:(v){
        final s=(v??'').trim();
        if(s.isEmpty&&selectedLevel>=2&&selectedLevel<=4&&!outside&&account['tem_cpf']!=true&&!(editing&&(account['email']?.toString().isNotEmpty??false)))return 'Informe o CPF.';
        if(s.isNotEmpty&&!RegExp(r'^\d{11}$').hasMatch(s.replaceAll(RegExp(r'\D'),'')))return 'Informe os 11 dígitos do CPF.';
        return null;
      }),
      if(!editing) OutlinedButton.icon(onPressed:saving || checking || photoBusy ? null : lookup,icon:const Icon(Icons.manage_search),label:const Text('Localizar cadastro pelo CPF')),
      CheckboxListTile(contentPadding:EdgeInsets.zero,value:outside,onChanged:saving || checking ? null : (v) => setState(() { outside = v ?? false; }),title:const Text('Mora fora do Brasil')),
      field('email','E-mail',validate:(v){
        final s=(v??'').trim();
        if(s.isEmpty&&fields['cpf']!.text.trim().isEmpty&&account['tem_cpf']!=true)return 'Informe CPF ou e-mail para o login.';
        if(s.isNotEmpty&&!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s))return 'Informe um e-mail válido.';
        return null;
      }),
      field('telefone','Telefone / WhatsApp'),
      OutlinedButton.icon(onPressed:()=>shareIdeWhatsApp(context,fields['telefone']!.text.trim().isNotEmpty?fields['telefone']!.text:userWhatsApp(account),denominacaoId:widget.profile['denominacao_id']),icon:const Icon(Icons.chat,color:Colors.green),label:const Text('Enviar link do IDE+ pelo WhatsApp')),
      Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(
        controller:fields['nascimento'],readOnly:true,enabled:!saving&&!checking,
        decoration:InputDecoration(labelText:'Nascimento (AAAA-MM-DD)',suffixIcon:IconButton(
          tooltip:'Limpar nascimento',onPressed:saving||checking?null:()=>setState(()=>fields['nascimento']!.clear()),icon:const Icon(Icons.clear))),
        onTap:()async{
          final now=DateTime.now();
          final current=DateTime.tryParse(fields['nascimento']!.text);
          final selected=await showDatePicker(context:context,initialDate:current!=null&&current.year>=1900&&!current.isAfter(now)?current:DateTime(now.year-30),firstDate:DateTime(1900),lastDate:now);
          if(mounted&&selected!=null)setState(()=>fields['nascimento']!.text=selected.toIso8601String().substring(0,10));
        },
      )),
      DropdownButtonFormField<int>(key:ValueKey('level-$selectedLevel'),initialValue:selectedLevel,decoration:const InputDecoration(labelText:'Nível de acesso'),
        items:levels.map((n) => DropdownMenuItem(value:n,child:Text('$n — ${userRoles[n]}'))).toList(),isExpanded:true,
        onChanged:saving || checking || own || levels.length==1 ? null : (v) { if(v != null) setState(() { selectedLevel=v; cargo=null; }); }),
      const SizedBox(height:12),
      CityFields(cities:cityRows,value:city,cityLabel:'Cidade de atuação',requiredValue:selectedLevel>=2,clearable:selectedLevel==1,onChanged:manager==1&&selectedLevel!=5&&widget.fixedCity==null&&!saving&&!checking?(v)=>setState((){city=v;cargo=null;}):null),
      if(manager==1&&selectedLevel!=5&&widget.read!=null&&widget.fixedCity==null)quickButton('Cadastrar cidade',saving||checking?null:()=>addLinked(true)),
      if(selectedLevel!=5) select('Cargo / função',cargo,availableCargos,(v) => setState(() { cargo=v; })),
      if(selectedLevel!=5&&widget.read!=null&&canQuick(widget.profile,'cargos.gerenciar')&&(manager==1||selectedLevel>manager))quickButton('Cadastrar cargo / função',saving||checking?null:()=>addLinked(false)),
      TextFormField(controller:fields['senha'],enabled:!saving && !checking,obscureText:obscure,decoration:InputDecoration(
        labelText:editing ? 'Nova senha (opcional)' : 'Senha provisória *',
        suffixIcon:IconButton(onPressed:() => setState(() { obscure=!obscure; }),icon:Icon(obscure ? Icons.visibility : Icons.visibility_off))),
        validator:(v) => (!editing || (v ?? '').isNotEmpty) && (v ?? '').length < 6 ? 'Mínimo de 6 caracteres.' : null),
      if(editing && !own) CheckboxListTile(contentPadding:EdgeInsets.zero,value:active,onChanged:saving || checking ? null : (v) => setState(() { active=v ?? true; }),title:const Text('Usuário ativo')),
      if(error != null) Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if(saving || checking) const LinearProgressIndicator(),
    ])))),
    actions:[TextButton(onPressed:saving || checking || photoBusy ? null : () => Navigator.pop(context),child:const Text('Cancelar')),
      FilledButton(onPressed:saving || checking || photoBusy ? null : submit,child:Text(saving ? 'Salvando…' : editing ? 'Salvar alterações' : 'Cadastrar'))],
  ));
}

class IndividualPermissions extends StatefulWidget {
  const IndividualPermissions({super.key,required this.user,required this.request});
  final Map<String,dynamic> user;
  final UserRequest request;
  @override
  State<IndividualPermissions> createState()=>_IndividualPermissionsState();
}
class _IndividualPermissionsState extends State<IndividualPermissions>{
  List<Map<String,dynamic>> rows=[];
  Map<String,String> choices={};
  bool loading=true,saving=false,total=false;
  String? error;
  String get path=>'/usuarios/${widget.user['id']}/permissoes';
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{
      final r=await widget.request(path,'GET',null);
      final raw=r['permissoes'];
      if(raw is! List)throw Exception('Resposta de permissões inválida.');
      final items=raw.map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      if(mounted){setState((){
        rows=items;total=r['acesso_total']==true;
        choices={for(final p in items) p['codigo'].toString():p['individual']==true?'sim':p['individual']==false?'nao':'padrao'};
      });}
    }catch(e){if(mounted)setState((){error=e.toString();});}
    finally{if(mounted)setState((){loading=false;});}
  }
  Future<void> save()async{
    if(saving||loading||total||rows.isEmpty)return;
    setState((){saving=true;error=null;});
    try{
      await widget.request(path,'PUT',{'permissoes':[for(final p in choices.entries)
        {'codigo':p.key,'individual':p.value=='padrao'?null:p.value=='sim'}]});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState((){saving=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context){
    final groups=<String,List<Map<String,dynamic>>>{};
    for(final p in rows){groups.putIfAbsent(p['modulo']?.toString()??'Outros',()=>[]).add(p);}
    return PopScope(canPop:!saving,child:AlertDialog(
      title:Text('Acessos — ${widget.user['nome'] ?? ''}'),
      content:SizedBox(width:560,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        const Text('O padrão vem do nível e do cargo. Altere somente as exceções desta pessoa.'),
        if(total)const Text('Este nível possui acesso total.'),
        if(loading||saving)const LinearProgressIndicator(),
        if(error!=null)...[Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),if(rows.isEmpty)TextButton(onPressed:load,child:const Text('Tentar novamente'))],
        for(final g in groups.entries)...[
          const Divider(),
          Text(g.key,style:Theme.of(context).textTheme.titleMedium),
          for(final p in g.value)Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(p['descricao']?.toString()??p['codigo'].toString()),
            Text('Padrão: ${p['padrao']==true?'tem acesso':'sem acesso'}',style:Theme.of(context).textTheme.bodySmall),
            const SizedBox(height:4),
            DropdownButtonFormField<String>(initialValue:choices[p['codigo'].toString()]??'padrao',isExpanded:true,
              items:const [DropdownMenuItem(value:'padrao',child:Text('Padrão')),DropdownMenuItem(value:'sim',child:Text('Tem acesso')),DropdownMenuItem(value:'nao',child:Text('Sem acesso'))],
              onChanged:loading||saving||total?null:(v){if(v!=null)setState(()=>choices[p['codigo'].toString()]=v);}),
          ])),
        ],
      ]))),
      actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Cancelar')),
        if(!total)FilledButton(onPressed:loading||saving||rows.isEmpty?null:save,child:const Text('Salvar acessos'))],
    ));
  }
}

class DenominationDirectory extends StatefulWidget {
  const DenominationDirectory({super.key,required this.read,this.request,this.profile=const {},this.managed=const [],this.onEdit,this.onPermissions,this.onChanged,this.includePeople=false,this.onEditPerson});
  final UserList read;
  final UserRequest? request;
  final Map<String,dynamic> profile;
  final List<Map<String,dynamic>> managed;
  final Future<void> Function(Map<String,dynamic>)? onEdit,onPermissions;
  final Future<void> Function()? onChanged;
  final bool includePeople;
  final Future<bool> Function(String)? onEditPerson;
  @override
  State<DenominationDirectory> createState()=>_DenominationDirectoryState();
}
class _DenominationDirectoryState extends State<DenominationDirectory>{
  List<Map<String,dynamic>> rows=[];
  final search=TextEditingController();
  final filters=<String,String>{};
  bool loading=true;
  String sortKey='nome';
  bool ascending=true;
  final horizontal=ScrollController();
  static const cols=['foto','nome','acoes','cpf','nivel','cargo','cidade','nascimento','idade','telefone','email','pais','estado','bairro','endereco','numero','congregacoes','ativo','denominacao','cadastrado_por','criado_em','id','fora_do_brasil','trocar_senha'];
  String? error;
  static const labels={'nome':'Nome do usuário','cpf':'CPF','cargo':'Cargo / função','nivel':'Nível','nascimento':'Nascimento','idade':'Idade','telefone':'Telefone','email':'E-mail','pais':'País','estado':'Estado','cidade':'Cidade','bairro':'Bairro','endereco':'Endereço','numero':'Número','congregacoes':'Congregações','denominacao':'Denominação','cadastrado_por':'Cadastrado por','criado_em':'Cadastro','ativo':'Situação','id':'Código','fora_do_brasil':'Mora fora do Brasil','trocar_senha':'Senha provisória'};
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){search.dispose();horizontal.dispose();super.dispose();}
  Future<void> load()async{
    setState((){loading=true;error=null;});
    try{final data=await widget.read('/usuarios/cadastro-geral');final pessoas=widget.includePeople?await widget.read('/usuarios/pessoas-sem-nivel'):<Map<String,dynamic>>[];if(mounted)setState(()=>rows=[...data,...pessoas.map(normalizeUnassigned)]);}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  String value(Map<String,dynamic> u,String k){
    if(u['sem_nivel']==true){if(k=='nivel')return 'Sem nível';if(k=='ativo')return 'Sem acesso';if(k=='id')return 'Pessoa #${u['pessoa_id']}';}
    final v=u[k];if(v==null)return k=='cidade'?'Sem cidade':k=='cpf'&&u['tem_cpf']==true?(u['cpf_mascarado']?.toString()??'Protegido'):'';
    if(k=='cpf'){final digits=v.toString().replaceAll(RegExp(r'\D'),'');if(digits.length==11)return '${digits.substring(0,3)}.${digits.substring(3,6)}.${digits.substring(6,9)}-${digits.substring(9)}';}
    if(k=='nivel'){final n=userLevel(v);return n==5?'5 — Aluno':n>=0&&n<userRoles.length?'$n — ${userRoles[n]}':v.toString();}
    if(k=='ativo')return v==true?'Ativo':'Inativo';
    if(k=='fora_do_brasil'||k=='trocar_senha')return v==true?'Sim':'Não';
    if(k=='nascimento'||k=='criado_em'){final d=DateTime.tryParse(v.toString());if(d!=null)return '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';}
    return v.toString();
  }
  bool birthday(Map<String,dynamic> u){
    final f=filters['aniv']??'';if(f.isEmpty)return true;
    final d=DateTime.tryParse(u['nascimento']?.toString()??'');if(d==null)return false;
    final now=DateTime.now();if(f=='Mês')return d.month==now.month;
    for(var i=0;i<(f=='Hoje'?1:7);i++){final x=DateTime(now.year,now.month,now.day+i);if(x.month==d.month&&x.day==d.day)return true;}return false;
  }
  List<Map<String,dynamic>> get filtered=>rows.where((u)=>labels.keys.any((k)=>value(u,k).toLowerCase().contains(search.text.trim().toLowerCase()))&&filters.entries.every((e)=>e.key=='aniv'||e.value.isEmpty||(e.key=='cpf_status'?(hasCpf(u)?'Com CPF':'Sem CPF')==e.value:value(u,e.key)==e.value))&&birthday(u)).toList();
  bool hasCpf(Map<String,dynamic> u)=>u['tem_cpf']==true||(u['cpf']?.toString().trim()??'').isNotEmpty;
  int compareRows(Map<String,dynamic> a,Map<String,dynamic> b){
    final av=value(a,sortKey),bv=value(b,sortKey);
    int cmp;
    if(sortKey=='cpf' && hasCpf(a)!=hasCpf(b)) {
      cmp=hasCpf(a)?1:-1;
    } else if(['nivel','idade','id'].contains(sortKey)){
      cmp=(int.tryParse(a[sortKey]?.toString()??'')??-1).compareTo(int.tryParse(b[sortKey]?.toString()??'')??-1);
    } else if(['nascimento','criado_em'].contains(sortKey)){
      cmp=(a[sortKey]?.toString()??'').compareTo(b[sortKey]?.toString()??'');
    } else {
      cmp=av.toLowerCase().compareTo(bv.toLowerCase());
    }
    if(cmp==0)return value(a,'nome').toLowerCase().compareTo(value(b,'nome').toLowerCase());
    return ascending?cmp:-cmp;
  }
  void sortBy(String key){setState((){if(sortKey==key){ascending=!ascending;}else{sortKey=key;ascending=true;}});}
  Widget filter(String k,String label,List<String> options){
    final selected=filters[k]??'';
    return SizedBox(width:180,child:DropdownButtonFormField<String>(key:ValueKey('$k-$selected'),initialValue:options.contains(selected)?selected:'',isExpanded:true,decoration:InputDecoration(labelText:label),items:[const DropdownMenuItem(value:'',child:Text('Todos')),for(final s in options)DropdownMenuItem(value:s,child:Text(s,overflow:TextOverflow.ellipsis))],onChanged:(v)=>setState(()=>filters[k]=v??'')));
  }
  Map<String,dynamic>? managedUser(Map<String,dynamic> u){
    if(u['sem_nivel']==true)return null;
    if(userLevel(widget.profile['nivel'])==1 && u['gerenciavel']==true)return u;
    for(final m in widget.managed){if(userId(m['id'])==userId(u['id']))return m;}
    return null;
  }
  bool ownAccount(Map<String,dynamic> u)=>userId(u['id'])==userId(widget.profile['id']);
  bool changing=false;
  Future<void> runAction(String action,Map<String,dynamic> u) async {
    if(action=='view'){ficha(u);return;}
    if(action=='define'&&widget.request!=null){final done=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>DefinePersonAccessDialog(personId:u['pessoa_id'].toString(),request:widget.request!,read:widget.read,profile:widget.profile));if(mounted&&done==true){await widget.onChanged?.call();if(mounted)await load();}return;}
    if(action=='personEdit'&&widget.onEditPerson!=null){if(await widget.onEditPerson!(u['pessoa_id'].toString())&&mounted)await load();return;}
    if(action=='share'){await shareIdeWhatsApp(context,userWhatsApp(u),denominacaoId:widget.profile['denominacao_id']);return;}
    final m=managedUser(u);
    if(m==null||changing)return;
    if(action=='purge'&&widget.request!=null){
      final deleted=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>UserPurgeDialog(user:u,request:widget.request!));
      if(!mounted||deleted!=true)return;
      await widget.onChanged?.call();
      if(mounted)await load();
      return;
    }
    if(action=='edit'&&widget.onEdit!=null){await widget.onEdit!(m);if(mounted)await load();return;}
    if(action=='permissions'&&widget.onPermissions!=null&&!ownAccount(u)&&userLevel(u['nivel'])>1&&userLevel(u['nivel'])<5){await widget.onPermissions!(m);return;}
    if((action!='deactivate'&&action!='remove')||ownAccount(u)||widget.request==null||u['ativo']!=true)return;
    setState(()=>changing=true);
    try{
      final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:Text(action=='remove'?'Excluir acesso':'Desativar usuário'),
        content:Text('Confirma desativar o acesso de ${value(u,'nome')}? O histórico será preservado. Esta operação não apaga o cadastro do banco.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
      if(confirmed!=true||!mounted)return;
      await widget.request!('/usuarios/${u['id']}','DELETE',null);
      if(!mounted)return;
      await widget.onChanged?.call();
      if(mounted){await load();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Acesso desativado. Histórico preservado.')));}
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>changing=false);}
  }
  List<PopupMenuEntry<String>> actionItems(Map<String,dynamic> u,{bool includeView=true}){
    if(u['sem_nivel']==true){return [
      if(includeView)const PopupMenuItem(value:'view',child:Text('Visualizar pessoa')),
      const PopupMenuItem(value:'define',child:Text('Definir nível e acesso')),
      if(widget.onEditPerson!=null)const PopupMenuItem(value:'personEdit',child:Text('Alterar pessoa')),
      const PopupMenuItem(value:'share',child:Text('Enviar link IDE+ pelo WhatsApp')),
    ];}
    final allowed=managedUser(u)!=null;
    final other=!ownAccount(u);
    final canDisable=allowed&&other&&u['ativo']==true&&widget.request!=null;
    return [
      if(includeView)const PopupMenuItem(value:'view',child:Text('Visualizar')),
      PopupMenuItem(value:'edit',enabled:allowed&&widget.onEdit!=null,child:const Text('Alterar dados')),
      PopupMenuItem(value:'permissions',enabled:allowed&&other&&userLevel(u['nivel'])>1&&userLevel(u['nivel'])<5&&widget.onPermissions!=null,child:const Text('Alterar permissões')),
      PopupMenuItem(value:'deactivate',enabled:canDisable,child:const Text('Desativar usuário')),
      PopupMenuItem(value:'remove',enabled:canDisable,child:const Text('Excluir acesso (preserva histórico)')),
      const PopupMenuItem(value:'share',child:Text('Enviar link IDE+ pelo WhatsApp')),
      if(allowed&&canPurgeUser(widget.profile,u)&&widget.request!=null)const PopupMenuItem(value:'purge',child:Text('Excluir definitivamente',style:TextStyle(color:Colors.red))),
      if(!allowed)const PopupMenuItem<String>(enabled:false,child:Text('Fora da sua responsabilidade direta. Utilize o perfil do gestor responsável.',style:TextStyle(fontSize:12))),
      if(allowed&&!other)const PopupMenuItem<String>(enabled:false,child:Text('Sua própria conta não pode ser desativada ou excluída.',style:TextStyle(fontSize:12))),
      if(allowed&&other&&u['ativo']!=true)const PopupMenuItem<String>(enabled:false,child:Text('Conta já inativa.',style:TextStyle(fontSize:12))),
    ];
  }
  void ficha(Map<String,dynamic> u){
    showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text(value(u,'nome')),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      PhotoAvatar(photo:u['foto'],fallback:Icons.person_outline),
      for(final e in labels.entries) Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Text('${e.value}: ${value(u,e.key).isEmpty?'Não informado':value(u,e.key)}')),
    ]))),actions:[if(actionItems(u,includeView:false).isNotEmpty) PopupMenuButton<String>(tooltip:'Ações do usuário',enabled:!changing,itemBuilder:(_)=>actionItems(u,includeView:false),onSelected:(action){Navigator.pop(ctx);runAction(action,u);},child:const Padding(padding:EdgeInsets.all(12),child:Text('Ações'))),TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
  }
  @override
  Widget build(BuildContext context){
    final result=filtered..sort(compareRows);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const SizedBox(height:12),
      Text(widget.includePeople?'Pessoas • Cadastro geral':userLevel(widget.profile['nivel'])==2?'Cadastro geral da gestão local':'Cadastro geral da denominação',style:Theme.of(context).textTheme.titleLarge),
      Text(userLevel(widget.profile['nivel'])==2?'Usuários dos níveis 3 a 5 da sua cidade.':'Todos os usuários dos níveis 1 a 5, de todas as cidades desta denominação, inclusive inativos e sem cidade definida.'),
      const SizedBox(height:12),
      if(userLevel(widget.profile['nivel'])==1&&!loading&&error==null)...[
        Card(color:const Color(0xFFE3ECF7),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(widget.includePeople?'${rows.length} pessoas cadastradas':'${rows.length} usuários cadastrados',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:19,color:Color(0xFF175DA8))),
          Wrap(spacing:8,runSpacing:4,children:[
            Text('${rows.where((u)=>u['ativo']==true).length} ativos',style:const TextStyle(color:Color(0xFF176B42),fontWeight:FontWeight.bold)),
            Text('${rows.where((u)=>u['ativo']==false).length} inativos',style:const TextStyle(color:Color(0xFFB42318))),
            if(widget.includePeople)Text('${rows.where((u)=>u['sem_nivel']==true).length} sem nível / sem acesso'),
            Text('${rows.where((u)=>u['trocar_senha']==true).length} com senha provisória',style:const TextStyle(color:Color(0xFF9A4C08))),
          ]),
        ]))),
        Wrap(spacing:5,runSpacing:4,children:[
          ChoiceChip(label:const Text('Todos os níveis'),selected:(filters['nivel']??'').isEmpty,onSelected:(_)=>setState(()=>filters.remove('nivel'))),
          if(widget.includePeople)ChoiceChip(label:Text('Sem nível · ${rows.where((u)=>u['sem_nivel']==true).length}'),selected:filters['nivel']=='Sem nível',onSelected:(_)=>setState(()=>filters['nivel']='Sem nível')),
          for(final n in [1,2,3,4,5]) ChoiceChip(label:Text('Nível $n · ${rows.where((u)=>userLevel(u['nivel'])==n).length}'),selected:filters['nivel']=='$n — ${userRoles[n]}',onSelected:(_)=>setState(()=>filters['nivel']='$n — ${userRoles[n]}')),
        ]),
        const SizedBox(height:12),
      ],
      TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Pesquisar usuário',prefixIcon:Icon(Icons.search))),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        for(final k in ['nivel','cargo','pais','estado','cidade','ativo']) filter(k,labels[k]!,k=='nivel'&&userLevel(widget.profile['nivel'])==1?[if(widget.includePeople)'Sem nível',for(final n in [1,2,3,4,5])'$n — ${userRoles[n]}']:(rows.map((u)=>value(u,k)).where((s)=>s.isNotEmpty).toSet().toList()..sort())),
        filter('cpf_status','CPF',['Com CPF','Sem CPF']),
        filter('aniv','Aniversariantes',['Hoje','Próximos 7 dias','Mês']),
        TextButton(onPressed:(){setState((){filters.clear();search.clear();});},child:const Text('Limpar filtros')),
        IconButton(onPressed:loading?null:load,tooltip:'Atualizar',icon:const Icon(Icons.refresh)),
      ]),
      if(loading)const LinearProgressIndicator(),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(!loading&&error==null)...[
        const SizedBox(height:12),
        Text('${result.length} de ${rows.length} ${widget.includePeople?'pessoas':'usuários'} · ${result.where((u)=>u['ativo']==true).length} ativos · ${result.map((u)=>u['cidade_id']).where((x)=>x!=null).toSet().length} cidades'),
        if(result.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Nenhum usuário encontrado.')),
        Text('CPF: ${result.where(hasCpf).length} informado(s) · ${result.where((u)=>!hasCpf(u)).length} não informado(s)',style:const TextStyle(fontWeight:FontWeight.w600)),
        const SizedBox(height:6),
        const Text('Toque no cabeçalho para ordenar. Deslize a tabela para os lados para ver as demais colunas.',style:TextStyle(fontSize:12)),
        if(result.isNotEmpty) Scrollbar(
          controller:horizontal,thumbVisibility:true,notificationPredicate:(n)=>n.metrics.axis==Axis.horizontal,
          child:SingleChildScrollView(controller:horizontal,scrollDirection:Axis.horizontal,
            child:DataTable(
              sortColumnIndex:cols.indexOf(sortKey),sortAscending:ascending,columnSpacing:16,horizontalMargin:10,
              headingRowHeight:42,dataRowMinHeight:38,dataRowMaxHeight:54,
              headingRowColor:WidgetStatePropertyAll(Theme.of(context).colorScheme.surfaceContainerHighest),
              columns:[for(final k in cols)DataColumn(label:Text(k=='foto'?'Foto':k=='acoes'?'Ações':labels[k]!,style:const TextStyle(fontWeight:FontWeight.bold)),onSort:k=='foto'||k=='acoes'?null:(_,__)=>sortBy(k))],
              rows:[for(final u in result)DataRow(cells:[for(final k in cols)if(k=='acoes')DataCell(PopupMenuButton<String>(icon:const Icon(Icons.more_vert,color:Colors.blue),tooltip:'Ações do usuário',enabled:!changing,itemBuilder:(_)=>actionItems(u),onSelected:(action)=>runAction(action,u)))else DataCell(
                k=='foto'?PhotoAvatar(photo:u['foto'],fallback:Icons.person_outline):
                k=='cpf'&&!hasCpf(u)?const Text('Não informado',style:TextStyle(color:Colors.red,fontWeight:FontWeight.w600)):
                ConstrainedBox(constraints:BoxConstraints(maxWidth:k=='nome'?170:k=='cargo'?220:240),child:Text(value(u,k),maxLines:2,overflow:TextOverflow.ellipsis)),
                onTap:()=>ficha(u))])],
            ),
          ),
        ),
      ],
    ]);
  }
}

class UserPurgeDialog extends StatefulWidget{
  const UserPurgeDialog({super.key,required this.user,required this.request});
  final Map<String,dynamic> user;
  final UserRequest request;
  @override State<UserPurgeDialog> createState()=>_UserPurgeDialogState();
}
class _UserPurgeDialogState extends State<UserPurgeDialog>{
  final confirmation=TextEditingController(),password=TextEditingController();
  Map<String,dynamic>? preview;
  bool busy=true;
  String? error;
  String get path=>'/usuarios/${widget.user['id']}/exclusao';
  static const labels={'usuarios':'Conta de acesso','turmas':'Turmas como titular (serão apagadas)','inscricoes_turma':'Matrículas das turmas / aluno','aulas_ministradas':'Aulas das turmas','presenca_aulas':'Registros de frequência','provas':'Provas','respostas_prova':'Resultados de provas','diplomas':'Diplomas','entregas_aula':'Entregas de tarefas','chamada_checkins':'Registros de presença online','visitas':'Visitas próprias','pessoa_acompanhamentos':'Acompanhamentos próprios','turmas_auxiliar':'Turmas como auxiliar (apenas desvinculado)','cidades_responsaveis':'Cidades (responsável desvinculado)','congregacoes_responsaveis':'Congregações (responsável desvinculado)','usuarios_subordinados':'Contas subordinadas (preservadas)','ide_congregacao_solicitacoes':'Solicitações de congregação da conta'};
  @override void initState(){super.initState();load();}
  @override void dispose(){confirmation.dispose();password.dispose();super.dispose();}
  Future<void> load()async{
    setState((){busy=true;error=null;preview=null;confirmation.clear();password.clear();});
    try{final r=await widget.request('$path/previa','POST',{});if(mounted)setState(()=>preview=r);}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> execute()async{
    if(busy||preview==null)return;
    setState((){busy=true;error=null;});
    try{
      await widget.request('$path/executar','POST',{'chave':preview!['chave'],'confirmacao':confirmation.text.trim(),'senha':password.text});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context){
    final p=preview;
    final count=p?['contagem'];
    final phrase=p?['frase']?.toString()??'EXCLUIR DEFINITIVAMENTE';
    return PopScope(canPop:!busy,child:AlertDialog(
      title:const Text('Exclusão definitiva',style:TextStyle(color:Colors.red)),
      content:SizedBox(width:480,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        Text("${widget.user['nome']} · Conta #${widget.user['id']}",style:const TextStyle(fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        const Text('Atenção: esta operação é irreversível. Ao excluir o titular, serão apagadas suas turmas e o histórico de todos os alunos dessas turmas. As contas e cadastros de outras pessoas, biblioteca, auditoria e turmas de outro titular serão preservados.',style:TextStyle(color:Colors.red)),
        if(busy)const LinearProgressIndicator(),
        if(count is Map) ...[
          const SizedBox(height:12),
          for(final item in labels.entries) if((count[item.key]??0)!=0) Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Text('${item.value}: ${count[item.key]}')),
          const SizedBox(height:12),
          Text('Digite $phrase para autorizar:'),
          TextField(controller:confirmation,enabled:!busy,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Frase de confirmação')),
          const SizedBox(height:8),
          TextField(controller:password,enabled:!busy,obscureText:true,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Sua senha atual de login')),
        ],
        if(error!=null)...[Text(error!,style:const TextStyle(color:Colors.red)),TextButton(onPressed:busy?null:load,child:const Text('Gerar nova prévia'))],
      ]))),
      actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancelar')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.red),onPressed:busy||p==null||confirmation.text.trim()!=phrase||password.text.isEmpty?null:execute,child:const Text('Excluir definitivamente'))],
    ));
  }
}

class UnassignedPeopleDialog extends StatefulWidget{
 const UnassignedPeopleDialog({super.key,required this.read,required this.request,required this.profile});
 final UserList read;
 final UserRequest request;
 final Map<String,dynamic> profile;
 @override State<UnassignedPeopleDialog> createState()=>_UnassignedPeopleDialogState();
}
class _UnassignedPeopleDialogState extends State<UnassignedPeopleDialog>{
 List<Map<String,dynamic>> rows=[];
 String query='';
 String? error;
 bool loading=true;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  setState(()=>loading=true);
  try{final data=await widget.read('/usuarios/pessoas-sem-nivel');if(mounted)setState(()=>rows=data);}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>loading=false);}
 }
 @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Pessoas sem nível de acesso'),content:SizedBox(width:500,child:Column(mainAxisSize:MainAxisSize.min,children:[
  TextField(onChanged:(s)=>setState(()=>query=s.toLowerCase()),decoration:const InputDecoration(labelText:'Pesquisar pessoa')),
  if(loading)const LinearProgressIndicator(),
  if(error!=null)Text(error!),
  Flexible(child:SizedBox(height:300,child:ListView(children:[
   if(!loading&&rows.isEmpty)const Text('Nenhuma pessoa sem nível nesta área.'),
   for(final p in rows.where((x)=>'${x['nome']} ${x['cidade']}'.toLowerCase().contains(query)))ListTile(title:Text(p['nome']?.toString()??'Pessoa'),subtitle:Text(p['cidade']?.toString()??''),trailing:const Icon(Icons.person_add_alt_1),onTap:()async{
    final done=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>DefinePersonAccessDialog(personId:p['id'].toString(),request:widget.request,read:widget.read,profile:widget.profile));
    if(context.mounted&&done==true)Navigator.pop(context,true);
   }),
  ]))),
 ])),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Fechar'))]);
}

class DefinePersonAccessDialog extends StatefulWidget{
 const DefinePersonAccessDialog({super.key,required this.personId,required this.request,required this.read,required this.profile});
 final String personId;
 final UserRequest request;
 final UserList read;
 final Map<String,dynamic> profile;
 @override State<DefinePersonAccessDialog> createState()=>_DefinePersonAccessDialogState();
}
class _DefinePersonAccessDialogState extends State<DefinePersonAccessDialog>{
 Map<String,dynamic>? person;
 List<Map<String,dynamic>> cargos=[];
 late int level;
 String? cargo,error;
 final password=TextEditingController();
 bool busy=true;
 int get manager=>userLevel(widget.profile['nivel']);
 List<int> get levels=>[1,2,3,4,5].where((n)=>manager==1||n>manager).toList();
 bool get hasAccount=>person?['tem_usuario']==true;
 String get path=>'/usuarios/pessoas/${widget.personId}/acesso';
 @override void initState(){super.initState();level=manager==1?5:manager+1;load();}
 @override void dispose(){password.dispose();super.dispose();}
 Future<void> load()async{
  try{
   final r=await widget.request(path,'GET',null),c=manager<=3?await widget.read('/cargos'):<Map<String,dynamic>>[];
   if(mounted){setState((){
    person=r;cargos=c;
    final current=userLevel(r['nivel']);if(levels.contains(current))level=current;
    cargo=userId(r['cargo_id']);
   });}
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> save()async{
  if(busy||person?['gerenciavel']!=true)return;
  if(!hasAccount&&password.text.length<6){setState(()=>error='Informe uma senha provisória de pelo menos 6 caracteres.');return;}
  setState((){busy=true;error=null;});
  try{
   await widget.request(path,'POST',{'nivel':level,'cargo_id':level==5?null:cargo,if(!hasAccount)'senha':password.text});
   if(mounted)Navigator.pop(context,true);
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context){
  final roles=cargos.where((r)=>userLevel(r['nivel'])==level&&r['ativo']!=false&&(r['cidade_id']==null||userId(r['cidade_id'])==userId(person?['cidade_id']))).toList();
  return PopScope(canPop:!busy,child:AlertDialog(title:const Text('Definir nível e acesso'),content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   Text(person?['nome']?.toString()??'',style:const TextStyle(fontWeight:FontWeight.bold)),
   if(busy)const LinearProgressIndicator(),
   if(person?['gerenciavel']==false)const Text('Esta conta pertence a outro nível de responsabilidade.'),
   if(person?['gerenciavel']==true)...[
    Text(hasAccount?'A mesma conta e o histórico serão preservados.':'Cria o acesso desta pessoa, sem novo cadastro de pessoa.'),
    const SizedBox(height:12),
    DropdownButtonFormField<int>(key:ValueKey(level),initialValue:level,decoration:const InputDecoration(labelText:'Nível de acesso'),items:[for(final n in levels)DropdownMenuItem(value:n,child:Text('$n · ${userRoles[n]}'))],onChanged:busy?null:(n)=>setState((){level=n??level;cargo=null;})),
    if(level!=5&&roles.isNotEmpty)DropdownButtonFormField<String>(key:ValueKey('cargo-$level-$cargo'),initialValue:roles.any((r)=>userId(r['id'])==cargo)?cargo:null,decoration:const InputDecoration(labelText:'Cargo / função (opcional)'),items:[const DropdownMenuItem(value:null,child:Text('Sem seleção')),for(final c in roles)DropdownMenuItem(value:userId(c['id']),child:Text(c['nome'].toString()))],onChanged:busy?null:(v)=>setState(()=>cargo=v)),
    if(!hasAccount)...[const SizedBox(height:12),TextField(controller:password,enabled:!busy,obscureText:false,decoration:const InputDecoration(labelText:'Senha provisória *',helperText:'A pessoa deverá trocá-la ao entrar.'))],
   ],
   if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
  ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancelar')),FilledButton(onPressed:busy||person?['gerenciavel']!=true?null:save,child:const Text('Salvar nível e acesso'))]));
 }
}
