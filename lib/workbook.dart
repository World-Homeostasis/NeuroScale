// Excel 的文本单元格使用 inlineStr，保留前导零，也不会执行用户输入的公式。
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

String _xml(String value) {
  if (value.length > 32767) throw StateError('单元格超过 Excel 字数上限，请改用 CSV 或 JSON');
  return const HtmlEscape(HtmlEscapeMode.element).convert(
    value.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]'), ''),
  );
}

Uint8List workbook(Iterable<List<dynamic>> rows) {
  final zip = Archive();
  void add(String path, String xml) =>
      zip.addFile(ArchiveFile.bytes(path, utf8.encode(xml)));
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const types = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  add(
    '[Content_Types].xml',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Override PartName="/xl/workbook.xml" ContentType="$types.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="$types.worksheet+xml"/></Types>',
  );
  String link(String type, String path) =>
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="$rel/$type" Target="$path"/></Relationships>';
  add('_rels/.rels', link('officeDocument', 'xl/workbook.xml'));
  add(
    'xl/workbook.xml',
    '<workbook xmlns="$main" xmlns:r="$rel"><sheets><sheet name="NeuroScale" sheetId="1" r:id="rId1"/></sheets></workbook>',
  );
  add('xl/_rels/workbook.xml.rels', link('worksheet', 'worksheets/sheet1.xml'));
  final xml = StringBuffer(
    '<worksheet xmlns="$main"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultColWidth="20" defaultRowHeight="16"/><sheetData>',
  );
  int count = 0;
  for (final row in rows) {
    if (++count > 1048576 || row.length > 16384) {
      throw StateError('超出 Excel 行列上限，请缩小筛选范围');
    }
    xml.write('<row>');
    for (final v in row) {
      if (v == null) {
        xml.write('<c/>');
      } else if (v is num) {
        xml.write('<c><v>$v</v></c>');
      } else {
        xml.write(
          '<c t="inlineStr"><is><t xml:space="preserve">${_xml(v.toString())}</t></is></c>',
        );
      }
    }
    xml.write('</row>');
  }
  xml.write('</sheetData></worksheet>');
  add('xl/worksheets/sheet1.xml', xml.toString());
  return ZipEncoder().encodeBytes(zip);
}
