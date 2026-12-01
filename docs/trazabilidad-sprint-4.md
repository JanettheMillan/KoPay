# Revisión de Pull Requests y dependencias del Sprint 4 (S4-15)

**Tarjeta:** #81 · S4-15 · Sprint 4 (21 de noviembre–4 de diciembre de 2026)
**Historias:** HU-31 a HU-41
**Revisó:** Rubén (RuAbogado) · **Fecha:** 1 de diciembre de 2026 · **Código:** `develop` en `988c492`
**Formato:** el mismo de [trazabilidad-sprint-2.md](trazabilidad-sprint-2.md)

## 1. Criterio de aceptación

> Cada tarjeta cerrada tiene evidencia y revisión registrada.

**Resultado: se cumple.**
- Las 19 tarjetas del Sprint 4 (S4-01 a S4-14 y S4-16 a S4-20) están cerradas en el Project, cada una con su PR mergeado en `develop`.
- Cada PR enlaza su Issue con `Closes #…` y tiene una sección **Pruebas** con historias, archivos de prueba y resultado real.
- Cada PR tiene registrada la revisión de RuAbogado: una aprobación o un comentario de revisión con lo que se corrió.
- S4-15 es esta misma tarjeta.

## 2. Tarjetas, PR, revisión y pruebas

