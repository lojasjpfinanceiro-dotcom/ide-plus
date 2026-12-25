import 'package:flutter/material.dart';
import 'geo_fields.dart';
import 'offline_people.dart';
import 'quick_create.dart';
import 'users.dart' show UserRequest,userId;
import 'photos.dart';

typedef ReadList = Future<List<Map<String, dynamic>>> Function(String path);
typedef SavePerson = Future<void> Function(Map<String, dynamic> data);
typedef ReadDetail = Future<Map<String, dynamic>> Function(String path);
typedef EditPerson = Future<void> Function(String id, Map<String, dynamic> data);
typedef PersonAction = Future<void> Function(String id, String action, Map<String,dynamic> data);

const personStatuses = {
  '': 'Todos',
  'CONVERTIDO': 'Convertidos',
  'DISCIPULADO': 'Em discipulado',
  'BATIZADO': 'Batizados',
  'AFASTADO': 'Afastados',
  'CONVERSAO_MES':'Convertidos no mês',
  'BATISMO_MES':'Batizados no mês',
  'BATISMO_PENDENTE':'Preparação para batismo',
};

const baptismStages={'EM_FORMACAO':'Em formação','AGUARDANDO':'Aguardando avaliação pastoral','AUTORIZADO':'Autorizado para batismo','AGENDADO':'Batismo agendado','REALIZADO':'Batismo realizado','SUSPENSO':'Suspenso por afastamento'};

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.read, required this.save, required this.profile,
    required this.canCreate, required this.onChanged, this.readDetail, this.edit, this.canEdit = false, this.action,this.request,this.initialStatus='',this.quickCreate=false,this.offline});
  final OfflinePeople? offline;
  final String initialStatus;
  final bool quickCreate;
  final ReadList read;
  final SavePerson save;
  final UserRequest? request;
  final Map<String, dynamic> profile;
  final bool canCreate;
  final bool canEdit;
  final ReadDetail? readDetail;
  final EditPerson? edit;
  final PersonAction? action;
  final VoidCallback onChanged;
  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  final search = TextEditingController();
  String status = '';
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> people = [];
  int requestNumber = 0;
  @override
  void initState() { super.initState(); status=widget.initialStatus; load(); if(widget.quickCreate&&widget.canCreate)WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)create();}); }
  @override
  void dispose() { search.dispose(); super.dispose(); }
  Future<void> load() async {
    final number = ++requestNumber;
    setState(() { loading = true; error = null; });
    try {
      final query = Uri(queryParameters: {'busca': search.text.trim(), 'status': status}).query;
      final rows = await widget.read('/pessoas?$query');
      if (mounted && number == requestNumber) setState(() { people = rows; });
    } catch (e) {
      if (mounted && number == requestNumber) setState(() { error = e.toString(); people = []; });
    } finally {
      if (mounted && number == requestNumber) setState(() { loading = false; });
    }
  }

  Future<void> create() async {
    final offline=widget.offline;
    final useOffline=offline!=null&&offline.active&&offline.ready;
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => PersonForm(read: useOffline?offline.readOptions:widget.read, save: useOffline?offline.save:widget.save, profile: widget.profile,request:useOffline?null:widget.request,localRegistration:useOffline));
    if (!mounted || saved != true) return;
    if(useOffline){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Cadastro salvo no dispositivo. Envio automático quando houver conexão.')));
      if(!offline.online)return;
    }
    widget.onChanged();
    await load();
  }

  Future<void> openPerson(Map<String,dynamic> p) async {
    final id = p['id'].toString();
    final read = widget.readDetail;
    if (read == null) return;
    final edited = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => PersonDetail(
      load: () => read('/acompanhamento/pessoas/$id'),
      deletionPreview: widget.request==null?null:()=>widget.request!('/pessoas/$id/exclusao','GET',null),
      deletePerson: widget.request==null?null:(body)async{await widget.request!('/pessoas/$id','DELETE',body);},
      action: widget.action == null ? null : (kind, data) => widget.action!(id, kind, data),
      edit: widget.canEdit && widget.edit != null ? () async {
        final record = await read('/pessoas/$id');
        if (!mounted) return false;
        final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => PersonForm(
          read: widget.read, profile: widget.profile, initial: record,request:widget.request,
          save: (data) => widget.edit!(id, data),
        ));
        return saved == true;
      } : null,
    ));
    if (mounted && edited == true) { widget.onChanged(); await load(); }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 12, children: [
      Text('Pessoas', style: Theme.of(context).textTheme.headlineSmall),
      if (widget.canCreate) FilledButton.icon(onPressed: create, icon: const Icon(Icons.person_add_alt), label: const Text('Cadastrar convertido')),
    ]),
    if(widget.offline!=null)Padding(padding:const EdgeInsets.only(top:8),child:Card(child:ListTile(
      leading:Icon(widget.offline!.online?Icons.cloud_upload_outlined:Icons.cloud_off_outlined),
      title:Text(widget.offline!.ready?(widget.offline!.online?'Cadastro offline preparado':'Sem conexão · cadastro offline disponível'):'Preparando cadastro offline'),
      subtitle:Text('${widget.offline!.pending} cadastro(s) pendente(s)${widget.offline!.issue==null?'':'\n${widget.offline!.issue}'}'),
      trailing:IconButton(onPressed:widget.offline!.syncing?null:()=>widget.offline!.refresh(),tooltip:'Atualizar / sincronizar',icon:const Icon(Icons.sync)),
    ))),
    const SizedBox(height: 16),
    TextField(controller: search, onSubmitted: (_) => load(), textInputAction: TextInputAction.search,
      decoration: InputDecoration(labelText: 'Nome, telefone, e-mail ou CPF', prefixIcon: const Icon(Icons.search),
        suffixIcon: IconButton(onPressed: load, icon: const Icon(Icons.arrow_forward), tooltip: 'Buscar'))),
    const SizedBox(height: 12),
    Wrap(spacing: 8, runSpacing: 8, children: personStatuses.entries.map((e) => ChoiceChip(
      label: Text(e.value), selected: status == e.key, onSelected: (_) { setState(() { status = e.key; }); load(); },
    )).toList()),
    const SizedBox(height: 16),
    if (loading) const LinearProgressIndicator(),
    if (error != null) ...[Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      OutlinedButton(onPressed: load, child: const Text('Tentar novamente'))],
    if (!loading && error == null) ...[
      Text('${people.length} registro(s) exibido(s) · até 500 por consulta'),
      const SizedBox(height: 10),
      if (people.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('Nenhuma pessoa encontrada.'))),
      ...people.map((p) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Card(child: ListTile(
        leading: PhotoAvatar(photo:p['foto']),
        title: Text(p['nome']?.toString() ?? 'Sem nome'),
        subtitle: Text([p['congregacao'], personStatuses[p['status']] ?? p['status'],baptismStages[p['preparacao_batismo']]].where((v) => v != null && v.toString().isNotEmpty).join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: widget.readDetail == null ? null : () => openPerson(p),
      )))),
    ],
  ]);
}

