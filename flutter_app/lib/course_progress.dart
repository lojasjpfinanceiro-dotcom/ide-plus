import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'users.dart';
import 'diploma_pdf.dart';

typedef RowData = Map<String, dynamic>;
List<RowData> rows(dynamic v) =>
    v is List ? v.whereType<Map>().map((r) => RowData.from(r)).toList() : [];
String stage(RowData student) {
  if (student['status'] == 'DESISTENTE') return 'Desistente';
  if (student['status'] == 'TRANSFERIDO') return 'Transferido';
  if (student['diplomado'] == true || student['certificado'] != null) {
    return 'Diplomado';
  }
  if (student['status'] == 'CONCLUIDO') {
    return student['data_diplomacao'] == null
        ? 'Aguardando diplomação'
        : 'Diplomação agendada';
  }
  final items = rows(student['progresso']);
  return items.isNotEmpty && items.every((l) => l['concluida'] == true)
      ? 'Aguardando validação'
      : 'Em andamento';
}

const green = Color(0xff167348);
String stateOf(RowData item) => item['concluida'] == true
    ? 'Concluída'
    : item['presente'] == true
        ? 'Falta validar a tarefa'
        : 'Presença pendente';

class CourseGrid extends StatelessWidget {
  const CourseGrid({super.key, required this.student});
  final RowData student;
  @override
  Widget build(BuildContext context) {
    final items = rows(student['progresso']);
    if (items.isEmpty) return const Text('Sem lições na programação');
    final percent =
        (100 * items.where((l) => l['concluida'] == true).length / items.length)
            .round();
    return InkWell(
        onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: Text(
                        student['nome'] ?? student['turma'] ?? 'Minhas lições'),
                    content: SizedBox(
                        width: 460,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              for (final (index, item) in items.indexed)
                                ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                        item['concluida'] == true
                                            ? Icons.check_box
                                            : Icons.check_box_outline_blank,
                                        color: item['concluida'] == true
                                            ? green
                                            : Colors.blueGrey),
                                    title:
                                        Text("${index + 1}. ${item['titulo']}"),
                                    subtitle: Text(
                                        "${item['modulo']} · ${stateOf(item)}")),
                            ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Fechar'))
                    ])),
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text('${stage(student)} · $percent%',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xff142b50)))),
                    const Icon(Icons.chevron_right, size: 19)
                  ]),
                  const SizedBox(height: 6),
                  LayoutBuilder(builder: (_, box) {
                    final size = ((box.maxWidth - 33) / 12).clamp(13.0, 24.0);
                    return Wrap(spacing: 3, runSpacing: 4, children: [
                      for (final (index, item) in items.indexed)
                        Semantics(
                            label:
                                "Lição ${index + 1} · ${item['titulo']} · ${stateOf(item)}",
                            child: Container(
                                width: size,
                                height: size,
                                decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(3),
                                    color: item['concluida'] == true
                                        ? green
                                        : Colors.white,
                                    border: Border.all(
                                        color: item['concluida'] == true
                                            ? green
                                            : const Color(0xff8995aa))),
                                child: item['concluida'] == true
                                    ? Icon(Icons.check,
                                        size: size - 3, color: Colors.white)
                                    : null)),
                    ]);
                  }),
                  if (student['data_diplomacao'] != null)
                    Text("Cerimônia · ${student['data_diplomacao']}"),
                ])));
  }
}

class CourseOverview extends StatefulWidget {
  const CourseOverview({super.key, required this.request});
  final UserRequest request;
  @override
  State<CourseOverview> createState() => _CourseOverviewState();
}

