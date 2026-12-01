# S5-16 · Registro de instalación del APK

Formato de la [guía de evidencias](../../guia-de-evidencias.md), §3.

```text
Caso: S5-16 · Instalar y abrir el APK de entrega
Fecha y hora: 1 de diciembre de 2026, 16:28 (hora del dispositivo)
Responsable: Rubén (RuAbogado)
Versión o commit: KoPay 1.0.0 (versionCode 1), develop en 0357383
APK: kopay-1.0.0-0357383.apk, 52.9 MB, SHA-256 158016cd923b9c8d747cc37b591865b3cb7bcc52e38c485a049dca2eaa3ed34b
  Paquete com.kodisof.kopay, minSdk 24, targetSdk 36
  Firmado con la llave de entrega (certificado SHA-256 179e8ef9…8fae3d, apksigner verify)
  Compilado con --dart-define-from-file=config/prod.json --obfuscate --split-debug-info (símbolos guardados fuera del repo)
Dispositivo y sistema: emulador Android, Pixel 7 (sdk_gphone64_arm64), Android 15 (API 35), arm64-v8a, imagen Google APIs
API: https://kopay-api-production.up.railway.app (Railway)
Datos usados: cuenta de prueba creada para este caso (apk.s516.12011628@kopay.test), sin datos personales
Pasos realizados:
  1. adb install -r kopay-1.0.0-0357383.apk → Success
  2. Abrir KoPay → pantalla Iniciar sesión (sin sesión guardada)
  3. Crear cuenta con nombre, correo y contraseña de prueba
  4. Iniciar sesión con esa cuenta
Resultado esperado: el APK instala, abre sin cerrarse, y registro e inicio de sesión funcionan contra la API publicada
Resultado observado: instala (Success), abre en 1.9 s (am start -W), sin errores FATAL en logcat; la cuenta se crea en la API y el inicio de sesión abre Inicio con el mes en curso vacío
Estado: Aprobado
Evidencia: apk-instalacion-2026-12-01-abre.png, apk-instalacion-2026-12-01-inicio.png
Issue de defecto, si aplica: ninguno
```

**Pendiente:** repetir la instalación en un teléfono Android físico con el APK final de `main` (`v1.0.0`, #103), antes de la demo ([guion-demo.md](../../guion-demo.md), P-1).
