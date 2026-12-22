import 'package:flutter/material.dart';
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
};

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.read, required this.save, required this.profile,
    required this.canCreate, required this.onChanged, this.readDetail, this.edit, this.canEdit = false, this.action});
  final ReadList read;
  final SavePerson save;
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
  void initState() { super.initState(); load(); }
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
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => PersonForm(read: widget.read, save: widget.save, profile: widget.profile));
    if (!mounted || saved != true) return;
    widget.onChanged();
    await load();
  }

  Future<void> openPerson(Map<String,dynamic> p) async {
    final id = p['id'].toString();
    final read = widget.readDetail;
    if (read == null) return;
    final edited = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => PersonDetail(
      load: () => read('/acompanhamento/pessoas/$id'),
      action: widget.action == null ? null : (kind, data) => widget.action!(id, kind, data),
      edit: widget.canEdit && widget.edit != null ? () async {
        final record = await read('/pessoas/$id');
        if (!mounted) return false;
        final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => PersonForm(
          read: widget.read, profile: widget.profile, initial: record,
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
    const SizedBox(height: 16),
    TextField(controller: search, onSubmitted: (_) => load(), textInputAction: TextInputAction.search,
      decoration: InputDecoration(labelText: 'Nome, telefone ou CPF', prefixIcon: const Icon(Icons.search),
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
        subtitle: Text([p['congregacao'], personStatuses[p['status']] ?? p['status']].where((v) => v != null && v.toString().isNotEmpty).join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: widget.readDetail == null ? null : () => openPerson(p),
      )))),
    ],
  ]);
}

class PersonForm extends StatefulWidget {
  const PersonForm({super.key, required this.read, required this.save, required this.profile, this.initial});
  final ReadList read;
  final SavePerson save;
  final Map<String, dynamic> profile;
  final Map<String,dynamic>? initial;
  @override
  State<PersonForm> createState() => _PersonFormState();
}
class _PersonFormState extends State<PersonForm> {
  final form = GlobalKey<FormState>();
  final fields = {for (final k in ['nome','telefone','cpf','endereco','numero','bairro','observacao']) k: TextEditingController()};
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
      final rows = await widget.read('/estrutura/cidades');
      if (!mounted) return;
      final preferred = (widget.initial?['cidade_id'] ?? widget.profile['cidade_id'])?.toString();
      setState(() { cities = rows; });
      await selectCity(rows.any((c) => c['id'].toString() == preferred) ? preferred : null);
      if (!mounted || widget.initial == null) return;
      final oldCong = widget.initial!['congregacao_id']?.toString();
      final oldOrigin = widget.initial!['como_chegou_id']?.toString();
      setState(() {
        congregation = congregations.any((g) => g['id'].toString() == oldCong) ? oldCong : null;
        // O cadastro existente pode manter uma origem desativada; não oferecê-la em novos cadastros.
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
      final rows = await widget.read('/config?$q');
      if (mounted && current == sequence) setState(() { origins = rows; });
    } catch (e) {
      if (mounted && current == sequence) setState(() { error = e.toString(); });
    } finally {
      if (mounted && current == sequence) setState(() { loading = false; });
    }
  }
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
    child: TextFormField(controller: fields[key], enabled: !saving, decoration: InputDecoration(labelText: label),
      keyboardType:key=='cpf'||key=='telefone'?TextInputType.phone:TextInputType.text,
      validator:(v){
        final t=(v??'').trim();
        if(required&&t.isEmpty)return 'Campo obrigatório';
        if(key=='cpf'&&t.isNotEmpty&&!RegExp(r'^\d{11}
  Widget choice(String label, String? selected, List<Map<String,dynamic>> options, ValueChanged<String?>? change) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$city-$selected'), initialValue: selected, isExpanded: true,
      decoration: InputDecoration(labelText: label), items: options.map((x) => DropdownMenuItem<String>(
        value: x['id'].toString(), child: Text(x['nome']?.toString() ?? '', overflow: TextOverflow.ellipsis))).toList(),
      onChanged: saving || loading ? null : change, validator: (v) => v == null ? 'Selecione uma opção' : null));
  @override
  Widget build(BuildContext context) => PopScope(canPop: !saving && !photoBusy, child: AlertDialog(
    title: Text(widget.initial == null ? 'Cadastrar convertido' : 'Alterar cadastro'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (loading) const LinearProgressIndicator(),
      if (president) choice('Cidade', city, cities, widget.initial == null ? selectCity : null),
      if (!president && city == null && !loading) const Text('Sua cidade não está configurada.'),
      PhotoEditor(photo:photo,enabled:!saving,onChanged:(v)=>setState(()=>photo=v),onBusy:(v)=>setState(()=>photoBusy=v)),
      field('nome','Nome completo *',required:true), field('telefone','Telefone / WhatsApp'), field('cpf','CPF'),
      OutlinedButton(onPressed: saving ? null : () => pick(true), child: Text('Nascimento: ${birth == null ? 'Selecionar' : date(birth!)}')),
      OutlinedButton(onPressed: saving ? null : () => pick(false), child: Text('Conversão: ${date(conversion)}')),
      const SizedBox(height: 12),
      choice('Congregação *', congregation, congregations, (v) => setState(() { congregation = v; })),
      choice('Como chegou *', origin, origins, (v) => setState(() { origin = v; })),
      field('endereco','Endereço *',required:true), field('numero','Número ou S/N *',required:true),
      field('bairro','Bairro'), field('observacao','Observação'),
      CheckboxListTile(contentPadding: EdgeInsets.zero, value: consent, onChanged: saving ? null : (v) => setState(() { consent = v ?? false; }),
        title: const Text('A pessoa autorizou o uso dos seus dados pela igreja')),
      if (error != null) ...[
        Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if(!saving&&(cities.isEmpty||origins.isEmpty))TextButton(onPressed:(){setState(()=>loading=true);init();},child:const Text('Recarregar opções')),
      ],
    ])))),
    actions: [TextButton(onPressed: saving || photoBusy ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: loading || saving || photoBusy || city == null ? null : submit, child: Text(saving ? 'Salvando…' : widget.initial == null ? 'Cadastrar' : 'Salvar alterações'))],
  ));
}

