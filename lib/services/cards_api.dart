import 'package:http/http.dart' as http;

import '../models/card_model.dart';
import 'api_http.dart';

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
}
