import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models.dart';
import '../data/projekt_store.dart';
import '../data/schlagworte.dart';

/// Verkleinert ein Bild auf höchstens [maxKante] Pixel und liefert JPEG-Bytes.
typedef BildVerkleinern = Future<Uint8List> Function(String pfad, int maxKante);

/// Einstellungen für einen Bericht.
class BerichtOptionen {
  const BerichtOptionen({required this.planIds, this.pinsOhneFotos = true, this.titel = 'Fotodokumentation'});

  /// Pläne in dieser Reihenfolge.
  final List<String> planIds;

  /// Pins ohne Fotos aufnehmen?
  final bool pinsOhneFotos;

  final String titel;
}

/// Erzeugt den PDF-Bericht eines Projekts:
/// Deckblatt, dann je Plan eine Seite mit nummerierten Pins und danach je Pin
/// Schlagworte, Blickrichtung, Notiz und Fotos.
class PdfBericht {
  PdfBericht({
    required this.store,
    required this.schlagworte,
    required this.verkleinern,
    required this.schriftNormal,
    required this.schriftFett,
  });

  final ProjektStore store;
  final Schlagworte schlagworte;
  final BildVerkleinern verkleinern;
  final Uint8List schriftNormal;
  final Uint8List schriftFett;

  static const _gruen = PdfColor.fromInt(0xFF2E6B4F);
  static const _grau = PdfColor.fromInt(0xFF666666);

