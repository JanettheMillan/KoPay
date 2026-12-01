import 'package:http/http.dart' as http;

import '../models/card_model.dart';
import 'api_http.dart';
import 'movements_api.dart';

/// Tarjeta como la guarda la API: su `id` en el servidor (UUID), la
/// `version` para detectar cambios de otro dispositivo (HU-36) y los
/// datos, sin `id` local.
typedef RemoteCard = ({String remoteId, int version, CardModel card});

/// `/api/cards` (contrato §3.14, S5-04). Igual que `IncomesApi`: cada
/// método recibe el token de acceso, que quien llama obtiene con
/// `SessionProvider.authorized`. Lanza `ApiException` o
/// `NetworkException`.
abstract class CardsApi {
  /// Tarjetas de la cuenta, en el orden en que se registraron.
  Future<List<RemoteCard>> list(String accessToken);

  /// Registra una tarjeta. Responde con `version` 1.
  Future<RemoteCard> create(String accessToken, CardModel card);

  /// Cambia la tarjeta [remoteId]. Con [version] vieja la API responde
  /// `409 VERSION_CONFLICT` sin cambiar nada.
  Future<RemoteCard> update(
    String accessToken,
    String remoteId,
    CardModel card, {
    int? version,
  });

  /// Borra la tarjeta. Sus pagos quedan sin tarjeta (S2-15).
  Future<void> delete(String accessToken, String remoteId);

  /// Pagos de la tarjeta [remoteId], del más reciente al más antiguo
  /// (`GET /api/cards/:id/payments`, §3.16, S5-11).
  Future<List<RemoteMovement>> payments(String accessToken, String remoteId);

  /// Registra un pago (`POST /api/cards/:id/payments`, §3.16, S5-11). El
  /// pago y el descuento del saldo ocurren en una sola transacción de la
  /// API, que responde los dos.
  Future<({RemoteMovement payment, RemoteCard card})> pay(
    String accessToken,
    String remoteId, {
    required double amount,
    required DateTime date,
    String? note,
  });
}

/// [CardsApi] por HTTP, con el envío común de [ApiHttp].
class HttpCardsApi implements CardsApi {
  HttpCardsApi({
    http.Client? client,
    Uri? baseUrl,
    Duration timeout = const Duration(seconds: 10),
  }) : _http = ApiHttp(client: client, baseUrl: baseUrl, timeout: timeout);

  final ApiHttp _http;

  @override
  Future<List<RemoteCard>> list(String accessToken) async {
    final body = await _http.send('GET', '/api/cards', token: accessToken);
    return ApiHttp.parse(
      () => (body['cards'] as List)
          .map((c) => fromApi(c as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<RemoteCard> create(String accessToken, CardModel card) async {
    final body = await _http.send(
      'POST',
      '/api/cards',
      token: accessToken,
      body: toApi(card),
    );
    return ApiHttp.parse(() => fromApi(body['card'] as Map<String, dynamic>));
  }

  @override
  Future<RemoteCard> update(
    String accessToken,
    String remoteId,
    CardModel card, {
    int? version,
  }) async {
    final body = await _http.send(
      'PUT',
      '/api/cards/${Uri.encodeComponent(remoteId)}',
      token: accessToken,
      body: {...toApi(card), 'version': ?version},
    );
    return ApiHttp.parse(() => fromApi(body['card'] as Map<String, dynamic>));
  }

  @override
  Future<void> delete(String accessToken, String remoteId) async {
    await _http.send(
      'DELETE',
      '/api/cards/${Uri.encodeComponent(remoteId)}',
      token: accessToken,
    );
  }

  @override
  Future<List<RemoteMovement>> payments(
    String accessToken,
    String remoteId,
  ) async {
    final body = await _http.send(
      'GET',
      '/api/cards/${Uri.encodeComponent(remoteId)}/payments',
      token: accessToken,
    );
    return ApiHttp.parse(
      () => (body['payments'] as List)
          .map((p) => HttpMovementsApi.fromApi(p as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<({RemoteMovement payment, RemoteCard card})> pay(
    String accessToken,
    String remoteId, {
    required double amount,
    required DateTime date,
    String? note,
  }) async {
    final body = await _http.send(
      'POST',
      '/api/cards/${Uri.encodeComponent(remoteId)}/payments',
      token: accessToken,
      body: {'amount': amount, 'date': _day(date), 'note': note},
    );
    return ApiHttp.parse(
      () => (
        payment: HttpMovementsApi.fromApi(
          body['payment'] as Map<String, dynamic>,
        ),
        card: fromApi(body['card'] as Map<String, dynamic>),
      ),
    );
  }

  /// Cierra las conexiones si el cliente lo creó esta clase.
  void close() => _http.close();

  /// Cuerpo de `POST` y `PUT` (§3.14). `available` no se manda: lo
  /// calcula la API.
  static Map<String, Object?> toApi(CardModel c) => {
    'name': c.name,
    'bank': c.bank,
    'creditLimit': c.creditLimit,
    'usedBalance': c.usedBalance,
    'cutDay': c.cutDay,
    'paymentDay': c.paymentDay,
    'minimumPayment': c.minimumPayment,
  };

  /// Tarjeta de la API.
  static RemoteCard fromApi(Map<String, dynamic> map) => (
    remoteId: map['id'] as String,
    version: (map['version'] as num).toInt(),
    card: CardModel(
      name: map['name'] as String,
      bank: map['bank'] as String,
      creditLimit: (map['creditLimit'] as num).toDouble(),
      usedBalance: (map['usedBalance'] as num).toDouble(),
      cutDay: (map['cutDay'] as num).toInt(),
      paymentDay: (map['paymentDay'] as num).toInt(),
      minimumPayment: (map['minimumPayment'] as num? ?? 0).toDouble(),
    ),
  );

  /// Fecha como `AAAA-MM-DD`, para que no cambie de día por la zona
  /// horaria.
  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
