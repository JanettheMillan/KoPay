// S5-10 · Estados de error de tarjetas y deudas con la API (HU-13 a
// HU-16, HU-19, HU-36).
//
// Criterio de la tarjeta: formularios y detalles muestran datos remotos y
// estados de error. Los proveedores responden como con sesión: lanzan los
// errores de la API o de red, o dicen que la lista es la copia guardada.
// El plan de pruebas no tiene casos de esto; UIR-01 a UIR-06 son pruebas
// nuevas, anotadas en el PR.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/screens/card_detail_screen.dart';
import 'package:kopay/screens/debt_detail_screen.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/utils/app_strings.dart';
import 'package:kopay/utils/validators.dart';
import 'package:kopay/widgets/cards_section.dart';
import 'package:kopay/widgets/debts_section.dart';
import 'package:provider/provider.dart';

const _oro = CardModel(
  id: 1,
  name: 'Oro',
  bank: 'BBVA',
  creditLimit: 10000,
  usedBalance: 2000,
  cutDay: 5,
  paymentDay: 25,
);

final _auto = DebtModel(
  id: 1,
  name: 'Auto',
  monthlyPayment: 1000,
  remainingBalance: 3000,
  dueDate: DateTime(2026, 12, 10),
);

const _conflict = ApiException(
  409,
  'VERSION_CONFLICT',
  'La tarjeta cambió en otro dispositivo. Vuelve a cargarla.',
);

/// Tarjetas que responden como con sesión: [error] en cada cambio.
class _Cards extends CardProvider {
  Object? error;
  bool isOffline = false;
  int syncs = 0;

  @override
  List<CardModel> get cards => const [_oro];

  @override
  bool get offline => isOffline;

  @override
  CardModel? byId(int id) => id == 1 ? _oro : null;

  @override
  Future<void> sync() async => syncs++;

  @override
  Future<CardModel> add(CardModel card) async => throw error!;

  @override
  Future<void> update(CardModel card) async => throw error!;

  @override
  Future<void> delete(int id) async => throw error!;

  @override
  Future<Movement> pay(
    int cardId,
    double amount, {
    DateTime? date,
    String? note,
  }) async => throw error!;

  @override
  Future<List<Movement>> paymentsOf(int cardId) async => payments;

  /// Pagos que muestra el detalle.
  List<Movement> payments = const [];

  @override
  Future<void> cancelPayment(int paymentId) async => throw error!;
}

/// Deudas que responden como con sesión: [error] en cada cambio.
class _Debts extends DebtProvider {
  Object? error;
  bool isOffline = false;

  @override
  List<DebtModel> get debts => [_auto];

  @override
  bool get offline => isOffline;

  @override
  DebtModel? byId(int id) => id == 1 ? _auto : null;

  @override
  Future<void> sync() async {}

  @override
  Future<void> delete(int id) async => throw error!;

  @override
  Future<List<Movement>> paymentsOf(int debtId) async => const [];
}

