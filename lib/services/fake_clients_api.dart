import '../models/accountant_client.dart';
import '../models/movement_model.dart';
import 'auth_api.dart';
import 'clients_api.dart';
import 'fake_accountants_api.dart';

/// [ClientsApi] en memoria que responde como el contrato §3.10, para las
/// pruebas y el recorrido sin servidor (S5-12). **No se conecta a nada.**
///
/// Lee los permisos de [grants], la misma [FakeAccountantsApi] con la que
/// la persona autoriza o revoca en Ajustes: así el contador [accountantEmail]
/// ve a [client] solo mientras tenga un permiso vigente (HU-38, HU-41), y
/// sin permiso recibe `403` como la API.
class FakeClientsApi implements ClientsApi {
  FakeClientsApi({
    required this.grants,
    required this.accountantEmail,
    required this.client,
    this.records = const [],
  });

  final FakeAccountantsApi grants;
  final String accountantEmail;

  /// La persona que puede autorizar al contador.
  final ClientInfo client;

  /// Movimientos e ingresos de [client], con los ingresos como movimientos
  /// positivos (`Income.toMovement`), como los manda la API.
  final List<Movement> records;

  static const _forbidden = ApiException(
    403,
    ApiErrorCode.forbidden,
    'No tienes acceso a los datos de esta persona',
  );

  /// Fecha del permiso vigente, o `null` si no hay.
  DateTime? get _grantedAt {
    for (final g in grants.grants) {
      if (g.accountantEmail == accountantEmail) return g.grantedAt;
    }
    return null;
  }

  void _check(String clientId) {
    if (clientId != client.id || _grantedAt == null) throw _forbidden;
  }

  @override
  Future<List<ClientInfo>> list(String accessToken) async {
    final grantedAt = _grantedAt;
    if (grantedAt == null) return const [];
    return [
      ClientInfo(
        id: client.id,
        name: client.name,
        email: client.email,
        grantedAt: grantedAt.toLocal(),
      ),
    ];
  }

  @override
  Future<PeriodSummary> summary(
    String accessToken,
    String clientId,
    DateTime month,
  ) async {
    _check(clientId);
    return PeriodSummary.of(records, month);
  }

  @override
  Future<List<Movement>> movements(
    String accessToken,
    String clientId,
    DateTime month,
  ) async {
    _check(clientId);
    return records
        .where((m) => m.date.year == month.year && m.date.month == month.month)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }
}
