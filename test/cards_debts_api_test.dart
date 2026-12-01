// S5-10 · Clientes HTTP de tarjetas y deudas (HU-13 a HU-15, HU-19,
// HU-21, HU-36).
//
// Sin red: MockClient responde como /api/cards y /api/debts (contrato
// §3.14 y §3.15). El plan de pruebas no tiene casos de estos clientes;
// CDA-01 a CDA-07 son pruebas nuevas, anotadas en el PR de S5-10. CDA-08 a
// CDA-10 son de los pagos (§3.16, S5-11).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/cards_api.dart';
import 'package:kopay/services/debts_api.dart';

final _base = Uri.parse('http://api.prueba:3000');

http.Response _json(int status, Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _apiCard({int version = 1, num used = 4500.5}) => {
  'id': 'd5e6',
  'name': 'Oro',
  'bank': 'BBVA',
  'creditLimit': 20000,
  'usedBalance': used,
  'available': 20000 - used,
  'cutDay': 5,
  'paymentDay': 25,
  'minimumPayment': 900,
  'version': version,
  'createdAt': '2026-11-27T18:30:00.000Z',
  'updatedAt': '2026-11-27T18:30:00.000Z',
};

Map<String, Object?> _apiDebt({
  int version = 1,
  num remaining = 42000,
  String status = 'pending',
}) => {
  'id': 'e7f8',
  'name': 'Préstamo auto',
  'monthlyPayment': 3500,
  'remainingBalance': remaining,
  'dueDate': '2026-12-10T00:00:00.000Z',
  'status': status,
  'version': version,
  'createdAt': '2026-11-27T18:30:00.000Z',
  'updatedAt': '2026-11-27T18:30:00.000Z',
};

/// Cliente que responde [response] y guarda las peticiones.
(MockClient, List<http.Request>) _answering(http.Response response) {
  final requests = <http.Request>[];
  return (
    MockClient((r) async {
      requests.add(r);
      return response;
    }),
    requests,
  );
}

const _oro = CardModel(
  id: 7,
  name: 'Oro',
  bank: 'BBVA',
  creditLimit: 20000,
  usedBalance: 4500.5,
  cutDay: 5,
  paymentDay: 25,
  minimumPayment: 900,
);

final _auto = DebtModel(
  id: 3,
  name: 'Préstamo auto',
  monthlyPayment: 3500,
  remainingBalance: 42000,
  dueDate: DateTime(2026, 12, 10, 22, 30),
);

void main() {
  test('CDA-01 · HU-13 · list lee las tarjetas con su versión y sin id '
      'local', () async {
    final (client, requests) = _answering(
      _json(200, {
        'cards': [_apiCard(version: 3)],
      }),
    );
    final api = HttpCardsApi(client: client, baseUrl: _base);

    final cards = await api.list('tok');

    expect(requests.single.method, 'GET');
    expect(requests.single.url.toString(), 'http://api.prueba:3000/api/cards');
    expect(requests.single.headers['Authorization'], 'Bearer tok');
    final card = cards.single;
    expect(card.remoteId, 'd5e6');
    expect(card.version, 3);
    expect(card.card.id, isNull);
    expect(card.card.name, 'Oro');
    expect(card.card.usedBalance, 4500.5);
    expect(card.card.available, 15499.5);
    expect(card.card.minimumPayment, 900);
  });

  test('CDA-02 · HU-13 · create manda los campos del contrato y no manda '
      'id ni disponible', () async {
    final (client, requests) = _answering(_json(201, {'card': _apiCard()}));
    final api = HttpCardsApi(client: client, baseUrl: _base);

    final created = await api.create('tok', _oro);

    expect(requests.single.method, 'POST');
    expect(jsonDecode(requests.single.body), {
      'name': 'Oro',
      'bank': 'BBVA',
      'creditLimit': 20000,
      'usedBalance': 4500.5,
      'cutDay': 5,
      'paymentDay': 25,
      'minimumPayment': 900,
    });
    expect(created.version, 1);
  });

  test('CDA-03 · HU-14 · HU-36 · update manda la versión leída; una versión '
      'vieja llega como 409 con su mensaje', () async {
    final (client, requests) = _answering(
      _json(409, {
        'error': 'La tarjeta cambió en otro dispositivo. Vuelve a cargarla.',
        'code': 'VERSION_CONFLICT',
      }),
    );
    final api = HttpCardsApi(client: client, baseUrl: _base);

    await expectLater(
      api.update('tok', 'd5e6', _oro, version: 2),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having(
              (e) => e.displayMessage,
              'displayMessage',
              'La tarjeta cambió en otro dispositivo. Vuelve a cargarla.',
            ),
      ),
    );
    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/api/cards/d5e6');
    expect(jsonDecode(requests.single.body)['version'], 2);
  });

  test(
    'CDA-04 · HU-15 · delete usa DELETE /api/cards/:id y acepta 204',
    () async {
      final (client, requests) = _answering(http.Response('', 204));
      final api = HttpCardsApi(client: client, baseUrl: _base);

      await api.delete('tok', 'd5e6');

      expect(requests.single.method, 'DELETE');
      expect(requests.single.url.path, '/api/cards/d5e6');
    },
  );

  test('CDA-05 · HU-19 · HU-21 · las deudas mandan la fecha AAAA-MM-DD sin '
      'estado y leen el estado de la API', () async {
    final (client, requests) = _answering(
      _json(201, {'debt': _apiDebt(remaining: 0, status: 'paid')}),
    );
    final api = HttpDebtsApi(client: client, baseUrl: _base);

    final created = await api.create('tok', _auto);

    expect(requests.single.url.path, '/api/debts');
    expect(jsonDecode(requests.single.body), {
      'name': 'Préstamo auto',
      'monthlyPayment': 3500,
      'remainingBalance': 42000,
      'dueDate': '2026-12-10',
    });
    expect(created.debt.dueDate, DateTime(2026, 12, 10));
    expect(created.debt.status, DebtStatus.paid);
    expect(created.debt.id, isNull);
  });

  test(
    'CDA-06 · HU-19 · un 400 de la deuda trae el mensaje del campo',
    () async {
      final (client, _) = _answering(
        _json(400, {
          'error': 'Revisa los datos marcados',
          'code': 'VALIDATION_FAILED',
          'fields': {'name': 'El nombre puede tener hasta 40 caracteres'},
        }),
      );
      final api = HttpDebtsApi(client: client, baseUrl: _base);

      await expectLater(
        api.update('tok', 'e7f8', _auto, version: 1),
        throwsA(
          isA<ApiException>().having(
            (e) => e.displayMessage,
            'displayMessage',
            'El nombre puede tener hasta 40 caracteres',
          ),
        ),
      );
    },
  );

  test('CDA-07 · HU-13 · HU-19 · sin red o una respuesta sin la forma del '
      'contrato es NetworkException', () async {
    final sinRed = HttpCardsApi(
      client: MockClient((_) async => throw http.ClientException('sin red')),
      baseUrl: _base,
    );
    await expectLater(sinRed.list('tok'), throwsA(isA<NetworkException>()));

    final (client, _) = _answering(_json(200, {'debts': 'nada'}));
    final rara = HttpDebtsApi(client: client, baseUrl: _base);
    await expectLater(rara.list('tok'), throwsA(isA<NetworkException>()));
  });

  Map<String, Object?> apiPayment({String? cardId, String? debtId}) => {
    'id': 'b1c2',
    'amount': -500.5,
    'description': 'Pago Oro',
    'category': 'Pago',
    'date': '2026-12-01T00:00:00.000Z',
    'note': 'nov',
    'type': 'payment',
    'cardId': cardId,
    'debtId': debtId,
    'version': 1,
    'createdAt': '2026-12-01T18:30:00.000Z',
    'updatedAt': '2026-12-01T18:30:00.000Z',
  };

  test('CDA-08 · HU-16 · pay manda monto positivo, fecha AAAA-MM-DD y nota, '
      'y lee el pago y la tarjeta con su saldo nuevo', () async {
    final (client, requests) = _answering(
      _json(201, {
        'payment': apiPayment(cardId: 'd5e6'),
        'card': _apiCard(version: 2, used: 4000),
      }),
    );
    final api = HttpCardsApi(client: client, baseUrl: _base);

    final saved = await api.pay(
      'tok',
      'd5e6',
      amount: 500.5,
      date: DateTime(2026, 12, 1, 23, 50),
      note: 'nov',
    );

    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/cards/d5e6/payments');
    expect(jsonDecode(requests.single.body), {
      'amount': 500.5,
      'date': '2026-12-01',
      'note': 'nov',
    });
    expect(saved.payment.remoteId, 'b1c2');
    expect(saved.payment.movement.amount, -500.5);
    expect(saved.payment.movement.type, MovementType.payment);
    expect(saved.payment.movement.date, DateTime(2026, 12, 1));
    expect(saved.card.card.usedBalance, 4000);
    expect(saved.card.version, 2);
  });

  test(
    'CDA-09 · HU-20 · HU-21 · el pago de una deuda trae la deuda pagada',
    () async {
      final (client, requests) = _answering(
        _json(201, {
          'payment': apiPayment(debtId: 'e7f8'),
          'debt': _apiDebt(version: 4, remaining: 0, status: 'paid'),
        }),
      );
      final api = HttpDebtsApi(client: client, baseUrl: _base);

      final saved = await api.pay(
        'tok',
        'e7f8',
        amount: 500.5,
        date: DateTime(2026, 12, 1),
      );

      expect(requests.single.url.path, '/api/debts/e7f8/payments');
      expect(saved.debt.debt.status, DebtStatus.paid);
      expect(saved.debt.version, 4);
    },
  );

  test('CDA-10 · HU-16 · payments lee el historial; un pago mayor que el saldo '
      'llega como 400 con su mensaje', () async {
    final (client, requests) = _answering(
      _json(200, {
        'payments': [apiPayment(cardId: 'd5e6')],
      }),
    );
    final pagos = await HttpCardsApi(
      client: client,
      baseUrl: _base,
    ).payments('tok', 'd5e6');
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/api/cards/d5e6/payments');
    expect(pagos.single.movement.note, 'nov');

    final (bad, _) = _answering(
      _json(400, {
        'error': 'Revisa los datos marcados',
        'code': 'VALIDATION_FAILED',
        'fields': {'amount': 'El pago no puede ser mayor que el saldo usado'},
      }),
    );
    await expectLater(
      HttpCardsApi(
        client: bad,
        baseUrl: _base,
      ).pay('tok', 'd5e6', amount: 99999, date: DateTime(2026, 12, 1)),
      throwsA(
        isA<ApiException>().having(
          (e) => e.displayMessage,
          'mensaje',
          'El pago no puede ser mayor que el saldo usado',
        ),
      ),
    );
  });
}
