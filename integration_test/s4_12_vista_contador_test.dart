// S4-12 · Vista de contador en la app real (HU-37, HU-39, HU-42).
//
// Corre a 390 × 844 pt con el tema de KoPay, una sesión de contador
// guardada y una API de clientes en memoria: el contador entra a Clientes (sin navegación
// inferior ni botones para crear), abre un cliente, su historial de solo
// lectura, su cuenta y cierra sesión. Guarda una captura por paso y falla
// si hay un desborde.
//
//   flutter test integration_test/s4_12_vista_contador_test.dart -d macos

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kopay/data/accountant_sample_data.dart';
import 'package:kopay/main.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/screens/session_gate.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/clients_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:provider/provider.dart';

/// Clientes de ejemplo servidos como si vinieran de la API.
class _ClientsApi implements ClientsApi {
  final clients = accountantSampleClients();

  @override
  Future<List<ClientInfo>> list(String accessToken) async =>
      clients.map((c) => c.info).toList();

  @override
  Future<PeriodSummary> summary(
    String accessToken,
    String clientId,
    DateTime month,
  ) async => PeriodSummary.of(
    clients.firstWhere((c) => c.info.id == clientId).movements,
    month,
  );

  @override
  Future<List<Movement>> movements(
    String accessToken,
    String clientId,
    DateTime month,
  ) async =>
      clients.firstWhere((c) => c.info.id == clientId).movementsFor(month);
}

final carla = AuthUser(
  id: 'c-1',
  name: 'Carla Contadora',
  email: 'carla@conta.mx',
  role: 'accountant',
  createdAt: DateTime.utc(2026, 11, 26),
);

/// Confirma la sesión de Carla y acepta el cierre.
class _AuthApi implements AuthApi {
  @override
  Future<AuthUser> me(String accessToken) async => carla;

  @override
  Future<void> logout(String accessToken) async {}

  @override
  Future<AuthSession> refresh(String refreshToken) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<AuthUser> register({
    required String name,
    required String email,
    required String password,
  }) => throw UnimplementedError();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.testTextInput.register();

  final boundary = GlobalKey();
  final outDir = Directory('${Directory.systemTemp.path}/kopay_s4_12')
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
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('S4-12 · Vista de contador y cerrar sesión', (tester) async {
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

    final api = _AuthApi();
    final session = SessionProvider(
      api: api,
      store: MemorySessionStore(
        StoredSession(
          accessToken: 'acceso',
          accessExpiresAt: DateTime.now().add(const Duration(minutes: 10)),
          refreshToken: 'renovar',
          refreshExpiresAt: DateTime.now().add(const Duration(days: 30)),
          user: carla,
        ),
      ),
    );
    await session.restore();
    final clients = _ClientsApi();

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MultiProvider(
          providers: [
            Provider<AuthApi>.value(value: api),
            Provider<ClientsApi>.value(value: clients),
            ChangeNotifierProvider<SessionProvider>.value(value: session),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildKopayTheme(),
            home: const SessionGate(home: SizedBox()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    await shot(tester, '1-clientes');

    final first = clients.clients.first.info.id;
    await tap(tester, 'client-$first');
    expect(find.byType(FloatingActionButton), findsNothing);
    await shot(tester, '2-resumen');

    await tap(tester, 'summary-view-movements');
    expect(find.byKey(const Key('history-read-only')), findsOneWidget);
    await shot(tester, '3-historial');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, 'clients-account');
    expect(find.text('Contador'), findsOneWidget);
    await shot(tester, '4-cuenta');

    await tap(tester, 'account-logout');
    await tap(tester, 'logout-confirm');
    expect(find.byKey(const Key('login-title')), findsOneWidget);
    await shot(tester, '5-iniciar-sesion');

    // ignore: avoid_print
    print('OVERFLOWS=${overflows.isEmpty ? 'ninguno' : overflows.join(' | ')}');
    // ignore: avoid_print
    print('CAPTURAS=${outDir.path}');
    expect(overflows, isEmpty);
  });
}
