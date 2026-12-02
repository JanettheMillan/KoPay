# Evidencias y defectos de la versión candidata

**Tarjeta:** S5-15 · [#101](https://github.com/JanettheMillan/KoPay/issues/101). **Historias:** HU-01 a HU-42.
**Criterio:** casos, capturas e issues abiertos quedan ligados a versión y dispositivo.

Este documento reúne en un solo lugar lo que ya registraron las demás tarjetas, ligado a la versión del código y al equipo donde se probó. No repite el detalle de cada prueba: cada fila apunta a su registro. El índice por tarjeta del Project está en [evidencias-por-tarjeta.md](evidencias-por-tarjeta.md).

## 1. Versión candidata

| Dato | Valor |
| :--- | :--- |
| Código | `develop` en `eb071c2` (1 de diciembre de 2026). Su código es el de `90fdfb6`, donde se ejecutó todo: lo único que se agregó después es S5-20 (#251), con pruebas y un documento, y la definición de la anulación de pagos (#252), que solo cambia el contrato |
| App | KoPay 1.0.0+1, paquete `com.kodisof.kopay` |
| APK probado | `kopay-1.0.0-0357383.apk`, compilado desde `develop` en `0357383` ([registro](evidencias/s5-16/registro-instalacion.md)) |
| ¿Es el mismo código? | Entre `0357383` y `90fdfb6` solo cambió `backend/src/services/exchange-rate.service.js` (4 líneas, D-13). **`lib/`, `android/` y `config/` no cambiaron**: el APK probado tiene el mismo código de la app que la candidata |
| Falta | APK final de `main` (`v1.0.0`, [#103](https://github.com/JanettheMillan/KoPay/issues/103)) y su instalación en un teléfono físico ([guion de la demostración](guion-demo.md), P-1) |

## 2. Dónde se probó

| Entorno | Qué se ejecutó | Registros |
| :--- | :--- | :--- |
| Windows 11, `flutter test`, sin dispositivo | Pruebas unitarias, de pantalla y de punta a punta con la API local | Casi todos los registros de los Sprints 2 a 5 |
| macOS 27, app de escritorio (390 × 844 pt) | Recorridos con `integration_test/` y capturas | S1-17 y S1-18 (plan §8.2 y §8.3). Los recorridos de `integration_test/` de los Sprints 2 a 5 indican `-d macos` en su comando; cada tarjeta registra dónde los ejecutó |
| Emulador Android 15 (API 35), Pixel 7 | APK de entrega y capturas de la app con la API local | S5-16 y [capturas del 1 de diciembre](evidencias/capturas-2026-12-01/README.md), sobre `develop` en `2fdb919` |
| **iPhone** | — | **No se ha probado** |
| **Android físico** | — | **No se ha probado** (pendiente, P-1 de la demostración) |

La API de las pruebas de punta a punta es la de este repositorio, en local. Las versiones de PostgreSQL y de Node varían entre registros:

| Registros | PostgreSQL | Node |
| :--- | :--- | :--- |
| S4-16, S4-17 y S4-18 | 17.11 | 22.20.0 |
| S5-13, S5-14, S5-15 y S5-20 | 16.16 (la que indica el README) | 26.13.1 |

## 3. Resultado por historia

Cifras de una sola corrida sobre `develop` en `90fdfb6` (sección 8). Cada cifra es el número de pruebas cuyo nombre cita la historia; una prueba que cita varias historias cuenta en cada una. «Con API» son las pruebas de Flutter contra la API local y PostgreSQL, incluidas en la primera cifra. «Dispositivo» indica evidencia fuera de `flutter test`: **A** emulador Android, **M** macOS.

**Todas las pruebas citadas pasan: 0 fallidas.** La única omitida de una historia es HU-31 (CFG-06, que necesita un archivo de configuración).

| Historia | Resultado | Flutter | Con API | Backend (memoria / PostgreSQL) | Dispositivo |
| :--- | :--- | :---: | :---: | :---: | :---: |
| HU-01 Registrar un gasto | Aprobado | 11 | 1 | 1 / 1 | A, M |
| HU-02 Registrar un ingreso | Aprobado | 16 | 1 | 4 / 2 | A, M |
| HU-03 Movimiento positivo | Aprobado | 3 | 1 | 1 / 0 | — |
| HU-04 Evitar registros incompletos | Aprobado | 4 | 1 | 1 / 1 | — |
| HU-05 Editar un movimiento | Aprobado | 7 | 1 | 1 / 1 | A |
| HU-06 Eliminar un movimiento | Aprobado | 8 | 1 | 1 / 1 | — |
| HU-07 Consultar el historial | Aprobado | 2 | 1 | 1 / 0 | A |
| HU-08 Consultar un mes | Aprobado | 6 | 1 | 1 / 0 | — |
| HU-09 Conocer el balance | Aprobado | 14 | 2 | 4 / 1 | A, M |
| HU-10 Usar categorías | Aprobado | 9 | 0 | 0 / 0 | — |
| HU-11 Crear categorías | Aprobado | 4 | 0 | 0 / 0 | — |
| HU-12 Administrar categorías | Aprobado | 5 | 0 | 0 / 0 | — |
| HU-13 Registrar una tarjeta | Aprobado | 44 | 1 | 4 / 2 | A |
| HU-14 Editar una tarjeta | Aprobado | 20 | 1 | 1 / 1 | A |
| HU-15 Eliminar una tarjeta | Aprobado | 6 | 0 | 1 / 1 | — |
| HU-16 Registrar un pago de tarjeta | Aprobado. No se puede anular un pago ya guardado en la cuenta (#211) | 36 | 2 | 4 / 1 | A |
| HU-17 Evitar pagos de tarjeta inválidos | Aprobado | 3 | 0 | 2 / 1 | — |
| HU-18 Ver pagos próximos de tarjeta | Aprobado el cálculo; **la app no tiene pantalla** (H-01) | 15 | 0 | 3 / 0 | — |
| HU-19 Registrar una deuda | Aprobado | 38 | 1 | 4 / 2 | A |
| HU-20 Pagar una deuda | Aprobado. Mismo límite que HU-16 | 19 | 2 | 2 / 1 | A |
| HU-21 Liquidar una deuda | Aprobado | 18 | 1 | 3 / 3 | — |
| HU-22 Evitar pagos de deuda inválidos | Aprobado | 4 | 0 | 1 / 0 | — |
| HU-23 Ver compromisos próximos | Aprobado el cálculo; **la app no tiene pantalla** (H-01) | 15 | 1 | 4 / 1 | — |
| HU-24 Elegir moneda | Aprobado | 11 | 0 | 0 / 0 | — |
| HU-25 Elegir idioma | Aprobado | 11 | 0 | 0 / 0 | — |
| HU-26 Exportar respaldo Excel | Aprobado | 8 | 0 | 0 / 0 | — |
| HU-27 Importar respaldo CSV | Aprobado | 15 | 0 | 0 / 0 | — |
| HU-28 Borrar los datos locales | Aprobado | 13 | 0 | 0 / 0 | — |
| HU-29 Conservar datos al reabrir | Aprobado | 1 | 1 | 0 / 0 | M |
| HU-30 Crear una cuenta | Aprobado | 34 | 3 | 57 / 9 | A |
| HU-31 Iniciar sesión | Aprobado | 92 | 5 | 63 / 23 | A |
| HU-32 Recuperar acceso | Aprobado; de punta a punta con la API real en S5-20 (5 casos, 1 con las pantallas) | 10 | 0 | 44 / 5 | — |
| HU-33 Cerrar sesión | Aprobado | 11 | 0 | 19 / 17 | — |
| HU-34 Proteger mis datos por cuenta | Aprobado | 28 | 2 | 96 / 51 | — |
| HU-35 Usar un servicio externo | **Solo la API**: la app no consulta el tipo de cambio | 0 | 0 | 24 / 0 | — |
| HU-36 Sincronizar dispositivos | Aprobado con instalaciones simuladas (2 casos más en S5-20), no con dos dispositivos reales | 11 | 2 | 5 / 0 | — |
| HU-37 Acceder como contador | Aprobado | 23 | 0 | 49 / 40 | A |
| HU-38 Autorizar a un contador | Aprobado | 9 | 1 | 8 / 3 | — |
| HU-39 Ver clientes autorizados | Aprobado | 11 | 1 | 4 / 3 | A |
| HU-40 Ver resumen y movimientos | Aprobado | 13 | 2 | 9 / 1 | A |
| HU-41 Revocar el acceso | Aprobado | 9 | 1 | 13 / 4 | — |
| HU-42 Solo lectura del contador | Aprobado | 4 | 0 | 11 / 1 | A |

## 4. Registros de pruebas por tarjeta

Cada registro conserva la versión y el entorno en que se ejecutó; no se reescribieron.

| Tarjeta | PR | Registro | Versión | Entorno | Defectos |
| :--- | :--- | :--- | :--- | :--- | :--- |
| S1-16 Modelos y formatos | [#123](https://github.com/JanettheMillan/KoPay/pull/123) | [plan §8.1](plan-de-pruebas.md) | `develop` de la fecha | Flutter 3.47.6, macOS, sin dispositivo | D-01, D-02, D-03 |
| S1-17 Formularios y navegación | [#124](https://github.com/JanettheMillan/KoPay/pull/124), [#126](https://github.com/JanettheMillan/KoPay/pull/126) | [plan §8.2](plan-de-pruebas.md) | `develop` de la fecha | macOS 27.0.1, app de escritorio, 390 × 844 pt | D-05 |
| S1-18 Flujo gasto e ingreso | [#129](https://github.com/JanettheMillan/KoPay/pull/129) | [plan §8.3](plan-de-pruebas.md) | `develop` de la fecha | macOS 27, app de escritorio | D-05 |
| HU-05 y HU-06 | [#186](https://github.com/JanettheMillan/KoPay/pull/186) | [casos-hu-05-06.md](casos-hu-05-06.md) | `develop` en `9ca8249` | Windows 11, Flutter 3.47.5 | D-08 |
| HU-09 | [#193](https://github.com/JanettheMillan/KoPay/pull/193) | [casos-hu-09.md](casos-hu-09.md) | `develop` en `6212619` | Windows 11, Flutter 3.47.5 | — |
| S2-16 Próximos pagos | [#178](https://github.com/JanettheMillan/KoPay/pull/178) | `test/upcoming_payments_test.dart` | — | — | — |
| S2-17 Tarjetas, deudas y pagos | [#215](https://github.com/JanettheMillan/KoPay/pull/215) | [casos-s2-17.md](casos-s2-17.md) | `3b9fc23` y `2ad4c40` | Windows 11, Flutter 3.50.1 | D-09 |
| S2-18 Ajustes y respaldo | [#195](https://github.com/JanettheMillan/KoPay/pull/195) | [casos-s2-18.md](casos-s2-18.md) | `develop` en `3b9fc23` | Windows 11, Flutter 3.47.5 | — |
| S3-16 Validación y autorización | [#184](https://github.com/JanettheMillan/KoPay/pull/184) | [casos-s3-16.md](casos-s3-16.md) | — | — | D-07 |
| S3-17 Interfaz de acceso | [#223](https://github.com/JanettheMillan/KoPay/pull/223) | [casos-s3-17.md](casos-s3-17.md) | `63ecd16` y `e8f392f` | Windows 11, Flutter 3.50.1 | D-12 |
| S3-18 Acceso de punta a punta | [#226](https://github.com/JanettheMillan/KoPay/pull/226) | [casos-s3-18.md](casos-s3-18.md) | `243ac20` | Windows 11, PostgreSQL 16.16 | — |
| S4-16 JWT, renovación y cierre | [#238](https://github.com/JanettheMillan/KoPay/pull/238) | [pruebas-s4-16.md](pruebas-s4-16.md) | `4e424b2` | Windows 11, PostgreSQL 17.11 | — |
| S4-17 Roles y aislamiento | [#192](https://github.com/JanettheMillan/KoPay/pull/192) | [pruebas-s4-17.md](pruebas-s4-17.md) | `6212619` | Windows 11, PostgreSQL 17.11 | — |
| S4-18 Flutter autenticado | [#240](https://github.com/JanettheMillan/KoPay/pull/240) | [pruebas-s4-18.md](pruebas-s4-18.md) | `1f77497` | Windows 11, PostgreSQL 17.11 | — |
| S5-13 Regresión financiera | [#246](https://github.com/JanettheMillan/KoPay/pull/246) | [regresion-s5-13.md](regresion-s5-13.md) | `38bd4d4` | Windows 11, PostgreSQL 16.16 | — |
| S5-14 Contador y servicio externo | [#247](https://github.com/JanettheMillan/KoPay/pull/247) | [pruebas-s5-14.md](pruebas-s5-14.md) | `a264139` | Windows 11, PostgreSQL 16.16 | D-13 |
| S5-16 Instalación del APK | [#244](https://github.com/JanettheMillan/KoPay/pull/244) | [registro](evidencias/s5-16/registro-instalacion.md) | `0357383` | Emulador Android 15, Pixel 7 | — |
| S5-20 Recuperación y sincronización | [#251](https://github.com/JanettheMillan/KoPay/pull/251) | [pruebas-s5-20.md](pruebas-s5-20.md) | `24fd7a7` | Windows 11, PostgreSQL 16.16 | — |

## 5. Capturas

- **Sprint 1:** `evidencias/s1-17` (12) y `s1-18` (4), de la app de escritorio en macOS.
- **Sprints 2 a 4:** una carpeta por tarjeta en `docs/evidencias/` (`s2-04` a `s2-20`, `s3-10` a `s3-12`, `s4-11`), de los recorridos de `integration_test/`.
- **Defectos:** `d-05`, `d-10`, `bug-185` y `hu-09`.
- **1 de diciembre de 2026:** 12 capturas de la app actual en el emulador Android, con su [README](evidencias/capturas-2026-12-01/README.md). Cubren Inicio, Movimientos, formularios, detalle de tarjeta y deuda, editar un pago, el botón desactivado tras un 429 y las tres pantallas del contador.
- **APK:** 2 capturas de la instalación en el emulador.

Las carpetas `s3-15`, `s4-14` y `d-11` no tienen imágenes: son registros de la API o de un cambio sin pantalla.

## 6. Defectos

Todos los defectos registrados están **corregidos y cerrados**. Cada corrección tiene su prueba.

| Defecto | Historia | Detectado en | Issue | Corrección | Estado |
| :--- | :--- | :--- | :--- | :--- | :--- |
| D-01 Emoji de categoría con espacios y mayúsculas | HU-10 | S1-16 | [#132](https://github.com/JanettheMillan/KoPay/issues/132) | [#148](https://github.com/JanettheMillan/KoPay/pull/148) | Cerrado |
| D-02 El plan espera un campo `legacy_income` | HU-02 | S1-16 | [#133](https://github.com/JanettheMillan/KoPay/issues/133) | [#155](https://github.com/JanettheMillan/KoPay/pull/155) | Cerrado |
| D-03 `fromMap` acepta fechas imposibles | HU-08 | S1-16 | [#130](https://github.com/JanettheMillan/KoPay/issues/130) | [#163](https://github.com/JanettheMillan/KoPay/pull/163) | Cerrado |
| D-05 Inicio muestra datos de ejemplo | HU-09 | S1-17, S1-18 | [#131](https://github.com/JanettheMillan/KoPay/issues/131) | [#149](https://github.com/JanettheMillan/KoPay/pull/149) | Cerrado |
| D-06 Pagos con centavos fallan por redondeo | HU-16 | revisión de S2-09 | [#153](https://github.com/JanettheMillan/KoPay/issues/153) | [#154](https://github.com/JanettheMillan/KoPay/pull/154) | Cerrado |
| D-07 `can()` falla con roles como `constructor` | HU-34 | S3-16 | [#183](https://github.com/JanettheMillan/KoPay/issues/183) | [#225](https://github.com/JanettheMillan/KoPay/pull/225) | Cerrado |
| D-08 No se puede eliminar un movimiento | HU-06 | HU-05 y HU-06 | [#185](https://github.com/JanettheMillan/KoPay/issues/185) | [#190](https://github.com/JanettheMillan/KoPay/pull/190) | Cerrado |
| D-09 Editar un pago lo vuelve movimiento normal | HU-16, HU-20 | S2-17 | [#205](https://github.com/JanettheMillan/KoPay/issues/205) | [#206](https://github.com/JanettheMillan/KoPay/pull/206) | Cerrado |
| D-10 No se puede anular un pago | HU-16 | mejora de D-09 | [#207](https://github.com/JanettheMillan/KoPay/issues/207) | [#214](https://github.com/JanettheMillan/KoPay/pull/214) | Cerrado, solo para pagos locales (#211) |
| D-11 El respaldo XLSX omite tarjetas y deudas | HU-26 | cierre del Sprint 2 | [#216](https://github.com/JanettheMillan/KoPay/issues/216) | [#222](https://github.com/JanettheMillan/KoPay/pull/222) | Cerrado |
| D-12 Botón de entrar activo tras un 429 | HU-31 | S3-17 | [#220](https://github.com/JanettheMillan/KoPay/issues/220) | [#221](https://github.com/JanettheMillan/KoPay/pull/221) | Cerrado |
| D-13 Una redirección reenvía el token de Banxico | HU-35 | S5-14 | [#249](https://github.com/JanettheMillan/KoPay/issues/249) | [#250](https://github.com/JanettheMillan/KoPay/pull/250) | Cerrado |

No existe un defecto D-04. En [guion-demo.md](guion-demo.md), D-01 a D-08 son **pasos de la demostración**, no defectos: usan el mismo identificador (véase la sección 7).

## 7. Issues abiertos y limitaciones conocidas

### Issues abiertos

| Issue | Responsable | Qué falta | ¿Afecta a la candidata? |
| :--- | :--- | :--- | :--- |
| [#101](https://github.com/JanettheMillan/KoPay/issues/101) S5-15 | GleipM | Este documento | No |
| [#103](https://github.com/JanettheMillan/KoPay/issues/103) S5-17 | RuAbogado | Revisión final de la documentación y release `v1.0.0` | Entrega |
| [#104](https://github.com/JanettheMillan/KoPay/issues/104) S5-18 | RuAbogado | Demostración y cierre de la entrega | Entrega |

No hay defectos abiertos. [#211](https://github.com/JanettheMillan/KoPay/issues/211), que definía cómo anular un pago en la API, se cerró con el contrato §3.16.1 (#252); falta implementarlo.

### Limitaciones de la candidata (sin issue de defecto)

1. **Anular un pago guardado en la cuenta (#211).** El contrato ya define la ruta (DELETE /api/cards/:id/payments/:paymentId y la de deudas, §3.16.1), pero **la API y la app todavía no la implementan**, y no hay una tarjeta de seguimiento abierta. Con sesión iniciada, la app avisa «Todavía no se puede anular un pago guardado en tu cuenta»; es deliberado y lo vigilan RCD-07 y UIR-07. Sin sesión, anular un pago sigue funcionando y devuelve el saldo (D-10).
2. **Próximos pagos sin pantalla (H-01, HU-18 y HU-23).** `computeUpcoming` pasa sus pruebas y la API responde `/api/upcoming`, pero ninguna pantalla de la app los muestra. El manual dice que dependía de S5-11, que ya se mergeó sin esa pantalla. **Atendido después de esta consolidación:** Inicio tiene el resumen "Próximos pagos" y la pantalla con la lista (UI-PROX-01 a 05, [capturas](evidencias/capturas-2026-12-01/README.md)).
3. **El tipo de cambio no está en la app (HU-35).** Solo existe la API; no hay pantalla ni consulta en `lib/`.
4. **Sin dispositivos reales.** No se probó en iPhone ni en un Android físico, ni la sincronización en dos teléfonos reales.
5. **UT-30 omitido:** no existe la función de fecha relativa.
6. **Etiqueta del resumen del contador.** En `contador-resumen.png`, «Pagos de tarjeta» suma también el pago de la deuda; el total es correcto. Observación de las [capturas del 1 de diciembre](evidencias/capturas-2026-12-01/README.md), sin issue.

### Documentación que no coincide con la versión

- **Plan de pruebas.** UT-03, UT-20 y UT-33 ya tenían su reejecución (§8.4, §8.6 y §8.7). UT-14, UT-15, UI-07 y FUT-25 seguían como Bloqueado en §8.1 y §8.2 aunque hoy pasan; se reejecutaron en [plan §8.9](plan-de-pruebas.md). UT-15 solo comprueba las fechas en español, y UT-30 sigue bloqueado.
- **Manual del sistema.** Indica HU-36 como *pendiente* y los próximos pagos como dependientes de S5-11.
- **Contrato.** Documenta la ruta de anulación de pagos (§3.16.1), que todavía no existe en la API. La afirmación de S4-14 de que lo que responde la API coincide con el contrato no incluye esa ruta.
- **Guion de la demostración.** Usa D-01 a D-08 para sus pasos, igual que los defectos; conviene renombrarlos (por ejemplo, P-xx) para no confundirlos.
- **PostgreSQL.** Los registros de S4-16, S4-17 y S4-18 dicen 17.11 y el README, 16. S5-13 comprobó S4-16 con la 16: pasa.

## 8. Ejecución de esta consolidación

| Dato | Valor |
| :--- | :--- |
| Fecha | 1 de diciembre de 2026 |
| Responsable | `GleipM` |
| Versión | `develop` en `90fdfb6` |
| Entorno | Windows 11, Flutter 3.50.1, Node 26.13.1, PostgreSQL 16.16 local, sin dispositivo |

| Ejecución | Resultado |
| :--- | :--- |
| `flutter test` (suite completa, sin la API) | 619 aprobadas, 23 omitidas, 0 fallidas |
| Pruebas de punta a punta con la API y PostgreSQL (acceso, tarjetas y deudas, movimientos e ingresos, contador) | 21 aprobadas, 0 fallidas |
| Suma de las dos (21 de las 23 omitidas se ejecutaron aparte) | 640 aprobadas, 2 omitidas, 0 fallidas |
| `npx jest` en `backend/` (memoria) | 371 aprobadas, 0 fallidas |
| `npx jest --config jest.db.config.js --runInBand` (PostgreSQL) | 102 aprobadas, 0 fallidas |
| `flutter analyze` | 0 errores, 0 advertencias, 89 avisos informativos |

Las 2 omitidas son CFG-06 y UT-30. Las 7 pruebas de punta a punta de S5-20 (#251) se agregaron a `develop` después de esta corrida y se ejecutaron en su tarjeta, sobre `24fd7a7`.

## 9. Sin ejecutar

- Android físico, iPhone y la sincronización en dos teléfonos reales.
- El APK final de `main` y su instalación en un teléfono.
- El envío real de correo (SMTP) y el servicio de Banxico real: no hay `BANXICO_TOKEN` en este equipo.
- La API publicada en Railway.
- Las pruebas de `integration_test/` en esta corrida: se ejecutaron en las tarjetas de cada Sprint, en macOS.
