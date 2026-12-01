// S4-10 · Perfil y estados de sesión en la app real (HU-31, HU-33).
//
// Corre a 390 × 844 pt con el tema de KoPay y FakeAuthApi: perfil con su
// rol, sin conexión, sigue sin conexión, reintento correcto, confirmación
// de Cerrar sesión y regreso a Iniciar sesión. Al final repite el perfil
// a 320 × 568 pt con un nombre largo. Guarda una captura por paso y falla
// si hay un desborde.
//
//   flutter test integration_test/s4_10_perfil_sesion_test.dart -d macos

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kopay/main.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/screens/session_gate.dart';
import 'package:kopay/screens/settings_screen.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/fake_auth_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:provider/provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.testTextInput.register();

  final boundary = GlobalKey();
  final outDir = Directory('${Directory.systemTemp.path}/kopay_s4_10')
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

  Future<SessionProvider> open(
    WidgetTester tester,
    FakeAuthApi api, {
    required String name,
    required String email,
  }) async {
    await api.register(name: name, email: email, password: 'kopay2026');
    final session = SessionProvider(api: api, store: MemorySessionStore());
    await session.login(email: email, password: 'kopay2026');
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MultiProvider(
          key: UniqueKey(),
          providers: [
            Provider<AuthApi>.value(value: api),
            ChangeNotifierProvider<SessionProvider>.value(value: session),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildKopayTheme(),
            home: const SessionGate(home: Scaffold(body: SettingsScreen())),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('S4-10 · Perfil, sin conexión y cerrar sesión', (tester) async {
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

    final api = FakeAuthApi();
    final session = await open(
      tester,
      api,
      name: 'Ana López',
      email: 'ana@mail.com',
    );
    expect(find.text('Usuario'), findsOneWidget);
    await shot(tester, '1-perfil');

    // La API no responde al confirmar la sesión guardada.
    api.failNextWith(const NetworkException());
    await session.restore();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-offline')), findsOneWidget);
    await shot(tester, '2-sin-conexion');

    api.failNextWith(const NetworkException());
    await tap(tester, 'account-retry');
    expect(find.text('Sigue sin conexión. Intenta más tarde.'), findsOneWidget);
    await shot(tester, '3-sigue-sin-conexion');

    await tap(tester, 'account-retry');
    expect(find.byKey(const Key('account-offline')), findsNothing);

    await tap(tester, 'account-logout');
    expect(find.text('¿Cerrar sesión?'), findsOneWidget);
    await shot(tester, '4-confirmar-cerrar');

    await tap(tester, 'logout-confirm');
    expect(find.byKey(const Key('login-title')), findsOneWidget);
    await shot(tester, '5-iniciar-sesion');

    // Pantalla angosta con un nombre largo.
    tester.view.physicalSize = const Size(960, 1704);
    final narrow = await open(
      tester,
      FakeAuthApi(),
      name: 'María Fernanda de los Ángeles Rodríguez Hernández',
      email: 'maria.fernanda.rodriguez.hernandez@universidad.edu.mx',
    );
    expect(narrow.isSignedIn, isTrue);
    await shot(tester, '6-perfil-320');

    // ignore: avoid_print
    print('OVERFLOWS=${overflows.isEmpty ? 'ninguno' : overflows.join(' | ')}');
    // ignore: avoid_print
    print('CAPTURAS=${outDir.path}');
    expect(overflows, isEmpty);
  });
}
