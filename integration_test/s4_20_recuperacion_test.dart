// S4-20 · Recuperar acceso en la app real (HU-32).
//
// Corre a 390 × 844 pt con el tema de KoPay, FakeAuthApi y
// FakeRecoveryApi: pedir código, código vencido, demasiados intentos,
// otro código y contraseña cambiada de vuelta en Iniciar sesión. Guarda
// una captura por paso y falla si hay un desborde.
//
//   flutter test integration_test/s4_20_recuperacion_test.dart -d macos

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kopay/main.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/screens/login_screen.dart';
import 'package:kopay/services/fake_auth_api.dart';
import 'package:kopay/services/fake_recovery_api.dart';
import 'package:kopay/services/recovery_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:provider/provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.testTextInput.register();

  final boundary = GlobalKey();
  final outDir = Directory('${Directory.systemTemp.path}/kopay_s4_20')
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

  Future<void> cambiar(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(const Key('recover-code')), code);
    await tester.enterText(
      find.byKey(const Key('recover-password')),
      'nueva2026',
    );
    await tap(tester, 'recover-submit');
  }

  testWidgets('S4-20 · Recuperar acceso con éxito, error y expiración', (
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

    final recovery = FakeRecoveryApi(accounts: {'ana@mail.com'});
    final session = SessionProvider(
      api: FakeAuthApi(),
      store: MemorySessionStore(),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<SessionProvider>.value(value: session),
            Provider<RecoveryApi>.value(value: recovery),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildKopayTheme(),
            home: const LoginScreen(),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('login-email')),
      'ana@mail.com',
    );
    await shot(tester, '1-login-olvide');

    await tap(tester, 'login-forgot');
    await shot(tester, '2-pedir-codigo');

    await tap(tester, 'recover-send');
    await shot(tester, '3-codigo-enviado');

    final viejo = recovery.codes['ana@mail.com']!;
    recovery.expire('ana@mail.com');
    await cambiar(tester, viejo);
    expect(find.text(FakeRecoveryApi.invalidCode), findsOneWidget);
    await shot(tester, '4-codigo-vencido');

    await tap(tester, 'recover-resend');
    for (var i = 0; i < 5; i++) {
      await cambiar(tester, '00000$i');
    }
    await cambiar(tester, recovery.codes['ana@mail.com']!);
    expect(find.text(FakeRecoveryApi.tooManyAttempts), findsOneWidget);
    await shot(tester, '5-demasiados-intentos');

    await tap(tester, 'recover-resend');
    await cambiar(tester, recovery.codes['ana@mail.com']!);
    expect(find.byKey(const Key('login-info')), findsOneWidget);
    await shot(tester, '6-contrasena-cambiada');

    // ignore: avoid_print
    print('OVERFLOWS=${overflows.isEmpty ? 'ninguno' : overflows.join(' | ')}');
    // ignore: avoid_print
    print('CAPTURAS=${outDir.path}');
    expect(overflows, isEmpty);
  });
}
