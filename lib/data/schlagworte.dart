import 'dart:convert';
import 'dart:io';

/// Die vier Schlagwort-Kategorien eines Pins.
enum Kategorie {
  gewerk('Gewerk', 'gewerk'),
  bauteil('Bauteil', 'bauteil'),
  anlage('Anlage', 'anlage'),
  zustand('Zustand', 'zustand');

  const Kategorie(this.titel, this.spalte);

  final String titel;

  /// Spaltenname in der Tabelle `pins`.
  final String spalte;
}

/// Feste Farbpalette für Zustände (ARGB).
const zustandFarben = <int>[
  0xFF2E7D32, // grün
  0xFFF9A825, // gelb
  0xFFEF6C00, // orange
  0xFFC62828, // rot
  0xFF1565C0, // blau
  0xFF6A1B9A, // lila
  0xFF546E7A, // grau
  0xFF00838F, // türkis
];

/// Schlagwortlisten für alle Projekte. Liegen als `schlagworte.json` im Wurzelordner.
///
/// Pins speichern den gewählten Text, nicht einen Verweis. Umbenennen oder Löschen
/// in der Liste ändert also keine vorhandenen Pins.
class Schlagworte {
  Schlagworte(this._datei, this.listen, this.zustandFarbe);

  final File? _datei;

  /// Werte je Kategorie, in Anzeigereihenfolge.
  final Map<Kategorie, List<String>> listen;

  /// Farbe je Zustand (ARGB).
  final Map<String, int> zustandFarbe;

  static Schlagworte standard([File? datei]) => Schlagworte(
    datei,
    {
      Kategorie.gewerk: [
        'Rohbau',
        'Elektro',
        'Heizung',
        'Sanitär',
        'Lüftung',
        'Trockenbau',
        'Maler',
        'Fliesen',
        'Fenster/Türen',
        'Dach',
      ],
      Kategorie.bauteil: ['Wand', 'Decke', 'Boden', 'Fenster', 'Tür', 'Treppe', 'Dach', 'Fassade', 'Leitung'],
      Kategorie.anlage: ['Heizungsanlage', 'Trinkwasser', 'Abwasser', 'Lüftungsanlage', 'Elektroverteilung'],
      Kategorie.zustand: ['In Ordnung', 'Hinweis', 'Prüfen', 'Mangel', 'Erledigt'],
    },
    {
      'In Ordnung': zustandFarben[0],
      'Hinweis': zustandFarben[1],
      'Prüfen': zustandFarben[2],
      'Mangel': zustandFarben[3],
      'Erledigt': zustandFarben[4],
    },
  );

  static Future<Schlagworte> laden(String pfad) async {
    final datei = File(pfad);
    if (!await datei.exists()) {
      final s = standard(datei);
      await s.speichern();
      return s;
    }
    try {
      final json = jsonDecode(await datei.readAsString()) as Map<String, dynamic>;
      final listen = <Kategorie, List<String>>{
        for (final k in Kategorie.values) k: [...((json[k.spalte] as List?) ?? const []).cast<String>()],
      };
      final farben = <String, int>{
        for (final e in ((json['zustandFarben'] as Map?) ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      };
      return Schlagworte(datei, listen, farben);
    } catch (_) {
      // Beschädigte Datei: Standardlisten verwenden, Datei nicht überschreiben.
      final s = standard();
      return Schlagworte(datei, s.listen, s.zustandFarbe);
    }
  }

  Future<void> speichern() async {
    final datei = _datei;
    if (datei == null) return;
    final json = {for (final k in Kategorie.values) k.spalte: listen[k], 'zustandFarben': zustandFarbe};
    await datei.writeAsString(const JsonEncoder.withIndent('  ').convert(json));
  }

  List<String> werte(Kategorie k) => listen[k] ?? const [];

  /// Farbe eines Zustands, oder null wenn unbekannt / kein Zustand.
  int? farbe(String? zustand) => zustand == null ? null : zustandFarbe[zustand];

  Future<void> hinzufuegen(Kategorie k, String wert, {int? farbe}) async {
    final w = wert.trim();
    if (w.isEmpty) return;
    final liste = listen.putIfAbsent(k, () => []);
    if (!liste.contains(w)) liste.add(w);
    if (k == Kategorie.zustand) {
      zustandFarbe[w] = farbe ?? zustandFarbe[w] ?? zustandFarben[liste.length % zustandFarben.length];
    }
    await speichern();
  }

  Future<void> umbenennen(Kategorie k, String alt, String neu) async {
    final n = neu.trim();
    final liste = listen[k];
    if (liste == null || n.isEmpty) return;
    final i = liste.indexOf(alt);
    if (i < 0 || liste.contains(n)) return;
    liste[i] = n;
    if (k == Kategorie.zustand) {
      final f = zustandFarbe.remove(alt);
      if (f != null) zustandFarbe[n] = f;
    }
    await speichern();
  }

  Future<void> entfernen(Kategorie k, String wert) async {
    listen[k]?.remove(wert);
    if (k == Kategorie.zustand) zustandFarbe.remove(wert);
    await speichern();
  }

  Future<void> farbeSetzen(String zustand, int farbe) async {
    zustandFarbe[zustand] = farbe;
    await speichern();
  }

  /// Verschiebt den Eintrag an Position [alt] so, dass er danach an Position [neu] steht.
  Future<void> verschieben(Kategorie k, int alt, int neu) async {
    final liste = listen[k];
    if (liste == null) return;
    final w = liste.removeAt(alt);
    liste.insert(neu.clamp(0, liste.length), w);
    await speichern();
  }
}
