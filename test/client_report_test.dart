// Reporte mensual del cliente para el contador (HU-40, HU-42).
//
// Casos nuevos REP-01 a REP-06. El contador descarga desde el resumen
// del cliente un XLSX con el resumen y los movimientos del mes. Solo lee:
// no cambia nada del cliente. No es una factura fiscal (CFDI) y el archivo
// lo dice.

import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/models/accountant_client.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/screens/accountant_summary_screen.dart';
import 'package:kopay/services/accountant_data.dart';
import 'package:kopay/services/backup_platform.dart';
import 'package:kopay/services/client_report.dart';

final _ana = ClientInfo(
  id: 'u-1',
  name: 'Ana López',
  email: 'ana@mail.com',
  grantedAt: DateTime(2026, 11, 20),
);

final _diciembre = DateTime(2026, 12);

const _resumen = PeriodSummary(
  income: 12500,
  expenses: 85.5,
  cardPayments: 1500,
);

final _movimientos = [
  Movement(
    id: 1,
    amount: -85.5,
    description: 'Café',
    category: 'Comida',
    date: DateTime(2026, 12, 1),
  ),
  Movement(
    id: 2,
    amount: 12500,
    description: 'Nómina',
    category: 'Ingreso',
    date: DateTime(2026, 12, 2),
  ),
  Movement(
    id: 3,
    amount: -500,
    description: 'Pago Oro',
    category: 'Pago',
    date: DateTime(2026, 12, 1),
    type: MovementType.payment,
    cardId: 1,
  ),
];

class _Data implements AccountantData {
  bool revoked = false;
  bool fail = false;
  int movementCalls = 0;

  @override
  bool get isSample => false;

  @override
  Future<List<ClientInfo>> clients() async => [_ana];

  @override
  Future<PeriodSummary> summary(String clientId, DateTime month) async =>
      _resumen;

  @override
  Future<List<Movement>> movements(String clientId, DateTime month) async {
    movementCalls++;
    if (revoked) throw const ClientAccessRevoked();
    if (fail) throw Exception('sin red');
    return _movimientos;
  }
}

class _Platform implements BackupPlatform {
  Uint8List? bytes;
  String? name;

  @override
  Future<Uint8List?> pickCsv() async => null;

  @override
  Future<void> shareXlsx(Uint8List bytes, String fileName) async {
    this.bytes = bytes;
    name = fileName;
  }
}

List<String> _row(Sheet sheet, int i) => [
  for (final c in sheet.rows[i])
    c?.value is TextCellValue
        ? (c!.value as TextCellValue).value.toString()
        : '${c?.value}',
];

void main() {
  group('Archivo', () {
    final bytes = ClientReport.buildXlsx(
      client: _ana,
      month: _diciembre,
      summary: _resumen,
      movements: _movimientos,
      generatedAt: DateTime(2026, 12, 1, 18, 5),
    );
    final excel = Excel.decodeBytes(bytes);

    test(
      'REP-01 · HU-40 · el nombre lleva el cliente sin acentos y el mes',
      () {
        expect(
          ClientReport.fileName(_ana, _diciembre),
          'kopay-reporte-ana-lopez-2026-12.xlsx',
        );
      },
    );

    test('REP-02 · HU-40 · la hoja Resumen trae cliente, periodo, totales, '
        'balance y el aviso de que no es factura', () {
      final r = excel[ClientReport.summarySheet];
      expect(_row(r, 0), ['Cliente', 'Ana López']);
      expect(_row(r, 2), ['Periodo', 'diciembre 2026']);
      expect(_row(r, 3), ['Generado', '2026-12-01 18:05']);
      expect(_row(r, 4), ['Ingresos', '12500']);
      expect(_row(r, 5), ['Gastos', '85.5']);
      expect(_row(r, 6), ['Pagos de tarjetas y deudas', '1500']);
      expect(_row(r, 7), ['Balance', '10914.5']);
      expect(_row(r, 8), ['Movimientos', '3']);
      expect(_row(r, 9).first, contains('No es una factura fiscal'));
    });

    test('REP-03 · HU-40 · la hoja Movimientos va del más reciente al más '
        'antiguo, con su tipo', () {
      final m = excel[ClientReport.movementsSheet];
      expect(_row(m, 0), ClientReport.movementsHeader);
      expect(m.maxRows, 4);
      expect(_row(m, 1)[1], 'Nómina');
      expect(_row(m, 1)[3], 'Entrada');
      expect({_row(m, 2)[3], _row(m, 3)[3]}, {'Gasto', 'Pago'});
    });
  });

  group('Pantalla', () {
    late _Data data;
    late _Platform platform;

    setUp(() {
      data = _Data();
      platform = _Platform();
      BackupPlatform.instance = platform;
    });

    tearDown(() => BackupPlatform.instance = DeviceBackupPlatform());

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<bool>(
                        builder: (_) => AccountantSummaryScreen(
                          client: _ana,
                          data: data,
                          initialMonth: _diciembre,
                        ),
                      ),
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    Future<void> download(WidgetTester tester) async {
      final button = find.byKey(const Key('summary-download-report'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('REP-04 · HU-40 · el contador descarga el reporte del mes '
        'desde el resumen del cliente', (tester) async {
      await open(tester);
      await download(tester);

      expect(platform.name, 'kopay-reporte-ana-lopez-2026-12.xlsx');
      final excel = Excel.decodeBytes(platform.bytes!);
      expect(excel[ClientReport.movementsSheet].maxRows, 4);
      expect(find.text('Reporte del mes listo'), findsOneWidget);
    });

    testWidgets('REP-05 · HU-41 · si el cliente revocó, no se genera nada y '
        'avisa que el acceso se retiró', (tester) async {
      await open(tester);
      data.revoked = true;
      await download(tester);

      expect(platform.bytes, isNull);
      expect(find.byKey(const Key('access-revoked-dialog')), findsOneWidget);
    });

    testWidgets('REP-06 · HU-40 · si falla la consulta, avisa y se puede '
        'reintentar', (tester) async {
      await open(tester);
      data.fail = true;
      await download(tester);

      expect(platform.bytes, isNull);
      expect(
        find.text('No se pudo generar el reporte. Inténtalo de nuevo.'),
        findsOneWidget,
      );
      data.fail = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await download(tester);
      expect(platform.bytes, isNotNull);
      expect(data.movementCalls, 2);
    });
  });
}