class PersonForm extends StatefulWidget {
  const PersonForm({super.key, required this.read, required this.save, required this.profile, this.initial,this.request,this.localRegistration=false});
  final bool localRegistration;
  final ReadList read;
  final SavePerson save;
  final UserRequest? request;
  final Map<String, dynamic> profile;
  final Map<String,dynamic>? initial;
  @override
  State<PersonForm> createState() => _PersonFormState();
}
class _PersonFormState extends State<PersonForm> {
  final form = GlobalKey<FormState>();
  final fields = {for (final k in ['nome','telefone','email','cpf','endereco','numero','bairro','observacao','local_conversao']) k: TextEditingController()};
  List<Map<String,dynamic>> cities = [], origins = [], congregations = [];
  String? city, congregation, origin, error;
  bool loading = true, saving = false, consent = false, photoBusy = false;
  String? photo;
  DateTime conversion = DateTime.now();
  DateTime? birth;
  int sequence = 0;
  bool get president => widget.profile['nivel'].toString() == '1';
  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    if (p != null) {
      for (final e in fields.entries) { e.value.text = p[e.key]?.toString() ?? ''; }
      consent = p['autoriza_dados'] == true;
      photo = p['foto']?.toString();
      birth = DateTime.tryParse(p['nascimento']?.toString().split('T').first ?? '');
      conversion = DateTime.tryParse(p['data_conversao']?.toString().split('T').first ?? '') ?? conversion;
    }
    init();
  }
  @override
  void dispose() { for (final c in fields.values) { c.dispose(); } super.dispose(); }
  Future<void> init() async {
    try {
      final rows = await widget.read(widget.initial==null?'/pessoas/destinos/cidades':'/estrutura/cidades');
      if (!mounted) return;
      final preferred = (widget.initial?['cidade_id'] ?? widget.profile['cidade_id'])?.toString();
      setState(() { cities = rows; });
      await selectCity(rows.any((c) => c['id'].toString() == preferred) ? preferred : null);
      if (!mounted || widget.initial == null) return;
      final oldCong = widget.initial!['congregacao_id']?.toString();
      final oldOrigin = widget.initial!['como_chegou_id']?.toString();
      setState(() {
        congregation = congregations.any((g) => g['id'].toString() == oldCong) ? oldCong : null;
        if(oldOrigin!=null&&!origins.any((g)=>g['id'].toString()==oldOrigin)){
          origins=[...origins,{'id':oldOrigin,'nome':'Origem anterior (preservar)'}];
        }
        origin = origins.any((g) => g['id'].toString() == oldOrigin) ? oldOrigin : null;
      });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }
  Future<void> selectCity(String? id) async {
    final current = ++sequence;
    setState(() { city = id; congregation = null; origin = null; origins = []; congregations = []; error = null; loading = id != null; });
    if (id == null) return;
    final match = cities.where((c) => c['id'].toString() == id).firstOrNull;
    final raw = match?['congregacoes'];
    if (raw is List) setState(() { congregations = raw.whereType<Map>().map((x) => Map<String,dynamic>.from(x)).toList(); });
    try {
      final q = Uri(queryParameters: {'tipo':'COMO_CHEGOU','ativos':'1','cidade_id':id}).query;
      final rows = await widget.read(widget.initial==null?'/pessoas/destinos/origens/$id':'/config?$q');
      if (mounted && current == sequence) setState(() { origins = rows; });
    } catch (e) {
      if (mounted && current == sequence) setState(() { error = e.toString(); });
    } finally {
      if (mounted && current == sequence) setState(() { loading = false; });
    }
  }
  Future<void> addLinked(String kind)async{
    final request=widget.request;
    if(request==null||saving||loading)return;
    final current=city;
    setState(()=>loading=true);
    try{
      final id=await (kind=='origem'?quickConfig(context,request,'COMO_CHEGOU','Cadastrar forma de chegada'):
        quickStructure(context,widget.read,request,widget.profile,kind,city:kind=='congregacao'?current:null));
      if(!mounted||id==null)return;
      if(kind=='origem'){
        final q=Uri(queryParameters:{'tipo':'COMO_CHEGOU','ativos':'1','cidade_id':current!}).query;
        final rows=await widget.read('/config?$q');
        if(mounted){setState((){origins=rows;origin=rows.any((r)=>userId(r['id'])==id)?id:null;});}
      }else{
        final rows=await widget.read('/estrutura/cidades');
        if(!mounted)return;
        setState(()=>cities=rows);
        if(kind=='cidade'){await selectCity(id);}
        else{
          final raw=rows.where((r)=>userId(r['id'])==current).firstOrNull?['congregacoes'];
          final list=raw is List?raw.whereType<Map>().map((r)=>Map<String,dynamic>.from(r)).toList():<Map<String,dynamic>>[];
          if(mounted){setState((){congregations=list;congregation=list.any((r)=>userId(r['id'])==id)?id:null;});}
        }
      }
    }catch(e){if(mounted){setState(()=>error=e.toString());}}
    finally{if(mounted){setState(()=>loading=false);}}
  }
  String brDate(DateTime d)=>'${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
  String date(DateTime d) => '${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Future<void> pick(bool isBirth) async {
    final d = await showDatePicker(context: context, initialDate: isBirth ? birth ?? DateTime(2000) : conversion,
      firstDate: DateTime(1900), lastDate: DateTime.now());
    if (mounted && d != null) setState(() { if (isBirth) { birth = d; } else { conversion = d; } });
  }
  Future<void> submit() async {
    if (saving || loading || photoBusy || city == null) return;
    if (!(form.currentState?.validate() ?? false)) return;
    if(birth!=null&&date(birth!).compareTo(date(conversion))>0){setState(()=>error='O nascimento não pode ser posterior à conversão.');return;}
    setState(() { saving = true; error = null; });
    try {
      await widget.save({
        for (final e in fields.entries) e.key: e.value.text.trim(),
        'cidade_id': city, 'congregacao_id': congregation, 'como_chegou_id': origin,
        'foto': photo,
        'data_conversao': date(conversion), 'nascimento': birth == null ? null : date(birth!), 'autoriza_dados': consent,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); saving = false; });
    }
  }
  Widget field(String key, String label, {bool required = false}) => Padding(padding: const EdgeInsets.only(bottom: 12),
    child: ValueListenableBuilder<TextEditingValue>(valueListenable: fields[key]!, builder: (context, value, _) => TextFormField(controller: fields[key], enabled: !saving, scrollPadding: const EdgeInsets.only(bottom: 48, top: 24), decoration: InputDecoration(labelText: label, filled: true, fillColor: value.text.trim().isNotEmpty ? const Color(0xFFE5F5E8) : Colors.white),
      keyboardType:key=='email'?TextInputType.emailAddress:key=='cpf'||key=='telefone'?TextInputType.phone:TextInputType.text,
      validator:(v){
        final t=(v??'').trim();
        if(required&&t.isEmpty)return 'Campo obrigatório';
        if(key=='cpf'&&t.isNotEmpty&&!RegExp(r'^\d{11}$').hasMatch(t.replaceAll(RegExp(r'\D'),'')))return 'Informe os 11 dígitos do CPF.';
        if(key=='email'&&t.isNotEmpty&&(t.length>180||!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+
  Widget choice(String label, String? selected, List<Map<String,dynamic>> options, ValueChanged<String?>? change) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$city-$selected'), initialValue: selected, isExpanded: true,
      decoration: InputDecoration(labelText: label, filled: true, fillColor: selected != null && options.any((x) => x['id'].toString() == selected) ? const Color(0xFFE5F5E8) : Colors.white), items: options.map((x) => DropdownMenuItem<String>(
        value: x['id'].toString(), child: Text(x['nome']?.toString() ?? '', overflow: TextOverflow.ellipsis))).toList(),
      onChanged: saving || loading ? null : change, validator: (v) => v == null ? 'Selecione uma opção' : null));
  @override
  Widget build(BuildContext context) => PopScope(canPop: !saving && !photoBusy, child: AlertDialog(
    title: Text(widget.initial == null ? 'Cadastrar convertido' : 'Alterar cadastro'),
    insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: MediaQuery.viewInsetsOf(context).bottom > 0 ? 8 : 24),
    scrollable: true,
    content: SizedBox(width: 520, child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if(widget.localRegistration)const Padding(padding:EdgeInsets.only(bottom:12),child:Text('Cadastro salvo no dispositivo e sincronizado automaticamente. Autorize o uso dos dados antes de salvar.')),
      if (loading) const LinearProgressIndicator(),
      const Align(alignment:Alignment.centerLeft,child:Text('Cidade onde vai congregar',style:TextStyle(fontWeight:FontWeight.bold))),
      CityFields(cities:cities,value:city,onChanged:widget.initial==null&&!saving&&!loading?selectCity:null),
      if(president&&widget.request!=null&&widget.initial==null)quickButton('Cadastrar cidade',saving||loading?null:()=>addLinked('cidade')),
      if (!president && city == null && !loading) const Text('Sua cidade não está configurada.'),
      PhotoEditor(photo:photo,enabled:!saving,onChanged:(v)=>setState(()=>photo=v),onBusy:(v)=>setState(()=>photoBusy=v)),
      field('nome','Nome completo *',required:true), field('telefone','Telefone / WhatsApp'), field('email','E-mail (necessário para acesso do aluno)'), field('cpf','CPF'),
      OutlinedButton(style: OutlinedButton.styleFrom(backgroundColor: birth != null ? const Color(0xFFE5F5E8) : Colors.white), onPressed: saving ? null : () => pick(true), child: Text('Nascimento: ${birth == null ? 'Selecionar' : brDate(birth!)}')),
      OutlinedButton(style: OutlinedButton.styleFrom(backgroundColor: const Color(0xFFE5F5E8)), onPressed: saving ? null : () => pick(false), child: Text('Conversão: ${brDate(conversion)}')),
      const SizedBox(height: 12),
      field('local_conversao','Local onde aconteceu a conversão'),
      choice('Congregação de destino *', congregation, congregations, (v) => setState(() { congregation = v; })),
      if(president&&widget.request!=null)quickButton('Cadastrar congregação',saving||loading||city==null?null:()=>addLinked('congregacao')),
      choice('Como chegou *', origin, origins, (v) => setState(() { origin = v; })),
      if(widget.request!=null&&(president||city==widget.profile['cidade_id']?.toString())&&canQuick(widget.profile,'config.gerenciar',maxLevel:2))quickButton('Cadastrar forma de chegada',saving||loading||city==null?null:()=>addLinked('origem')),
      field('endereco','Endereço *',required:true), field('numero','Número ou S/N *',required:true),
      field('bairro','Bairro'), field('observacao','Observação'),
      CheckboxListTile(tileColor: consent ? const Color(0xFFE5F5E8) : Colors.transparent, contentPadding: EdgeInsets.zero, value: consent, onChanged: saving ? null : (v) => setState(() { consent = v ?? false; }),
        title: const Text('A pessoa autorizou o uso dos seus dados pela igreja')),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ]))),
    actions: [TextButton(onPressed: saving || photoBusy ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: loading || saving || photoBusy || city == null ? null : submit, child: Text(saving ? 'Salvando…' : widget.initial == null ? 'Cadastrar' : 'Salvar alterações'))],
  ));
}