void main() {
  late _Cards cards;
  late _Debts debts;

  setUp(() {
    cards = _Cards();
    debts = _Debts();
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1170, 2532); // 390 × 844 pt
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<CardProvider>.value(value: cards),
          ChangeNotifierProvider<DebtProvider>.value(value: debts),
        ],
        // Los detalles son pantallas; las secciones de Inicio van en una
        // lista, como en Inicio.
        child: MaterialApp(
          home:
              screen is Scaffold ||
                  screen is CardDetailScreen ||
                  screen is DebtDetailScreen
              ? screen
              : Scaffold(body: ListView(children: [screen])),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> fillCard(WidgetTester tester) async {
    for (final (key, text) in [
      ('card-name', 'Oro'),
      ('card-bank', 'BBVA'),
      ('card-limit', '10000'),
      ('card-used', '2000'),
      ('card-cut-day', '5'),
      ('card-payment-day', '25'),
    ]) {
      await tester.enterText(find.byKey(Key(key)), text);
    }
  }

  testWidgets('UIR-01 · HU-13 · sin red, el formulario de tarjeta avisa dentro '
      'de la hoja y sigue abierto', (tester) async {
    cards.error = const NetworkException();
    await open(tester, const CardsSection());
    await tapKey(tester, 'cards-add');
    await fillCard(tester);
    await tapKey(tester, 'card-save');

    // El error va dentro de la hoja: un SnackBar quedaría detrás.
    expect(
      find.descendant(
        of: find.byKey(const Key('card-error')),
        matching: find.text(NetworkException.message),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('card-save')), findsOneWidget);
  });

  testWidgets('UIR-02 · HU-14 · HU-36 · si la tarjeta cambió en otro '
      'dispositivo, editar muestra el mensaje de la API', (tester) async {
    cards.error = _conflict;
    await open(tester, const CardDetailScreen(cardId: 1));
    await tapKey(tester, 'card-edit');
    await tapKey(tester, 'card-save');

    expect(
      find.descendant(
        of: find.byKey(const Key('card-error')),
        matching: find.text(_conflict.message),
      ),
      findsOneWidget,
    );
  });

  testWidgets('UIR-03 · HU-16 · un pago que la API no acepta muestra su '
      'mensaje y no cierra la hoja', (tester) async {
    cards.error = const ApiException(
      400,
      ApiErrorCode.validationFailed,
      'Revisa los datos marcados',
      fields: {'amount': 'El pago no puede ser mayor que el saldo usado'},
    );
    await open(tester, const CardDetailScreen(cardId: 1));
    await tapKey(tester, 'card-pay');
    await tester.enterText(find.byKey(const Key('pay-amount')), '100');
    await tapKey(tester, 'pay-save');

    expect(
      find.descendant(
        of: find.byKey(const Key('pay-error')),
        matching: find.text('El pago no puede ser mayor que el saldo usado'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('pay-save')), findsOneWidget);
  });

  testWidgets('UIR-04 · HU-19 · sin red, eliminar una deuda avisa y la deja '
      'en su detalle', (tester) async {
    debts.error = const NetworkException();
    await open(tester, const DebtDetailScreen(debtId: 1));
    await tapKey(tester, 'debt-delete');
    await tapKey(tester, 'debt-delete-confirm');

    expect(find.text(NetworkException.message), findsOneWidget);
    expect(find.byKey(const Key('debt-remaining-value')), findsOneWidget);
  });

  testWidgets('UIR-05 · HU-13 · HU-19 · con la copia guardada, Inicio avisa '
      'en tarjetas y deudas y Reintentar vuelve a leer la API', (tester) async {
    cards.isOffline = true;
    debts.isOffline = true;
    await open(
      tester,
      const Column(children: [CardsSection(), DebtsSection()]),
    );

    expect(find.byKey(const Key('cards-offline')), findsOneWidget);
    expect(find.byKey(const Key('debts-offline')), findsOneWidget);
    expect(find.text(AppStrings.es.savedCopyNotice), findsNWidgets(2));
    // La copia se sigue viendo.
    expect(find.text('Oro'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('cards-offline')),
        matching: find.text(AppStrings.es.retry),
      ),
    );
    await tester.pumpAndSettle();
    expect(cards.syncs, 1);
  });

  testWidgets('UIR-07 · HU-16 · anular un pago guardado en la cuenta '
      'explica que todavía no se puede (S5-11, #211)', (tester) async {
    cards
      ..error = const ValidationException(CardProvider.cancelUnavailable)
      ..payments = [
        Movement(
          id: 9,
          amount: -500,
          description: 'Pago Oro',
          category: 'Pago',
          date: DateTime(2026, 12, 1),
          type: MovementType.payment,
          cardId: 1,
        ),
      ];
    await open(tester, const CardDetailScreen(cardId: 1));
    await tapKey(tester, 'payment-cancel-0');
    await tapKey(tester, 'cancel-payment-confirm');

    expect(find.text(CardProvider.cancelUnavailable), findsOneWidget);
    expect(find.byKey(const Key('payment-row-0')), findsOneWidget);
  });

  testWidgets('UIR-06 · HU-13 · con la API al día no hay aviso', (
    tester,
  ) async {
    await open(
      tester,
      const Column(children: [CardsSection(), DebtsSection()]),
    );
    expect(find.byKey(const Key('cards-offline')), findsNothing);
    expect(find.byKey(const Key('debts-offline')), findsNothing);
  });
}
