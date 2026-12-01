# Pruebas de JWT, renovación y cierre de sesión

**Tarjeta:** S4-16 · [#82](https://github.com/JanettheMillan/KoPay/issues/82). **Historias:** HU-31 y HU-33.
**Base:** [contrato-api-acceso.md](contrato-api-acceso.md), secciones 3.4 y 3.5.

## 1. Cómo se prueba

Los casos recorren la API con registro, inicio de sesión y tokens reales. El reloj se adelanta en la prueba para llegar a los vencimientos. El tipo de cambio y el correo se reemplazan por falsos: no se usa la red.

Se definen una vez en `backend/test/helpers/session-cases.js` y se ejecutan dos veces:

| Almacén | Archivo | Comando (en `backend/`) |
| :--- | :--- | :--- |
| Memoria | `backend/test/session-lifecycle.test.js` | `npm test` |
| PostgreSQL, el que usa `server.js` | `backend/test/db/session-lifecycle.db.test.js` | `npm run test:db` |

## 2. Tokens ausentes, inválidos y vencidos (SES-01 · HU-31, HU-33)

Cada forma de la tabla se envía a las **34 rutas protegidas** de la lista `RUTAS_PROTEGIDAS`: `/api/auth/me`, contadores, clientes, movimientos, ingresos, tarjetas, deudas, sus pagos, próximos vencimientos y tipo de cambio. Son 13 casos y 442 peticiones.

Resultado esperado: todas responden `401 UNAUTHENTICATED` con el mismo cuerpo, y los permisos, movimientos, ingresos, tarjetas y deudas de la persona no cambian.

| Grupo | Forma de la petición |
| :--- | :--- |
| Ausente | Sin encabezado; solo `Bearer` |
| Inválido | Esquema `Basic`; texto cualquiera; contenido alterado; firmado con otro secreto; `alg: none`; `HS512`; bien firmado pero sin sesión; el `refreshToken` como token de acceso |
| Vencido | Pasaron los 900 segundos |
| Ya no vigente | Después de `logout`; el `accessToken` anterior a un `refresh` |

La lista de rutas se escribe a mano: una ruta nueva hay que agregarla ahí.

## 3. Renovación y cierre

| Caso | Historia | Qué se hace | Resultado esperado |
| :--- | :--- | :--- | :--- |
| SES-02 | HU-31 | Control: las 34 rutas con un token vigente | Las lecturas dan `200`; ninguna ruta da `401` |
| FUT-03 | HU-31 | Credenciales correctas y después incorrectas | Solo las correctas abren sesión; el error no trae tokens ni la contraseña |
| SES-03 | HU-31 | Dejar vencer el `accessToken` y renovar | El nuevo funciona; el anterior sigue en `401` |
| SES-04 | HU-33 | Cerrar sesión con el `accessToken` ya vencido | `204`, y el `refreshToken` ya no sirve |
| SES-05 | HU-31 | Mandar el `accessToken` a `refresh` | `401`; la sesión sigue abierta |
| SES-06 | HU-33 | Dos sesiones y cerrar una | Solo la cerrada deja de renovar |
| SES-07 | HU-33, HU-32 | Cambiar la contraseña con dos sesiones abiertas | Ningún `refreshToken` anterior sirve |
| SES-08 | HU-31 | Cinco renovaciones simultáneas y después esperar 30 días | Solo una gana; al vencer da `401` |

## 4. Casos que ya existían

Estas pruebas son de otras tarjetas, se ejecutaron en esta corrida y no se modificaron.

| Tema | Casos | Archivo en `backend/test/` |
| :--- | :--- | :--- |
| Firma y verificación del JWT | JWT-01 a JWT-09 | `jwt.test.js` |
| Login y `/me` | CON-11 a CON-14, LOG-01 a LOG-09 | `login.test.js` |
| Sesiones en `pg-store` (con base simulada) | LOG-10 a LOG-13 | `pg-store-sessions.test.js` |
| Renovar y cerrar | CON-16, CON-29 a CON-34 | `session-refresh.test.js` |
| Cambio de contraseña | CON-20 | `recovery.test.js` |
| Rutas financieras sin sesión | FIN-01 | `finances-guard.test.js` |
| PostgreSQL | E2E-01 a E2E-04, DB-08 | `db/auth-flow.test.js`, `db/migrations.test.js` |

## 5. Resultado

| Dato | Valor |
| :--- | :--- |
| Fecha | 1 de diciembre de 2026 |
| Responsable | `GleipM` |
| Versión | `develop` en `4e424b2`, más las pruebas de esta tarjeta |
| Equipo | Windows 11, Node 22.20.0, Flutter 3.50.1, PostgreSQL 17.11 en una base local temporal |

| Ejecución | Resultado |
| :--- | :--- |
| `npx jest test/session-lifecycle.test.js` | 21 aprobadas, 0 fallidas |
| `npx jest --config jest.db.config.js --runInBand test/db/session-lifecycle` (con `NODE_ENV=test`) | 21 aprobadas, 0 fallidas |
| `npx jest` | 362 aprobadas, 0 fallidas |
| `npx jest --config jest.db.config.js --runInBand` (con `NODE_ENV=test`) | 102 aprobadas, 0 fallidas |
| `flutter test` | 592 aprobadas, 14 omitidas, 0 fallidas |
| `flutter analyze` | 0 errores, 0 advertencias, 85 avisos informativos |

El README del backend indica PostgreSQL 16; esta ejecución usó la 17.

### Comprobación de que las pruebas detectan fallos

Se introdujo cada defecto de forma temporal, se ejecutaron los 21 casos y se restauró el código.

| Defecto introducido | Almacén | Casos que fallaron |
| :--- | :--- | :--- |
| No revisar si la sesión está cerrada | Memoria | 2 de SES-01 (después de `logout` y de `refresh`) |
| `logout` no cierra si el `accessToken` venció | Memoria | SES-04 |
| Tipo de cambio sin pedir sesión | Memoria | Los 13 de SES-01 |
| `refresh` no revisa su vencimiento | Memoria | SES-08 |
| La consulta que revoca no descarta las sesiones ya revocadas | PostgreSQL | SES-08 |

No se encontraron defectos nuevos.

## 6. Fuera del alcance

- **App Flutter:** cómo guarda, renueva y borra la sesión corresponde a S4-18 ([#84](https://github.com/JanettheMillan/KoPay/issues/84)). Aquí solo se ejecutó la suite existente.
- **Producción:** no se probó contra la API publicada en Railway.
- **Cuenta borrada:** no se probó renovar la sesión de una cuenta que ya no existe; `/me` en ese caso lo cubre LOG-09.
