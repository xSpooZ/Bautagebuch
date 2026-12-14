import 'package:material_ui/material_ui.dart';

import '../data/schlagworte.dart';
import 'dialoge.dart';

/// Pflege der Schlagwortlisten (gelten für alle Projekte).
class SchlagworteSeite extends StatefulWidget {
  const SchlagworteSeite({super.key, required this.schlagworte});

  final Schlagworte schlagworte;

  @override
  State<SchlagworteSeite> createState() => _SchlagworteSeiteState();
}

class _SchlagworteSeiteState extends State<SchlagworteSeite> {
  Schlagworte get _s => widget.schlagworte;

  Future<void> _neu(Kategorie k) async {
    final werte = await texteAbfragen(
      context,
      titel: '${k.titel} hinzufügen',
      felder: const ['Name'],
      bestaetigen: 'Hinzufügen',
    );
    if (werte == null) return;
    await _s.hinzufuegen(k, werte[0]);
    setState(() {});
  }

  Future<void> _umbenennen(Kategorie k, String alt) async {
    final werte = await texteAbfragen(context, titel: 'Umbenennen', felder: const ['Name'], startwerte: [alt]);
    if (werte == null) return;
    await _s.umbenennen(k, alt, werte[0]);
    setState(() {});
  }

  Future<void> _entfernen(Kategorie k, String wert) async {
    final ok = await bestaetigen(
      context,
      titel: '„$wert“ entfernen?',
      text: 'Der Eintrag verschwindet aus der Auswahlliste. Pins, die ihn schon haben, behalten ihn.',
      ja: 'Entfernen',
    );
    if (!ok) return;
    await _s.entfernen(k, wert);
    setState(() {});
  }

  Future<void> _farbeWaehlen(String zustand) async {
    final farbe = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Farbe für „$zustand“'),
        contentPadding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final f in zustandFarben)
                InkWell(
                  onTap: () => Navigator.pop(context, f),
                  customBorder: const CircleBorder(),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: Color(f),
                    child: _s.farbe(zustand) == f ? const Icon(Icons.check, color: Colors.white) : null,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    if (farbe == null) return;
    await _s.farbeSetzen(zustand, farbe);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: Kategorie.values.length,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Schlagwortlisten'),
            bottom: TabBar(isScrollable: true, tabs: [for (final k in Kategorie.values) Tab(text: k.titel)]),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _neu(Kategorie.values[DefaultTabController.of(context).index]),
            icon: const Icon(Icons.add),
            label: const Text('Hinzufügen'),
          ),
          body: TabBarView(children: [for (final k in Kategorie.values) _liste(k)]),
        ),
      ),
    );
  }

  Widget _liste(Kategorie k) {
    final werte = _s.werte(k);
    return ReorderableListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: werte.length,
      onReorderItem: (alt, neu) async {
        await _s.verschieben(k, alt, neu);
        setState(() {});
      },
      header: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(
          k == Kategorie.zustand
              ? 'Die Farbe bestimmt, wie Pins mit diesem Zustand auf dem Plan aussehen. Farbpunkt antippen zum Ändern.'
              : 'Gilt für alle Projekte. Reihenfolge per Ziehen ändern.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      itemBuilder: (context, i) {
        final w = werte[i];
        return ListTile(
          key: ValueKey('$k/$w'),
          leading: k == Kategorie.zustand
              ? InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _farbeWaehlen(w),
                  child: CircleAvatar(radius: 14, backgroundColor: Color(_s.farbe(w) ?? 0xFF9E9E9E)),
                )
              : null,
          title: Text(w),
          trailing: PopupMenuButton<String>(
            onSelected: (a) => a == 'umbenennen' ? _umbenennen(k, w) : _entfernen(k, w),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'umbenennen', child: Text('Umbenennen')),
              PopupMenuItem(value: 'entfernen', child: Text('Entfernen')),
            ],
          ),
        );
      },
    );
  }
}
