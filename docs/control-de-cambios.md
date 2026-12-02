# Control de cambios

Registra los cambios al alcance, a los requisitos o al plan después de aprobarse el [plan del proyecto](plan-del-proyecto.md).

**Regla del equipo** (plan §7 y [contrato](contrato-api-acceso.md)): cualquier cambio sigue estos pasos.
1. Se propone en un Issue.
2. Si toca la API, primero se cambia el contrato en un PR propio.
3. Se agrega o ajusta la historia, la prueba y la tarjeta antes de implementarlo.

## 1. Cambios aprobados

| ID | Fecha | Cambio | Motivo | Impacto | Registro |
| :--- | :--- | :--- | :--- | :--- | :--- |
| CC-01 | 26 nov 2026 | Un pago no se edita como movimiento normal: conserva su tarjeta o deuda y el monto solo se cambia desde ahí | D-09: editarlo rompía el saldo | Hoja de edición con el monto bloqueado | [#205](https://github.com/JanettheMillan/KoPay/issues/205) |
| CC-02 | 26 nov 2026 | Se puede anular un pago desde su tarjeta o deuda, y eso devuelve el saldo | D-10: no había forma de corregir un pago | Nueva acción en el detalle | [#207](https://github.com/JanettheMillan/KoPay/issues/207) |
| CC-03 | 26 nov 2026 | Después de un `429`, el botón de entrar se desactiva 30 segundos | D-12: el contrato decía "un momento" sin medida | Contrato §2 actualizado | [#220](https://github.com/JanettheMillan/KoPay/issues/220) |
| CC-04 | 26 nov 2026 | Límite de 10 intentos de inicio de sesión en 15 minutos; producción no arranca con `CORS_ORIGIN=*` | Revisión de seguridad S4-13 | Contrato §2 y §3.2 | [#202](https://github.com/JanettheMillan/KoPay/pull/202) |
| CC-05 | 27 nov 2026 | El respaldo XLSX incluye tarjetas, deudas y pagos | D-11: el respaldo estaba incompleto | Formato de exportación | [#216](https://github.com/JanettheMillan/KoPay/issues/216) |
| CC-06 | 27 nov 2026 | Identidad final de la app: `com.kodisof.kopay` y nombre "KoPay" | Requisito para firmar el primer APK | Android e iOS | [#227](https://github.com/JanettheMillan/KoPay/pull/227) |
| CC-07 | 1 dic 2026 | Los pagos se registran en la API con `POST …/payments` en lugar de un `PUT` del saldo | Revisión de #236: el pago solo quedaba en el teléfono | Contrato §3.16; S5-11 | [#237](https://github.com/JanettheMillan/KoPay/pull/237) |
| CC-08 | 1 dic 2026 | La API no sigue redirecciones de Banxico | D-13: el token se reenviaba a otro servidor | Servicio de tipo de cambio | [#249](https://github.com/JanettheMillan/KoPay/issues/249), [#250](https://github.com/JanettheMillan/KoPay/pull/250) |
| CC-09 | 1 dic 2026 | Se define cómo anular un pago guardado en la API (`DELETE …/payments/:paymentId`) | Completar D-10 con la API | Contrato §3.16.1; falta implementar | [#211](https://github.com/JanettheMillan/KoPay/issues/211), [#252](https://github.com/JanettheMillan/KoPay/pull/252) |
| CC-10 | 1 dic 2026 | En el resumen del contador, "Pagos de tarjeta" pasa a "Pagos de tarjetas y deudas" | La cifra ya sumaba ambos pagos; solo el texto era impreciso | Texto en español e inglés | [captura](evidencias/capturas-2026-12-01/contador-resumen-etiqueta-corregida.png) |
| CC-11 | 1 dic 2026 | Inicio muestra "Próximos pagos": un resumen que abre la lista de compromisos de tarjetas y deudas | H-01 de S5-15 (#256): el cálculo existía pero ninguna pantalla lo mostraba (HU-18, HU-23) | Sección en Inicio y pantalla nueva | [captura](evidencias/capturas-2026-12-01/proximos-pagos.png) |
| CC-12 | 1 dic 2026 | El contador descarga un **reporte mensual** (XLSX) del cliente desde su resumen: totales del mes y movimientos | La vista del contador solo consultaba; el equipo pidió que tuviera una salida útil. Cambia en parte CD-02 ("informes descargables"): es un reporte informativo, **no una factura fiscal (CFDI)** | Botón en el resumen del cliente; sigue siendo solo lectura (HU-42) | [captura](evidencias/capturas-2026-12-01/contador-reporte-boton.png) |

## 2. Cambios descartados o que quedan fuera

| ID | Fecha | Qué | Decisión | Registro |
| :--- | :--- | :--- | :--- | :--- |
| CD-01 | nov 2026 | Tarjeta "Probar registro de un ingreso (HU-02)" como prueba manual aparte | Descartada por decisión del equipo. HU-02 queda cubierta por la prueba automática de #134 y la regresión S5-13 | [#8](https://github.com/JanettheMillan/KoPay/issues/8) |
| CD-02 | — | Conexión automática con bancos, edición de finanzas ajenas por el contador e informes contables descargables | Fuera de alcance desde el plan. Desde CC-12 el contador sí descarga un reporte mensual informativo; las facturas fiscales (CFDI) y la edición siguen fuera | [plan](plan-del-proyecto.md) §7 |

## 3. Pendientes conocidos para la entrega

| Qué | Por qué queda pendiente | Dónde |
| :--- | :--- | :--- |
| Pantalla del tipo de cambio en la app (HU-35) | La API está lista (Banxico FIX en Railway); la pantalla no se priorizó | [revision-contrato-s4-14.md](revision-contrato-s4-14.md), [pruebas-s5-14.md](pruebas-s5-14.md) |
| Implementar la anulación de pagos en la API | El contrato se aprobó el 1 de diciembre; la app avisa y no cambia nada mientras tanto | [#211](https://github.com/JanettheMillan/KoPay/issues/211) |