class PersonDetail extends StatefulWidget {
  const PersonDetail({super.key, required this.load, this.edit, this.action, this.assign,this.deletionPreview,this.deletePerson});
  final Future<Map<String,dynamic>> Function()? deletionPreview;
  final Future<void> Function(Map<String,dynamic>)? deletePerson;
  final Future<Map<String,dynamic>> Function() load;
  final Future<bool> Function()? edit;
  final Future<bool> Function()? assign;
  final Future<void> Function(String kind, Map<String,dynamic> data)? action;
  @override
  State<PersonDetail> createState() => _PersonDetailState();
}
class _PersonDetailState extends State<PersonDetail> {
  Map<String,dynamic>? data;
  String? error;
  bool loading = true, changed = false, editing = false;
  @override
  void initState() { super.initState(); reload(); }
  Future<void> reload() async {
    setState(() { loading = true; error = null; });
    try {
      final result = await widget.load();
      if (mounted) setState(() { data = result; });
    } catch (e) { if (mounted) setState(() { error = e.toString(); }); }
    finally { if (mounted) setState(() { loading = false; }); }
  }
  Future<void> edit() async {
    setState(() { editing = true; error = null; });
    try {
      final saved = await widget.edit!();
      if (!mounted) return;
      if (saved) { changed = true; await reload(); }
    } catch(e) { if (mounted) setState(() { error = e.toString(); }); }
    finally { if (mounted) setState(() { editing = false; }); }
  }
  Future<void> removePerson() async {
    if(editing||widget.deletionPreview==null||widget.deletePerson==null)return;
    setState((){editing=true;error=null;});
    try{
      final preview=await widget.deletionPreview!();
      if(!mounted)return;
      final counts=preview['contagem'] is Map?Map<String,dynamic>.from(preview['contagem'] as Map):<String,dynamic>{};
      final turmas=preview['turmas'] is List?preview['turmas'] as List:const [];
      final moved=preview['tem_movimento']==true;
      const labels={'matriculas':'Matrículas','frequencias':'Frequências','avaliacoes':'Avaliações','certificados':'Certificados','discipulados':'Discipulados individuais','aulas_individuais':'Aulas individuais','visitas':'Visitas','acompanhamentos':'Acompanhamentos','campanhas':'Vínculos com campanhas','afastamentos':'Afastamentos','acessos_aluno':'Vínculos com contas de aluno','batismo':'Batismo / preparação','plano':'Plano / responsável'};
      final ok=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>AlertDialog(
        title:Text(moved?'Pessoa com movimentação':'Excluir pessoa?'),
        scrollable:true,
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(preview['nome']?.toString()??'Pessoa',style:const TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          if(moved)...[
            const Text('Esta pessoa possui movimentações ou uma etapa registrada. Deseja excluir as movimentações e depois o cadastro?'),
            for(final e in counts.entries)if((int.tryParse(e.value.toString())??0)>0)Text('${labels[e.key]??e.key}: ${e.value}'),
            for(final t in turmas)if(t is Map)Text('Turma: ${t['nome']} (${t['status']})'),
            const SizedBox(height:8),
            const Text('As turmas, aulas coletivas e contas de usuários não serão excluídas.'),
          ]else const Text('Deseja excluir este cadastro?'),
          const SizedBox(height:8),
          const Text('Esta operação é definitiva e não pode ser desfeita.',style:TextStyle(fontWeight:FontWeight.bold)),
        ]),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Não / Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),style:FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error,foregroundColor:Theme.of(ctx).colorScheme.onError),child:Text(moved?'Sim, excluir tudo':'Sim, excluir'))],
      ));
      if(!mounted||ok!=true)return;
      await widget.deletePerson!({'confirmar':true,'excluir_movimentacao':moved,'contagem':counts,'status':preview['status']});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>editing=false);}
  }
  Future<void> assignPerson() async {
    setState(() { editing = true; error = null; });
    try {
      final saved = await widget.assign!();
      if (!mounted) return;
      if (saved) { changed = true; await reload(); }
    } catch(e) { if (mounted) setState(() { error = e.toString(); }); }
    finally { if (mounted) setState(() { editing = false; }); }
  }
  Future<void> followUp(bool plan) async {
    final action = widget.action;
    if (action == null || data?['pode_registrar'] != true) return;
    final raw = data?['pessoa'];
    final p = raw is Map ? Map<String,dynamic>.from(raw) : <String,dynamic>{};
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => FollowUpForm(plan: plan, person: p, save: (body) => action(plan ? 'plano' : 'registros', body)));
    if (!mounted || saved != true) return;
    changed = true;
    await reload();
  }
  List<String> stages(Map p){
    final status=p['status'];
    final edit=data?['pode_alterar_etapa']==true;
    final baptism=data?['pode_registrar_batismo']==true;
    if(status=='AFASTADO')return edit?['VOLTOU']:[];
    return [
      if(baptism&&data?['batismo'] is Map&&data!['batismo']['etapa']=='AGUARDANDO')'BATISMO_AUTORIZAR',
      if(baptism&&data?['batismo'] is Map&&['AUTORIZADO','AGENDADO'].contains(data!['batismo']['etapa']))'BATISMO_AGENDAR',
      if(baptism&&data?['batismo'] is Map&&['AUTORIZADO','AGENDADO'].contains(data!['batismo']['etapa']))'BATISMO_REVISAR',
      if(baptism&&data?['batismo'] is Map&&data!['batismo']['etapa']=='AGENDADO')'BATIZADO',
      if(edit)'AFASTADO',
    ];
  }
  Future<void> changeStage(Map p)async{
    final options=stages(p);
    if(options.isEmpty||widget.action==null)return;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PersonStageForm(person:Map<String,dynamic>.from(p),options:options,save:(body)=>widget.action!('status',body)));
    if(mounted&&saved==true){changed=true;await reload();}
  }
  @override
  Widget build(BuildContext context) {
    final raw = data?['pessoa'];
    final p = raw is Map ? raw : const {};
    final history = data?['historico'];
    final campaigns = data?['campanhas'];
    final summary = data?['resumo'];
    final formation = data?['formacao'];
    final classes = data?['aulas'];
    return PopScope(canPop: false, child: AlertDialog(
      title: Text(p['nome']?.toString() ?? 'Ficha da pessoa'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (loading || editing) const LinearProgressIndicator(),
          if (error != null) ...[Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            TextButton(onPressed: loading || editing ? null : reload, child: const Text('Tentar novamente'))],
          if (data != null) ...[
            Center(child:PhotoAvatar(photo:p['foto'],size:100)),
            const SizedBox(height:12),
            Text('Etapa: ${personStatuses[p['status']] ?? p['status'] ?? '—'}'),
            Text('Conversão: ${p['data_conversao']?.toString().split('T').first ?? '—'}'),
            Text('Último contato: ${p['ultimo_contato']?.toString().split('T').first ?? '—'}'),
            if(p['data_batismo']!=null)Text('Batismo: ${p['data_batismo']}'),
            if(data?['batismo'] is Map)...[
              const Divider(),
              Text('Preparação para batismo',style:Theme.of(context).textTheme.titleMedium),
              Text(baptismStages[data!['batismo']['etapa']]??'—'),
              if(data!['batismo']['candidato'] is Map)Text("Turma concluída: ${data!['batismo']['candidato']['turma']}"),
              if(data!['batismo']['previsto']!=null)Text("Data prevista: ${data!['batismo']['previsto']} · ${data!['batismo']['local']??''}"),
              if(data!['batismo']['etapa']=='AGUARDANDO')const Text('O pastor deve avaliar e autorizar o candidato.'),
            ],
            if(p['status']=='AFASTADO')...[
              Text('Etapa anterior: ${personStatuses[p['etapa_antes_afastar']]??'—'}'),
              Text('Afastamento: ${p['data_afastamento']??'—'}'),
              if(p['motivo_afastamento']!=null)Text('Motivo: ${p['motivo_afastamento']}'),
            ],
            if(widget.action!=null&&stages(p).isNotEmpty)OutlinedButton.icon(onPressed:loading||editing?null:()=>changeStage(p),icon:const Icon(Icons.swap_horiz),label:const Text('Alterar etapa / batismo')),
            Text('Cidade: ${p['cidade'] ?? '—'}'),
            Text('Congregação: ${p['congregacao'] ?? '—'}'),
            Text('Telefone: ${p['telefone'] ?? '—'}'),
            Text('E-mail: ${p['email'] ?? '—'}'),
            Text('Responsável: ${p['responsavel_nome'] ?? '—'}'),
            Text('Próxima ação: ${p['proxima_acao'] ?? '—'}'),
            Text('Data prevista: ${p['proxima_acao_data']?.toString().split('T').first ?? '—'}'),
            if (data?['pode_registrar'] == true && widget.action != null) Padding(
              padding: const EdgeInsets.symmetric(vertical: 12), child: Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(onPressed: loading || editing ? null : () => followUp(false), icon: const Icon(Icons.add_comment_outlined), label: const Text('Registrar atividade')),
                OutlinedButton.icon(onPressed: loading || editing ? null : () => followUp(true), icon: const Icon(Icons.event_outlined), label: const Text('Planejar próxima ação')),
              ])),
            if (data?['pode_encaminhar'] == true && widget.assign != null) OutlinedButton.icon(onPressed: loading || editing ? null : assignPerson, icon: const Icon(Icons.assignment_ind_outlined), label: const Text('Encaminhar / definir responsável')),
            const Divider(),
            if(summary is Map)...[
              Text('Resumo do acompanhamento',style:Theme.of(context).textTheme.titleMedium),
              Wrap(spacing:8,runSpacing:8,children:[
                Chip(label:Text("Visitas: ${summary['visitas']??0}")),
                Chip(label:Text("Contatos: ${summary['contatos']??0}")),
                Chip(label:Text("Aulas individuais: ${summary['aulas_individuais']??0}")),
              ]),
              const Divider(),
            ],
            if(formation is List)...[
              Text('Formação e frequência',style:Theme.of(context).textTheme.titleMedium),
              if(formation.isEmpty)const Text('Nenhuma turma vinculada.'),
              for(final f in formation.whereType<Map>())Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text(f['turma']?.toString()??'Turma',style:Theme.of(context).textTheme.titleSmall),
                Text('Situação: ${f['status']}'),
                Text('Presenças: ${f['presencas']} · Faltas: ${f['faltas']}'),
                if((num.tryParse(f['frequencia_registrada'].toString())??0)>0)...[
                  const SizedBox(height:6),
                  LinearProgressIndicator(value:((num.tryParse(f['presencas'].toString())??0)/(num.tryParse(f['frequencia_registrada'].toString())??1)).clamp(0.0,1.0).toDouble()),
                  Text('Frequência nas chamadas registradas: ${((num.tryParse(f['presencas'].toString())??0)/(num.tryParse(f['frequencia_registrada'].toString())??1)*100).toStringAsFixed(0)}%'),
                ]else const Text('Nenhuma chamada registrada.'),
              ]))),
              if(classes is List && classes.isNotEmpty)ExpansionTile(title:const Text('Histórico de frequência (até 100 registros)'),children:[
                for(final a in classes.whereType<Map>())ListTile(contentPadding:EdgeInsets.zero,leading:Icon(a['presente']==true?Icons.check_circle_outline:Icons.cancel_outlined),title:Text(a['titulo']?.toString()??'Aula'),subtitle:Text("${a['turma']} · ${a['data']?.toString().split('T').first}"),trailing:Text(a['presente']==true?'Presente':'Falta')),
              ]),
              const Divider(),
            ],
            if(data?['afastamentos'] is List && (data!['afastamentos'] as List).isNotEmpty)...[
              Text('Histórico de afastamentos e retornos',style:Theme.of(context).textTheme.titleMedium),
              for(final a in (data!['afastamentos'] as List).whereType<Map>())ListTile(contentPadding:EdgeInsets.zero,title:Text("Afastamento: ${a['data_afastamento']}"),subtitle:Text("Retorno: ${a['data_retorno']??'Em acompanhamento'}")),
              const Divider(),
            ],
            Text('Histórico de acompanhamento', style: Theme.of(context).textTheme.titleMedium),
            const Text('Até 100 registros mais recentes.'),
            if (history is! List || history.isEmpty) const Text('Nenhum registro.'),
            if (history is List) ...history.whereType<Map>().map((h) => ListTile(
              contentPadding: EdgeInsets.zero, leading: const Icon(Icons.history),
              title: Text(h['observacao']?.toString() ?? h['tipo']?.toString() ?? 'Registro'),
              subtitle: Text([h['tipo'], h['data']?.toString().split('T').first, h['usuario_nome']].where((x) => x != null).join(' · ')),
            )),
            const Divider(),
            Text('Campanhas', style: Theme.of(context).textTheme.titleMedium),
            if (campaigns is! List || campaigns.isEmpty) const Text('Nenhuma campanha vinculada.'),
            if (campaigns is List) ...campaigns.whereType<Map>().map((c) => ListTile(
              contentPadding: EdgeInsets.zero, leading: const Icon(Icons.flag_outlined), title: Text(c['nome']?.toString() ?? 'Campanha'),
            )),
          ],
        ],
      ))),
      actions: [
        TextButton(onPressed: editing ? null : () => Navigator.pop(context, changed), child: const Text('Fechar')),
        if(widget.deletePerson!=null&&data?['pode_excluir']==true)TextButton.icon(onPressed:loading||editing?null:removePerson,style:TextButton.styleFrom(foregroundColor:Theme.of(context).colorScheme.error),icon:const Icon(Icons.delete_outline),label:const Text('Excluir pessoa')),
        if (widget.edit != null) FilledButton.icon(onPressed: loading || editing || data == null ? null : edit,
          icon: const Icon(Icons.edit_outlined), label: const Text('Alterar cadastro')),
      ],
    ));
  }
}

