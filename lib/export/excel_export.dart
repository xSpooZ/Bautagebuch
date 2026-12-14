import 'dart:typed_data';

import '../data/models.dart';
import '../data/projekt_store.dart';
import 'xlsx.dart';

/// Excel-Liste eines Projekts: Blatt „Pins“ mit allen Attributen, Blatt „Mängel“.
Future<Uint8List> excelExport(ProjektStore store) async {
  final pins = XlsxTabelle(
    'Pins',
    [
      'Plan', 'Pin', 'Gewerk', 'Bauteil', 'Anlage', 'Zustand', 'Blickrichtung (°)', 'Notiz', //
      'Fotos', 'Erstes Foto', 'Angelegt', 'Mängel offen', 'Mängel gesamt', 'Position X (%)', 'Position Y (%)',
    ],
    breiten: {0: 22, 1: 6, 2: 16, 3: 16, 4: 16, 5: 14, 6: 10, 7: 48, 8: 7, 9: 16, 10: 16, 11: 8, 12: 8, 13: 9, 14: 9},
    umbrechen: {7},
  );
  final maengel = XlsxTabelle(
    'Mängel',
    [
      'Plan',
      'Pin',
      'Gewerk',
      'Zustand',
      'Titel',
      'Beschreibung',
      'Zuständig',
      'Frist',
      'Status',
      'Erledigt am',
      'Angelegt',
    ],
    breiten: {0: 22, 1: 6, 2: 16, 3: 14, 4: 30, 5: 44, 6: 20, 7: 12, 8: 11, 9: 12, 10: 16},
    umbrechen: {4, 5},
  );

  for (final plan in [...await store.geschosse(), ProjektStore.ohnePlan]) {
    final infos = await store.pinInfos(plan.id);
    for (final pin in await store.pins(plan.id)) {
      final liste = await store.maengel(pin.id);
      final info = infos[pin.id];
      pins.zeile([
        plan.name,
        pin.nummer,
        pin.gewerk,
        pin.bauteil,
        pin.anlage,
        pin.zustand,
        pin.richtung?.round(),
        pin.notiz.isEmpty ? null : pin.notiz,
        info?.fotoAnzahl ?? 0,
        info?.erstesFoto == null ? null : XlsxDatumZeit(info!.erstesFoto!),
        XlsxDatumZeit(pin.erstelltAm),
        liste.where((m) => !m.erledigt).length,
        liste.length,
        if (plan.id == ProjektStore.ohnePlanId) ...[
          null,
          null,
        ] else ...[
          (pin.x * 1000).round() / 10,
          (pin.y * 1000).round() / 10,
        ],
      ]);
      for (final m in liste) {
        maengel.zeile([
          plan.name,
          pin.nummer,
          pin.gewerk,
          pin.zustand,
          m.titel,
          m.beschreibung.isEmpty ? null : m.beschreibung,
          m.zustaendig.isEmpty ? null : m.zustaendig,
          m.frist,
          _status(m),
          m.erledigtAm,
          XlsxDatumZeit(m.erstelltAm),
        ]);
      }
    }
  }
  return xlsxSchreiben([pins, maengel]);
}

String _status(Mangel m) => m.erledigt ? 'erledigt' : (m.ueberfaellig ? 'überfällig' : 'offen');
