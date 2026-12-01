# Revisión del contrato Flutter–Node y estados de error (S4-14)

**Tarjeta:** #80 · S4-14 · Sprint 4
**Historias:** HU-31 (iniciar sesión) y HU-37 (vista según el rol). El recorrido también pasa por HU-30, HU-32 a HU-36 y HU-38 a HU-42, porque toca todas las rutas.
**Revisó:** Rubén (RuAbogado) · **Fecha:** 1 de diciembre de 2026 · **Código:** `develop` en `38bd4d4` (después de #240)
**Contrato revisado:** [contrato-api-acceso.md](contrato-api-acceso.md), secciones 2 (forma de los errores), 3 (rutas) y 4 (resumen)

## 1. Criterio de aceptación

> Rutas y errores observados coinciden con el contrato documentado.

**Resultado: sí coinciden.**
- **API:** 77 de 77 respuestas observadas coinciden con el contrato, en estado y en `code` (§2).
- **App:** 16 de 16 pruebas de punta a punta de Flutter contra la misma API pasan (§3).
- **Estados de error:** cada código de error tiene una reacción de Flutter y una prueba que la cubre (§4).

## 2. Recorrido de la API

API local con PostgreSQL 16 y una base vacía con `npm run migrate` (001 a 007). Script: [`evidencias/s4-14/recorrido-contrato.sh`](evidencias/s4-14/recorrido-contrato.sh). Salida completa: [`evidencias/s4-14/recorrido-contrato.txt`](evidencias/s4-14/recorrido-contrato.txt).

Cada línea compara el estado HTTP y el `code` esperados con lo observado. Se usan tres cuentas:
- **Ana** (`user`), la persona dueña de los datos.
- **Beto** (`user`), otra cuenta, para comprobar que no ve los datos de Ana.
- **Carla** (`accountant`). Se pasa a contador con un `UPDATE`, porque el registro solo crea cuentas `user` (§3.1).

| Sección del contrato | Qué se comprobó | Casos | Resultado |
| :--- | :--- | ---: | :--- |
| §2 Forma de los errores | Ruta inexistente, JSON roto, cuerpo de más de 100 kB | 3 | 3 OK |
| §3.1–3.5 Cuenta y sesión | Registro (válido, rol pedido ignorado, sin `password` en la respuesta, repetido, inválido); login (sin campo, incorrecto, sin cuenta con el mismo cuerpo, correcto); `me` con, sin y con token alterado; `refresh` (sin campo, inexistente, válido, reusado, token anterior) | 19 | 19 OK |
| §3.7–3.8 Recuperación | `recover` con y sin cuenta (mismo cuerpo), correo mal formado; `reset` con datos inválidos y `429` tras 5 códigos incorrectos | 5 | 5 OK |
| §3.6 Contadores autorizados | Listar; autorizar con correo inválido, de una cuenta `user` y sin cuenta (mismo `404`); autorizar dos veces (mismo permiso); contador `403`; sin sesión `401` | 8 | 8 OK |
| §3.12–3.13 Movimientos e ingresos | Crear, inválido con `fields`, listar, de otra cuenta `404`, editar con versión vigente y vieja (`409`), contador `403`, borrar propio y ajeno | 11 | 11 OK |
| §3.14–3.17 Tarjetas, deudas, pagos y vencimientos | `available` calculado; inválidos; de otra cuenta `404`; pago que baja el saldo y sube la `version`; pago mayor que el saldo `400`; `PUT` con la versión anterior al pago `409`; liquidar deuda (`status: "paid"`); `/upcoming` con y sin fecha válida; contador `403` | 15 | 15 OK |
| §3.10 Consultas del contador | Lista, cliente, resumen (`balance = income − expenses − payments`), historial, mes faltante `400`, escritura `403`, cuenta `user` `403`, revocar y `403` inmediato, id mal formado `403` | 11 | 11 OK |
| §3.11 Tipo de cambio | Sin sesión `401`; sin `BANXICO_TOKEN` en el servidor `503 UNAVAILABLE` | 2 | 2 OK |
| §3.4 Cierre de sesión | `logout`, `me` después `401`, `logout` sin token `204` | 3 | 3 OK |
| **Total** | | **77** | **77 OK, 0 fallas** |

Además de los estados, el script revisa en el cuerpo de la respuesta:
- Los mismos cuerpos en los `401` del login, en los `200` de `recover` y en los `404` de autorizar. Así no se revela qué correos tienen cuenta (§3.2, §3.6, §3.7).
- Que `user.role` sea `user` aunque el registro pida otro rol.
- Que la respuesta no traiga `password`.
- Que autorizar dos veces devuelva el mismo `grant.id`.
- Los mensajes de `fields`, tal como los manda la API.

La consola del servidor no mostró contraseñas ni tokens. El código de recuperación sí aparece, pero solo en `development` con `jsonTransport`, como permite CON-26.

El `200` del tipo de cambio no se puede ver en local sin token de Banxico. Se comprobó en producción (Railway) el 1 de diciembre de 2026: `200` con `source: "Banxico FIX"` y `rate` 19.7268.

## 3. La app contra la misma API

Las tres suites de punta a punta usan los clientes reales de la app (`HttpAuthApi`, `MovementsApi`, `CardsApi`, `DebtsApi`, `HttpAccountantsApi`, `HttpClientsApi`) contra la API local con PostgreSQL 16:

```
flutter test test/e2e_auth_api_test.dart test/e2e_cards_debts_api_test.dart test/e2e_contador_api_test.dart \
  --dart-define=API_URL=http://localhost:3001 --dart-define=E2E_DB=postgres://kopay@localhost:55432/kopay_e2e \
  --dart-define=ACCOUNTANT_EMAIL=carla@conta.mx --dart-define=ACCOUNTANT_PASSWORD=kopay2026
00:16 +16: All tests passed!
```

| Suite | Casos | Resultado |
| :--- | :--- | :--- |
| `e2e_auth_api_test.dart` | E2E-AUTH-01 a 08 (registro, login, mismo aviso con correo sin cuenta, sesión revocada, `429` y botón desactivado) | 8 pasan |
| `e2e_cards_debts_api_test.dart` | E2E-CD-01 a 04 (tarjetas, deudas, `409` desde otro teléfono, pagos y `/upcoming`) | 4 pasan |
| `e2e_contador_api_test.dart` | E2E-CON-01 a 04 (autorizar, resumen igual a Inicio, historial del mes, revocar y `403`) | 4 pasan |

Suite completa sin API: `flutter test`, 619 pasan, 18 omitidas y 0 fallan. `flutter analyze` no encontró problemas.

## 4. Estados de error en Flutter

Flutter arma `ApiException` con `{ status, code, error, fields }` y decide con `status` y `code`, nunca con el texto (`lib/services/auth_api.dart`).

| Código | Qué pide el contrato | Qué hace la app | Prueba |
| :--- | :--- | :--- | :--- |
| `VALIDATION_FAILED` | Marcar los campos de `fields` | Registro, login y recuperación marcan cada campo. Los formularios de datos muestran el primer campo (`displayMessage`). | `auth_ui_states_test`, `register_screen_test`, `recover_screen_test`, `movements_api_test` |
| `INVALID_CREDENTIALS` | Aviso arriba del formulario y limpiar la contraseña | Igual | `login_screen_test`, `http_auth_api_test`, E2E-AUTH-04 |
| `UNAUTHENTICATED` | Borrar la sesión y abrir Iniciar sesión | `SessionProvider` intenta un `refresh` y, si también da `401`, borra la sesión. `SessionGate` vuelve a Iniciar sesión. | `session_provider_test`, `session_gate_test`, `authenticated_app_test` (APP-02), E2E-AUTH-07 |
| `FORBIDDEN` | Mostrar `error`; en la vista de contador, aviso de acceso retirado | `ApiAccountantData` lo convierte en `ClientAccessRevoked`: aviso "Acceso retirado" y lista vacía | `accountant_api_view_test`, `contador_flujo_completo_test` (FLC-04), E2E-CON-04 |
| `NOT_FOUND` | Mostrar `error` | Autorizar con un correo sin contador muestra el aviso. Un registro borrado en otro teléfono vuelve a sincronizar la lista. | `accountants_screen_test`, `movement_provider_remote_test`, `card_debt_provider_remote_test` |
| `EMAIL_TAKEN` | Marcar el campo correo | Igual | `auth_ui_states_test`, E2E-AUTH-03 |
| `VERSION_CONFLICT` | Recargar y avisar, sin sobrescribir | Los cuatro proveedores sincronizan con `409` y muestran el mensaje de la API | `movement_provider_remote_test`, `income_provider_remote_test`, `card_debt_provider_remote_test`, E2E-CD-03 |
| `TOO_MANY_ATTEMPTS` | Aviso y desactivar el botón (30 s en el login); en recuperación, pedir un código nuevo | Igual | `login_screen_test`, `recover_screen_test`, E2E-AUTH-08 |
| `INTERNAL` / `UNAVAILABLE` | Mostrar `error` y permitir reintentar | Igual; la sesión guardada no se borra | `auth_ui_states_test`, `session_provider_test`, `register_screen_test` |
| `INVALID_JSON` / `PAYLOAD_TOO_LARGE` | Mostrar `error` | Sin manejo propio: el mensaje sale por el mismo camino de `ApiException`. La app siempre manda JSON válido y cuerpos pequeños. | Comprobado del lado de la API (§2) |
| Sin red | "No se pudo conectar con KoPay…" y no borrar la sesión | `NetworkException` con ese texto, en todas las pantallas que llaman a la API | `session_gate_test`, `account_section_test`, `cards_debts_remote_ui_test`, `recover_screen_test` |

## 5. Observaciones

| # | Observación | Qué se hizo |
| :--- | :--- | :--- |
| 1 | Al inicio del contrato decía que la mayoría de las rutas "todavía no existen" | Corregido en este PR: todas existen y se enlaza esta revisión |
| 2 | La app no tiene pantalla para el tipo de cambio (HU-35). La API cumple §3.11, pero el aviso de `503` que pide el contrato no tiene dónde mostrarse | Queda como pendiente conocido para la regresión de QA (#99, #100) y para la entrega (#103) |
| 3 | `ApiErrorCode` no tiene constantes para `VERSION_CONFLICT`, `INVALID_JSON` ni `PAYLOAD_TOO_LARGE`. Los proveedores deciden el `409` por `status` | Cumple el contrato, porque no compara el texto. No se cambia código en esta tarjeta |
| 4 | Anular un pago no existe todavía en la API | Ya está en #211; la app avisa y no cambia nada (S5-11) |

No se encontraron diferencias entre lo que la API responde y lo que el contrato documenta.