class PersonDetail extends StatefulWidget {
  const PersonDetail({super.key, required this.load, this.edit, this.action, this.assign});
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
      if(edit&&status=='CONVERTIDO')'DISCIPULADO',
      if(baptism&&status!='BATIZADO')'BATIZADO',
      if(edit)'AFASTADO',
      if(edit&&status=='DISCIPULADO')'CONVERTIDO',
      if(edit&&baptism&&status=='BATIZADO')'DISCIPULADO',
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
            if(p['data_batismo']!=null)Text('Batismo: ${p['data_batismo']}'),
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
            Text('Histórico de acompanhamento', style: Theme.of(context).textTheme.titleMedium),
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
  DateTime day=DateTime.now();
  bool busy=false;
  static const labels={'CONVERTIDO':'Corrigir para convertido','DISCIPULADO':'Marcar em discipulado','BATIZADO':'Registrar batismo','AFASTADO':'Registrar afastamento','VOLTOU':'Registrar retorno'};
  @override
  void dispose(){reason.dispose();super.dispose();}
  String iso(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Future<void> submit()async{
    if(stage==null||busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.save({'status':stage,if(stage=='BATIZADO')'data_batismo':iso(day),if(stage=='AFASTADO')...{'data_afastamento':iso(day),'motivo':reason.text.trim()}});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){busy=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Atualizar etapa'),
    content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.person['nome']?.toString()??''),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:stage,isExpanded:true,decoration:const InputDecoration(labelText:'Operação'),items:[for(final s in widget.options)DropdownMenuItem(value:s,child:Text(labels[s]!))],onChanged:busy?null:(v)=>setState(()=>stage=v)),
      if(stage=='BATIZADO'||stage=='AFASTADO')...[
        const SizedBox(height:12),OutlinedButton.icon(onPressed:busy?null:()async{
          final picked=await showDatePicker(context:context,initialDate:day,firstDate:DateTime(1900),lastDate:DateTime.now());
          if(mounted&&picked!=null)setState(()=>day=picked);
        },icon:const Icon(Icons.calendar_today_outlined),label:Text('Data: ${iso(day)}')),
      ],
      if(stage=='AFASTADO')TextField(controller:reason,enabled:!busy,maxLength:1000,maxLines:3,decoration:const InputDecoration(labelText:'Motivo (opcional)')),
      if(stage=='VOLTOU')Text('Retornará à etapa anterior: ${personStatuses[widget.person['etapa_antes_afastar']]??'Convertidos'}.'),
      if(stage=='CONVERTIDO'||(stage=='DISCIPULADO'&&widget.person['status']=='BATIZADO'))const Text('Esta operação corrige a etapa atual. Ao retirar a etapa de batizado, o registro de batismo atual será removido.'),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(busy)const LinearProgressIndicator(),
    ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy||stage==null?null:submit,child:const Text('Confirmar alteração'))]));
}
).hasMatch(t.replaceAll(RegExp(r'\D'),'')))return 'Informe os 11 dígitos do CPF.';
        return null;
      }));
  Widget choice(String label, String? selected, List<Map<String,dynamic>> options, ValueChanged<String?>? change) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$city-$selected'), initialValue: selected, isExpanded: true,
      decoration: InputDecoration(labelText: label), items: options.map((x) => DropdownMenuItem<String>(
        value: x['id'].toString(), child: Text(x['nome']?.toString() ?? '', overflow: TextOverflow.ellipsis))).toList(),
      onChanged: saving ? null : change, validator: (v) => v == null ? 'Selecione uma opção' : null));
  @override
  Widget build(BuildContext context) => PopScope(canPop: !saving && !photoBusy, child: AlertDialog(
    title: Text(widget.initial == null ? 'Cadastrar convertido' : 'Alterar cadastro'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (loading) const LinearProgressIndicator(),
      if (president) choice('Cidade', city, cities, widget.initial == null ? selectCity : null),
      if (!president && city == null && !loading) const Text('Sua cidade não está configurada.'),
      PhotoEditor(photo:photo,enabled:!saving,onChanged:(v)=>setState(()=>photo=v),onBusy:(v)=>setState(()=>photoBusy=v)),
      field('nome','Nome completo *',required:true), field('telefone','Telefone / WhatsApp'), field('cpf','CPF'),
      OutlinedButton(onPressed: saving ? null : () => pick(true), child: Text('Nascimento: ${birth == null ? 'Selecionar' : date(birth!)}')),
      OutlinedButton(onPressed: saving ? null : () => pick(false), child: Text('Conversão: ${date(conversion)}')),
      const SizedBox(height: 12),
      choice('Congregação *', congregation, congregations, (v) => setState(() { congregation = v; })),
      choice('Como chegou *', origin, origins, (v) => setState(() { origin = v; })),
      field('endereco','Endereço *',required:true), field('numero','Número ou S/N *',required:true),
      field('bairro','Bairro'), field('observacao','Observação'),
      CheckboxListTile(contentPadding: EdgeInsets.zero, value: consent, onChanged: saving ? null : (v) => setState(() { consent = v ?? false; }),
        title: const Text('A pessoa autorizou o uso dos seus dados pela igreja')),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])))),
    actions: [TextButton(onPressed: saving || photoBusy ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: loading || saving || photoBusy || city == null ? null : submit, child: Text(saving ? 'Salvando…' : widget.initial == null ? 'Cadastrar' : 'Salvar alterações'))],
  ));
}