class FollowUpForm extends StatefulWidget {
  const FollowUpForm({super.key, required this.plan, required this.person, required this.save});
  final bool plan;
  final Map<String,dynamic> person;
  final SavePerson save;
  @override
  State<FollowUpForm> createState() => _FollowUpFormState();
}
class _FollowUpFormState extends State<FollowUpForm> {
  final key = GlobalKey<FormState>();
  final note = TextEditingController();
  final next = TextEditingController();
  static const types = {'CONTATO':'Contato','VISITA':'Visita','AULA':'Aula','OBSERVACAO':'Observação'};
  String type = 'CONTATO';
  DateTime performed = DateTime.now();
  DateTime? nextDate;
  bool completed = false, saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    if (widget.plan) {
      next.text = widget.person['proxima_acao']?.toString() ?? '';
      nextDate = DateTime.tryParse(widget.person['proxima_acao_data']?.toString().split('T').first ?? '');
    }
  }
  @override
  void dispose() { note.dispose(); next.dispose(); super.dispose(); }
  String iso(DateTime d) => '${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  String br(DateTime d) => '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
  Future<void> pick(bool future) async {
    final now = DateTime.now();
    final first = future ? (widget.plan ? DateTime(1900) : DateUtils.dateOnly(performed)) : DateTime(1900);
    final last = future ? DateTime(now.year + 10, 12, 31) : now;
    final candidate = future ? nextDate ?? now : performed;
    final initial = candidate.isBefore(first) ? first : candidate.isAfter(last) ? last : candidate;
    final d = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
    if (!mounted || d == null) return;
    setState(() { if (future) { nextDate = d; } else { performed = d; } });
  }
  Future<void> submit() async {
    if (saving || !(key.currentState?.validate() ?? false)) return;
    if (next.text.trim().isEmpty != (nextDate == null)) {
      setState(() { error = 'Informe a próxima ação e a data juntas, ou deixe ambas vazias.'; });
      return;
    }
    if (!widget.plan && nextDate != null && nextDate!.isBefore(DateUtils.dateOnly(performed))) {
      setState(() { error = 'A próxima data não pode anteceder a atividade.'; }); return;
    }
    if (widget.plan && next.text.trim().isEmpty && widget.person['proxima_acao'] != null) {
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Remover ação agendada?'), content: const Text('A próxima ação atual será retirada do plano.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Confirmar'))]));
      if (!mounted || ok != true) return;
    }
    setState(() { saving = true; error = null; });
    try {
      await widget.save({
        if (!widget.plan) ...{'tipo':type, 'data':iso(performed), 'observacao':note.text.trim(), 'concluir_acao':completed},
        'proxima_acao':next.text.trim().isEmpty ? null : next.text.trim(),
        'proxima_acao_data':nextDate == null ? null : iso(nextDate!),
      });
      if (mounted) Navigator.pop(context,true);
    } catch(e) {
      if (mounted) setState(() { saving = false; error = e.toString(); });
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !saving, child: AlertDialog(
    title: Text(widget.plan ? 'Planejar próxima ação' : 'Registrar atividade'),
    content: SizedBox(width: 460, child: SingleChildScrollView(child: Form(key: key, child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!widget.plan) ...[
          DropdownButtonFormField<String>(initialValue:type, decoration: const InputDecoration(labelText:'Tipo de atividade'),
            items: types.entries.map((e) => DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),
            onChanged:saving ? null : (v) { if(v != null) setState(() { type = v; }); }),
          const SizedBox(height:12),
          OutlinedButton.icon(onPressed:saving ? null : () => pick(false), icon: const Icon(Icons.calendar_today), label: Text('Realizada em ${br(performed)}')),
          const SizedBox(height:12),
          TextFormField(controller:note, enabled:!saving, maxLength:4000, minLines:3, maxLines:6,
            decoration: const InputDecoration(labelText:'Descrição da atividade *', alignLabelWithHint:true),
            validator:(v) => (v ?? '').trim().isEmpty ? 'Informe a descrição.' : null),
          CheckboxListTile(contentPadding:EdgeInsets.zero, value:completed, onChanged:saving ? null : (v) => setState(() { completed = v ?? false; }),
            title:const Text('Concluir a ação anteriormente agendada')),
          const Divider(),
        ],
        TextFormField(controller:next, enabled:!saving, maxLength:200, decoration:const InputDecoration(labelText:'Próxima ação (opcional)')),
        OutlinedButton.icon(onPressed:saving ? null : () => pick(true), icon:const Icon(Icons.event), label:Text(nextDate == null ? 'Selecionar data prevista' : br(nextDate!))),
        if(nextDate != null || widget.plan) TextButton(onPressed:saving ? null : () => setState(() { nextDate = null; next.clear(); }), child:const Text('Limpar próxima ação')),
        if(error != null) Text(error!, style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ],
    )))),
    actions:[TextButton(onPressed:saving ? null : () => Navigator.pop(context),child:const Text('Cancelar')),
      FilledButton(onPressed:saving ? null : submit,child:Text(saving ? 'Salvando…' : 'Salvar'))],
  ));
}

