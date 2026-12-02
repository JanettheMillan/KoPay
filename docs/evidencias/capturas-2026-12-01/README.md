# Capturas de pantallas · 1 de diciembre de 2026

Capturas de la app actual para las tarjetas cuya pantalla no tenía captura en su PR. Se tomaron **el 1 de diciembre de 2026**, no en la fecha de cada tarjeta: muestran cómo funciona hoy lo que esa tarjeta construyó ([guía de evidencias](../../guia-de-evidencias.md): no se asignan fechas atrasadas).

- **App:** KoPay de `develop` en `2fdb919`, compilada en modo debug con `config/dev.json`.
- **Dispositivo:** emulador Android 15 (API 35), Pixel 7, arm64.
- **API:** la API Node de este repositorio en local (`10.0.2.2:3000`), con PostgreSQL 16 y las migraciones 001 a 007.
- **Datos:** de ejemplo, no personales:
  - Ana (`user`): gastos, una entrada, nómina, tarjeta Oro con un pago y préstamo con un pago.
  - Carla (`accountant`), autorizada por Ana.
  - Beto (`user`), con 10 intentos fallidos de inicio de sesión.

| Captura | Qué muestra | Tarjetas |
| :--- | :--- | :--- |
| `inicio.png` | Inicio con balance, ingresos, gastos y pagos del mes, cargados desde la API | #21 (S1-06), #94 (S5-08) |
| `inicio-tarjetas-deudas.png` | Inicio: tarjeta con crédito disponible y deuda con saldo y estado | #42 (S2-10), #43 (S2-11) |
| `movimientos.png` | Historial por mes con gastos, entradas, pagos e ingresos de la API | #30 (S1-15), #93 (S5-07) |
| `nuevo-gasto.png` | Formulario de gasto o entrada: monto, descripción, categoría, fecha y nota | #28 (S1-13) |
| `nuevo-ingreso.png` | Formulario de ingreso: nombre, monto, fecha y nota | #29 (S1-14) |
| `detalle-tarjeta.png` | Crédito disponible = límite − saldo usado; pagos de la tarjeta | #42 (S2-10) |
| `detalle-deuda.png` | Saldo restante después del pago, mensualidad, vencimiento y estado | #43 (S2-11) |
| `editar-pago.png` | Editar un pago: sigue en la categoría Pago y el monto solo se cambia desde su tarjeta o deuda | #205 (D-09) |
| `login-429-boton-desactivado.png` | Tras 10 fallos, la contraseña correcta recibe "Demasiados intentos" y el botón Entrar queda desactivado | #220 (D-12) |
| `contador-clientes.png` | Vista de contador: solo Clientes autorizados, sin Inicio, Ajustes ni botón + | #75 (S4-09), #95 (S5-09) |
| `contador-resumen.png` | Resumen de Ana que ve el contador; coincide con su Inicio | #95 (S5-09) |
| `contador-historial.png` | Historial del mes de Ana, marcado "Solo lectura" | #95 (S5-09) |
| `inicio-proximos-pagos.png` | Inicio: resumen "1 por pagar · el próximo vence el 10 dic" (el préstamo ya está cubierto) | HU-18, HU-23 |
| `proximos-pagos.png` | Pantalla Próximos pagos: Oro pendiente en 9 días y Préstamo cubierto en 11 días | HU-18, HU-23 |
| `contador-reporte-boton.png` | Resumen del cliente para el contador con el botón "Descargar reporte del mes" | HU-40 |
| `contador-reporte-compartir.png` | Al tocarlo se comparte `kopay-reporte-ana-ejemplo-2026-12.xlsx` (hojas Resumen y Movimientos) | HU-40, HU-42 |

**Observación:** en el resumen del contador, la fila "Pagos de tarjeta" ($1,500) suma también el pago de la deuda ($1,000). El total es correcto y coincide con "Pagos" de Inicio de Ana, pero la etiqueta debería decir solo "Pagos". **Corregido el mismo día:** ahora dice "Pagos de tarjetas y deudas" (`contador-resumen-etiqueta-corregida.png`).
