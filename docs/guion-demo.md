# Guion de la demostración (S5-18)

**Tarjeta:** #104 · S5-18 · Sprint 5
**Historias:** HU-01 a HU-42
**Criterio de aceptación:** la demo recorre usuario, contador y errores clave, con resultados registrados.

Este guion fija qué se muestra, en qué orden, con qué datos y qué debe verse. La columna **Resultado** se llena **el día de la demo** con lo que realmente pase. Mientras no se haya ejecutado dice *Pendiente* ([guía de evidencias](guia-de-evidencias.md), §3).

## 1. Preparación (un día antes)

| # | Qué | Cómo se comprueba |
| :--- | :--- | :--- |
| P-1 | APK final de `main` con la etiqueta `v1.0.0` (#103), instalado en el teléfono de la demo | En Ajustes del teléfono → Apps → KoPay se ve la versión `1.0.0` |
| P-2 | La API de Railway responde | `https://kopay-api-production.up.railway.app/api/health` → `data.ok: true` |
| P-3 | Dos cuentas preparadas, **con datos de ejemplo y no personales**: Ana (`user`) y Carla (`accountant`) | Carla se pasa a contador con el `UPDATE` de §3 de `e2e_contador_api_test.dart` |
| P-4 | Un segundo teléfono o un emulador con la misma cuenta de Ana, para mostrar la sincronización | Ana entra en los dos |
| P-5 | Pantalla del teléfono proyectada o grabada | La grabación queda como evidencia |
| P-6 | Plan B si no hay internet: grabación del recorrido completo hecha el día anterior | Archivo en `docs/evidencias/s5-18/` |

## 2. Recorrido

Duración objetivo: 12 minutos. Datos sugeridos: un gasto "Café 85.50", un ingreso "Nómina 12,500", la tarjeta "Oro BBVA" con límite de 20,000 y la deuda "Préstamo 3,000".

### Usuario (Ana)

| # | Paso | Historias | Qué debe verse | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| DEMO-01 | Abrir la app sin sesión y crear la cuenta de Ana | HU-30 | Registro y entrada directa a Inicio | Pendiente |
| DEMO-02 | Registrar el gasto, la entrada y el ingreso | HU-01 a HU-04 | Aparecen en Movimientos con su categoría | Pendiente |
| DEMO-03 | Ver Inicio | HU-09 | Ingresos, gastos y balance del mes cuadran con lo capturado | Pendiente |
| DEMO-04 | Editar el gasto y borrar la entrada | HU-05, HU-06 | El cambio y el borrado se reflejan en Inicio | Pendiente |
| DEMO-05 | Crear la tarjeta y pagarle 500 | HU-13 a HU-16 | El saldo usado baja y aparece el pago | Pendiente |
| DEMO-06 | Crear la deuda y liquidarla | HU-19 a HU-21 | La deuda queda *Pagada* | Pendiente |
| DEMO-07 | Ver próximos vencimientos | HU-18, HU-23 | La tarjeta aparece con su día de pago | Pendiente |
| DEMO-08 | En el segundo teléfono, abrir con la cuenta de Ana | HU-36 | Ve los mismos movimientos, tarjeta, pago y deuda | Pendiente |
| DEMO-09 | Ajustes: moneda, idioma y exportar respaldo | HU-24 a HU-27 | El formato cambia y el archivo se genera | Pendiente |
| DEMO-10 | Autorizar a Carla como contador | HU-38 | Diálogo de consentimiento y aviso "Contador autorizado" | Pendiente |
| DEMO-11 | Cerrar sesión | HU-33, HU-34 | Vuelve a Iniciar sesión sin datos de Ana a la vista | Pendiente |

### Contador (Carla)

| # | Paso | Historias | Qué debe verse | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| DEMO-12 | Entrar como Carla | HU-31, HU-37 | Vista de contador, sin Ajustes ni botón + | Pendiente |
| DEMO-13 | Abrir la lista de clientes y elegir a Ana | HU-39 | Ana aparece con la fecha del permiso | Pendiente |
| DEMO-14 | Ver el resumen y el historial del mes | HU-40 | Mismo resumen que Inicio de Ana (DEMO-03) | Pendiente |
| DEMO-15 | Intentar modificar algo | HU-42 | No hay forma de editar; solo lectura | Pendiente |
| DEMO-16 | En el otro teléfono, Ana revoca a Carla. Carla actualiza | HU-41 | Aviso "Acceso retirado" y lista vacía | Pendiente |

### Errores clave

| # | Paso | Historias | Qué debe verse | Resultado |
| :--- | :--- | :--- | :--- | :--- |
| DEMO-17 | Registrar con el correo de Ana | HU-30 | "Ya existe una cuenta con ese correo" en el campo | Pendiente |
| DEMO-18 | Entrar con contraseña incorrecta | HU-31 | Aviso arriba del formulario y contraseña vacía | Pendiente |
| DEMO-19 | Capturar un gasto sin monto | HU-01 | Mensaje en el campo; no se guarda | Pendiente |
| DEMO-20 | Pagar más que el saldo de la tarjeta | HU-17 | "El pago no puede ser mayor que el saldo usado" | Pendiente |
| DEMO-21 | Modo avión y registrar un pago | HU-36 | "No se pudo conectar con KoPay…"; no se guarda nada | Pendiente |
| DEMO-22 | Recuperar acceso con el correo de Ana | HU-32 | Llega el correo con el código y se cambia la contraseña | Pendiente |

## 3. Registro

- Al terminar se llena la columna **Resultado** con *Aprobado* o *Fallido*. Lo que falle se abre como Issue de defecto y se enlaza aquí.
- Capturas o la grabación van en `docs/evidencias/s5-18/`, con nombres como `DEMO-05-pago-tarjeta.png`, sin datos personales ni contraseñas.
- La fecha, el teléfono, la versión de Android y el commit de `v1.0.0` se anotan arriba de la tabla.

## 4. Pendientes conocidos para mencionar

- Anular un pago guardado en la cuenta todavía no existe en la API (#211). La app avisa y no cambia nada.
- El tipo de cambio existe en la API (Banxico FIX), pero la app no tiene pantalla para mostrarlo (HU-35, [revision-contrato-s4-14.md](revision-contrato-s4-14.md)).