class PersonStageForm extends StatefulWidget{
  const PersonStageForm({super.key,required this.person,required this.options,required this.save});
  final Map<String,dynamic> person;
  final List<String> options;
  final SavePerson save;
  @override
  State<PersonStageForm> createState()=>_PersonStageFormState();
}
class _PersonStageFormState extends State<PersonStageForm>{
  String? stage,error;
  final reason=TextEditingController();
  final baptismPlace=TextEditingController();
  DateTime day=DateTime.now();
  bool busy=false;
  static const labels={'CONVERTIDO':'Corrigir para convertido','BATIZADO':'Registrar batismo','AFASTADO':'Registrar afastamento','VOLTOU':'Registrar retorno','BATISMO_AUTORIZAR':'Autorizar após avaliação pastoral','BATISMO_AGENDAR':'Agendar ou remarcar batismo','BATISMO_REVISAR':'Retornar para avaliação pastoral'};
  @override
  void dispose(){reason.dispose();baptismPlace.dispose();super.dispose();}
  String iso(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Future<void> submit()async{
    if(stage==null||busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.save({'status':stage,if(stage=='BATIZADO'||stage=='BATISMO_AUTORIZAR')'confirmar':true,if(stage=='BATIZADO')'data_batismo':iso(day),if(stage=='BATISMO_AGENDAR')...{'data_prevista':iso(day),'local':baptismPlace.text.trim()},if(stage=='BATISMO_REVISAR')'motivo':reason.text.trim(),if(stage=='AFASTADO')...{'data_afastamento':iso(day),'motivo':reason.text.trim()}});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){busy=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Atualizar etapa'),
    content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.person['nome']?.toString()??''),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:stage,isExpanded:true,decoration:const InputDecoration(labelText:'Operação'),items:[for(final s in widget.options)DropdownMenuItem(value:s,child:Text(labels[s]!))],onChanged:busy?null:(v)=>setState((){stage=v;day=DateTime.now();})),
      if(stage=='BATIZADO'||stage=='AFASTADO'||stage=='BATISMO_AGENDAR')...[
        const SizedBox(height:12),OutlinedButton.icon(onPressed:busy?null:()async{
          final picked=await showDatePicker(context:context,initialDate:day,firstDate:stage=='BATISMO_AGENDAR'?DateUtils.dateOnly(DateTime.now()):DateTime(1900),lastDate:stage=='BATISMO_AGENDAR'?DateTime(DateTime.now().year+5):DateTime.now());
          if(mounted&&picked!=null)setState(()=>day=picked);
        },icon:const Icon(Icons.calendar_today_outlined),label:Text('Data: ${iso(day)}')),
      ],
      if(stage=='BATISMO_AUTORIZAR')const Text('Confirme que avaliou o candidato e autoriza sua preparação para o batismo.'),
      if(stage=='BATIZADO')const Text('Confirme somente se o batismo já foi realizado.'),
      if(stage=='BATISMO_AGENDAR')TextField(controller:baptismPlace,enabled:!busy,maxLength:200,decoration:const InputDecoration(labelText:'Local do batismo (obrigatório)')),
      if(stage=='BATISMO_REVISAR')TextField(controller:reason,enabled:!busy,maxLength:1000,decoration:const InputDecoration(labelText:'Motivo da revisão (obrigatório)')),
      if(stage=='AFASTADO')TextField(controller:reason,enabled:!busy,maxLength:1000,maxLines:3,decoration:const InputDecoration(labelText:'Motivo (opcional)')),
      if(stage=='VOLTOU')Text('Retornará à etapa anterior: ${personStatuses[widget.person['etapa_antes_afastar']]??'Convertidos'}.'),
      if(stage=='CONVERTIDO'||(stage=='DISCIPULADO'&&widget.person['status']=='BATIZADO'))const Text('Esta operação corrige a etapa atual. Ao retirar a etapa de batizado, o registro de batismo atual será removido.'),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(busy)const LinearProgressIndicator(),
    ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy||stage==null?null:submit,child:const Text('Confirmar alteração'))]));
}
).hasMatch(t))){return 'Informe um e-mail válido.';}
        return null;
      })));
  Widget choice(String label, String? selected, List<Map<String,dynamic>> options, ValueChanged<String?>? change) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$city-$selected'), initialValue: selected, isExpanded: true,
      decoration: InputDecoration(labelText: label, filled: true, fillColor: selected != null && options.any((x) => x['id'].toString() == selected) ? const Color(0xFFE5F5E8) : Colors.white), items: options.map((x) => DropdownMenuItem<String>(
        value: x['id'].toString(), child: Text(x['nome']?.toString() ?? '', overflow: TextOverflow.ellipsis))).toList(),
      onChanged: saving || loading ? null : change, validator: (v) => v == null ? 'Selecione uma opção' : null));
  @override
  Widget build(BuildContext context) => PopScope(canPop: !saving && !photoBusy, child: AlertDialog(
    title: Text(widget.initial == null ? 'Cadastrar convertido' : 'Alterar cadastro'),
    insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: MediaQuery.viewInsetsOf(context).bottom > 0 ? 8 : 24),
    scrollable: true,
    content: SizedBox(width: 520, child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if(widget.localRegistration)const Padding(padding:EdgeInsets.only(bottom:12),child:Text('Cadastro salvo no dispositivo e sincronizado automaticamente. Autorize o uso dos dados antes de salvar.')),
      if (loading) const LinearProgressIndicator(),
      const Align(alignment:Alignment.centerLeft,child:Text('Cidade onde vai congregar',style:TextStyle(fontWeight:FontWeight.bold))),
      CityFields(cities:cities,value:city,onChanged:widget.initial==null&&!saving&&!loading?selectCity:null),
      if(president&&widget.request!=null&&widget.initial==null)quickButton('Cadastrar cidade',saving||loading?null:()=>addLinked('cidade')),
      if (!president && city == null && !loading) const Text('Sua cidade não está configurada.'),
      PhotoEditor(photo:photo,enabled:!saving,onChanged:(v)=>setState(()=>photo=v),onBusy:(v)=>setState(()=>photoBusy=v)),
      field('nome','Nome completo *',required:true), field('telefone','Telefone / WhatsApp'), field('email','E-mail (necessário para acesso do aluno)'), field('cpf','CPF'),
      OutlinedButton(style: OutlinedButton.styleFrom(backgroundColor: birth != null ? const Color(0xFFE5F5E8) : Colors.white), onPressed: saving ? null : () => pick(true), child: Text('Nascimento: ${birth == null ? 'Selecionar' : brDate(birth!)}')),
      OutlinedButton(style: OutlinedButton.styleFrom(backgroundColor: const Color(0xFFE5F5E8)), onPressed: saving ? null : () => pick(false), child: Text('Conversão: ${brDate(conversion)}')),
      const SizedBox(height: 12),
      field('local_conversao','Local onde aconteceu a conversão'),
      choice('Congregação de destino *', congregation, congregations, (v) => setState(() { congregation = v; })),
      if(president&&widget.request!=null)quickButton('Cadastrar congregação',saving||loading||city==null?null:()=>addLinked('congregacao')),
      choice('Como chegou *', origin, origins, (v) => setState(() { origin = v; })),
      if(widget.request!=null&&(president||city==widget.profile['cidade_id']?.toString())&&canQuick(widget.profile,'config.gerenciar',maxLevel:2))quickButton('Cadastrar forma de chegada',saving||loading||city==null?null:()=>addLinked('origem')),
      field('endereco','Endereço *',required:true), field('numero','Número ou S/N *',required:true),
      field('bairro','Bairro'), field('observacao','Observação'),
      CheckboxListTile(tileColor: consent ? const Color(0xFFE5F5E8) : Colors.transparent, contentPadding: EdgeInsets.zero, value: consent, onChanged: saving ? null : (v) => setState(() { consent = v ?? false; }),
        title: const Text('A pessoa autorizou o uso dos seus dados pela igreja')),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ]))),
    actions: [TextButton(onPressed: saving || photoBusy ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: loading || saving || photoBusy || city == null ? null : submit, child: Text(saving ? 'Salvando…' : widget.initial == null ? 'Cadastrar' : 'Salvar alterações'))],
  ));
}

