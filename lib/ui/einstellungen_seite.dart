import 'package:material_ui/material_ui.dart';

import '../data/einstellungen.dart';
import '../data/schlagworte.dart';
import '../update/update_dialog.dart';
import '../update/update_pruefer.dart';
import 'schlagworte_seite.dart';

/// Einstellungen, nach Abschnitten gegliedert. Neue Abschnitte kommen einfach dazu.
class EinstellungenSeite extends StatelessWidget {
  const EinstellungenSeite({super.key, required this.einstellungen, required this.schlagworte});

  final Einstellungen einstellungen;
  final Schlagworte schlagworte;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
        children: [
          const _Abschnitt('Design'),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: einstellungen.design,
            builder: (context, modus, _) => RadioGroup<ThemeMode>(
              groupValue: modus,
              onChanged: (m) {
                if (m != null) einstellungen.designSetzen(m);
              },
              child: const Column(
                children: [
                  RadioListTile(
                    value: ThemeMode.light,
                    title: Text('Hell'),
                    secondary: Icon(Icons.light_mode_outlined),
                  ),
                  RadioListTile(
                    value: ThemeMode.dark,
                    title: Text('Dunkel'),
                    secondary: Icon(Icons.dark_mode_outlined),
                  ),
                  RadioListTile(
                    value: ThemeMode.system,
                    title: Text('Wie das System'),
                    subtitle: Text('Folgt der Einstellung von Windows bzw. Android'),
                    secondary: Icon(Icons.brightness_auto_outlined),
                  ),
                ],
              ),
            ),
          ),
          const Divider(),
          const _Abschnitt('Schlagworte'),
          ListTile(
            leading: const Icon(Icons.sell_outlined),
            title: const Text('Schlagwortlisten bearbeiten'),
            subtitle: const Text('Gewerke, Bauteile, Anlagen, Zustände'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => SchlagworteSeite(schlagworte: schlagworte)),
            ),
          ),
          const Divider(),
          const _Abschnitt('Programm'),
          FutureBuilder<int>(
            future: UpdatePruefer.eigeneBuildNummer(),
            builder: (context, snap) => ListTile(
              leading: const Icon(Icons.system_update),
              title: const Text('Nach Updates suchen'),
              subtitle: Text(snap.hasData ? 'Installiert: Build ${snap.data}' : ''),
              onTap: () => nachUpdateSuchen(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _Abschnitt extends StatelessWidget {
  const _Abschnitt(this.titel);

  final String titel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      titel,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
