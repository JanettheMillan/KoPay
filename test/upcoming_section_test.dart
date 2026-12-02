// Próximos pagos en Inicio (HU-18, HU-23).
//
// El cálculo (computeUpcoming) ya se probaba en upcoming_payments_test.dart,
// pero ninguna pantalla lo mostraba (hallazgo de S5-15, #256). Estos casos
// nuevos (UI-PROX-xx) comprueban la sección de Inicio: orden por días
// restantes, estado cubierto, urgente o pendiente, el resumen de Inicio que
// abre la pantalla Próximos pagos, y que tocar una fila abre el detalle.
// Usan proveedores en memoria, sin SQLite.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/models/income_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/providers/movement_provider.dart';
import 'package:kopay/widgets/upcoming_section.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _EmptyDb extends DatabaseHelper {
  _EmptyDb() : super.withFactory(databaseFactoryFfi, ':memory:');

  @override
  Future<List<Movement>> getMovements({DateTime? month}) async => [];

  @override
  Future<List<Income>> getIncomes({DateTime? month}) async => [];
}

class _Cards extends CardProvider {
  final List<CardModel> list;
  _Cards(this.list);

  @override
  bool get isLoaded => true;
  @override
  List<CardModel> get cards => List.unmodifiable(list);
  @override
  CardModel? byId(int id) => list.where((c) => c.id == id).firstOrNull;
}

class _Debts extends DebtProvider {
  final List<DebtModel> list;
  _Debts(this.list);

  @override
  bool get isLoaded => true;
  @override
  List<DebtModel> get debts => List.unmodifiable(list);
  @override
  DebtModel? byId(int id) => list.where((d) => d.id == id).firstOrNull;
}

class _Movements extends MovementProvider {
  final List<Movement> list;
  _Movements(this.list) : super(database: _EmptyDb());

  @override
  List<Movement> get movements => List.unmodifiable(list);
}

final _today = DateTime(2026, 12, 1);

CardModel _card({
  required int id,
  required String name,
  required int paymentDay,
  double used = 4000,
  double minimum = 900,
}) => CardModel(
  id: id,
  name: name,
  bank: 'BBVA',
  creditLimit: 20000,
  usedBalance: used,
  cutDay: 1,
  paymentDay: paymentDay,
  minimumPayment: minimum,
);

void main() {
  Future<void> start(
    WidgetTester tester, {
    List<CardModel> cards = const [],
    List<DebtModel> debts = const [],
    List<Movement> movements = const [],
  }) async {
    tester.view.physicalSize = const Size(1170, 2532); // 390 × 844 pt
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<CardProvider>.value(value: _Cards(cards)),
          ChangeNotifierProvider<DebtProvider>.value(value: _Debts(debts)),
          ChangeNotifierProvider<MovementProvider>.value(
            value: _Movements(movements),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: UpcomingSection(now: _today)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String? textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data;

  Future<void> openList(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('upcoming-open')));
    await tester.pumpAndSettle();
    expect(find.text('Próximos pagos'), findsOneWidget);
  }

  testWidgets('UI-PROX-01 · HU-23 · sin tarjetas ni deudas por pagar, Inicio '
      'avisa que no hay pagos próximos', (tester) async {
    await start(
      tester,
      cards: [_card(id: 1, name: 'Sin saldo', paymentDay: 10, used: 0)],
    );

    expect(find.text('PRÓXIMOS PAGOS'), findsOneWidget);
    expect(textOf(tester, 'upcoming-summary'), 'No tienes pagos próximos.');
  });

  testWidgets('UI-PROX-02 · HU-18 · HU-23 · Inicio resume cuántos hay por '
      'pagar y la lista los ordena por días restantes, con fecha e importe', (
    tester,
  ) async {
    await start(
      tester,
      cards: [_card(id: 1, name: 'Oro', paymentDay: 20)],
      debts: [
        DebtModel(
          id: 7,
          name: 'Préstamo',
          monthlyPayment: 1000,
          remainingBalance: 3000,
          dueDate: DateTime(2026, 12, 12),
        ),
      ],
    );

    expect(
      textOf(tester, 'upcoming-summary'),
      '2 por pagar · el próximo vence el 12 dic',
    );
    await openList(tester);
    final deuda = tester.getTopLeft(find.byKey(const Key('upcoming-debt-7')));
    final tarjeta = tester.getTopLeft(find.byKey(const Key('upcoming-card-1')));
    expect(deuda.dy, lessThan(tarjeta.dy)); // 11 días antes que 19
    expect(find.text('Vence en 11 días · 12 dic'), findsOneWidget);
    expect(find.text('Vence en 19 días · 20 dic'), findsOneWidget);
    expect(find.text('\$1,000.00'), findsOneWidget);
    expect(find.text('\$900.00'), findsOneWidget);
    expect(textOf(tester, 'upcoming-status-card-1'), 'Pendiente');
  });

  testWidgets('UI-PROX-03 · HU-18 · a 5 días o menos un compromiso sin pagar '
      'aparece como urgente', (tester) async {
    await start(tester, cards: [_card(id: 2, name: 'Plata', paymentDay: 3)]);

    await openList(tester);
    expect(find.text('Vence en 2 días · 3 dic'), findsOneWidget);
    expect(textOf(tester, 'upcoming-status-card-2'), 'Urgente');
  });

  testWidgets('UI-PROX-04 · HU-18 · HU-23 · con pagos que cubren el periodo '
      'aparece como cubierto y Inicio dice que todo está cubierto', (
    tester,
  ) async {
    await start(
      tester,
      cards: [_card(id: 3, name: 'Oro', paymentDay: 2)],
      movements: [
        Movement(
          id: 50,
          amount: -900,
          description: 'Pago Oro',
          category: 'Pago',
          date: DateTime(2026, 11, 30),
          type: MovementType.payment,
          cardId: 3,
        ),
      ],
    );

    expect(textOf(tester, 'upcoming-summary'), 'Todo cubierto en este periodo');
    await openList(tester);
    expect(find.text('Vence mañana · 2 dic'), findsOneWidget);
    expect(textOf(tester, 'upcoming-status-card-3'), 'Cubierto');
  });

  testWidgets('UI-PROX-05 · HU-23 · tocar un compromiso abre el detalle de su '
      'tarjeta', (tester) async {
    await start(tester, cards: [_card(id: 4, name: 'Oro', paymentDay: 1)]);

    await openList(tester);
    expect(find.text('Vence hoy · 1 dic'), findsOneWidget);
    await tester.tap(find.byKey(const Key('upcoming-card-4')));
    await tester.pumpAndSettle();

    expect(find.text('Crédito disponible'), findsOneWidget);
  });
}
