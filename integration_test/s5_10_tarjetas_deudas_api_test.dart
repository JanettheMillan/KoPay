// S5-10 · Tarjetas y deudas con la API en la app real (HU-13 a HU-16,
// HU-19, HU-36).
//
// Corre a 390 × 844 pt con el tema de KoPay. Los proveedores responden
// como con sesión: datos de la API, la copia guardada sin red y errores
// de la API al guardar. Guarda una captura por paso y falla si hay un
// desborde.
//
//   flutter test integration_test/s5_10_tarjetas_deudas_api_test.dart -d macos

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
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/widgets/cards_section.dart';
import 'package:kopay/widgets/debts_section.dart';
import 'package:provider/provider.dart';

const _cards = [
  CardModel(
    id: 1,
    name: 'Oro',
    bank: 'BBVA',
    creditLimit: 20000,
    usedBalance: 4500.5,
    cutDay: 5,
    paymentDay: 25,
    minimumPayment: 900,
  ),
  CardModel(
    id: 2,
    name: 'Platino',
    bank: 'Santander',
    creditLimit: 35000,
    usedBalance: 12000,
    cutDay: 12,
    paymentDay: 2,
  ),
];

final _debts = [
  DebtModel(
    id: 1,
    name: 'Préstamo auto',
    monthlyPayment: 3500,
    remainingBalance: 42000,
    dueDate: DateTime(2026, 12, 10),
  ),
];

class _Cards extends CardProvider {
  Object? error;
  bool isOffline = false;

  @override
  List<CardModel> get cards => _cards;

  @override
  bool get offline => isOffline;

  @override
  CardModel? byId(int id) => _cards.where((c) => c.id == id).firstOrNull;

  @override
  Future<void> sync() async {
    isOffline = false;
    notifyListeners();
  }

  @override
  Future<void> update(CardModel card) async => throw error!;

  @override
  Future<Movement> pay(
    int cardId,
    double amount, {
    DateTime? date,
    String? note,
  }) async => throw error!;

  @override
  Future<List<Movement>> paymentsOf(int cardId) async => const [];
}

class _Debts extends DebtProvider {
  bool isOffline = false;

  @override
  List<DebtModel> get debts => _debts;

  @override
  bool get offline => isOffline;

  @override
  DebtModel? byId(int id) => _debts.where((d) => d.id == id).firstOrNull;

  @override
  Future<void> sync() async {
    isOffline = false;
    notifyListeners();
  }

  @override
  Future<List<Movement>> paymentsOf(int debtId) async => const [];
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.testTextInput.register();

  final boundary = GlobalKey();
  final outDir = Directory('${Directory.systemTemp.path}/kopay_s5_10')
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

  testWidgets('S5-10 · Datos remotos, copia sin red y errores de la API', (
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

    final cards = _Cards()..isOffline = true;
    final debts = _Debts()..isOffline = true;
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<CardProvider>.value(value: cards),
            ChangeNotifierProvider<DebtProvider>.value(value: debts),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildKopayTheme(),
            home: Scaffold(
              body: SafeArea(
                child: ListView(
                  children: const [CardsSection(), DebtsSection()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cards-offline')), findsOneWidget);
    await shot(tester, '1-copia-sin-red');

    await tester.tap(find.text('Reintentar').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cards-offline')), findsNothing);
    await shot(tester, '2-datos-de-la-api');

    // Editar con una versión vieja (409).
    cards.error = const ApiException(
      409,
      'VERSION_CONFLICT',
      'La tarjeta cambió en otro dispositivo. Vuelve a cargarla.',
    );
    await tester.tap(find.text('Oro'));
    await tester.pumpAndSettle();
    await tap(tester, 'card-edit');
    await tap(tester, 'card-save');
    expect(find.byKey(const Key('card-error')), findsOneWidget);
    await shot(tester, '3-editar-409');
    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();

    // Pagar sin red.
    cards.error = const NetworkException();
    await tap(tester, 'card-pay');
    await tester.enterText(find.byKey(const Key('pay-amount')), '500');
    await tap(tester, 'pay-save');
    expect(find.byKey(const Key('pay-error')), findsOneWidget);
    await shot(tester, '4-pago-sin-red');

    // ignore: avoid_print
    print('OVERFLOWS=${overflows.isEmpty ? 'ninguno' : overflows.join(' | ')}');
    // ignore: avoid_print
    print('CAPTURAS=${outDir.path}');
    expect(overflows, isEmpty);
  });
}
