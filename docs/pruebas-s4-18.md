# Pruebas de Flutter autenticado y regresión

**Tarjeta:** S4-18 · [#84](https://github.com/JanettheMillan/KoPay/issues/84). **Historias:** HU-31 a HU-41.

## 1. Alcance

Se ejecutó la app Flutter con `flutter test`, sin dispositivo. Incluye la suite completa, las pruebas de punta a punta contra la API local con PostgreSQL y los casos nuevos de la sección 3.

## 2. Resultado por historia

«Aprobado» significa que las pruebas citadas se ejecutaron y pasaron.

| Historia | Qué se comprobó en la app | Casos | Resultado |
| :--- | :--- | :--- | :--- |
| HU-31 · Iniciar sesión | Acceso, errores, sesión guardada, renovación y vencimiento | UI-LOG-01 a UI-LOG-08, UI-AUTH, NAV-01 a NAV-03 y NAV-07, SES (`session_provider_test.dart`), PRF-01 a PRF-05, E2E-AUTH-02, E2E-AUTH-04, E2E-AUTH-06 a E2E-AUTH-08, APP-02 | **Aprobado** |
| HU-32 · Recuperar acceso | Pantalla de recuperación y sus errores | REC-01 a REC-10 (`recover_screen_test.dart`) | **Aprobado** con API simulada |
| HU-33 · Cerrar sesión | Confirmación, cierre y retorno al acceso | NAV-05, PRF-06 a PRF-09, GRD-11, VCO-03 | **Aprobado** |
| HU-34 · Proteger mis datos | Pantallas privadas y cambio de cuenta | GRD-01 a GRD-04, GRD-09, NAV-06, APP-01, APP-02, REM-08, REM-15, RIN-10, RIN-14, RCD-11, E2E-CD-03 | **Aprobado** |
| HU-35 · Servicio externo | La app no consulta ni muestra el tipo de cambio | — | **No comprobable** en la app (sección 5) |
| HU-36 · Sincronizar dispositivos | Lo guardado se ve desde otro cliente (tarjetas) | E2E-CD-03; los casos REM, RIN y RCD de la suite | **Aprobado** en lo ejecutado; falta en dos dispositivos reales |
| HU-37 · Acceder como contador | Cada rol llega a su vista | FUT-25, GRD-07, GRD-10, NAV-04, NAV-08, VCO-01, VCO-02, VCO-04, ACV-08 | **Aprobado** |
| HU-38 · Autorizar contador | Lista, consentimiento y errores | ACC-01 a ACC-04, ACC-07 a ACC-09 | **Aprobado** con API simulada |
| HU-39 · Clientes autorizados | Lista, vacío y error de red | ACV-01, ACV-06, ACV-07, CLA-01, CLA-06 | **Aprobado** con API simulada |
| HU-40 · Resumen y movimientos | Datos del cliente y mes elegido | ACV-02, ACV-03, CLA-02, CLA-03, CLA-05 | **Aprobado** con API simulada |
| HU-41 · Revocar acceso | Confirmación y efecto en la vista del contador | ACC-05, ACC-06, ACV-04, ACV-05, CLA-04 | **Aprobado** con API simulada |

HU-42 no está en la tarjeta; VCO-06 y ACV-03 comprueban además que la vista del contador no tiene botones de edición.

## 3. Casos nuevos

Están en `test/authenticated_app_test.dart`. Abren la app completa (`KopayApp`) con SQLite real en memoria. La API de acceso, la de contadores y la de clientes son simuladas.

| Caso | Historia | Qué se hace | Resultado esperado | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| FUT-25 (del plan) | HU-37 | Entrar desde la pantalla con una cuenta de usuario y después con una de contador | Cada una ve su navegación | Aprobado |
| APP-01 | HU-34, HU-37 | Entrar como usuario, cerrar sesión y entrar como contador en el mismo teléfono | No se ven la tarjeta ni la deuda de la cuenta de usuario | Aprobado |
| APP-02 (8 casos) | HU-31, HU-34 | Con una pantalla privada abierta, la API rechaza la sesión y su renovación | Vuelve a Iniciar sesión con el aviso; no queda la pantalla, ni al pulsar «atrás» | Aprobado en las 8 |

APP-02 se ejecuta en: Inicio, detalle de tarjeta, pago de tarjeta, detalle de deuda, formulario de gasto, formulario de tarjeta, formulario de deuda y Contadores autorizados.

**FUT-25** estaba omitido porque no existían el inicio de sesión ni la vista de contador.

### Comprobación de que las pruebas detectan fallos

Se introdujo cada defecto de forma temporal, se ejecutaron los 10 casos y se restauró el código.

| Defecto introducido | Casos que fallaron |
| :--- | :--- |
| Al cambiar la sesión no se cierran las pantallas abiertas | 7 de APP-02 (todas menos Inicio) |
| El contador entra a la vista de usuario | FUT-25 y APP-01 |
| Sin sesión se muestra la vista de usuario | Los 10 |

**Observación:** en el código de `lib/`, `RoleGuard` solo envuelve Contadores autorizados. Las demás pantallas privadas se quitan porque `SessionGate` cierra lo abierto al cambiar la sesión. Funciona hoy y APP-02 lo vigila en las pantallas listadas.

## 4. Ejecución

| Dato | Valor |
| :--- | :--- |
| Fecha | 1 de diciembre de 2026 |
| Responsable | `GleipM` |
| Versión | `develop` en `1f77497`, más las pruebas de esta tarjeta |
| Entorno | Windows 11, Flutter 3.50.1, Node 22.20.0, PostgreSQL 17.11 en una base local temporal |

| Ejecución | Resultado |
| :--- | :--- |
| `flutter test test/authenticated_app_test.dart` | 10 aprobadas, 0 fallidas |
| `flutter test` con los 17 archivos de acceso, sesión, roles y contador (lista abajo) | 177 aprobadas, 0 fallidas |
| `flutter test` (suite completa) | 619 aprobadas, 18 omitidas, 0 fallidas |
| `e2e_auth_api_test.dart` y `e2e_cards_debts_api_test.dart` con la API local y PostgreSQL (ejecutadas antes de #237 y #239, sobre `4e424b2`) | 11 aprobadas, 0 fallidas |
| `api_config_files_test.dart` con `config/dev.json` y con `config/prod.json` (incluye CFG-06) | 6 aprobadas en cada una |
| `flutter analyze` | 0 errores, 0 advertencias, 89 avisos informativos |

Los 17 archivos, todos en `test/` y terminados en `_test.dart`: `authenticated_app`, `role_guard`, `session_gate`, `account_section`, `auth_ui_states`, `auth_roles_limits`, `login_screen`, `register_screen`, `recover_screen`, `session_provider`, `session_store`, `http_auth_api`, `accountants_screen`, `accountant_view`, `accountant_api_view`, `accountant_preview` y `clients_api`.

### Las 18 omitidas de la suite completa

| Omitidas | Motivo | Ejecutadas aparte |
| :---: | :--- | :--- |
| 11 | Necesitan la API en ejecución (y 8 de ellas, PostgreSQL) | Sí: aprobadas |
| 5 | `e2e_contador_api_test.dart` (S5-12) necesita la API y credenciales de contador | No: no se ejecutaron en esta tarjeta |
| 1 | CFG-06 necesita un archivo de configuración | Sí: aprobada con `dev.json` y `prod.json` |
| 1 | UT-30: no existe la función de fecha relativa | No: sigue bloqueada |

La API local se levantó con `npm start` sobre una base vacía, como indica [casos-s3-18.md](casos-s3-18.md) (esa guía usa PostgreSQL 16).

## 5. Hallazgos y pendientes

- **No se encontraron defectos nuevos** en lo ejecutado.
- **HU-35:** `lib/` no tiene ninguna consulta ni pantalla del tipo de cambio; la función está en la API (S5-06). Falta confirmar si la app debe mostrarlo. S5-14 ([#100](https://github.com/JanettheMillan/KoPay/issues/100)) prueba el servicio externo.

## 6. Sin ejecutar

- No se probó en Android ni en iPhone: no había teléfono ni emulador. Por eso **no hay capturas de la app en un dispositivo**; la evidencia es la salida de `flutter test`.
- No se ejecutaron las pruebas de `integration_test/`.
- El guardado en Keystore o Keychain no se probó: el almacén seguro se simula.
- No se probó contra la API publicada en Railway.
