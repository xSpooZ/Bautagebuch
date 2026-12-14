import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/plan_filter.dart';
import '../data/schlagworte.dart';
import 'format.dart';

/// Unterer Bereich zum Einstellen des Filters. Ändert [filter] direkt.
Future<void> zeigeFilter(
  BuildContext context, {
  required PlanFilter filter,
  required List<Pin> pins,
  required Map<String, PinInfo> infos,
  required Schlagworte schlagworte,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final theme = Theme.of(context);
        final sichtbar = pins.where((p) => filter.passt(p, infos[p.id])).length;

        List<Widget> kategorie(Kategorie k) {
          // Nur Werte anbieten, die auf diesem Plan vorkommen (in Listenreihenfolge).
          final vorhanden = <String>{for (final p in pins) ?p.schlagwort(k)};
          final ohne = pins.any((p) => p.schlagwort(k) == null);
          if (vorhanden.isEmpty) return const [];
          final liste = schlagworte.werte(k);
          final werte = vorhanden.toList()
            ..sort((a, b) {
              final ia = liste.indexOf(a), ib = liste.indexOf(b);
              final c = (ia < 0 ? 999 : ia).compareTo(ib < 0 ? 999 : ib);
              return c != 0 ? c : a.compareTo(b);
            });
          final auswahl = filter.werte[k]!;
          Widget chip(String wert, String text) => FilterChip(
            label: Text(text),
            avatar: k == Kategorie.zustand && wert != PlanFilter.ohne
                ? CircleAvatar(backgroundColor: Color(schlagworte.farbe(wert) ?? 0xFF9E9E9E))
                : null,
            selected: auswahl.contains(wert),
            onSelected: (an) => setState(() => an ? auswahl.add(wert) : auswahl.remove(wert)),
          );
          return [
            const SizedBox(height: 12),
            Text(k.titel, style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [for (final w in werte) chip(w, w), if (ohne) chip(PlanFilter.ohne, 'ohne ${k.titel}')],
            ),
          ];
        }

        Future<void> datumWaehlen() async {
          final jetzt = DateTime.now();
          final bereich = await showDateRangePicker(
            context: context,
            firstDate: DateTime(2000),
            lastDate: DateTime(jetzt.year + 1),
            initialDateRange: filter.von != null && filter.bis != null
                ? DateTimeRange(start: filter.von!, end: filter.bis!)
                : null,
            helpText: 'Zeitraum der Aufnahmen',
          );
          if (bereich != null) {
            setState(() {
              filter.von = bereich.start;
              filter.bis = bereich.end;
            });
          }
        }

        final kategorien = [for (final k in Kategorie.values) ...kategorie(k)];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Filter · $sichtbar von ${pins.length} Pins', style: theme.textTheme.titleMedium),
                    ),
                    TextButton(onPressed: () => setState(filter.zuruecksetzen), child: const Text('Zurücksetzen')),
                  ],
                ),
                if (kategorien.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Noch keine Schlagworte an den Pins dieses Plans. Vergib sie in der Pin-Ansicht.'),
                  ),
                ...kategorien,
                const SizedBox(height: 12),
                Text('Zeitraum (ältestes Foto des Pins)', style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: datumWaehlen,
                      icon: const Icon(Icons.date_range),
                      label: Text(
                        filter.von == null ? 'Zeitraum wählen' : '${datum(filter.von!)} – ${datum(filter.bis!)}',
                      ),
                    ),
                    if (filter.von != null)
                      TextButton(
                        onPressed: () => setState(() {
                          filter.von = null;
                          filter.bis = null;
                        }),
                        child: const Text('Zeitraum entfernen'),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
              ],
            ),
          ),
        );
      },
    ),
  );
}