class _CourseOverviewState extends State<CourseOverview> {
  List<RowData> students = [];
  String search = '', filter = 'Todos';
  final selected = <String>{};
  bool busy = false, manager = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.request('/nivel4/progresso', 'GET', null);
      if (mounted) {
        setState(() {
          students = rows(result['alunos']);
          manager = result['gestao'] == true;
          selected.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> batch(bool issue) async {
    DateTime? day;
    if (!issue) {
      final today = DateTime.now();
      day = await showDatePicker(
          context: context,
          firstDate: today,
          lastDate: DateTime(today.year + 5),
          initialDate: today);
      if (day == null || !mounted) return;
    }
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(issue ? 'Emitir diplomas?' : 'Agendar diplomação?'),
                content: Text(issue
                    ? 'Registrar ${selected.length} certificado(s) permanente(s) e gerar um PDF?'
                    : 'Agendar para ${day!.toIso8601String().split("T").first} e avisar os alunos selecionados pelo sino?'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Voltar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Confirmar'))
                ]));
    if (!mounted || confirmed != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.request('/nivel4/diplomacao', 'POST', {
        'ids': selected.toList(),
        if (day != null) 'data': day.toIso8601String().split('T').first,
        'emitir': issue
      });
      if (issue) {
        final pdf = await buildDiplomasPdf(rows(result['diplomas']));
        if (mounted) {
          await Printing.sharePdf(bytes: pdf, filename: 'diplomas.pdf');
        }
      }
      if (mounted) await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = students
        .where((s) => [s['nome'], s['cidade'], s['turma'], s['programa']]
            .join(' ')
            .toLowerCase()
            .contains(search))
        .toList();
    final grouped = <String, List<RowData>>{};
    for (final item in matches) {
      grouped.putIfAbsent(item['turma_id'].toString(), () => []).add(item);
    }
    final visible =
        matches.where((s) => filter == 'Todos' || stage(s) == filter).toList();
    final lessons = matches.expand((s) => rows(s['progresso'])).toList();
    final completed = lessons.where((l) => l['concluida'] == true).length;
    return Scaffold(
        appBar: AppBar(title: const Text('Progresso do discipulado'), actions: [
          IconButton(
              onPressed: busy ? null : load, icon: const Icon(Icons.refresh))
        ]),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: Column(children: [
                      if (busy) const LinearProgressIndicator(),
                      if (error != null)
                        Text(error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      if (manager && selected.isNotEmpty)
                        Wrap(children: [
                          TextButton(
                              onPressed: busy ? null : () => batch(false),
                              child: Text('Agendar (${selected.length})')),
                          FilledButton(
                              onPressed: busy ? null : () => batch(true),
                              child: const Text('Emitir PDF')),
                        ]),
                      Expanded(
                          child: ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: visible.length + 1,
                              itemBuilder: (_, i) {
                                if (i == 0) {
                                  return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        TextField(
                                            enabled: !busy,
                                            decoration: const InputDecoration(
                                                prefixIcon: Icon(Icons.search),
                                                hintText:
                                                    'Aluno, turma, cidade ou programa'),
                                            onChanged: (v) => setState(() {
                                                  search =
                                                      v.trim().toLowerCase();
                                                  selected.clear();
                                                })),
                                        const SizedBox(height: 12),
                                        Text(
                                            '${matches.length} matrículas · ${lessons.isEmpty ? 0 : (100 * completed / lessons.length).round()}% das lições concluídas',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold)),
                                        const SizedBox(height: 8),
                                        LinearProgressIndicator(
                                            value: lessons.isEmpty
                                                ? 0
                                                : completed / lessons.length,
                                            color: green),
                                        const SizedBox(height: 10),
                                        if (grouped.isNotEmpty)
                                          ExpansionTile(
                                              title: const Text(
                                                  'Progresso por turma'),
                                              tilePadding: EdgeInsets.zero,
                                              children: [
                                                for (final group
                                                    in grouped.values)
                                                  ClassProgress(group: group)
                                              ]),
                                        Wrap(spacing: 5, children: [
                                          for (final label in [
                                            'Todos',
                                            'Em andamento',
                                            'Aguardando validação',
                                            'Aguardando diplomação',
                                            'Diplomação agendada',
                                            'Diplomado'
                                          ])
                                            ChoiceChip(
                                                label: Text(label == 'Todos'
                                                    ? label
                                                    : '$label · ${matches.where((s) => stage(s) == label).length}'),
                                                selected: label == filter,
                                                onSelected: busy
                                                    ? null
                                                    : (_) => setState(() {
                                                          filter = label;
                                                          selected.clear();
                                                        }))
                                        ]),
                                        if (visible.isEmpty && !busy)
                                          const Text(
                                              'Nenhuma matrícula neste filtro.'),
                                      ]);
                                }
                                final s = visible[i - 1],
                                    id = s['id'].toString();
                                return Card(
                                    child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Row(children: [
                                                if (manager &&
                                                    s['status'] ==
                                                        'CONCLUIDO' &&
                                                    s['diplomado'] != true)
                                                  Checkbox(
                                                      value:
                                                          selected.contains(id),
                                                      onChanged: busy
                                                          ? null
                                                          : (v) => setState(() {
                                                                if (v == true) {
                                                                  selected
                                                                      .add(id);
                                                                } else {
                                                                  selected
                                                                      .remove(
                                                                          id);
                                                                }
                                                              })),
                                                Expanded(
                                                    child: Text(s['nome'],
                                                        style: const TextStyle(
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold)))
                                              ]),
                                              Text(
                                                  "${s['cidade']} · ${s['turma']} · ${s['programa']}"),
                                              CourseGrid(student: s),
                                            ])));
                              })),
                    ])))));
  }
}

