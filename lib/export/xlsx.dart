import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Zellwert für [XlsxTabelle]: String, num, DateTime (Datum) oder [XlsxDatumZeit], null = leer.
class XlsxDatumZeit {
  const XlsxDatumZeit(this.wert);
  final DateTime wert;
}

class XlsxTabelle {
  XlsxTabelle(this.name, this.kopf, {this.breiten = const {}, this.umbrechen = const {}});

  /// Name des Blatts (max. 31 Zeichen, ohne []:*?/\).
  final String name;
  final List<String> kopf;

  /// Spaltenbreiten in Zeichen, nach Spaltenindex.
  final Map<int, double> breiten;

  /// Spalten mit Zeilenumbruch.
  final Set<int> umbrechen;
  final zeilen = <List<Object?>>[];

  void zeile(List<Object?> werte) => zeilen.add(werte);
}

/// Schreibt eine schlichte Excel-Datei (.xlsx): fette Kopfzeile, fixiert, mit Autofilter.
/// Bewusst ohne zusätzliches Paket, damit das Format vollständig unter Kontrolle bleibt.
Uint8List xlsxSchreiben(List<XlsxTabelle> tabellen) {
  final a = Archive();
  void datei(String pfad, String inhalt) => a.add(ArchiveFile.bytes(pfad, utf8.encode(inhalt)));

  datei('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
${[for (var i = 1; i <= tabellen.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join('\n')}
</Types>''');
  datei('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');
  datei('xl/workbook.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets>
${[for (var i = 0; i < tabellen.length; i++) '<sheet name="${_xml(_blattName(tabellen[i].name))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join('\n')}
</sheets>
<definedNames>
${[for (var i = 0; i < tabellen.length; i++) '<definedName name="_xlnm._FilterDatabase" localSheetId="$i" hidden="1">\'${_xml(_blattName(tabellen[i].name))}\'!\$A\$1:\$${_spalte(tabellen[i].kopf.length - 1)}\$${tabellen[i].zeilen.length + 1}</definedName>'].join('\n')}
</definedNames>
</workbook>''');
  datei('xl/_rels/workbook.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
${[for (var i = 1; i <= tabellen.length; i++) '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join('\n')}
<Relationship Id="rId${tabellen.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''');
  // Stile: 0 normal, 1 Kopf, 2 Datum, 3 Datum+Zeit, 4 Umbruch.
  datei('xl/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="2"><numFmt numFmtId="164" formatCode="dd.mm.yyyy"/><numFmt numFmtId="165" formatCode="dd.mm.yyyy hh:mm"/></numFmts>
<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>
<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF2E6B4F"/><bgColor indexed="64"/></patternFill></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="5">
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="top"/></xf>
<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment vertical="top"/></xf>
<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment vertical="top"/></xf>
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''');
  for (var i = 0; i < tabellen.length; i++) {
    datei('xl/worksheets/sheet${i + 1}.xml', _blatt(tabellen[i]));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

String _blatt(XlsxTabelle t) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    ..write(
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
    )
    ..write('<cols>');
  for (var c = 0; c < t.kopf.length; c++) {
    b.write('<col min="${c + 1}" max="${c + 1}" width="${t.breiten[c] ?? 14}" customWidth="1"/>');
  }
  b.write('</cols><sheetData>');
  void zeile(int r, List<Object?> werte, {bool kopf = false}) {
    b.write('<row r="$r">');
    for (var c = 0; c < werte.length; c++) {
      final ref = '${_spalte(c)}$r';
      final v = werte[c];
      if (v == null) continue;
      if (kopf) {
        b.write('<c r="$ref" t="inlineStr" s="1"><is><t>${_xml('$v')}</t></is></c>');
      } else if (v is num) {
        b.write('<c r="$ref"><v>$v</v></c>');
      } else if (v is DateTime) {
        b.write('<c r="$ref" s="2"><v>${_serial(v).floor()}</v></c>');
      } else if (v is XlsxDatumZeit) {
        b.write('<c r="$ref" s="3"><v>${_serial(v.wert)}</v></c>');
      } else {
        final s = t.umbrechen.contains(c) ? 4 : 0;
        b.write('<c r="$ref" t="inlineStr" s="$s"><is><t xml:space="preserve">${_xml('$v')}</t></is></c>');
      }
    }
    b.write('</row>');
  }

  zeile(1, t.kopf, kopf: true);
  for (var i = 0; i < t.zeilen.length; i++) {
    zeile(i + 2, t.zeilen[i]);
  }
  b
    ..write('</sheetData>')
    ..write('<autoFilter ref="A1:${_spalte(t.kopf.length - 1)}${t.zeilen.length + 1}"/>')
    ..write('</worksheet>');
  return b.toString();
}

/// Excel-Seriennummer (Tage seit 30.12.1899) in Ortszeit.
double _serial(DateTime d) {
  final l = d.toLocal();
  final tage = DateTime.utc(l.year, l.month, l.day).difference(DateTime.utc(1899, 12, 30)).inDays;
  return tage + (l.hour * 3600 + l.minute * 60 + l.second) / 86400;
}

String _spalte(int i) {
  var s = '';
  var n = i + 1;
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

String _blattName(String n) {
  final s = n.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  return s.length > 31 ? s.substring(0, 31) : (s.isEmpty ? 'Tabelle' : s);
}

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