class PersonDetail extends StatefulWidget {
  const PersonDetail({super.key, required this.load, this.edit, this.action, this.assign,this.deletionPreview,this.deletePerson});
  final Future<Map<String,dynamic>> Function()? deletionPreview;
  final Future<void> Function(Map<String,dynamic>)? deletePerson;
  final Future<Map<String,dynamic>> Function() load;
  final Future<bool> Function()? edit;
  final Future<bool> Function()? assign;
  final Future<void> Function(String kind, Map<String,dynamic> data)? action;
  @override
  State<PersonDetail> createState() => _PersonDetailState();
}
class _PersonDetailState extends State<PersonDetail> {
  Map<String,dynamic>? data;
  String? error;
  bool loading = true, changed = false, editing = false;
  @override
  void initState() { super.initState(); reload(); }
  Future<void> reload() async {
    setState(() { loading = true; error = null; });
    try {
      final result = await widget.load();
      if (mounted) setState(() { data = result; });
    } catch (e) { if (mounted) setState(() { error = e.toString(); }); }
    finally { if (mounted) setState(() { loading = false; }); }
  }
  Future<void> edit() async {
    setState(() { editing = true; error = null; });
    try {
      final saved = await widget.edit!();
      if (!mounted) return;
      if (saved) { changed = true; await reload(); }
    } catch(e) { if (mounted) setState(() { error = e.toString(); }); }
    finally { if (mounted) setState(() { editing = false; }); }
  }
  Future<void> removePerson() async {
    if(editing||widget.deletionPreview==null||widget.deletePerson==null)return;
    setState((){editing=true;error=null;});
    try{
      final preview=await widget.deletionPreview!();
      if(!mounted)return;
      final counts=preview['contagem'] is Map?Map<String,dynamic>.from(preview['contagem'] as Map):<String,dynamic>{};
      final turmas=preview['turmas'] is List?preview['turmas'] as List:const [];
      final moved=preview['tem_movimento']==true;
      const labels={'matriculas':'Matrículas','frequencias':'Frequências','avaliacoes':'Avaliações','certificados':'Certificados','discipulados':'Discipulados individuais','aulas_individuais':'Aulas individuais','visitas':'Visitas','acompanhamentos':'Acompanhamentos','campanhas':'Vínculos com campanhas','afastamentos':'Afastamentos','acessos_aluno':'Vínculos com contas de aluno','batismo':'Batismo / preparação','plano':'Plano / responsável'};
      final ok=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>AlertDialog(
        title:Text(moved?'Pessoa com movimentação':'Excluir pessoa?'),
        scrollable:true,
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(preview['nome']?.toString()??'Pessoa',style:const TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          if(moved)...[
            const Text('Esta pessoa possui movimentações ou uma etapa registrada. Deseja excluir as movimentações e depois o cadastro?'),
            for(final e in counts.entries)if((int.tryParse(e.value.toString())??0)>0)Text('${labels[e.key]??e.key}: ${e.value}'),
            for(final t in turmas)if(t is Map)Text('Turma: ${t['nome']} (${t['status']})'),
            const SizedBox(height:8),
            const Text('As turmas, aulas coletivas e contas de usuários não serão excluídas.'),
          ]else const Text('Deseja excluir este cadastro?'),
          const SizedBox(height:8),
          const Text('Esta operação é definitiva e não pode ser desfeita.',style:TextStyle(fontWeight:FontWeight.bold)),
        ]),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Não / Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),style:FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error,foregroundColor:Theme.of(ctx).colorScheme.onError),child:Text(moved?'Sim, excluir tudo':'Sim, excluir'))],
      ));
      if(!mounted||ok!=true)return;
      await widget.deletePerson!({'confirmar':true,'excluir_movimentacao':moved,'contagem':counts,'status':preview['status']});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>editing=false);}
  }
  Future<void> assignPerson() async {
    setState(() { editing = true; error = null; });
    try {
      final saved = await widget.assign!();
      if (!mounted) return;
      if (saved) { changed = true; await reload(); }
    } catch(e) { if (mounted) setState(() { error = e.toString(); }); }
    finally { if (mounted) setState(() { editing = false; }); }
  }
  Future<void> followUp(bool plan) async {
    final action = widget.action;
    if (action == null || data?['pode_registrar'] != true) return;
    final raw = data?['pessoa'];
    final p = raw is Map ? Map<String,dynamic>.from(raw) : <String,dynamic>{};
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => FollowUpForm(plan: plan, person: p, save: (body) => action(plan ? 'plano' : 'registros', body)));
    if (!mounted || saved != true) return;
    changed = true;
    await reload();
  }
  List<String> stages(Map p){
    final status=p['status'];
    final edit=data?['pode_alterar_etapa']==true;
    final baptism=data?['pode_registrar_batismo']==true;
    if(status=='AFASTADO')return edit?['VOLTOU']:[];
    return [
      if(baptism&&data?['batismo'] is Map&&data!['batismo']['etapa']=='AGUARDANDO')'BATISMO_AUTORIZAR',
      if(baptism&&data?['batismo'] is Map&&['AUTORIZADO','AGENDADO'].contains(data!['batismo']['etapa']))'BATISMO_AGENDAR',
      if(baptism&&data?['batismo'] is Map&&['AUTORIZADO','AGENDADO'].contains(data!['batismo']['etapa']))'BATISMO_REVISAR',
      if(baptism&&data?['batismo'] is Map&&data!['batismo']['etapa']=='AGENDADO')'BATIZADO',
      if(edit)'AFASTADO',
    ];
  }
  Future<void> changeStage(Map p)async{
    final options=stages(p);
    if(options.isEmpty||widget.action==null)return;
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>PersonStageForm(person:Map<String,dynamic>.from(p),options:options,save:(body)=>widget.action!('status',body)));
    if(mounted&&saved==true){changed=true;await reload();}
  }
  @override
  Widget build(BuildContext context) {
    final raw = data?['pessoa'];
    final p = raw is Map ? raw : const {};
    final history = data?['historico'];
    final campaigns = data?['campanhas'];
    final summary = data?['resumo'];
    final formation = data?['formacao'];
    final classes = data?['aulas'];
    return PopScope(canPop: false, child: AlertDialog(
      title: Text(p['nome']?.toString() ?? 'Ficha da pessoa'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (loading || editing) const LinearProgressIndicator(),
          if (error != null) ...[Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            TextButton(onPressed: loading || editing ? null : reload, child: const Text('Tentar novamente'))],
          if (data != null) ...[
            Center(child:PhotoAvatar(photo:p['foto'],size:100)),
            const SizedBox(height:12),
            Text('Etapa: ${personStatuses[p['status']] ?? p['status'] ?? '—'}'),
            Text('Conversão: ${p['data_conversao']?.toString().split('T').first ?? '—'}'),
            Text('Último contato: ${p['ultimo_contato']?.toString().split('T').first ?? '—'}'),
            if(p['data_batismo']!=null)Text('Batismo: ${p['data_batismo']}'),
            if(data?['batismo'] is Map)...[
              const Divider(),
              Text('Preparação para batismo',style:Theme.of(context).textTheme.titleMedium),
              Text(baptismStages[data!['batismo']['etapa']]??'—'),
              if(data!['batismo']['candidato'] is Map)Text("Turma concluída: ${data!['batismo']['candidato']['turma']}"),
              if(data!['batismo']['previsto']!=null)Text("Data prevista: ${data!['batismo']['previsto']} · ${data!['batismo']['local']??''}"),
              if(data!['batismo']['etapa']=='AGUARDANDO')const Text('O pastor deve avaliar e autorizar o candidato.'),
            ],
            if(p['status']=='AFASTADO')...[
              Text('Etapa anterior: ${personStatuses[p['etapa_antes_afastar']]??'—'}'),
              Text('Afastamento: ${p['data_afastamento']??'—'}'),
              if(p['motivo_afastamento']!=null)Text('Motivo: ${p['motivo_afastamento']}'),
            ],
            if(widget.action!=null&&stages(p).isNotEmpty)OutlinedButton.icon(onPressed:loading||editing?null:()=>changeStage(p),icon:const Icon(Icons.swap_horiz),label:const Text('Alterar etapa / batismo')),
            Text('Cidade: ${p['cidade'] ?? '—'}'),
            Text('Congregação: ${p['congregacao'] ?? '—'}'),
            Text('Telefone: ${p['telefone'] ?? '—'}'),
            Text('Responsável: ${p['responsavel_nome'] ?? '—'}'),
            Text('Próxima ação: ${p['proxima_acao'] ?? '—'}'),
            Text('Data prevista: ${p['proxima_acao_data']?.toString().split('T').first ?? '—'}'),
            if (data?['pode_registrar'] == true && widget.action != null) Padding(
              padding: const EdgeInsets.symmetric(vertical: 12), child: Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(onPressed: loading || editing ? null : () => followUp(false), icon: const Icon(Icons.add_comment_outlined), label: const Text('Registrar atividade')),
                OutlinedButton.icon(onPressed: loading || editing ? null : () => followUp(true), icon: const Icon(Icons.event_outlined), label: const Text('Planejar próxima ação')),
              ])),
            if (data?['pode_encaminhar'] == true && widget.assign != null) OutlinedButton.icon(onPressed: loading || editing ? null : assignPerson, icon: const Icon(Icons.assignment_ind_outlined), label: const Text('Encaminhar / definir responsável')),
            const Divider(),
            if(summary is Map)...[
              Text('Resumo do acompanhamento',style:Theme.of(context).textTheme.titleMedium),
              Wrap(spacing:8,runSpacing:8,children:[
                Chip(label:Text("Visitas: ${summary['visitas']??0}")),
                Chip(label:Text("Contatos: ${summary['contatos']??0}")),
                Chip(label:Text("Aulas individuais: ${summary['aulas_individuais']??0}")),
              ]),
              const Divider(),
            ],
            if(formation is List)...[
              Text('Formação e frequência',style:Theme.of(context).textTheme.titleMedium),
              if(formation.isEmpty)const Text('Nenhuma turma vinculada.'),
              for(final f in formation.whereType<Map>())Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text(f['turma']?.toString()??'Turma',style:Theme.of(context).textTheme.titleSmall),
                Text('Situação: ${f['status']}'),
                Text('Presenças: ${f['presencas']} · Faltas: ${f['faltas']}'),
                if((num.tryParse(f['frequencia_registrada'].toString())??0)>0)...[
                  const SizedBox(height:6),
                  LinearProgressIndicator(value:((num.tryParse(f['presencas'].toString())??0)/(num.tryParse(f['frequencia_registrada'].toString())??1)).clamp(0.0,1.0).toDouble()),
                  Text('Frequência nas chamadas registradas: ${((num.tryParse(f['presencas'].toString())??0)/(num.tryParse(f['frequencia_registrada'].toString())??1)*100).toStringAsFixed(0)}%'),
                ]else const Text('Nenhuma chamada registrada.'),
              ]))),
              if(classes is List && classes.isNotEmpty)ExpansionTile(title:const Text('Histórico de frequência (até 100 registros)'),children:[
                for(final a in classes.whereType<Map>())ListTile(contentPadding:EdgeInsets.zero,leading:Icon(a['presente']==true?Icons.check_circle_outline:Icons.cancel_outlined),title:Text(a['titulo']?.toString()??'Aula'),subtitle:Text("${a['turma']} · ${a['data']?.toString().split('T').first}"),trailing:Text(a['presente']==true?'Presente':'Falta')),
              ]),
              const Divider(),
            ],
            if(data?['afastamentos'] is List && (data!['afastamentos'] as List).isNotEmpty)...[
              Text('Histórico de afastamentos e retornos',style:Theme.of(context).textTheme.titleMedium),
              for(final a in (data!['afastamentos'] as List).whereType<Map>())ListTile(contentPadding:EdgeInsets.zero,title:Text("Afastamento: ${a['data_afastamento']}"),subtitle:Text("Retorno: ${a['data_retorno']??'Em acompanhamento'}")),
              const Divider(),
            ],
            Text('Histórico de acompanhamento', style: Theme.of(context).textTheme.titleMedium),
            const Text('Até 100 registros mais recentes.'),
            if (history is! List || history.isEmpty) const Text('Nenhum registro.'),
            if (history is List) ...history.whereType<Map>().map((h) => ListTile(
              contentPadding: EdgeInsets.zero, leading: const Icon(Icons.history),
              title: Text(h['observacao']?.toString() ?? h['tipo']?.toString() ?? 'Registro'),
              subtitle: Text([h['tipo'], h['data']?.toString().split('T').first, h['usuario_nome']].where((x) => x != null).join(' · ')),
            )),
            const Divider(),
            Text('Campanhas', style: Theme.of(context).textTheme.titleMedium),
            if (campaigns is! List || campaigns.isEmpty) const Text('Nenhuma campanha vinculada.'),
            if (campaigns is List) ...campaigns.whereType<Map>().map((c) => ListTile(
              contentPadding: EdgeInsets.zero, leading: const Icon(Icons.flag_outlined), title: Text(c['nome']?.toString() ?? 'Campanha'),
            )),
          ],
        ],
      ))),
      actions: [
        TextButton(onPressed: editing ? null : () => Navigator.pop(context, changed), child: const Text('Fechar')),
        if(widget.deletePerson!=null&&data?['pode_excluir']==true)TextButton.icon(onPressed:loading||editing?null:removePerson,style:TextButton.styleFrom(foregroundColor:Theme.of(context).colorScheme.error),icon:const Icon(Icons.delete_outline),label:const Text('Excluir pessoa')),
        if (widget.edit != null) FilledButton.icon(onPressed: loading || editing || data == null ? null : edit,
          icon: const Icon(Icons.edit_outlined), label: const Text('Alterar cadastro')),
      ],
    ));
  }
}

