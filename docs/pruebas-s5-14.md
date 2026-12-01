# Pruebas del módulo de contador y del servicio externo

**Tarjeta:** S5-14 · [#100](https://github.com/JanettheMillan/KoPay/issues/100). **Historias:** HU-35 y HU-37 a HU-42.
**Criterio:** se prueban autorización, revocación, acceso indebido y fallos externos.

## 1. Resultado por criterio

«Aprobado» significa que las pruebas citadas se ejecutaron y pasaron. No incluye un recorrido en dispositivo.

| Criterio | Historias | Qué se comprobó | Resultado | Defecto |
| :--- | :--- | :--- | :--- | :--- |
| Autorización | HU-38 | La persona autoriza a un contador por correo; solo después él la ve | **Aprobado** | — |
| Revocación | HU-41 | Revocar corta el acceso en la siguiente petición y la persona sale de la lista | **Aprobado** | — |
| Acceso indebido | HU-34, HU-37, HU-39, HU-40, HU-42 | Roles, permisos ajenos, escritura sobre datos de clientes, cuentas borradas y sesiones inválidas | **Aprobado** | — |
| Servicio externo | HU-35 | Tipo de cambio de Banxico, con sus caídas, lentitud y respuestas inválidas | **Aprobado** en lo que cubre. Una redirección reenvía el token | D-13 |

## 2. Pruebas por historia

Cada cifra es el número de pruebas cuyo nombre cita la historia; una prueba que cita varias historias cuenta en cada una. «Con API real» son las pruebas de Flutter contra la API local y PostgreSQL.

| Historia | Flutter | De ellas, con API real | Backend en memoria | Backend en PostgreSQL |
| :--- | :---: | :---: | :---: | :---: |
| HU-35 Usar un servicio externo | 0 | 0 | 23 (+1 omitida) | 0 |
| HU-37 Acceder como contador | 23 | 0 | 49 | 40 |
| HU-38 Autorizar a un contador | 9 | 1 | 8 | 3 |
| HU-39 Ver clientes autorizados | 11 | 1 | 4 | 3 |
| HU-40 Ver resumen y movimientos | 13 | 2 | 9 | 1 |
| HU-41 Revocar el acceso | 9 | 1 | 13 | 4 |
| HU-42 Solo lectura | 4 | 0 | 11 | 1 |

Todas pasaron. La omitida de HU-35 es FXN-09 (sección 4).

## 3. Casos nuevos

### Servicio externo con conexiones reales (FXN-xx)

Las pruebas de S5-06 (FX-01 a FX-10) simulan `fetch`. Estas usan el `fetch` real apuntado a un servidor HTTP local que hace de Banxico, para comprobar lo que solo ocurre con sockets. No salen a Internet. Están en `backend/test/exchange-rates-network.test.js`.

| Caso | Historia | Qué se hace | Resultado esperado | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| FXN-01 | HU-35 | Una consulta válida | Llega a Banxico con la ruta de la serie, `Bmx-Token` y `Accept`, y el token no sale en la respuesta | Aprobado |
| FXN-02 | HU-35 | El servidor acepta la petición y nunca contesta | 503 antes de 3 s; el log dice «sin respuesta» y no trae el token; el fallo no se guarda | Aprobado |
| FXN-03 | HU-35 | Conexión cortada, antes de responder y a mitad del cuerpo | 503 con el mismo cuerpo | Aprobado |
| FXN-04 | HU-35 | El cuerpo empieza y se queda a medias | 503 antes de 3 s | Aprobado |
| FXN-05 | HU-35 | Página HTML, JSON sin series, dato `N/E` y JSON de otra forma | 503; no se toma por un tipo de cambio | Aprobado |
| FXN-06 | HU-35 | Respuestas 400, 401, 403, 404, 429, 500, 502 y 503, con el token dentro del cuerpo | 503 igual en todas; ni la respuesta ni el log traen el token ni el detalle | Aprobado |
| FXN-07 | HU-35, HU-37 | La persona, el contador y alguien sin sesión | Los dos roles reciben lo mismo con una sola consulta a Banxico; sin sesión, 401 | Aprobado |
| FXN-08 | HU-35 | Caché vencida con Banxico caído | Dentro de la hora responde desde la caché; después, 503, no un dato viejo | Aprobado |
| FXN-09 | HU-35 | Banxico responde con una redirección a otro servidor | El token no llega al otro servidor y la consulta se rechaza | **Fallido** (D-13) |

**Controles.** Al quitar el tiempo de espera del servicio, FXN-02 y FXN-04 fallaron; el código se restauró.

### Panel de contador con la API real (E2E-CON-xx)

Los cuatro casos de `test/e2e_contador_api_test.dart` (S5-12) se omitían por falta de una cuenta de contador. Se ejecutaron con una cuenta de prueba en una base local: se registró por la API y se cambió su rol a `accountant` en la base, como indica el propio archivo.

| Caso | Historia | Resultado |
| :--- | :--- | :--- |
| E2E-CON-01 | HU-38, HU-39 | Aprobado |
| E2E-CON-02 | HU-40, HU-09 | Aprobado |
| E2E-CON-03 | HU-40 | Aprobado |
| E2E-CON-04 | HU-41 | Aprobado |

## 4. Defecto

### D-13 · Una redirección de Banxico reenvía el token a otro servidor

- **Historia:** HU-35.
- **Severidad propuesta:** Baja. Necesita que Banxico, o algo en el camino, responda con una redirección; la consulta va por HTTPS.
- **Esperado:** el token de Banxico (`Bmx-Token`) solo se manda a Banxico.
- **Observado (FXN-09):** al recibir una redirección `302` a otro servidor, `fetch` la sigue y reenvía `Bmx-Token` ahí. `fetch` solo quita `Authorization` al cambiar de origen. Además, la aplicación aceptaría la respuesta del otro servidor como si fuera de Banxico.
- **Causa (revisión del código):** `fetchFromBanxico` en `backend/src/services/exchange-rate.service.js` llama a `fetch` sin indicar qué hacer con las redirecciones.
- **A considerar al corregir:** `redirect: 'error'` en las opciones de `fetch`; la API de Banxico no necesita redirecciones.
- **En las pruebas:** FXN-09 conserva el resultado esperado y está con `skip`. Al ejecutarla sin `skip`, falló: el otro servidor recibió `bmx-token`.

## 5. Ejecución

| Dato | Valor |
| :--- | :--- |
| Fecha | 1 de diciembre de 2026 |
| Responsable | `GleipM` |
| Versión | `develop` en `a264139`, más las pruebas de esta tarjeta. El commit siguiente (#246) solo agrega las pruebas y el documento de S5-13 |
| Entorno | Windows 11, Flutter 3.50.1, Node 26.13.1, PostgreSQL 16.16 local, sin dispositivo |

| Ejecución | Resultado |
| :--- | :--- |
| `npx jest test/exchange-rates-network.test.js` | 8 aprobadas, 1 omitida (D-13), 0 fallidas |
| `npx jest` en `backend/` (memoria) | 370 aprobadas, 1 omitida, 0 fallidas |
| `npx jest --config jest.db.config.js --runInBand` (PostgreSQL) | 102 aprobadas, 0 fallidas |
| `flutter test` (suite completa, sin la API) | 619 aprobadas, 18 omitidas, 0 fallidas |
| Pruebas de punta a punta de acceso (8), tarjetas y deudas (4) y contador (4), con la API y PostgreSQL | 16 aprobadas, 0 fallidas |
| `flutter analyze` | 0 errores, 0 advertencias, 89 avisos informativos |

Las 18 omitidas de la suite son las 16 de punta a punta, que se ejecutaron aparte con la API, y CFG-06 y UT-30, que siguen omitidas.

## 6. Hallazgos

- **HU-35 no está en la app.** `lib/` no tiene ninguna consulta ni pantalla del tipo de cambio. Se probó solo la API; ya lo había anotado S4-18. Falta decidir si la app debe mostrarlo.
- **E2E-CON ya se ejecutaron.** Estaban omitidas desde S5-12; no hizo falta una cuenta de contador compartida.
- **Alcance:** esta tarjeta no repite la regresión financiera (HU-01 a HU-29), que es S5-13 ([#99](https://github.com/JanettheMillan/KoPay/issues/99)).

## 7. Sin ejecutar

- **Banxico real:** no hay `BANXICO_TOKEN` en este equipo. Los fallos se simularon con un servidor local; el formato real de la respuesta no se comprobó contra el servicio.
- No se probó en Android ni en iPhone: no hay dispositivo ni emulador. No hay capturas; la evidencia es la salida de `flutter test` y `jest`.
- No se ejecutaron las pruebas de `integration_test/`.
- No se probó contra la API publicada en Railway.
