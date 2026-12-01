import 'package:http/http.dart' as http;

import '../models/debt_model.dart';
import 'api_http.dart';
import 'movements_api.dart';

/// Deuda como la guarda la API: su `id` en el servidor (UUID), la
/// `version` (HU-36) y los datos, sin `id` local.
typedef RemoteDebt = ({String remoteId, int version, DebtModel debt});

/// `/api/debts` (contrato §3.15, S5-04), igual que `CardsApi`. El
/// `status` lo pone la API según el saldo (HU-21).
abstract class DebtsApi {
  /// Deudas de la cuenta, de la que vence antes a la que vence después.
  Future<List<RemoteDebt>> list(String accessToken);

  /// Registra una deuda. Responde con `version` 1.
  Future<RemoteDebt> create(String accessToken, DebtModel debt);

  /// Cambia la deuda [remoteId]. Con [version] vieja la API responde
  /// `409 VERSION_CONFLICT` sin cambiar nada.
  Future<RemoteDebt> update(
    String accessToken,
    String remoteId,
    DebtModel debt, {
    int? version,
  });

  /// Borra la deuda. Sus pagos quedan sin deuda (S2-15).
  Future<void> delete(String accessToken, String remoteId);

  /// Pagos de la deuda [remoteId], del más reciente al más antiguo
  /// (`GET /api/debts/:id/payments`, §3.16, S5-11).
  Future<List<RemoteMovement>> payments(String accessToken, String remoteId);

  /// Registra un pago (`POST /api/debts/:id/payments`, §3.16, S5-11). El
  /// pago y el descuento del saldo ocurren en una sola transacción de la
  /// API, que responde los dos.
  Future<({RemoteMovement payment, RemoteDebt debt})> pay(
    String accessToken,
    String remoteId, {
    required double amount,
    required DateTime date,
    String? note,
  });
}

/// [DebtsApi] por HTTP, con el envío común de [ApiHttp].
class HttpDebtsApi implements DebtsApi {
  HttpDebtsApi({
    http.Client? client,
    Uri? baseUrl,
    Duration timeout = const Duration(seconds: 10),
  }) : _http = ApiHttp(client: client, baseUrl: baseUrl, timeout: timeout);

  final ApiHttp _http;

  @override
  Future<List<RemoteDebt>> list(String accessToken) async {
    final body = await _http.send('GET', '/api/debts', token: accessToken);
    return ApiHttp.parse(
      () => (body['debts'] as List)
          .map((d) => fromApi(d as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<RemoteDebt> create(String accessToken, DebtModel debt) async {
    final body = await _http.send(
      'POST',
      '/api/debts',
      token: accessToken,
      body: toApi(debt),
    );
    return ApiHttp.parse(() => fromApi(body['debt'] as Map<String, dynamic>));
  }

  @override
  Future<RemoteDebt> update(
    String accessToken,
    String remoteId,
    DebtModel debt, {
    int? version,
  }) async {
    final body = await _http.send(
      'PUT',
      '/api/debts/${Uri.encodeComponent(remoteId)}',
      token: accessToken,
      body: {...toApi(debt), 'version': ?version},
    );
    return ApiHttp.parse(() => fromApi(body['debt'] as Map<String, dynamic>));
  }

  @override
  Future<void> delete(String accessToken, String remoteId) async {
    await _http.send(
      'DELETE',
      '/api/debts/${Uri.encodeComponent(remoteId)}',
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
      '/api/debts/${Uri.encodeComponent(remoteId)}/payments',
      token: accessToken,
    );
    return ApiHttp.parse(
      () => (body['payments'] as List)
          .map((p) => HttpMovementsApi.fromApi(p as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<({RemoteMovement payment, RemoteDebt debt})> pay(
    String accessToken,
    String remoteId, {
    required double amount,
    required DateTime date,
    String? note,
  }) async {
    final body = await _http.send(
      'POST',
      '/api/debts/${Uri.encodeComponent(remoteId)}/payments',
      token: accessToken,
      body: {'amount': amount, 'date': _day(date), 'note': note},
    );
    return ApiHttp.parse(
      () => (
        payment: HttpMovementsApi.fromApi(
          body['payment'] as Map<String, dynamic>,
        ),
        debt: fromApi(body['debt'] as Map<String, dynamic>),
      ),
    );
  }

  /// Cierra las conexiones si el cliente lo creó esta clase.
  void close() => _http.close();

  /// Cuerpo de `POST` y `PUT` (§3.15). La fecha va como `AAAA-MM-DD`,
  /// como en los movimientos, para que no cambie de día por la zona
  /// horaria. `status` no se manda: lo pone la API.
  static Map<String, Object?> toApi(DebtModel d) => {
    'name': d.name,
    'monthlyPayment': d.monthlyPayment,
    'remainingBalance': d.remainingBalance,
    'dueDate': _day(d.dueDate),
  };

  /// Deuda de la API. La fecha se toma por su día en UTC, el mismo que
  /// se envió.
  static RemoteDebt fromApi(Map<String, dynamic> map) {
    final utc = DateTime.parse(map['dueDate'] as String).toUtc();
    return (
      remoteId: map['id'] as String,
      version: (map['version'] as num).toInt(),
      debt: DebtModel(
        name: map['name'] as String,
        monthlyPayment: (map['monthlyPayment'] as num).toDouble(),
        remainingBalance: (map['remainingBalance'] as num).toDouble(),
        dueDate: DateTime(utc.year, utc.month, utc.day),
        status: DebtStatus.fromName(map['status'] as String?),
      ),
    );
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
