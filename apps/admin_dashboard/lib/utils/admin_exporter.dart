// CSV/PDF export helpers for admin reports.
import 'dart:convert';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'file_download.dart';

class AdminExporter {
  const AdminExporter();

  static String _escape(dynamic value) {
    var s = value?.toString() ?? '';
    // Spreadsheet apps execute cells beginning with these characters as
    // formulas. Neutralize untrusted exported values before quoting them.
    final trimmed = s.trimLeft();
    if (trimmed.startsWith(RegExp(r'[=+\-@]'))) {
      s = "'$s";
    }
    final escaped = s.replaceAll('"', '""');
    return '"$escaped"';
  }

  String buildCsv(List<String> headers, List<List<dynamic>> rows) {
    final buffer = StringBuffer()
      ..writeln(headers.map(_escape).join(','))
      ..write(rows.map((r) => r.map(_escape).join(',')).join('\n'));
    return buffer.toString();
  }

  Future<void> exportCsv(String filename, List<String> headers, List<List<dynamic>> rows) async {
    final bytes = utf8.encode(buildCsv(headers, rows));
    await downloadBytes(filename, bytes, 'text/csv; charset=utf-8');
  }

  Future<void> exportPdf(String filename, String title, List<String> lines) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Header(level: 0, child: pw.Text(title, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 8),
          ...lines.map(
            (line) => pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: pw.Text(line, style: const pw.TextStyle(fontSize: 11)),
            ),
          ),
        ],
      ),
    );
    await downloadBytes(filename, await doc.save(), 'application/pdf');
  }
}

const adminExporter = AdminExporter();
