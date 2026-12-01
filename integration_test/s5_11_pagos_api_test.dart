// S5-11 · Pagos con la API en la app real (HU-16, HU-20, HU-21).
//
// Corre a 390 × 844 pt con el tema de KoPay. Los proveedores responden
// como con sesión después de sincronizar con la API: la tarjeta trae el
// pago que se hizo en otro teléfono, anular un pago de la cuenta avisa que
// todavía no se puede (#211) y pagar toda la deuda la deja pagada. La
// sincronización real está en test/card_debt_provider_remote_test.dart y
// test/e2e_cards_debts_api_test.dart. Guarda una captura por paso y falla
// si hay un desborde.
//
//   flutter test integration_test/s5_11_pagos_api_test.dart -d macos

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kopay/main.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/screens/card_detail_screen.dart';
import 'package:kopay/screens/debt_detail_screen.dart';
import 'package:kopay/utils/validators.dart';
import 'package:provider/provider.dart';

/// Tarjeta de la cuenta con el pago que llegó de otro teléfono.
class _Cards extends CardProvider {
  static const _oro = CardModel(
    id: 1,
    name: 'Oro',
    bank: 'BBVA',
    creditLimit: 20000,
    usedBalance: 4000,
    cutDay: 5,
    paymentDay: 28,
    minimumPayment: 900,
  );

  @override
  List<CardModel> get cards => const [_oro];

  @override
  CardModel? byId(int id) => id == 1 ? _oro : null;

  @override
  Future<List<Movement>> paymentsOf(int cardId) async => [
    Movement(
      id: 7,
      amount: -500,
      description: 'Pago Oro',
      category: 'Pago',
      date: DateTime(2026, 12, 1),
      note: 'Desde el otro teléfono',
      type: MovementType.payment,
      cardId: 1,
    ),
  ];

  @override
  Future<void> cancelPayment(int paymentId) async =>
      throw const ValidationException(CardProvider.cancelUnavailable);
}

/// Deuda de la cuenta: pagarla toda la deja pagada, como responde la API.
class _Debts extends DebtProvider {
  DebtModel _auto = DebtModel(
    id: 1,
    name: 'Préstamo auto',
    monthlyPayment: 3500,
    remainingBalance: 3500,
    dueDate: DateTime(2026, 12, 10),
  );
  final List<Movement> _payments = [];

  @override
  List<DebtModel> get debts => [_auto];

  @override
  DebtModel? byId(int id) => id == 1 ? _auto : null;

  @override
  Future<List<Movement>> paymentsOf(int debtId) async => _payments;

  @override
  Future<Movement> pay(
    int debtId,
    double amount, {
    DateTime? date,
    String? note,
  }) async {
    final left = _auto.remainingBalance - amount;
    _auto = _auto.copyWith(
      remainingBalance: left,
      status: left == 0 ? DebtStatus.paid : DebtStatus.pending,
    );
    final payment = Movement(
      id: 8,
      amount: -amount,
      description: 'Pago ${_auto.name}',
      category: 'Pago',
      date: date ?? DateTime(2026, 12, 1),
      type: MovementType.payment,
      debtId: 1,
    );
    _payments.insert(0, payment);
    notifyListeners();
    return payment;
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.testTextInput.register();

  final boundary = GlobalKey();
  final outDir = Directory('${Directory.systemTemp.path}/kopay_s5_11')
    ..createSync(recursive: true);
  final overflows = <String>[];

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(
      '${outDir.path}/$name.png',
    ).writeAsBytesSync(bytes!.buffer.asUint8List());
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider<CardProvider>(create: (_) => _Cards()),
            ChangeNotifierProvider<DebtProvider>(create: (_) => _Debts()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildKopayTheme(),
            home: screen,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('S5-11 · Pago de otro teléfono, anular y liquidar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.exceptionAsString();
      if (text.contains('overflowed')) {
        overflows.add(text.split('\n').first);
      } else {
        previous?.call(details);
      }
    };
    addTearDown(() => FlutterError.onError = previous);

    await open(tester, const CardDetailScreen(cardId: 1));
    expect(find.byKey(const Key('payment-row-0')), findsOneWidget);
    await shot(tester, '1-pago-de-otro-telefono');

    await tap(tester, 'payment-cancel-0');
    await tap(tester, 'cancel-payment-confirm');
    expect(find.text(CardProvider.cancelUnavailable), findsOneWidget);
    await shot(tester, '2-anular-no-disponible');

    await open(tester, const DebtDetailScreen(debtId: 1));
    await tap(tester, 'debt-pay');
    await tap(tester, 'pay-all');
    await tap(tester, 'pay-save');
    expect(find.byKey(const Key('payment-row-0')), findsOneWidget);
    await shot(tester, '3-deuda-liquidada');

    // ignore: avoid_print
    print('OVERFLOWS=${overflows.isEmpty ? 'ninguno' : overflows.join(' | ')}');
    // ignore: avoid_print
    print('CAPTURAS=${outDir.path}');
    expect(overflows, isEmpty);
  });
}
