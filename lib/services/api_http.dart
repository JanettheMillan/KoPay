import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'auth_api.dart';

/// Envío HTTP común de los clientes de la API (contrato §2), con las
/// mismas reglas que `HttpAuthApi` (S4-07):
/// - Un error `{ error, code, fields? }` es [ApiException].
/// - Sin red, tiempo agotado o una respuesta que no es JSON (o no tiene la
///   forma del contrato) es [NetworkException].
///
/// Lo usan `HttpAccountantsApi` (S4-11) y `HttpRecoveryApi` (S4-20).
class ApiHttp {
  ApiHttp({
    http.Client? client,
    Uri? baseUrl,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       baseUrl = baseUrl ?? ApiConfig.baseUrl;

  final http.Client _client;
  final bool _ownsClient;

  /// Dirección de la API, por ejemplo `http://10.0.2.2:3000`.
  final Uri baseUrl;
  final Duration timeout;

  /// Hace la petición y devuelve el cuerpo JSON de una respuesta 2xx
  /// (vacío en `204`).
  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Map<String, Object?>? body,
    String? token,
  }) async {
    final request = http.Request(
      method,
      baseUrl.replace(path: '${baseUrl.path}$path'),
    )..headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw const NetworkException();
    } on http.ClientException {
      throw const NetworkException();
    }

    if (response.statusCode == 204) return const {};
    final Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const NetworkException();
      json = decoded;
    } on FormatException {
      throw const NetworkException();
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return json;
    throw ApiException.fromBody(response.statusCode, json);
  }

  /// Lee una respuesta 2xx; si no tiene la forma del contrato es como si
  /// no fuera JSON.
  static T parse<T>(T Function() read) {
    try {
      return read();
    } on TypeError {
      throw const NetworkException();
    } on FormatException {
      throw const NetworkException();
    }
  }

  /// Cierra las conexiones si el cliente lo creó esta clase.
  void close() {
    if (_ownsClient) _client.close();
  }
}