class FollowUpForm extends StatefulWidget {
  const FollowUpForm({super.key, required this.plan, required this.person, required this.save});
  final bool plan;
  final Map<String,dynamic> person;
  final SavePerson save;
  @override
  State<FollowUpForm> createState() => _FollowUpFormState();
}
class _FollowUpFormState extends State<FollowUpForm> {
  final key = GlobalKey<FormState>();
  final note = TextEditingController();
  final next = TextEditingController();
  static const types = {'CONTATO':'Contato','VISITA':'Visita','AULA':'Aula','OBSERVACAO':'Observação'};
  String type = 'CONTATO';
  DateTime performed = DateTime.now();
  DateTime? nextDate;
  bool completed = false, saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    if (widget.plan) {
      next.text = widget.person['proxima_acao']?.toString() ?? '';
      nextDate = DateTime.tryParse(widget.person['proxima_acao_data']?.toString().split('T').first ?? '');
    }
  }
  @override
  void dispose() { note.dispose(); next.dispose(); super.dispose(); }
  String iso(DateTime d) => '${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  String br(DateTime d) => '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
  Future<void> pick(bool future) async {
    final now = DateTime.now();
    final first = future ? (widget.plan ? DateTime(1900) : DateUtils.dateOnly(performed)) : DateTime(1900);
    final last = future ? DateTime(now.year + 10, 12, 31) : now;
    final candidate = future ? nextDate ?? now : performed;
    final initial = candidate.isBefore(first) ? first : candidate.isAfter(last) ? last : candidate;
    final d = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
    if (!mounted || d == null) return;
    setState(() { if (future) { nextDate = d; } else { performed = d; } });
  }
  Future<void> submit() async {
    if (saving || !(key.currentState?.validate() ?? false)) return;
    if (next.text.trim().isEmpty != (nextDate == null)) {
      setState(() { error = 'Informe a próxima ação e a data juntas, ou deixe ambas vazias.'; });
      return;
    }
    if (!widget.plan && nextDate != null && nextDate!.isBefore(DateUtils.dateOnly(performed))) {
      setState(() { error = 'A próxima data não pode anteceder a atividade.'; }); return;
    }
    if (widget.plan && next.text.trim().isEmpty && widget.person['proxima_acao'] != null) {
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Remover ação agendada?'), content: const Text('A próxima ação atual será retirada do plano.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Confirmar'))]));
      if (!mounted || ok != true) return;
    }
    setState(() { saving = true; error = null; });
    try {
      await widget.save({
        if (!widget.plan) ...{'tipo':type, 'data':iso(performed), 'observacao':note.text.trim(), 'concluir_acao':completed},
        'proxima_acao':next.text.trim().isEmpty ? null : next.text.trim(),
        'proxima_acao_data':nextDate == null ? null : iso(nextDate!),
      });
      if (mounted) Navigator.pop(context,true);
    } catch(e) {
      if (mounted) setState(() { saving = false; error = e.toString(); });
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !saving, child: AlertDialog(
    title: Text(widget.plan ? 'Planejar próxima ação' : 'Registrar atividade'),
    content: SizedBox(width: 460, child: SingleChildScrollView(child: Form(key: key, child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!widget.plan) ...[
          DropdownButtonFormField<String>(initialValue:type, decoration: const InputDecoration(labelText:'Tipo de atividade'),
            items: types.entries.map((e) => DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),
            onChanged:saving ? null : (v) { if(v != null) setState(() { type = v; }); }),
          const SizedBox(height:12),
          OutlinedButton.icon(onPressed:saving ? null : () => pick(false), icon: const Icon(Icons.calendar_today), label: Text('Realizada em ${br(performed)}')),
          const SizedBox(height:12),
          TextFormField(controller:note, enabled:!saving, maxLength:4000, minLines:3, maxLines:6,
            decoration: const InputDecoration(labelText:'Descrição da atividade *', alignLabelWithHint:true),
            validator:(v) => (v ?? '').trim().isEmpty ? 'Informe a descrição.' : null),
          CheckboxListTile(contentPadding:EdgeInsets.zero, value:completed, onChanged:saving ? null : (v) => setState(() { completed = v ?? false; }),
            title:const Text('Concluir a ação anteriormente agendada')),
          const Divider(),
        ],
        TextFormField(controller:next, enabled:!saving, maxLength:200, decoration:const InputDecoration(labelText:'Próxima ação (opcional)')),
        OutlinedButton.icon(onPressed:saving ? null : () => pick(true), icon:const Icon(Icons.event), label:Text(nextDate == null ? 'Selecionar data prevista' : br(nextDate!))),
        if(nextDate != null || widget.plan) TextButton(onPressed:saving ? null : () => setState(() { nextDate = null; next.clear(); }), child:const Text('Limpar próxima ação')),
        if(error != null) Text(error!, style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ],
    )))),
    actions:[TextButton(onPressed:saving ? null : () => Navigator.pop(context),child:const Text('Cancelar')),
      FilledButton(onPressed:saving ? null : submit,child:Text(saving ? 'Salvando…' : 'Salvar'))],
  ));
}

