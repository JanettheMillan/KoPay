# Requisitos no funcionales

Complementa las [historias de usuario](historias-de-usuario.md), que describen lo que hace KoPay. Aquí está **cómo debe hacerlo**: seguridad, confiabilidad, rendimiento, usabilidad, portabilidad y mantenibilidad.

Cada requisito trae dos cosas. La primera es dónde está implementado. La segunda es la prueba o el documento que lo comprueba. Los valores se tomaron del código de `develop` el 1 de diciembre de 2026.

## 1. Seguridad

| ID | Requisito | Dónde está | Cómo se comprueba |
| :--- | :--- | :--- | :--- |
| RNF-01 | Las contraseñas se guardan solo como hash con sal (scrypt) y nunca aparecen en respuestas, mensajes ni consola | `backend/src/services/password.service.js` | CON-10, E2E-AUTH-01; [revision-seguridad-s4-13.md](revision-seguridad-s4-13.md) |
| RNF-02 | El token de acceso vence a los 15 minutos (900 s) y la sesión se renueva con un refreshToken que vence a los 30 días y solo sirve una vez | `backend/src/services/session.service.js` | SES-03 a SES-08 ([pruebas-s4-16.md](pruebas-s4-16.md)) |
| RNF-03 | Cada cuenta ve solo sus datos; el dueño siempre sale de la sesión, nunca de lo que manda la app | `backend/src/middleware/owner.js`, `authenticate.js` | [pruebas-s4-17.md](pruebas-s4-17.md) (RBAC y aislamiento) |
| RNF-04 | El contador solo lee, y solo los datos de quien lo autorizó; al revocar, pierde el acceso en la siguiente consulta | `backend/src/middleware/rbac.js`, `client-access.js` | E2E-CON-04, FLC-04; [reglas-roles-contador.md](reglas-roles-contador.md) |
| RNF-05 | 10 intentos fallidos de inicio de sesión en 15 minutos bloquean ese correo (`429`) | `backend/src/services/login-throttle.js` | E2E-AUTH-08; captura `login-429-boton-desactivado.png` |
| RNF-06 | El código de recuperación vence a los 15 minutos, sirve una vez y se invalida tras 5 intentos | `backend/src/services/recovery.service.js` | CON-21 a CON-25, E2E-FIN-01 a 07 ([pruebas-s5-20.md](pruebas-s5-20.md)) |
| RNF-07 | En producción la comunicación va por HTTPS. El APK de release no permite `http` | Railway; `android/app/src/debug/AndroidManifest.xml` solo en debug | [manual-del-sistema.md](manual-del-sistema.md) §12 |
| RNF-08 | En el teléfono la sesión se guarda en el almacén seguro del sistema (Keystore / Keychain) | `flutter_secure_storage`, `lib/services/session_store.dart` | `session_store_test.dart` |
| RNF-09 | Los secretos (`JWT_SECRET`, SMTP, `BANXICO_TOKEN`, llave de firma) nunca se suben al repositorio. Producción no arranca sin ellos ni con `CORS_ORIGIN=*` | `backend/src/config/`, `.gitignore` | `config.test.js`; [revision-seguridad-s4-13.md](revision-seguridad-s4-13.md) |
| RNF-10 | Un servicio externo no recibe credenciales por redirecciones | `exchange-rate.service.js` (`redirect: 'error'`) | FXN-09 (D-13, #249) |

## 2. Confiabilidad y datos

| ID | Requisito | Dónde está | Cómo se comprueba |
| :--- | :--- | :--- | :--- |
| RNF-11 | La app funciona sin internet con sus datos locales (SQLite) y sube lo pendiente al iniciar sesión, sin duplicar | `lib/database/database_helper.dart`, proveedores | E2E-FIN-06, PAG-02 |
| RNF-12 | Si dos teléfonos cambian el mismo registro, gana uno y el otro recibe `409` y recarga, sin sobrescribir | Campo `version` en la API | E2E-CD-03, `movement_provider_remote_test.dart` |
| RNF-13 | Un pago, el descuento del saldo y la `version` se guardan en una sola transacción; dos pagos a la vez no pasan del saldo | `backend/src/services/payment.service.js` y `backend/src/data/pg-store.js` (`FOR UPDATE`) | `payments.db.test.js` |
| RNF-14 | Los montos se calculan en centavos para no perder precisión | Validadores y servicios | D-06 (#153) |
| RNF-15 | Al cerrar sesión se borran del teléfono los datos de la cuenta; otra cuenta en el mismo teléfono no los ve | `SessionProvider`, `DatabaseHelper` | PAG-05, FLC-06 |
| RNF-16 | Con la base de datos caída, la API responde `503` sin detalles internos | `backend/src/data/pg-store.js` | [revision-integracion-s3-15.md](revision-integracion-s3-15.md), paso 21 |

## 3. Rendimiento y disponibilidad

| ID | Requisito | Dónde está | Cómo se comprueba |
| :--- | :--- | :--- | :--- |
| RNF-17 | Una petición de la app a la API se da por perdida a los 10 s y muestra "No se pudo conectar con KoPay" sin borrar la sesión | `lib/services/api_http.dart` | `session_gate_test.dart`, `account_section_test.dart` |
| RNF-18 | El tipo de cambio se guarda una hora en memoria y la consulta a Banxico se corta a los 5 s | `exchange-rate.service.js` | FX y FXN ([pruebas-s5-14.md](pruebas-s5-14.md)) |
| RNF-19 | El cuerpo de una petición no pasa de 100 kB (`413`) | `backend/src/app.js` | CON-01; recorrido S4-14 |
| RNF-20 | La API publicada responde `GET /api/health` con el estado de la base | Railway, `health.routes.js` | Comprobado en producción el 1 de diciembre de 2026 |
| RNF-21 | El APK de release abre en menos de 3 s en un teléfono de gama media | Compilación AOT y ofuscada | 1.9 s en emulador Android 15 ([registro de instalación](evidencias/s5-16/registro-instalacion.md)) |

## 4. Usabilidad

| ID | Requisito | Dónde está | Cómo se comprueba |
| :--- | :--- | :--- | :--- |
| RNF-22 | Todos los mensajes para la persona están en español claro; cada error de un formulario aparece debajo de su campo | `lib/utils/app_strings.dart`; contrato §2 | `auth_ui_states_test.dart`, `register_screen_test.dart` |
| RNF-23 | La app se puede usar en español o inglés, en MXN, USD o EUR | `app_strings.dart`, `SettingsProvider` | HU-24, HU-25 |
| RNF-24 | Ninguna pantalla se desborda (`RenderFlex overflow`) en un teléfono | Manual de estilo | `integration_test/` (`OVERFLOWS=ninguno`) |
| RNF-25 | La app no decide con el texto de un error, sino con su código, para que cambiar un mensaje no rompa la app | `ApiException` | Revisión S4-14 §4 |

## 5. Portabilidad y mantenibilidad

| ID | Requisito | Dónde está | Cómo se comprueba |
| :--- | :--- | :--- | :--- |
| RNF-26 | La app corre en Android (APK firmado, `com.kodisof.kopay`) y compila para iOS | `android/`, `ios/` | [registro de instalación](evidencias/s5-16/registro-instalacion.md) |
| RNF-27 | La API corre con Node y PostgreSQL 16. Su configuración cambia por variables de ambiente, sin tocar código | `backend/src/config/` | [manual-del-sistema.md](manual-del-sistema.md) §6 y §7 |
| RNF-28 | El código pasa `flutter analyze` sin problemas, y cada cambio entra por un PR revisado con pruebas | `analysis_options.yaml`, [instrucciones-equipo.md](instrucciones-equipo.md) | [trazabilidad-sprint-4.md](trazabilidad-sprint-4.md) |
| RNF-29 | La forma de los errores y de cada ruta está documentada antes de implementarse, y cambiarla requiere un PR del contrato | [contrato-api-acceso.md](contrato-api-acceso.md) | CON-04 compara la tabla de códigos con Node |

## 6. Pendientes

- **HU-35 en la app:** el requisito de mostrar el tipo de cambio con su fecha no se cumple en Flutter, porque no hay pantalla para mostrarlo.
- **Anular pagos en la API (§3.16.1, #211):** está definido pero no implementado.
- **RNF-21 en un teléfono físico:** se medirá con el APK final ([guion-demo.md](guion-demo.md), P-1).
