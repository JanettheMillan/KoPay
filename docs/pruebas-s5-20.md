# Verificación final de recuperación y sincronización

**Tarjeta:** S5-20 · [#106](https://github.com/JanettheMillan/KoPay/issues/106). **Historias:** HU-32 (recuperar acceso) y HU-36 (sincronizar dispositivos).
**Tarjetas de origen:** S4-19 ([#85](https://github.com/JanettheMillan/KoPay/issues/85)), S4-20 ([#86](https://github.com/JanettheMillan/KoPay/issues/86)) y S5-19 ([#105](https://github.com/JanettheMillan/KoPay/issues/105)).

## 1. Qué se verificó y con qué

La recuperación y la sincronización solo se habían probado con APIs simuladas o con la API en memoria. Aquí se recorren con la app y la API reales:

- **App:** las pantallas de Iniciar sesión y Recuperar acceso, y los proveedores de movimientos, ingresos, tarjetas y deudas, con sus clientes HTTP reales.
- **API Node** en ejecución con **PostgreSQL 16**, en una base vacía de pruebas.
- **El correo:** en `development` la API no envía correos; escribe el código en su consola (contrato §3.7). Las pruebas lo leen del archivo donde se guardó esa salida.

**Dispositivos.** No hubo teléfonos ni emuladores. Cada «instalación» es una carpeta con su propia base SQLite y su propia sesión, corriendo dentro de `flutter test` en una computadora con Windows 11. Esto prueba la lógica de sincronización, pero **no** la app compilada en dos dispositivos reales.

## 2. Resultado por historia

«Aprobado» significa que las pruebas citadas se ejecutaron y pasaron.

| Historia | Criterio | Casos | Resultado |
| :--- | :--- | :--- | :--- |
| HU-32 · Recuperar acceso | Restablecer el acceso sin exponer la contraseña; el código no válido, vencido, usado o agotado se rechaza | E2E-FIN-01 a E2E-FIN-05 | **Aprobado** |
| HU-36 · Sincronizar dispositivos | Los cambios aparecen en la segunda instalación, sin duplicados ni datos de otra cuenta | E2E-FIN-04, E2E-FIN-06, E2E-FIN-07 | **Aprobado**, con dos instalaciones simuladas |

No se encontraron defectos nuevos.

## 3. Casos nuevos

Están en `test/e2e_recovery_sync_api_test.dart`.

### Recuperación de acceso (HU-32)

| Caso | Qué se hace | Resultado esperado y comprobado | Resultado |
| :--- | :--- | :--- | :--- |
| E2E-FIN-01 | Desde las pantallas: Olvidé mi contraseña, pedir el código, escribirlo con una contraseña nueva | Regresa a Iniciar sesión con el correo escrito y sin sesión; la contraseña anterior da «Correo o contraseña incorrectos»; la nueva abre la sesión | Aprobado |
| E2E-FIN-02 | Código incorrecto; correo sin cuenta; código vencido; código ya usado; código reemplazado por otro | Los cinco casos dan el mismo error (`El código no es válido o ya venció`); el código nuevo sí sirve | Aprobado |
| E2E-FIN-03 | Cinco intentos con código incorrecto; después, uno incorrecto y el correcto | Los cinco dan 400; desde el sexto, 429 `Demasiados intentos. Pide un código nuevo.`, aun con el código correcto; un código nuevo funciona | Aprobado |
| E2E-FIN-04 | Dos teléfonos con sesión; cambiar la contraseña con el código | Los dos pierden la sesión, también al renovar, y avisan que venció; con la contraseña nueva se vuelve a entrar y el movimiento guardado sigue ahí | Aprobado |
| E2E-FIN-05 | Revisar respuestas, base y consola de la API | La respuesta solo trae `message`; el código se guarda como hash de 64 caracteres; la contraseña se guarda con `scrypt`; la consola no muestra la contraseña | Aprobado |

El vencimiento se simuló moviendo en la base las fechas del código a hace 15 minutos; no se esperó el tiempo real. La espera de un minuto entre correos se saltó de la misma forma.

### Sincronización (HU-36)

| Caso | Qué se hace | Resultado esperado y comprobado | Resultado |
| :--- | :--- | :--- | :--- |
| E2E-FIN-06 | Guardar un movimiento, un ingreso, una tarjeta y una deuda **antes** de iniciar sesión; iniciar sesión en el primer teléfono, en el segundo y repetir salir y entrar dos veces en los dos | La API guarda **uno** de cada; las dos instalaciones muestran uno de cada; al cerrar sesión la copia local queda vacía; otra cuenta en el mismo teléfono no ve nada | Aprobado |
| E2E-FIN-07 | Un teléfono crea y paga (movimiento, ingreso, tarjeta, deuda, un pago de tarjeta y uno de deuda); el segundo edita, paga y borra | El segundo ve saldos y pagos correctos; el primero ve la edición, el pago extra y el borrado; la API guarda 1 movimiento, 3 pagos, 0 ingresos, 1 tarjeta y 1 deuda; otra cuenta no ve nada | Aprobado |

HU-36 también tiene las pruebas de versiones y conflictos (409) de S5-07 a S5-11 y de S5-13 (E2E-MI-05, E2E-CD-03 y REM-17).

**Datos usados:** cuentas de prueba con correos únicos por ejecución; montos como −45, 1 000, 3 000 y 9 000; tarjeta «Oro» y deuda «Préstamo auto». Sin datos reales.

## 4. Controles

- **Con la API apagada**, los 7 casos fallan.
- **Defecto introducido:** al quitar de `MovementProvider` el marcado de los movimientos locales que ya se subieron, E2E-FIN-06 falló con `[2, 1, 1, 1]` en lugar de `[1, 1, 1, 1]` (un movimiento duplicado). El código se restauró.

## 5. Ejecución

| Dato | Valor |
| :--- | :--- |
| Fecha | 1 de diciembre de 2026 |
| Responsable | `GleipM` |
| Versión | `develop` en `24fd7a7`, más las pruebas de esta tarjeta. Los commits siguientes hasta `90fdfb6` son S5-14 y D-13 (servicio de Banxico), que no tocan recuperación ni sincronización |
| Entorno | Windows 11, Flutter 3.50.1, Node 26.13.1, PostgreSQL 16.16 local, sin dispositivo |

| Ejecución | Resultado |
| :--- | :--- |
| `flutter test test/e2e_recovery_sync_api_test.dart` con la API y PostgreSQL | 7 aprobadas, 0 fallidas (dos veces seguidas) |
| Todas las pruebas de punta a punta con la API (acceso, tarjetas y deudas, movimientos e ingresos, contador y esta tarjeta) | 28 aprobadas, 0 fallidas |
| `flutter test` (suite completa, sin la API) | 619 aprobadas, 30 omitidas, 0 fallidas |
| Suma de las dos (28 de las 30 omitidas se ejecutaron aparte) | 647 aprobadas, 2 omitidas, 0 fallidas |
| `npx jest` en `backend/` (memoria) | 362 aprobadas, 0 fallidas |
| `npx jest --config jest.db.config.js --runInBand` (PostgreSQL) | 102 aprobadas, 0 fallidas |
| `flutter analyze` | 0 errores, 0 advertencias, 90 avisos informativos |

Las 2 omitidas son CFG-06 y UT-30. Las pruebas del backend se ejecutaron sobre `24fd7a7`.

Pruebas existentes de estas historias, también aprobadas en esa corrida: HU-32, 15 de Flutter (5 con API real), 44 del backend en memoria y 5 en PostgreSQL; HU-36, 14 de Flutter (5 con API real) y 5 del backend.

## 6. Cómo repetirlo

1. Base vacía de pruebas en PostgreSQL 16; en `backend/`: `npm ci`, `npm run migrate` y `npm start` con `NODE_ENV=development`, **guardando la salida de la API en un archivo**.
2. En la raíz, con la API en el puerto 3000:

```
flutter test test/e2e_recovery_sync_api_test.dart --dart-define=API_URL=http://127.0.0.1:3000 --dart-define=API_LOG=<archivo de la salida de la API> --dart-define=E2E_DB=postgres://usuario:clave@localhost:5432/<base> --dart-define=PSQL=<ruta de psql>
```

Sin esos datos, las pruebas se omiten. No usar una base con datos reales.

## 7. Hallazgos

- **Un correo por minuto:** pedir otro código antes de un minuto no genera uno nuevo y el anterior sigue valiendo (contrato §3.7). Para la persona parece que se reenvió el correo; es el comportamiento acordado.
- **Sin conexión:** con la sesión iniciada, guardar sin red lanza un error y no deja el cambio pendiente; es el alcance acordado para S5-19. Con red caída, la app solo muestra la copia guardada (E2E-MI-04).

## 8. Sin ejecutar

- **Dos dispositivos reales:** la tarjeta S5-19 pedía dos dispositivos o emuladores y no los hubo. Las instalaciones se simularon con carpetas separadas.
- **Correo real:** no se probó el envío por SMTP ni que el correo llegue; en producción el código nunca sale en la consola.
- No se probó en Android ni en iPhone. No hay capturas; la evidencia es la salida de `flutter test` y `jest`.
- No se ejecutaron las pruebas de `integration_test/`.
- No se probó contra la API publicada en Railway.
