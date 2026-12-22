import 'package:flutter/material.dart';

typedef ReadList = Future<List<Map<String, dynamic>>> Function(String path);
typedef SavePerson = Future<void> Function(Map<String, dynamic> data);

const personStatuses = {
  '': 'Todos',
  'CONVERTIDO': 'Convertidos',
  'DISCIPULADO': 'Em discipulado',
  'BATIZADO': 'Batizados',
  'AFASTADO': 'Afastados',
};

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.read, required this.save, required this.profile,
    required this.canCreate, required this.onChanged});
  final ReadList read;
  final SavePerson save;
  final Map<String, dynamic> profile;
  final bool canCreate;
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
        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
        title: Text(p['nome']?.toString() ?? 'Sem nome'),
        subtitle: Text([p['congregacao'], personStatuses[p['status']] ?? p['status']].where((v) => v != null && v.toString().isNotEmpty).join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showDialog<void>(context: context, builder: (ctx) => AlertDialog(
          title: Text(p['nome']?.toString() ?? 'Pessoa'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Etapa: ${personStatuses[p['status']] ?? p['status'] ?? '—'}'),
            Text('Congregação: ${p['congregacao'] ?? '—'}'),
            Text('Telefone: ${p['telefone'] ?? '—'}'),
            Text('Conversão: ${p['data_conversao']?.toString().split('T').first ?? '—'}'),
            const SizedBox(height: 12), const Text('Alterações e acompanhamento continuam na versão tradicional nesta etapa.'),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar'))],
        )),
      )))),
    ],
  ]);
}

class PersonForm extends StatefulWidget {
  const PersonForm({super.key, required this.read, required this.save, required this.profile});
  final ReadList read;
  final SavePerson save;
  final Map<String, dynamic> profile;
  @override
  State<PersonForm> createState() => _PersonFormState();
}
class _PersonFormState extends State<PersonForm> {
  final form = GlobalKey<FormState>();
  final fields = {for (final k in ['nome','telefone','cpf','endereco','numero','bairro','observacao']) k: TextEditingController()};
  List<Map<String,dynamic>> cities = [], origins = [], congregations = [];
  String? city, congregation, origin, error;
  bool loading = true, saving = false, consent = false;
  DateTime conversion = DateTime.now();
  DateTime? birth;
  int sequence = 0;
  bool get president => widget.profile['nivel'].toString() == '1';
  @override
  void initState() { super.initState(); init(); }
  @override
  void dispose() { for (final c in fields.values) { c.dispose(); } super.dispose(); }
  Future<void> init() async {
    try {
      final rows = await widget.read('/estrutura/cidades');
      if (!mounted) return;
      final preferred = widget.profile['cidade_id']?.toString();
      setState(() { cities = rows; });
      await selectCity(rows.any((c) => c['id'].toString() == preferred) ? preferred : null);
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
    if (saving || loading || !(form.currentState?.validate() ?? false) || city == null) return;
    setState(() { saving = true; error = null; });
    try {
      await widget.save({
        for (final e in fields.entries) e.key: e.value.text.trim(),
        'cidade_id': city, 'congregacao_id': congregation, 'como_chegou_id': origin,
        'data_conversao': date(conversion), 'nascimento': birth == null ? null : date(birth!), 'autoriza_dados': consent,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); saving = false; });
    }
  }
  Widget field(String key, String label, {bool required = false}) => Padding(padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(controller: fields[key], enabled: !saving, decoration: InputDecoration(labelText: label),
      validator: required ? (v) => (v ?? '').trim().isEmpty ? 'Campo obrigatório' : null : null));
  Widget choice(String label, String? selected, List<Map<String,dynamic>> options, ValueChanged<String?>? change) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$city-$selected'), initialValue: selected, isExpanded: true,
      decoration: InputDecoration(labelText: label), items: options.map((x) => DropdownMenuItem<String>(
        value: x['id'].toString(), child: Text(x['nome']?.toString() ?? '', overflow: TextOverflow.ellipsis))).toList(),
      onChanged: saving ? null : change, validator: (v) => v == null ? 'Selecione uma opção' : null));
  @override
  Widget build(BuildContext context) => PopScope(canPop: !saving, child: AlertDialog(
    title: const Text('Cadastrar convertido'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (loading) const LinearProgressIndicator(),
      if (president) choice('Cidade', city, cities, selectCity),
      if (!president && city == null && !loading) const Text('Sua cidade não está configurada.'),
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
    actions: [TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: loading || saving || city == null ? null : submit, child: Text(saving ? 'Salvando…' : 'Cadastrar'))],
  ));
}