| Tarjeta | Responsable | PR | Revisión registrada | Historias | Pruebas |
| :--- | :--- | :--- | :--- | :--- | :--- |
| S4-01 · Emisión y verificación de JWT (#67) | EnriqueLanda2 | #179 | Comentario de revisión, 26 nov | HU-30, HU-31, HU-34 | `backend/test/jwt.test.js`, `backend/test/db/auth-flow.test.js` |
| S4-02 · Renovación y cierre de sesión (#68) | EnriqueLanda2 | #188 | Comentario de revisión, 26 nov | HU-31, HU-33, HU-34 | `backend/test/session-refresh.test.js`, `backend/test/pg-store-sessions.test.js`, `backend/test/db/auth-flow.test.js` |
| S4-03 · Proteger rutas financieras (#69) | EnriqueLanda2 | #197 | Comentario de revisión, 26 nov | HU-34, HU-37, HU-42 | `backend/test/finances-guard.test.js` |
| S4-04 · Middleware RBAC (#70) | RichartM | #164 | Comentario de revisión, 26 nov | HU-34, HU-37, HU-42 | `backend/test/rbac.test.js` |
| S4-05 · Conceder y revocar contador (#71) | RichartM | #173 | Comentario de revisión, 26 nov | HU-34, HU-38, HU-41 | `backend/test/accountants.test.js` |
| S4-06 · Consultas autorizadas del contador (#72) | RichartM | #175 | Comentario de revisión, 26 nov | HU-34, HU-37, HU-39 a HU-42 | `backend/test/clients.test.js` |
| S4-07 · Cliente Flutter de autenticación (#73) | CiscoPaquitoTracer | #182 | Comentario de revisión, 26 nov | HU-30, HU-31 | `test/http_auth_api_test.dart`, `test/register_screen_test.dart` |
| S4-08 · Conservar y renovar sesión (#74) | CiscoPaquitoTracer | #191 | Comentario de revisión, 26 nov | HU-30, HU-31, HU-33 | `test/session_provider_test.dart`, `test/session_store_test.dart` |
| S4-09 · Guardas de navegación por rol (#75) | CiscoPaquitoTracer | #198 | Comentario de revisión, 26 nov | HU-31, HU-33, HU-34, HU-37 | `test/role_guard_test.dart` |
| S4-10 · Perfil y estados de sesión (#76) | JanettheMillan | #230 | Aprobado, 1 dic | HU-31, HU-33 | `test/account_section_test.dart`, `integration_test/s4_10_perfil_sesion_test.dart` (capturas en el PR) |
| S4-11 · Autorizar y revocar contador (#77) | JanettheMillan | #204 | Comentario de revisión, 26 nov | HU-37, HU-38, HU-41 | `test/accountants_screen_test.dart`, `integration_test/s4_11_contadores_test.dart` (capturas en el PR) |
| S4-12 · Vista de contador (#78) | JanettheMillan | #234 | Aprobado, 1 dic | HU-33, HU-37, HU-39, HU-42 | `test/accountant_view_test.dart`, `test/accountant_preview_test.dart`, `integration_test/s4_12_vista_contador_test.dart` (capturas en el PR) |
| S4-13 · Seguridad de sesiones y permisos (#79) | RuAbogado | #202 | Mergeado por el autor con pruebas en el cuerpo (acuerdo del equipo) | HU-31 a HU-34, HU-37 | `backend/test/login-throttle.test.js`, `backend/test/config.test.js`; [revision-seguridad-s4-13.md](revision-seguridad-s4-13.md) |
| S4-14 · Contrato Flutter–Node y errores (#80) | RuAbogado | #241 | Mergeado por el autor con la salida del recorrido (acuerdo del equipo) | HU-31, HU-37 | [revision-contrato-s4-14.md](revision-contrato-s4-14.md): recorrido 77/77 y E2E 16/16 |
| S4-16 · Pruebas de JWT, renovación y cierre (#82) | GleipM | #238 | Aprobado, 1 dic | HU-31, HU-32, HU-33 | `backend/test/session-lifecycle.test.js`, `backend/test/db/session-lifecycle.db.test.js`; [pruebas-s4-16.md](pruebas-s4-16.md) |
| S4-17 · Pruebas RBAC y aislamiento (#83) | GleipM | #192 | Comentario de revisión, 26 nov | HU-34, HU-37 a HU-39, HU-41 | `backend/test/rbac-isolation.test.js`, `backend/test/db/rbac-isolation.test.js`; [pruebas-s4-17.md](pruebas-s4-17.md) |
| S4-18 · Flutter autenticado y regresión (#84) | GleipM | #240 | Aprobado, 1 dic | HU-31, HU-34, HU-35, HU-37, HU-41 | `test/authenticated_app_test.dart`; [pruebas-s4-18.md](pruebas-s4-18.md) |
| S4-19 · Recuperación segura (#85) | CiscoPaquitoTracer | #180 | Comentario de revisión, 26 nov | HU-32, HU-34 | `backend/test/recovery.test.js`, `backend/test/pg-store-resets.test.js` |
| S4-20 · Pantalla de recuperación (#86) | JanettheMillan | #229 | Aprobado, 30 nov | HU-32 | `test/recover_screen_test.dart`, `integration_test/s4_20_recuperacion_test.dart` (capturas en el PR) |

Hasta el 26 de noviembre la revisión se dejaba como comentario en el PR. Desde el 30 de noviembre se usa además la aprobación formal de GitHub. Los dos casos registran qué se corrió y con qué resultado.

## 3. Dependencias

Las dependencias salen del campo "Depende de" de cada Issue. Todas están cerradas y en `develop`:

| Tarjeta | Depende de | Estado de la dependencia |
| :--- | :--- | :--- |
| S4-01 | S3-09 | Cerrada |
| S4-02 | S4-01 | Cerrada antes (mismo día, #179 → #188) |
| S4-03 | S4-01, S3-05 | Cerradas |
| S4-04 | S3-06, S4-03 | Cerradas |
| S4-05 → S4-06 | S4-04 → S4-05 | Cerradas en orden (#164 → #173 → #175) |
| S4-07 | S3-13, S4-01 | Cerradas |
| S4-08 | S4-02, S4-07 | Cerradas |
| S4-09 | S4-04, S4-08 | Cerradas |
| S4-10 | S4-08 | Cerrada |
| S4-11 | S4-05 | Cerrada |
| S4-12 | S2-19, S4-06, S4-09 | Cerradas |
| S4-13 | S4-01 a S4-06 | Cerradas |
| S4-14 | S4-07 a S4-12 | Cerradas |
| S4-16 | S4-01 a S4-03 | Cerradas |
| S4-17 | S4-04 a S4-06 | Cerradas |
| S4-18 | S4-07 a S4-12 | Cerradas |
| S4-19 | S3-09, S4-02 | Cerradas |
| S4-20 | S4-19, S3-11 | Cerradas |

S4-10 y S4-12 se cerraron hasta el 1 de diciembre, después de S4-14 y S4-18, que dependen de ellas. S4-14 y S4-18 se ejecutaron sobre `develop` con S4-10 y S4-12 ya mergeadas, así que el orden real respeta la dependencia.

## 4. Estado del código al cierre

Sobre `develop` en `988c492` (1 de diciembre de 2026, macOS, PostgreSQL 16):

| Comando | Resultado |
| :--- | :--- |
| `npx jest` (en `backend/`) | 362 aprobadas, 0 fallidas |
| `npx jest --config jest.db.config.js --runInBand` (en `backend/`) | 102 aprobadas, 0 fallidas |
| `flutter analyze` | Sin problemas |
| `flutter test` | 619 aprobadas, 18 omitidas, 0 fallidas |
| E2E de Flutter contra la API con PostgreSQL (S4-14) | 16 aprobadas |

## 5. Pendientes que salen del sprint

| Pendiente | Dónde quedó |
| :--- | :--- |
| Probar el acceso en un teléfono Android con la API de Railway | #102 (S5-16) y #106 (S5-20) |
| La app no tiene pantalla de tipo de cambio (HU-35) | Observación de #80; regresión #99 y #100 |
| Anular un pago en la API | #211 |
| Captura fechada del tablero al cierre de cada sprint ([guía de evidencias](guia-de-evidencias.md), §4) | No hay ninguna en `docs/evidencias/`. Se toma al cierre en #103 |
