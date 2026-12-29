import 'package:flutter/material.dart';

class LessonSummary extends StatelessWidget {
  const LessonSummary(
      {super.key,
      required this.lesson,
      required this.number,
      required this.expanded,
      required this.toggle,
      required this.menu,
      required this.details});
  final Map<String, dynamic> lesson;
  final int number;
  final bool expanded;
  final VoidCallback toggle;
  final Widget menu;
  final WidgetBuilder details;

  @override
  Widget build(BuildContext context) {
    const purple = Color(0xff6542a6), navy = Color(0xff142b50);
    final done = lesson['professora_confirmou'] == true;
    final ink = done ? const Color(0xff12623e) : const Color(0xff874500);
    final day = DateTime.tryParse('${lesson['data_aula']}');
    String two(int n) => n.toString().padLeft(2, '0');
    final date = day == null
        ? 'Sem data'
        : '${two(day.day)}/${two(day.month)}/${day.year}';
    final start = lesson['hora_inicio']?.toString() ?? '';
    final end = lesson['hora_fim']?.toString() ?? '';
    final time = start.length < 5
        ? ''
        : ' · ${start.substring(0, 5)}${end.length < 5 ? '' : '–${end.substring(0, 5)}'}';
    final mode = switch (lesson['tipo_aula']) {
      'HIBRIDA' => 'Híbrida',
      'ONLINE' => 'Online',
      _ => 'Presencial'
    };
    final count = lesson['presentes'] ?? 0;
    return Card(
        color: Colors.white,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side:
                BorderSide(color: expanded ? purple : const Color(0xffdfe3ee))),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
              expanded: expanded,
              button: true,
              child: InkWell(
                  onTap: toggle,
                  child: Padding(
                      padding:
                          const EdgeInsets.only(left: 12, top: 10, bottom: 10),
                      child: Row(children: [
                        Column(children: [
                          Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                  color: const Color(0xfff0ebfb),
                                  borderRadius: BorderRadius.circular(10)),
                              child: Text(two(number),
                                  semanticsLabel: 'Aula $number',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: purple,
                                      fontSize: 15))),
                          const SizedBox(height: 4),
                          Icon(expanded ? Icons.expand_less : Icons.expand_more,
                              size: 20, color: purple),
                        ]),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(lesson['licao_titulo']?.toString() ?? 'Aula',
                                  maxLines: expanded ? null : 2,
                                  overflow:
                                      expanded ? null : TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                      color: navy,
                                      height: 1.2)),
                              const SizedBox(height: 4),
                              Text('$date$time',
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xff475569))),
                              const SizedBox(height: 5),
                              DecoratedBox(
                                  decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      color: done
                                          ? const Color(0xffe4f6ee)
                                          : const Color(0xfffff2d9)),
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 3),
                                      child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                                done
                                                    ? Icons.check_circle_outline
                                                    : Icons.schedule,
                                                size: 14,
                                                color: ink),
                                            const SizedBox(width: 4),
                                            Flexible(
                                                child: Text(
                                                    done
                                                        ? 'Chamada realizada'
                                                        : 'Chamada pendente',
                                                    style: TextStyle(
                                                        color: ink,
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w600))),
                                          ]))),
                            ])),
                        menu,
                      ])))),
          if (expanded) ...[
            const Divider(height: 1),
            Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Text(
                    '$mode · $count ${count.toString() == '1' ? 'presente' : 'presentes'}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, color: navy))),
            details(context),
          ],
        ]));
  }
}
