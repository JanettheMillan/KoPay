# Regresión financiera de todos los módulos

**Tarjeta:** S5-13 · [#99](https://github.com/JanettheMillan/KoPay/issues/99). **Historias:** HU-01 a HU-29.

## 1. Alcance

Se ejecutó todo lo automatizado sobre `develop` y se agrupó el resultado por historia: movimientos e ingresos, categorías, tarjetas, deudas y pagos, ajustes, respaldo y borrado. La app ya guarda en la API cuando hay sesión (S5-07 a S5-11), así que además de la suite se corrieron las pruebas de punta a punta con la API local y PostgreSQL 16, y se agregaron las que faltaban para movimientos e ingresos.

«Aprobado» significa que las pruebas citadas se ejecutaron y pasaron. No incluye un recorrido en dispositivo.

## 2. Resultado por módulo

| Módulo | Historias | Resultado | Defecto |
| :--- | :--- | :--- | :--- |
| Movimientos e ingresos | HU-01 a HU-09 | **Aprobado** | — |
| Persistencia local | HU-29 | **Aprobado** | — |
| Categorías | HU-10 a HU-12 | **Aprobado** | — |
| Tarjetas | HU-13 a HU-18 | **Aprobado** | — |
| Deudas | HU-19 a HU-23 | **Aprobado** | — |
| Ajustes (moneda e idioma) | HU-24, HU-25 | **Aprobado** | — |
| Respaldo (XLSX y CSV) | HU-26, HU-27 | **Aprobado** | — |
| Borrado local | HU-28 | **Aprobado** | — |

Ninguna prueba falló. Una prueba omitida cita una historia de este rango (HU-09); se explica en la sección 6.

## 3. Pruebas por historia

Cada cifra es el número de pruebas cuyo nombre cita la historia. Una prueba que cita varias historias cuenta en cada una. «Backend» suma la corrida en memoria y la de PostgreSQL. Todas pasaron; la única omitida está en HU-09.

| Historia | Flutter | Backend | Historia | Flutter | Backend |
| :--- | :---: | :---: | :--- | :---: | :---: |
| HU-01 Registrar un gasto | 11 | 2 | HU-16 Pago de tarjeta | 36 | 5 |
| HU-02 Registrar un ingreso | 16 | 6 | HU-17 Pago de tarjeta inválido | 3 | 3 |
| HU-03 Movimiento positivo | 3 | 1 | HU-18 Pagos próximos de tarjeta | 15 | 3 |
| HU-04 Registros incompletos | 4 | 2 | HU-19 Registrar una deuda | 38 | 6 |
| HU-05 Editar un movimiento | 7 | 2 | HU-20 Pagar una deuda | 19 | 3 |
| HU-06 Eliminar un movimiento | 8 | 2 | HU-21 Liquidar una deuda | 18 | 6 |
| HU-07 Consultar el historial | 2 | 1 | HU-22 Pago de deuda inválido | 4 | 1 |
| HU-08 Consultar un mes | 6 | 1 | HU-23 Compromisos próximos | 15 | 5 |
| HU-09 Conocer el balance | 13 (+1 omitida) | 5 | HU-24 Elegir moneda | 11 | — |
| HU-10 Usar categorías | 9 | — | HU-25 Elegir idioma | 11 | — |
| HU-11 Crear categorías | 4 | — | HU-26 Exportar respaldo Excel | 8 | — |
| HU-12 Administrar categorías | 5 | — | HU-27 Importar respaldo CSV | 15 | — |
| HU-13 Registrar una tarjeta | 44 | 6 | HU-28 Borrar los datos locales | 13 | — |
| HU-14 Editar una tarjeta | 20 | 2 | HU-29 Conservar datos al reabrir | 1 | — |
| HU-15 Eliminar una tarjeta | 6 | 2 | | | |

Categorías, ajustes, respaldo y borrado son locales: no pasan por la API.

## 4. Casos nuevos

Los casos de movimientos e ingresos con la API real no existían. Están en `test/e2e_movements_incomes_api_test.dart`. Usan `MovementProvider` e `IncomeProvider` con sus clientes HTTP reales, la API en ejecución y PostgreSQL; SQLite va en un archivo temporal.

| Caso | Historia | Qué se hace | Resultado esperado | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| E2E-MI-01 | HU-01, HU-02, HU-03, HU-07, HU-08, HU-09 | Un gasto, una entrada y un gasto de otro mes, más un ingreso | La API guarda todo con versión 1; el historial va del más reciente al más antiguo; noviembre muestra solo sus dos movimientos; ingresos 13 000.75, gastos 150.55 y saldo 12 850.20 | Aprobado |
| E2E-MI-02 | HU-05, HU-06 | Editar y borrar un movimiento y un ingreso | La edición sube la versión a 2; borrar los quita de la API y del teléfono | Aprobado |
| E2E-MI-03 | HU-04 | Movimientos con monto cero, descripción vacía y sin categoría; ingreso sin nombre | Se rechazan y no llegan a la API ni a SQLite | Aprobado |
| E2E-MI-04 | HU-29 | Cerrar la app y reabrirla sin red, con la sesión iniciada | Los registros siguen y se marca que no hay conexión | Aprobado |
| E2E-MI-05 | HU-34, HU-36 | Dos teléfonos, una versión vieja, otra cuenta y cerrar sesión | El segundo teléfono ve lo mismo; la versión vieja da 409 en movimientos e ingresos; otra cuenta no ve nada; cerrar sesión borra la copia | Aprobado |

Se ejecutaron dos veces seguidas. **Control:** con la API apagada, los 5 casos fallaron. **Defecto introducido:** al quitar de `MovementProvider.delete` la llamada de borrado a la API, E2E-MI-02 falló; el código se restauró.

### Casos del plan que estaban en Fallido o Bloqueado

`docs/plan-de-pruebas.md` todavía muestra el resultado antiguo de estos casos. En esta corrida pasan, salvo UT-30:

| Caso | Antes | Ahora |
| :--- | :--- | :--- |
| UT-03 | Fallido (D-02) | Aprobado |
| UT-14 | Bloqueado (necesitaba HU-24) | Aprobado, en MXN, USD y EUR |
| UT-15 | Bloqueado (necesitaba HU-25) | Aprobado |
| UT-20 | Fallido (D-01) | Aprobado |
| UT-33 | Fallido (D-03) | Aprobado |
| UI-07 | Bloqueado | Aprobado |
| FUT-25 | Bloqueado | Aprobado |
| UT-30 | Bloqueado | **Sigue omitido:** no existe la función de fecha relativa |

## 5. Defectos

No se encontraron defectos nuevos. Los defectos anteriores de este rango están cerrados: D-01, D-02, D-03, D-05, D-06 y D-09 a D-12 (D-07 es de roles).

## 6. Ejecución

| Dato | Valor |
| :--- | :--- |
| Fecha | 1 de diciembre de 2026 |
| Responsable | `GleipM` |
| Versión | `develop` en `38bd4d4`, más las pruebas de esta tarjeta. Los commits siguientes hasta `b7451fb` solo cambian documentación |
| Entorno | Windows 11, Flutter 3.50.1, Node 26.13.1, PostgreSQL 16.16 local, sin dispositivo |

| Ejecución | Resultado |
| :--- | :--- |
| `flutter test` (suite completa, sin la API) | 619 aprobadas, 23 omitidas, 0 fallidas |
| `e2e_auth_api_test.dart`, `e2e_cards_debts_api_test.dart` y `e2e_movements_incomes_api_test.dart` con la API y PostgreSQL | 17 aprobadas, 0 fallidas |
| Suma de las dos (las 17 omitidas de la suite se ejecutaron aparte) | 636 aprobadas, 6 omitidas, 0 fallidas |
| `npx jest` en `backend/` (memoria) | 362 aprobadas, 0 fallidas |
| `npx jest --config jest.db.config.js --runInBand` (PostgreSQL) | 102 aprobadas, 0 fallidas |
| `flutter analyze` | 0 errores, 0 advertencias, 89 avisos informativos |

### Las 6 omitidas

| Omitida | Motivo |
| :--- | :--- |
| E2E-CON-01 a E2E-CON-04 (HU-38 a HU-41; E2E-CON-02 también cita HU-09) | Necesitan credenciales de una cuenta de contador. Corresponden a S5-14 ([#100](https://github.com/JanettheMillan/KoPay/issues/100)) |
| CFG-06 | Necesita un archivo de configuración; se ejecutó aparte en S4-18 |
| UT-30 | No existe la función de fecha relativa |

## 7. Hallazgos

- **HU-29:** solo una prueba la cita por nombre, la nueva E2E-MI-04. Ya había pruebas de reapertura sin la etiqueta, como `database_operations_test.dart` y el recorrido S1-17.
- **Plan de pruebas desactualizado:** la tabla de la sección anterior sigue con los resultados antiguos en `docs/plan-de-pruebas.md`. Conviene corregirla al consolidar la versión ([#101](https://github.com/JanettheMillan/KoPay/issues/101)).
- **PostgreSQL:** esta corrida usó la 16, que es la que indica el README. Las pruebas de S4-16 y S4-18 se documentaron con la 17.

## 8. Sin ejecutar

- No se probó en Android ni en iPhone: no hay dispositivo ni emulador. No hay capturas; la evidencia es la salida de `flutter test` y `jest`.
- No se ejecutaron las pruebas de `integration_test/`.
- No se probó contra la API publicada en Railway.
- La precisión financiera en dispositivo y el diseño responsive en iPhone y Android (DISP y PF del plan) siguen pendientes.