class PersonDetail extends StatefulWidget {
  const PersonDetail({super.key, required this.load, this.edit, this.action, this.assign});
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
      if(edit&&status=='CONVERTIDO')'DISCIPULADO',
      if(baptism&&status!='BATIZADO')'BATIZADO',
      if(edit)'AFASTADO',
      if(edit&&status=='DISCIPULADO')'CONVERTIDO',
      if(edit&&baptism&&status=='BATIZADO')'DISCIPULADO',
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
            if(p['data_batismo']!=null)Text('Batismo: ${p['data_batismo']}'),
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
            Text('Histórico de acompanhamento', style: Theme.of(context).textTheme.titleMedium),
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
  DateTime day=DateTime.now();
  bool busy=false;
  static const labels={'CONVERTIDO':'Corrigir para convertido','DISCIPULADO':'Marcar em discipulado','BATIZADO':'Registrar batismo','AFASTADO':'Registrar afastamento','VOLTOU':'Registrar retorno'};
  @override
  void dispose(){reason.dispose();super.dispose();}
  String iso(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Future<void> submit()async{
    if(stage==null||busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.save({'status':stage,if(stage=='BATIZADO')'data_batismo':iso(day),if(stage=='AFASTADO')...{'data_afastamento':iso(day),'motivo':reason.text.trim()}});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted){setState((){busy=false;error=e.toString();});}}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(title:const Text('Atualizar etapa'),
    content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.person['nome']?.toString()??''),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:stage,isExpanded:true,decoration:const InputDecoration(labelText:'Operação'),items:[for(final s in widget.options)DropdownMenuItem(value:s,child:Text(labels[s]!))],onChanged:busy?null:(v)=>setState(()=>stage=v)),
      if(stage=='BATIZADO'||stage=='AFASTADO')...[
        const SizedBox(height:12),OutlinedButton.icon(onPressed:busy?null:()async{
          final picked=await showDatePicker(context:context,initialDate:day,firstDate:DateTime(1900),lastDate:DateTime.now());
          if(mounted&&picked!=null)setState(()=>day=picked);
        },icon:const Icon(Icons.calendar_today_outlined),label:Text('Data: ${iso(day)}')),
      ],
      if(stage=='AFASTADO')TextField(controller:reason,enabled:!busy,maxLength:1000,maxLines:3,decoration:const InputDecoration(labelText:'Motivo (opcional)')),
      if(stage=='VOLTOU')Text('Retornará à etapa anterior: ${personStatuses[widget.person['etapa_antes_afastar']]??'Convertidos'}.'),
      if(stage=='CONVERTIDO'||(stage=='DISCIPULADO'&&widget.person['status']=='BATIZADO'))const Text('Esta operação corrige a etapa atual. Ao retirar a etapa de batizado, o registro de batismo atual será removido.'),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(busy)const LinearProgressIndicator(),
    ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:busy||stage==null?null:submit,child:const Text('Confirmar alteração'))]));
}