  Future<Uint8List> erzeugen(BerichtOptionen o, {void Function(String)? fortschritt}) async {
    final theme = pw.ThemeData.withFont(
      base: pw.Font.ttf(schriftNormal.buffer.asByteData()),
      bold: pw.Font.ttf(schriftFett.buffer.asByteData()),
    );
    final info = await store.info();
    final alle = {for (final g in await store.geschosse()) g.id: g, ProjektStore.ohnePlanId: ProjektStore.ohnePlan};
    final plaene = [
      for (final id in o.planIds)
        if (alle[id] != null) alle[id]!,
    ];
    final jetzt = DateTime.now();

    final doc = pw.Document(title: '${o.titel} – ${info.name}', author: 'Bautagebuch', creator: 'Bautagebuch');
    final seite = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 40, 40, 36),
      theme: theme,
    );

    // Daten einsammeln.
    final abschnitte = <_PlanAbschnitt>[];
    var fotoGesamt = 0;
    for (final plan in plaene) {
      final pins = await store.pins(plan.id);
      final eintraege = <_PinEintrag>[];
      for (final pin in pins) {
        final fotos = await store.fotos(pin.id);
        if (fotos.isEmpty && !o.pinsOhneFotos) continue;
        eintraege.add(_PinEintrag(pin, fotos, await store.maengel(pin.id)));
        fotoGesamt += fotos.length;
      }
      abschnitte.add(_PlanAbschnitt(plan, eintraege));
    }

    // Deckblatt.
    doc.addPage(
      pw.Page(
        pageTheme: seite,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(height: 120),
            pw.Text(o.titel, style: pw.TextStyle(fontSize: 14, color: _gruen)),
            pw.SizedBox(height: 8),
            pw.Text(info.name, style: pw.TextStyle(fontSize: 30, fontWeight: pw.FontWeight.bold)),
            if (info.adresse.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text(info.adresse, style: const pw.TextStyle(fontSize: 14)),
            ],
            pw.SizedBox(height: 40),
            _tabelle([
              ('Stand', _datum(jetzt)),
              ('Pläne', '${abschnitte.length}'),
              ('Pins', '${abschnitte.fold<int>(0, (s, a) => s + a.pins.length)}'),
              ('Fotos', '$fotoGesamt'),
            ]),
            pw.SizedBox(height: 30),
            pw.Text('Inhalt', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            for (final a in abschnitte)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Text('${a.plan.name}: ${a.pins.length} Pins'),
              ),
          ],
        ),
      ),
    );

    var fotoNr = 0;
    for (final a in abschnitte) {
      fortschritt?.call('Plan „${a.plan.name}“ …');
      // Planseite (nicht für „Ohne Plan“).
      final ohne = a.plan.id == ProjektStore.ohnePlanId;
      pw.Widget? planBild;
      var quer = false;
      if (a.plan.planDatei != null && File(store.planPfad(a.plan)).existsSync()) {
        final bild = pw.MemoryImage(await verkleinern(store.planPfad(a.plan), 2400));
        quer = (bild.width ?? 1) > (bild.height ?? 1);
        planBild = _planMitPins(a.plan, bild, a.pins.map((e) => e.pin).toList());
      }
      if (!ohne) {
        doc.addPage(
          pw.Page(
            pageTheme: quer ? seite.copyWith(pageFormat: PdfPageFormat.a4.landscape) : seite,
            build: (_) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _kopf(info.name, a.plan.name),
                pw.SizedBox(height: 10),
                pw.Expanded(
                  child: planBild == null
                      ? pw.Center(
                          child: pw.Text('Kein Planbild', style: const pw.TextStyle(color: _grau)),
                        )
                      : pw.Center(child: planBild),
                ),
              ],
            ),
          ),
        );
      }

      // Pins.
      final inhalt = <pw.Widget>[];
      for (final e in a.pins) {
        final bilder = <pw.Widget>[];
        for (final f in e.fotos) {
          fortschritt?.call('Foto ${++fotoNr} von $fotoGesamt …');
          final pfad = store.fotoPfad(f);
          if (!File(pfad).existsSync()) continue;
          final bytes = await verkleinern(pfad, 1400);
          bilder.add(
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Container(
                  height: 180,
                  alignment: pw.Alignment.center,
                  child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
                ),
                pw.SizedBox(height: 2),
                pw.Text(_datumZeit(f.aufgenommenAm), style: const pw.TextStyle(fontSize: 8, color: _grau)),
              ],
            ),
          );
        }
        inhalt.addAll(_pinBlock(e.pin, a.plan.name, bilder, e.maengel));
      }
      if (inhalt.isNotEmpty) {
        doc.addPage(
          pw.MultiPage(
            pageTheme: seite,
            header: (_) =>
                pw.Padding(padding: const pw.EdgeInsets.only(bottom: 10), child: _kopf(info.name, a.plan.name)),
            footer: (c) => pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text('Seite ${c.pageNumber}', style: const pw.TextStyle(fontSize: 8, color: _grau)),
            ),
            build: (_) => inhalt,
          ),
        );
      }
    }
    fortschritt?.call('PDF wird geschrieben …');
    return doc.save();
  }

  pw.Widget _kopf(String projekt, String plan) => pw.Container(
    padding: const pw.EdgeInsets.only(bottom: 4),
    decoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: _gruen, width: 1)),
    ),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(projekt, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ),
        pw.Text(plan, style: const pw.TextStyle(color: _grau)),
      ],
    ),
  );

  PdfColor _farbe(Pin pin) {
    final f = schlagworte.farbe(pin.zustand);
    return f == null ? _gruen : PdfColor.fromInt(f);
  }

  /// Plan als Bild mit eingezeichneten Pins (Kreis, Nummer, Blickrichtung).
  pw.Widget _planMitPins(Geschoss plan, pw.MemoryImage bild, List<Pin> pins) {
    final b = (bild.width ?? plan.planBreite ?? 1).toDouble();
    final h = (bild.height ?? plan.planHoehe ?? 1).toDouble();
    return pw.AspectRatio(
      aspectRatio: b / h,
      child: pw.LayoutBuilder(
        builder: (context, c) {
          final w = c!.maxWidth;
          final hh = c.maxHeight;
          const r = 7.0;
          return pw.Stack(
            children: [
              pw.Positioned.fill(child: pw.Image(bild, fit: pw.BoxFit.fill)),
              pw.Positioned.fill(
                child: pw.CustomPaint(
                  painter: (canvas, size) {
                    for (final pin in pins) {
                      final richtung = pin.richtung;
                      if (richtung == null) continue;
                      final cx = pin.x * size.x;
                      final cy = size.y - pin.y * size.y;
                      // 0° = oben, im Uhrzeigersinn. PDF-y zeigt nach oben.
                      const laenge = r * 3.2;
                      canvas
                        ..setFillColor(_farbe(pin).flatten(background: PdfColors.white))
                        ..setGraphicState(const PdfGraphicState(opacity: 0.45))
                        ..moveTo(cx, cy);
                      for (var g = -30.0; g <= 30.0; g += 10) {
                        final rad = (richtung + g) * math.pi / 180;
                        canvas.lineTo(cx + laenge * math.sin(rad), cy + laenge * math.cos(rad));
                      }
                      canvas
                        ..closePath()
                        ..fillPath()
                        ..setGraphicState(const PdfGraphicState(opacity: 1));
                    }
                  },
                ),
              ),
              for (final pin in pins)
                pw.Positioned(
                  left: pin.x * w - r,
                  top: pin.y * hh - r,
                  child: pw.Container(
                    width: r * 2,
                    height: r * 2,
                    alignment: pw.Alignment.center,
                    decoration: pw.BoxDecoration(
                      color: _farbe(pin),
                      shape: pw.BoxShape.circle,
                      border: pw.Border.all(color: PdfColors.white, width: 1),
                    ),
                    child: pw.Text(
                      '${pin.nummer}',
                      style: pw.TextStyle(fontSize: 6.5, color: PdfColors.white, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Nicht teilbarer Block (eine Zeile mit voller Breite wird nie über Seiten getrennt).
  static pw.Widget _block(pw.Widget kind) => pw.Row(children: [pw.Expanded(child: kind)]);

  static pw.Widget _fotoZeile(List<pw.Widget> zwei) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 8),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: zwei[0]),
        pw.SizedBox(width: 12),
        pw.Expanded(child: zwei.length > 1 ? zwei[1] : pw.SizedBox()),
      ],
    ),
  );

  /// Ein Pin: Kopf, Angaben und Notiz bleiben mit der ersten Fotoreihe zusammen;
  /// weitere Fotoreihen dürfen auf die nächste Seite rutschen.
  List<pw.Widget> _pinBlock(Pin pin, String plan, List<pw.Widget> bilder, List<Mangel> maengel) {
    final zeilen = <(String, String)>[
      for (final k in Kategorie.values)
        if ((pin.schlagwort(k) ?? '').isNotEmpty) (k.titel, pin.schlagwort(k)!),
      if (pin.richtung != null) ('Blickrichtung', richtungText(pin.richtung!)),
      ('Angelegt', _datumZeit(pin.erstelltAm)),
    ];
    final reihen = [for (var i = 0; i < bilder.length; i += 2) bilder.sublist(i, math.min(i + 2, bilder.length))];
    return [
      _block(
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              children: [
                pw.Container(
                  width: 22,
                  height: 22,
                  alignment: pw.Alignment.center,
                  decoration: pw.BoxDecoration(color: _farbe(pin), shape: pw.BoxShape.circle),
                  child: pw.Text(
                    '${pin.nummer}',
                    style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text('Pin ${pin.nummer}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                pw.Text('  ·  $plan', style: const pw.TextStyle(color: _grau)),
              ],
            ),
            pw.SizedBox(height: 6),
            _tabelle(zeilen),
            if (pin.notiz.trim().isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text('Notiz', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
              pw.Text(pin.notiz.trim()),
            ],
            if (maengel.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text('Mängel / Aufgaben', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
              for (final m in maengel) _mangelZeile(m),
            ],
            if (reihen.isEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Text('Keine Fotos', style: const pw.TextStyle(color: _grau, fontSize: 9)),
            ] else
              _fotoZeile(reihen.first),
          ],
        ),
      ),
      for (final r in reihen.skip(1)) _block(_fotoZeile(r)),
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8, bottom: 12),
        child: pw.Divider(color: PdfColors.grey300, thickness: 0.5),
      ),
    ];
  }

  pw.Widget _mangelZeile(Mangel m) {
    final farbe = m.erledigt
        ? const PdfColor.fromInt(0xFF2E7D32)
        : m.ueberfaellig
        ? const PdfColor.fromInt(0xFFC62828)
        : const PdfColor.fromInt(0xFFE65100);
    final status = m.erledigt
        ? 'erledigt${m.erledigtAm == null ? '' : ' ${_datum(m.erledigtAm!)}'}'
        : (m.ueberfaellig ? 'überfällig' : 'offen');
    final details = [
      if (m.frist != null) 'Frist ${_datum(m.frist!)}',
      if (m.zustaendig.isNotEmpty) m.zustaendig,
    ].join(' · ');
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 3),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: 62,
            padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 1),
            decoration: pw.BoxDecoration(color: farbe, borderRadius: pw.BorderRadius.circular(2)),
            child: pw.Text(status, style: const pw.TextStyle(color: PdfColors.white, fontSize: 7.5)),
          ),
          pw.SizedBox(width: 6),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(m.titel, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                if (details.isNotEmpty) pw.Text(details, style: const pw.TextStyle(fontSize: 8.5, color: _grau)),
                if (m.beschreibung.isNotEmpty) pw.Text(m.beschreibung, style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _tabelle(List<(String, String)> zeilen) => pw.Table(
    columnWidths: const {0: pw.FixedColumnWidth(90), 1: pw.FlexColumnWidth()},
    children: [
      for (final (k, v) in zeilen)
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
              child: pw.Text(k, style: const pw.TextStyle(color: _grau, fontSize: 9)),
            ),
            pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1.5), child: pw.Text(v)),
          ],
        ),
    ],
  );

  /// „Nordost (45°)“ – Norden ist oben auf dem Plan.
  static String richtungText(double grad) {
    const namen = ['oben', 'oben rechts', 'rechts', 'unten rechts', 'unten', 'unten links', 'links', 'oben links'];
    final g = grad % 360;
    return '${namen[((g + 22.5) ~/ 45) % 8]} (${g.round()}°)';
  }

  static String _zwei(int n) => n.toString().padLeft(2, '0');
  static String _datum(DateTime d) => '${_zwei(d.day)}.${_zwei(d.month)}.${d.year}';
  static String _datumZeit(DateTime d) => '${_datum(d)} ${_zwei(d.hour)}:${_zwei(d.minute)}';
}

class _PlanAbschnitt {
  _PlanAbschnitt(this.plan, this.pins);
  final Geschoss plan;
  final List<_PinEintrag> pins;
}

class _PinEintrag {
  _PinEintrag(this.pin, this.fotos, this.maengel);
  final Pin pin;
  final List<Foto> fotos;
  final List<Mangel> maengel;
}
