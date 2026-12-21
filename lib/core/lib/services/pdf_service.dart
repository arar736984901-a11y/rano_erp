import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

class PdfService {
  PdfService._();
  static final PdfService instance = PdfService._();

  Future<Uint8List> buildInvoicePdf({
    required String invoiceNo,
    required String invoiceType,
    required String date,
    required String partyName,
    required List> items,
    required double subtotal,
    required double tax,
    required double total,
  }) async {
    final doc = pw.Document();

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (context) {
          return pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Rano ERP - $invoiceType',
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Text('Invoice No: $invoiceNo'),
                pw.Text('Party: $partyName'),
                pw.Text('Date: $date'),
                pw.Divider(),
                pw.TableHelper.fromTextArray(
                  headers: ['Item', 'Qty', 'Price', 'Total'],
                  data: items
                      .map(
                        (row) => [
                          '${row['name'] ?? ''}',
                          '${row['qty'] ?? 0}',
                          '${row['unit_price'] ?? 0}',
                          '${row['line_total'] ?? 0}',
                        ],
                      )
                      .toList(),
                ),
                pw.SizedBox(height: 16),
                pw.Text('Subtotal: ${subtotal.toStringAsFixed(2)}'),
                pw.Text('Tax: ${tax.toStringAsFixed(2)}'),
                pw.Text(
                  'Total: ${total.toStringAsFixed(2)}',
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return doc.save();
  }

  Future<void> printPdf(Uint8List bytes, {required String name}) async {
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
  }

  Future<void> sharePdf(Uint8List bytes, {required String fileName}) async {
    final file = XFile.fromData(
      bytes,
      name: fileName,
      mimeType: 'application/pdf',
    );
    await Share.shareXFiles([file], text: 'مستند من نظام Rano ERP');
  }
}
