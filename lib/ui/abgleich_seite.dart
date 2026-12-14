import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/ablage.dart';
import '../sync/abgleich_client.dart';
import '../sync/abgleich_server.dart';
import '../sync/kopplung.dart';
import 'dialoge.dart';

/// PC: zeigt den QR-Code zum Koppeln. Handy: koppeln und abgleichen.
class AbgleichSeite extends StatelessWidget {
  const AbgleichSeite({super.key, required this.ablage, this.server, this.kopplung});

  final Ablage ablage;

  /// Nur am PC gesetzt.
  final AbgleichServer? server;
  final PcKopplung? kopplung;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Abgleich Handy ↔ PC')),
      body: Platform.isAndroid ? _HandyAbgleich(ablage: ablage) : _PcAnzeige(server: server, kopplung: kopplung),
    );
  }
}

class _PcAnzeige extends StatelessWidget {
  const _PcAnzeige({required this.server, required this.kopplung});

  final AbgleichServer? server;
  final PcKopplung? kopplung;

  @override
  Widget build(BuildContext context) {
    final s = server;
    final k = kopplung;
    if (s == null || k == null || !s.laeuft) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Der Abgleich konnte nicht gestartet werden.\n${s?.fehler ?? ''}\n\n'
            'Läuft Bautagebuch vielleicht schon ein zweites Mal? Dann bitte alle Fenster schließen und neu starten.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return FutureBuilder<List<String>>(
      future: PcKopplung.adressen(),
      builder: (context, snap) {
        final adressen = snap.data;
        if (adressen == null) return const Center(child: CircularProgressIndicator());
        final theme = Theme.of(context);
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('So koppelst du dein Handy', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              '1. Handy und PC ins selbe WLAN.\n'
              '2. Auf dem Handy: Bautagebuch → Abgleich-Symbol oben → „QR-Code scannen“.\n'
              '3. Diesen Code scannen. Danach reicht auf dem Handy ein Tipp auf „Jetzt abgleichen“, '
              'solange dieses Programm hier geöffnet ist.',
            ),
            const SizedBox(height: 24),
            if (adressen.isEmpty)
              const Text('Kein Netzwerk gefunden. Ist der PC mit dem WLAN oder per Kabel mit dem Router verbunden?')
            else
              Center(
                child: Container(
                  color: Colors.white,
                  child: QrImageView(data: k.qrInhalt(adressen), size: 260),
                ),
              ),
            const SizedBox(height: 24),
            Text('Ohne Kamera: von Hand eingeben', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText('Adresse: ${adressen.isEmpty ? '–' : adressen.join('  oder  ')}'),
            SelectableText('Code: ${codeAnzeigen(k.code)}', style: theme.textTheme.titleLarge),
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Hinweis: Beim ersten Start fragt die Windows-Firewall, ob Bautagebuch im Netzwerk erreichbar sein darf. '
                  'Bitte „Private Netzwerke“ erlauben. Sonst findet das Handy den PC nicht.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HandyAbgleich extends StatefulWidget {
  const _HandyAbgleich({required this.ablage});

  final Ablage ablage;

  @override
  State<_HandyAbgleich> createState() => _HandyAbgleichState();
}

class _HandyAbgleichState extends State<_HandyAbgleich> {
  Partner? _partner;
  bool _geladen = false;
  bool _laeuft = false;
  String? _status;
  String? _ergebnis;
  bool _fehler = false;

  @override
  void initState() {
    super.initState();
    Partner.laden(widget.ablage.wurzel).then((p) {
      if (mounted) {
        setState(() {
          _partner = p;
          _geladen = true;
        });
      }
    });
  }

  Future<void> _gekoppelt(Partner p) async {
    await p.speichern(widget.ablage.wurzel);
    setState(() {
      _partner = p;
      _ergebnis = null;
    });
    await _abgleichen();
  }

  Future<void> _scannen() async {
    final p = await Navigator.push<Partner>(context, MaterialPageRoute(builder: (_) => const _ScannerSeite()));
    if (p != null) await _gekoppelt(p);
  }

  Future<void> _vonHand() async {
    final werte = await texteAbfragen(
      context,
      titel: 'Mit PC koppeln',
      felder: const ['Adresse (z. B. 192.168.178.20)', 'Code (z. B. ABCD-EFGH)'],
      bestaetigen: 'Koppeln',
    );
    if (werte == null || !mounted) return;
    final p = Partner.ausEingabe(werte[0], werte[1]);
    if (p == null) {
      meldung(context, 'Adresse oder Code ungültig. Bitte genau wie am PC angezeigt eingeben.');
      return;
    }
    await _gekoppelt(p);
  }

  Future<void> _entkoppeln() async {
    final ok = await bestaetigen(
      context,
      titel: 'Kopplung entfernen?',
      text: 'Deine Daten bleiben auf dem Handy. Zum nächsten Abgleich musst du neu koppeln.',
      ja: 'Entfernen',
    );
    if (!ok) return;
    await Partner.entfernen(widget.ablage.wurzel);
    setState(() => _partner = null);
  }

  Future<void> _abgleichen() async {
    final p = _partner;
    if (p == null || _laeuft) return;
    setState(() {
      _laeuft = true;
      _ergebnis = null;
      _fehler = false;
      _status = 'Starte …';
    });
    final client = AbgleichClient(widget.ablage, p);
    try {
      final bericht = await client.abgleichen(
        fortschritt: (t) {
          if (mounted) setState(() => _status = t);
        },
      );
      _ergebnis = 'Abgleich fertig. ${bericht.text}';
    } on AbgleichFehler catch (e) {
      _ergebnis = e.meldung;
      _fehler = true;
    } catch (e) {
      _ergebnis = 'Abgleich abgebrochen: $e\nEinfach noch einmal versuchen, bereits Übertragenes bleibt erhalten.';
      _fehler = true;
    } finally {
      client.schliessen();
      if (mounted) setState(() => _laeuft = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_geladen) return const Center(child: CircularProgressIndicator());
    final theme = Theme.of(context);
    final p = _partner;
    if (p == null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Mit dem PC koppeln', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Öffne Bautagebuch auf dem PC und klicke dort oben auf das Abgleich-Symbol. '
            'Dann den angezeigten QR-Code scannen. Handy und PC müssen im selben WLAN sein.',
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _scannen,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('QR-Code scannen'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _vonHand, child: const Text('Adresse und Code von Hand eingeben')),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('Gekoppelt mit PC', style: theme.textTheme.titleLarge),
        Text(p.adressen.join(', '), style: theme.textTheme.bodySmall),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _laeuft ? null : _abgleichen,
          icon: const Icon(Icons.sync),
          label: const Padding(padding: EdgeInsets.all(12), child: Text('Jetzt abgleichen')),
        ),
        const SizedBox(height: 16),
        if (_laeuft) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(_status ?? ''),
          const SizedBox(height: 4),
          Text('Bitte die App geöffnet lassen, bis der Abgleich fertig ist.', style: theme.textTheme.bodySmall),
        ],
        if (_ergebnis != null)
          Card(
            color: _fehler ? theme.colorScheme.errorContainer : theme.colorScheme.secondaryContainer,
            child: Padding(padding: const EdgeInsets.all(16), child: Text(_ergebnis!)),
          ),
        const SizedBox(height: 32),
        Text(
          'Was abgeglichen wird: alle Projekte, Pläne, Pins, Fotos und die Schlagwortlisten, in beide Richtungen. '
          'Wurde dasselbe auf beiden Geräten geändert, gilt die jüngere Änderung.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            TextButton(onPressed: _laeuft ? null : _scannen, child: const Text('Neu koppeln')),
            TextButton(onPressed: _laeuft ? null : _entkoppeln, child: const Text('Kopplung entfernen')),
          ],
        ),
      ],
    );
  }
}

class _ScannerSeite extends StatefulWidget {
  const _ScannerSeite();

  @override
  State<_ScannerSeite> createState() => _ScannerSeiteState();
}

class _ScannerSeiteState extends State<_ScannerSeite> {
  bool _fertig = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QR-Code am PC scannen')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_fertig) return;
          for (final b in capture.barcodes) {
            final p = Partner.ausQr(b.rawValue ?? '');
            if (p != null) {
              _fertig = true;
              Navigator.pop(context, p);
              return;
            }
          }
        },
      ),
    );
  }
}