class TaskReview extends StatefulWidget {
  const TaskReview({super.key, required this.request, required this.lesson});
  final UserRequest request;
  final RowData lesson;
  @override
  State<TaskReview> createState() => _TaskReviewState();
}

class _TaskReviewState extends State<TaskReview> {
  bool busy = false;
  String? error;
  RowData data = {};
  String get path => "/nivel4/aulas/${widget.lesson['id']}";
  @override
  void initState() {
    super.initState();
    update();
  }

  Future<void> update([RowData? student, bool? value]) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (student != null) {
        await widget.request('$path/tarefas', 'PUT',
            {'inscricao_id': student['inscricao_id'], 'validada': value});
      }
      final result = await widget.request('$path/presencas', 'GET', null);
      if (mounted) setState(() => data = result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('Validar tarefas'),
          content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(data['tarefa'] ?? ''),
                if (busy) const LinearProgressIndicator(),
                if (error != null) Text(error!),
                for (final s in rows(data['alunos']))
                  CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s['nome']),
                      subtitle: Text(s['presente'] != true
                          ? 'Presença pendente'
                          : s['entrega_resposta'] ??
                              'Sem entrega digital · confira a tarefa presencial'),
                      value: s['tarefa_concluida'] == true,
                      onChanged: busy || s['presente'] != true
                          ? null
                          : (v) => update(s, v))
              ]))),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Fechar'))
          ]);
}

class ClassProgress extends StatelessWidget {
  const ClassProgress({super.key, required this.group});
  final List<RowData> group;
  @override
  Widget build(BuildContext context) {
    final items = group.expand((s) => rows(s['progresso'])).toList();
    final done = items.where((l) => l['concluida'] == true).length;
    final ratio = items.isEmpty ? 0.0 : done / items.length;
    final lessons = <String, List<RowData>>{};
    for (final item in items) {
      lessons.putIfAbsent(item['id'].toString(), () => []).add(item);
    }
    return ExpansionTile(
      title: Text("${group.first['turma']} · ${group.first['cidade']}"),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text("${group.length} matrículas · ${(ratio * 100).round()}%"),
        LinearProgressIndicator(value: ratio, color: green),
      ]),
      children: [
        for (final lesson in lessons.values)
          ListTile(
              title: Text(lesson.first['titulo']),
              subtitle: LinearProgressIndicator(
                  color: green,
                  value: lesson.where((i) => i['concluida'] == true).length /
                      lesson.length),
              trailing: Text(
                  '${(100 * lesson.where((i) => i['concluida'] == true).length / lesson.length).round()}%'))
      ],
    );
  }
}