class PersonStageForm extends StatefulWidget{
  const PersonStageForm({super.key,required this.person,required this.options,required this.save});
  final Map<String,dynamic> person;
  final List<String> options;
  final SavePerson save;
  @override
  State<PersonStageForm> createState()=>_PersonStageFormState();
}
class _PersonStageFormState extends State<PersonStageForm>{
  String? stage,error;
  final reason=TextEditingController();
  final baptismPlace=TextEditingController();
  DateTime day=DateTime.now();
  bool busy=false;
  static const labels={'CONVERTIDO':'Corrigir para convertido','BATIZADO':'Registrar batismo','AFASTADO':'Registrar afastamento','VOLTOU':'Registrar retorno','BATISMO_AUTORIZAR':'Autorizar após avaliação pastoral','BATISMO_AGENDAR':'Agendar ou remarcar batismo','BATISMO_REVISAR':'Retornar para avaliação pastoral'};
  @override
  void dispose(){reason.dispose();baptismPlace.dispose();super.dispose();}
  String iso(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Future<void> submit()async{
    if(stage==null||busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.save({'status':stage,if(stage=='BATIZADO'||stage=='BATISMO_AUTORIZAR')'confirmar':true,if(stage=='BATIZADO')'data_batismo':iso(day),if(stage=='BATISMO_AGENDAR')...{'data_prevista':iso(day),'local':baptismPlace.text.trim()},if(stage=='BATISMO_REVISAR')'motivo':reason.text.trim(),if(stage=='AFASTADO')...{'data_afastamento':iso(day),'motivo':reason.text.trim()}});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){busy=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Atualizar etapa'),
    content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.person['nome']?.toString()??''),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:stage,isExpanded:true,decoration:const InputDecoration(labelText:'Operação'),items:[for(final s in widget.options)DropdownMenuItem(value:s,child:Text(labels[s]!))],onChanged:busy?null:(v)=>setState((){stage=v;day=DateTime.now();})),
      if(stage=='BATIZADO'||stage=='AFASTADO'||stage=='BATISMO_AGENDAR')...[
        const SizedBox(height:12),OutlinedButton.icon(onPressed:busy?null:()async{
          final picked=await showDatePicker(context:context,initialDate:day,firstDate:stage=='BATISMO_AGENDAR'?DateUtils.dateOnly(DateTime.now()):DateTime(1900),lastDate:stage=='BATISMO_AGENDAR'?DateTime(DateTime.now().year+5):DateTime.now());
          if(mounted&&picked!=null)setState(()=>day=picked);
        },icon:const Icon(Icons.calendar_today_outlined),label:Text('Data: ${iso(day)}')),
      ],
      if(stage=='BATISMO_AUTORIZAR')const Text('Confirme que avaliou o candidato e autoriza sua preparação para o batismo.'),
      if(stage=='BATIZADO')const Text('Confirme somente se o batismo já foi realizado.'),
      if(stage=='BATISMO_AGENDAR')TextField(controller:baptismPlace,enabled:!busy,maxLength:200,decoration:const InputDecoration(labelText:'Local do batismo (obrigatório)')),
      if(stage=='BATISMO_REVISAR')TextField(controller:reason,enabled:!busy,maxLength:1000,decoration:const InputDecoration(labelText:'Motivo da revisão (obrigatório)')),
      if(stage=='AFASTADO')TextField(controller:reason,enabled:!busy,maxLength:1000,maxLines:3,decoration:const InputDecoration(labelText:'Motivo (opcional)')),
      if(stage=='VOLTOU')Text('Retornará à etapa anterior: ${personStatuses[widget.person['etapa_antes_afastar']]??'Convertidos'}.'),
      if(stage=='CONVERTIDO'||(stage=='DISCIPULADO'&&widget.person['status']=='BATIZADO'))const Text('Esta operação corrige a etapa atual. Ao retirar a etapa de batizado, o registro de batismo atual será removido.'),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(busy)const LinearProgressIndicator(),
    ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy||stage==null?null:submit,child:const Text('Confirmar alteração'))]));
}
