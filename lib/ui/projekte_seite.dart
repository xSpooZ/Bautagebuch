import 'package:material_ui/material_ui.dart';

import '../data/ablage.dart';
import '../data/models.dart';
import '../update/update_dialog.dart';
import '../sync/abgleich_server.dart';
import '../sync/kopplung.dart';
import 'abgleich_seite.dart';
import 'dialoge.dart';
import 'projekt_seite.dart';
import 'schlagworte_seite.dart';

class ProjekteSeite extends StatefulWidget {
  const ProjekteSeite({super.key, required this.ablage, this.server, this.kopplung});

  final Ablage ablage;
  final AbgleichServer? server;
  final PcKopplung? kopplung;

  @override
  State<ProjekteSeite> createState() => _ProjekteSeiteState();
}

class _ProjekteSeiteState extends State<ProjekteSeite> {
  late Future<List<ProjektInfo>> _projekte;

  @override
  void initState() {
    super.initState();
    _laden();
    widget.ablage.aenderungen.addListener(_laden);
    // Beim Start still nach Updates suchen.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await letztesUpdatePruefen(context);
      if (mounted) nachUpdateSuchen(context, still: true);
    });
  }

  @override
  void dispose() {
    widget.ablage.aenderungen.removeListener(_laden);
    super.dispose();
  }

  void _laden() {
    if (!mounted) return;
    setState(() => _projekte = widget.ablage.projekte());
  }

  Future<void> _neu() async {
    final werte = await texteAbfragen(
      context,
      titel: 'Neues Projekt',
      felder: const ['Name der Baustelle', 'Adresse (optional)'],
      bestaetigen: 'Anlegen',
    );
    if (werte == null) return;
    final projekt = await widget.ablage.projektAnlegen(name: werte[0], adresse: werte[1]);
    _laden();
    if (mounted) await _oeffnen(projekt);
  }

  Future<void> _oeffnen(ProjektInfo projekt) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProjektSeite(ablage: widget.ablage, projekt: projekt),
      ),
    );
    _laden();
  }

  Future<void> _bearbeiten(ProjektInfo projekt) async {
    final werte = await texteAbfragen(
      context,
      titel: 'Projekt bearbeiten',
      felder: const ['Name der Baustelle', 'Adresse (optional)'],
      startwerte: [projekt.name, projekt.adresse],
    );
    if (werte == null) return;
    final store = await widget.ablage.oeffnen(projekt);
    await store.umbenennen(name: werte[0], adresse: werte[1]);
    await store.schliessen();
    _laden();
  }

  Future<void> _loeschen(ProjektInfo projekt) async {
    final ok = await bestaetigen(
      context,
      titel: 'Projekt löschen?',
      text: '„${projekt.name}“ wird aus der Liste entfernt. Die Dateien bleiben im Projektordner erhalten.',
    );
    if (!ok) return;
    final store = await widget.ablage.oeffnen(projekt);
    await store.loeschen();
    await store.schliessen();
    _laden();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bautagebuch – Projekte'),
        actions: [
          IconButton(
            tooltip: 'Abgleich Handy ↔ PC',
            icon: const Icon(Icons.sync),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AbgleichSeite(ablage: widget.ablage, server: widget.server, kopplung: widget.kopplung),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Schlagwortlisten',
            icon: const Icon(Icons.sell_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => SchlagworteSeite(schlagworte: widget.ablage.schlagworte)),
            ),
          ),
          IconButton(
            tooltip: 'Nach Updates suchen',
            icon: const Icon(Icons.system_update),
            onPressed: () => nachUpdateSuchen(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _neu,
        icon: const Icon(Icons.add),
        label: const Text('Neues Projekt'),
      ),
      body: FutureBuilder<List<ProjektInfo>>(
        future: _projekte,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Fehler beim Laden: ${snapshot.error}'));
          }
          final projekte = snapshot.data;
          if (projekte == null) return const Center(child: CircularProgressIndicator());
          if (projekte.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Noch keine Projekte.\nLege mit „Neues Projekt“ deine erste Baustelle an.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: projekte.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final projekt = projekte[i];
              return ListTile(
                leading: const Icon(Icons.home_work_outlined),
                title: Text(projekt.name),
                subtitle: projekt.adresse.isEmpty ? null : Text(projekt.adresse),
                onTap: () => _oeffnen(projekt),
                trailing: PopupMenuButton<String>(
                  onSelected: (aktion) => aktion == 'bearbeiten' ? _bearbeiten(projekt) : _loeschen(projekt),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'bearbeiten', child: Text('Bearbeiten')),
                    PopupMenuItem(value: 'loeschen', child: Text('Löschen')),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
