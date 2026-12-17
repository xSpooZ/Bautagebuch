import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/einstellungen.dart';
import '../data/schlagworte.dart';
import '../sync/pc_abgleich_dienst.dart';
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
          if (PcAbgleichDienst.instanz != null) ...[
            const Divider(),
            const _Abschnitt('Abgleich mehrerer PCs und Foto-Ablage'),
            _OrdnerKachel(
              icon: Icons.cloud_sync_outlined,
              titel: 'Abgleichordner',
              erklaerung:
                  'Gemeinsamer Ordner, z. B. in Google Drive. Alle PCs mit demselben Ordner gleichen sich darüber ab.',
              wert: einstellungen.abgleichOrdner,
              setzen: einstellungen.abgleichOrdnerSetzen,
            ),
            _OrdnerKachel(
              icon: Icons.photo_library_outlined,
              titel: 'Foto-Export',
              erklaerung: 'Lesbare Kopie: je Plan ein Bild mit den Pins, ein Ordner je Pin mit seinen Fotos, dazu Pins.csv und Mängel.csv mit allen Texten.',
              wert: einstellungen.exportOrdner,
              setzen: einstellungen.exportOrdnerSetzen,
            ),
            _DienstKachel(PcAbgleichDienst.instanz!),
          ],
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

class _OrdnerKachel extends StatelessWidget {
  const _OrdnerKachel({
    required this.icon,
    required this.titel,
    required this.erklaerung,
    required this.wert,
    required this.setzen,
  });

  final IconData icon;
  final String titel;
  final String erklaerung;
  final ValueNotifier<String?> wert;
  final Future<void> Function(String?) setzen;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: wert,
    builder: (context, ordner, _) => ListTile(
      leading: Icon(icon),
      title: Text(titel),
      subtitle: Text(
        ordner == null ? '$erklaerung\nNicht eingerichtet: Tippen zum Auswählen.' : '$erklaerung\n$ordner',
      ),
      isThreeLine: true,
      onTap: () async {
        final uri = await FilePicker.pickDirectory(dialogTitle: '$titel wählen');
        if (uri != null) await setzen(uri.toFilePath(windows: Platform.isWindows));
      },
      trailing: ordner == null
          ? const Icon(Icons.folder_open)
          : IconButton(tooltip: 'Ausschalten', icon: const Icon(Icons.close), onPressed: () => setzen(null)),
    ),
  );
}

class _DienstKachel extends StatelessWidget {
  const _DienstKachel(this.dienst);

  final PcAbgleichDienst dienst;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DienstStatus>(
    valueListenable: dienst.status,
    builder: (context, s, _) {
      final zeit = s.zeit == null
          ? ''
          : 'Zuletzt ${s.zeit!.hour.toString().padLeft(2, '0')}:${s.zeit!.minute.toString().padLeft(2, '0')} Uhr\n';
      return ListTile(
        leading: s.laeuft
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(
                s.fehler ? Icons.error_outline : Icons.check_circle_outline,
                color: s.fehler ? Theme.of(context).colorScheme.error : null,
              ),
        title: Text(s.laeuft ? 'Läuft …' : 'Automatisch beim Start, alle 5 Minuten und beim Beenden'),
        subtitle: Text(s.laeuft ? s.text : '$zeit${s.text}'.trim()),
        trailing: FilledButton.tonal(
          onPressed: s.laeuft || !dienst.aktiv ? null : dienst.jetzt,
          child: const Text('Jetzt'),
        ),
      );
    },
  );
}
