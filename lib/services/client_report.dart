import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../models/accountant_client.dart';
import '../models/movement_model.dart';
import 'backup_service.dart';

/// Reporte mensual de un cliente para el contador (HU-40).
///
/// Es un libro XLSX con dos hojas:
/// - `Resumen`: cliente, periodo, fecha de generación, totales y balance.
/// - `Movimientos`: los movimientos del mes, del más reciente al más
///   antiguo. Los ingresos llegan como movimientos positivos.
///
/// Solo lee lo que la API ya le da al contador; no modifica nada (HU-42).
/// Es un reporte informativo, **no una factura fiscal (CFDI)**, y así lo
/// dice el propio archivo.
class ClientReport {
  ClientReport._();

  static const String summarySheet = 'Resumen';
  static const String movementsSheet = 'Movimientos';
  static const String notice =
      'Reporte informativo generado con KoPay. No es una factura fiscal '
      '(CFDI).';

  static const List<String> movementsHeader = [
    'Fecha',
    'Descripción',
    'Categoría',
    'Tipo',
    'Monto',
    'Nota',
  ];

  /// `kopay-reporte-ana-lopez-2026-12.xlsx`: nombre del cliente sin acentos
  /// ni espacios, y el mes.
  static String fileName(ClientInfo client, DateTime month) =>
      'kopay-reporte-${_slug(client.name)}-'
      '${month.year}-${month.month.toString().padLeft(2, '0')}.xlsx';

  static Uint8List buildXlsx({
    required ClientInfo client,
    required DateTime month,
    required PeriodSummary summary,
    required List<Movement> movements,
    required DateTime generatedAt,
  }) {
    final excel = Excel.createExcel();
    excel.rename(excel.getDefaultSheet()!, summarySheet);

    final r = excel[summarySheet];
    void row(String label, CellValue value) =>
        r.appendRow([TextCellValue(label), value]);
    row('Cliente', TextCellValue(client.name));
    row('Correo', TextCellValue(client.email));
    row('Periodo', TextCellValue(_period(month)));
    row('Generado', TextCellValue(_dateTime(generatedAt)));
    row('Ingresos', DoubleCellValue(summary.income));
    row('Gastos', DoubleCellValue(summary.expenses));
    row('Pagos de tarjetas y deudas', DoubleCellValue(summary.cardPayments));
    row('Balance', DoubleCellValue(summary.balance));
    row('Movimientos', IntCellValue(movements.length));
    r.appendRow([TextCellValue(notice)]);

    final ms = [...movements]..sort((a, b) => b.date.compareTo(a.date));
    final m = excel[movementsSheet];
    m.appendRow([for (final h in movementsHeader) TextCellValue(h)]);
    for (final x in ms) {
      m.appendRow([
        DateCellValue(year: x.date.year, month: x.date.month, day: x.date.day),
        TextCellValue(x.description),
        TextCellValue(x.category),
        TextCellValue(BackupService.typeLabel(x)),
        DoubleCellValue(x.amount),
        TextCellValue(x.note ?? ''),
      ]);
    }

    return Uint8List.fromList(excel.encode()!);
  }

  static const _months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  static String _period(DateTime month) =>
      '${_months[month.month - 1]} ${month.year}';

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _dateTime(DateTime d) =>
      '${d.year}-${_two(d.month)}-${_two(d.day)} '
      '${_two(d.hour)}:${_two(d.minute)}';

  static String _slug(String name) {
    const from = 'áéíóúüñÁÉÍÓÚÜÑ';
    const to = 'aeiouunAEIOUUN';
    final buffer = StringBuffer();
    for (final ch in name.trim().toLowerCase().split('')) {
      final i = from.indexOf(ch);
      final c = i >= 0 ? to[i].toLowerCase() : ch;
      if (RegExp(r'[a-z0-9]').hasMatch(c)) {
        buffer.write(c);
      } else if (buffer.isNotEmpty && !buffer.toString().endsWith('-')) {
        buffer.write('-');
      }
    }
    final slug = buffer.toString().replaceAll(RegExp(r'-+$'), '');
    return slug.isEmpty ? 'cliente' : slug;
  }
}
