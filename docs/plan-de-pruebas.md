# Plan de pruebas de KoPay

> **KoPay · Aplicación móvil de finanzas personales**
>
> Versión 3.1 · 9 de octubre de 2026 · Estado: planificación

El plan prioriza la lógica aislada para mantener la ejecución manejable: **85 casos propuestos**, de los cuales **79 son unitarios**, **3 de interfaz** y **3 de integración**. Ningún caso se presenta como aprobado sin evidencia de ejecución.

## Contenido

1. [Alcance y decisión del equipo](#1-alcance-y-decisión-del-equipo)
2. [Tipos de prueba](#2-tipos-de-prueba)
3. [Preparación](#3-preparación)
4. [Casos unitarios](#4-casos-unitarios)
5. [Casos de interfaz](#5-casos-de-interfaz)
6. [Casos de integración](#6-casos-de-integración)
7. [Cobertura por módulo](#7-cobertura-por-módulo)
8. [Registro y evidencia](#8-registro-y-evidencia)
9. [Alineación con el Manual de Estilo](#9-alineación-con-el-manual-de-estilo)

---

## 1. Alcance y decisión del equipo

Se eligió un catálogo **principalmente unitario** para comprobar modelos, cálculos, fechas, permisos y transformación de datos sin depender de un dispositivo o servidor. Se conservaron solo tres casos de interfaz y tres de integración como muestra de los recorridos más importantes. Esta selección no comprueba por sí sola todos los criterios de aceptación de las 42 historias.

El identificador **FUT** vincula los casos de cuentas, servicios y contador con las actividades del backlog. Los casos UT-31 a UT-70 especifican comportamientos que deberán implementarse como pruebas automatizadas y ejecutarse durante el desarrollo. Un caso documentado no equivale a una ejecución aprobada.

**Respaldos:** Exportar produce XLSX; Importar acepta CSV compatible. Son rutas distintas y se comprueban por separado.

## 2. Tipos de prueba

- **Unitaria:** comprueba una función, un modelo o un cálculo aislado con datos conocidos.
- **Interfaz:** comprueba controles, mensajes o navegación visibles sin afirmar que otra capa funcionó.
- **Integración:** comprueba el resultado de varias partes juntas, por ejemplo formulario, almacenamiento y resumen.

Un flujo completo no se etiqueta como unitario para aumentar la cantidad de esa categoría. Cada ficha tiene un solo tipo principal.

## 3. Preparación

1. Anotar fecha, responsable y versión o commit al ejecutar cada caso.
2. Usar datos ficticios y fechas conocidas. Para fechas relativas, fijar el reloj del entorno de prueba cuando sea posible.
3. Elegir dispositivo o emulador solo para interfaz e integración; las unitarias pueden ejecutarse sin UI.
4. Registrar resultado observado y evidencia. Hasta entonces, el estado es **pendiente**.

**Datos sugeridos:** ingreso de 500, gasto de 50, tarjeta con límite de 1000 y deuda con saldo de 300. Ajustar fechas al mes que se esté evaluando.

## 4. Casos unitarios

Se ordenan primero porque representan la mayor parte del plan. Los identificadores FUT en este bloque son casos unitarios de funciones de cuentas, configuración o contador.

### 4.1 Modelos, cálculos y formatos

#### UT-01 · Copia de movimiento

**HU-05** · Unitaria · Prioridad alta

- **Preparación:** Un MovementModel con fecha, monto y categoría conocidos.
- **Acción:** Aplicar copyWith cambiando solo monto y descripción.

> **Resultado esperado:** La copia contiene los valores nuevos y conserva los demás; el original no cambia.

#### UT-02 · Conversión de movimiento a mapa

**HU-01** · Unitaria · Prioridad media

- **Preparación:** Un MovementModel con todos sus campos.
- **Acción:** Convertir a mapa y reconstruir el modelo.

> **Resultado esperado:** Fecha, importe, tipo, categoría y descripción conservan sus valores.

#### UT-03 · Ingreso representado como movimiento

**HU-02** · Unitaria · Prioridad alta

- **Preparación:** IncomeModel: nombre Nómina, monto 500, fecha conocida.
- **Acción:** Aplicar toMovement().

> **Resultado esperado:** Se obtiene un movimiento positivo con nombre, fecha y categoría Ingreso, de tipo `regular` (no es un pago). El ingreso se distingue por su categoría y en el historial por `HistoryEntry.isIncome`; no hay tipo `legacy_income` (D-02).

#### UT-04 · Conversión de tarjeta a mapa

**HU-13** · Unitaria · Prioridad media

- **Preparación:** CardModel con límite 1000 y saldo usado 200.
- **Acción:** Convertir a mapa y reconstruir el modelo.

> **Resultado esperado:** Se conservan límite, usado, disponible y días de corte y pago.

#### UT-05 · Conversión de deuda a mapa

**HU-19** · Unitaria · Prioridad media

- **Preparación:** DebtModel con saldo, mensualidad, fecha y estado conocidos.
- **Acción:** Convertir a mapa y reconstruir el modelo.

> **Resultado esperado:** Todos los campos mantienen sus valores.

#### UT-06 · Urgencia de pago próximo

**HU-23** · Unitaria · Prioridad media

- **Preparación:** UpcomingPayment no pagado con 5 y 6 días restantes.
- **Acción:** Consultar isUrgent para ambos y para uno pagado.

> **Resultado esperado:** A 5 días es urgente; a 6 o ya pagado no lo es.

#### UT-07 · Importe visible de pago próximo

**HU-23** · Unitaria · Prioridad media

- **Preparación:** UpcomingPayment con importe 300, pagado 100 y estado pagado o pendiente.
- **Acción:** Consultar displayAmount en ambos estados.

> **Resultado esperado:** Muestra 100 si está pagado y tiene pago registrado; en otro caso muestra 300.

#### UT-08 · Orden de compromisos

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Dos tarjetas o deudas con vencimientos a 3 y 10 días.
- **Acción:** Invocar computeUpcoming con fecha de referencia controlada por el entorno de prueba.

> **Resultado esperado:** El compromiso a 3 días aparece primero.

#### UT-09 · Tarjeta con pago cubierto

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Tarjeta con pago mínimo 100 y movimiento de pago 100 del periodo vigente.
- **Acción:** Invocar computeUpcoming con la tarjeta y el movimiento.

> **Resultado esperado:** La tarjeta se marca cubierta y registra el importe pagado.

#### UT-10 · Deuda con pago cubierto

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Deuda con mensualidad 100 y movimiento de pago 100 del periodo vigente.
- **Acción:** Invocar computeUpcoming con la deuda y el movimiento.

> **Resultado esperado:** El compromiso se marca cubierto y registra el pago.

#### UT-11 · Deuda pagada o vencida

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Una deuda pagada y otra con fecha vencida.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** Ninguna se incluye en los compromisos próximos.

#### UT-12 · Cambio de mes en vencimiento de tarjeta

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Tarjeta cuyo día de pago de este mes ya pasó.
- **Acción:** Invocar computeUpcoming con fecha de referencia controlada.

> **Resultado esperado:** El siguiente vencimiento corresponde al próximo mes.

#### UT-13 · Texto de días restantes

**HU-23** · Unitaria · Prioridad baja

- **Preparación:** Valores de 0, 1 y 3 días, en español e inglés.
- **Acción:** Invocar formatDaysLeft.

> **Resultado esperado:** Se obtiene hoy, en 1 día o en 3 días; en inglés se obtienen sus equivalentes.

#### UT-14 · Formato de importe

**HU-24** · Unitaria · Prioridad media

- **Preparación:** Importe 1234.5 y monedas MXN, USD y EUR.
- **Acción:** Invocar fmtCurrency con la configuración correspondiente.

> **Resultado esperado:** El símbolo y dos decimales corresponden a la moneda seleccionada.

#### UT-15 · Formato de fecha ISO

**HU-08** · Unitaria · Prioridad baja

- **Preparación:** Fecha fija 2026-10-08.
- **Acción:** Invocar dateToIso y fmtDate.

> **Resultado esperado:** dateToIso devuelve 2026-10-08 y fmtDate presenta día y mes según el idioma.

#### UT-16 · Copia parcial de tarjeta

**HU-14** · Unitaria · Prioridad media

- **Preparación:** Tarjeta con límite y saldo conocidos.
- **Acción:** Aplicar copyWith modificando solo usedBalance.

> **Resultado esperado:** La copia cambia el campo pedido y conserva nombre, banco, límite y fechas.

#### UT-17 · Copia parcial de deuda

**HU-21** · Unitaria · Prioridad media

- **Preparación:** Deuda pendiente con saldo 300.
- **Acción:** Aplicar copyWith con saldo 0 y estado paid.

> **Resultado esperado:** La copia refleja ambos cambios y la instancia original conserva sus valores.

#### UT-18 · Copia parcial de ingreso

**HU-02** · Unitaria · Prioridad media

- **Preparación:** Ingreso con nombre, monto y fecha.
- **Acción:** Aplicar copyWith modificando solo amount.

> **Resultado esperado:** La copia contiene el nuevo importe y mantiene nombre y fecha.

#### UT-19 · Conversión de ingreso a mapa

**HU-02** · Unitaria · Prioridad media

- **Preparación:** IncomeModel con datos conocidos.
- **Acción:** Convertir a mapa y reconstruir el modelo.

> **Resultado esperado:** Nombre, importe, fecha e identificador se conservan.

#### UT-20 · Emoji de categoría conocida

**HU-10** · Unitaria · Prioridad baja

- **Preparación:** Categorías Comida, Transporte e Ingreso.
- **Acción:** Invocar categoryEmoji con espacios y diferencias de mayúsculas.

> **Resultado esperado:** Se devuelve el emoji correspondiente tras normalizar el texto.

#### UT-21 · Emoji de categoría desconocida

**HU-10** · Unitaria · Prioridad baja

- **Preparación:** Categoría nueva sin coincidencia conocida.
- **Acción:** Invocar categoryEmoji.

> **Resultado esperado:** Se devuelve el emoji genérico de etiqueta.

#### UT-22 · Sin compromisos próximos

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Listas vacías de tarjetas, deudas y movimientos.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** La lista resultante está vacía.

#### UT-23 · Tarjeta que vence hoy

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Tarjeta cuyo día de pago coincide con la fecha de ejecución.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** Los días restantes son cero y el compromiso aparece entre los próximos.

#### UT-24 · Deuda que vence hoy

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Deuda pendiente con fecha de vencimiento de hoy.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** El compromiso aparece con cero días restantes.

#### UT-25 · Pago parcial de tarjeta

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Tarjeta con mínimo 100 y pago vigente de 60.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** El importe pagado es 60 y el compromiso todavía no aparece cubierto.

#### UT-26 · Pago parcial de deuda

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Deuda con mensualidad 100 y pago vigente de 60.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** El importe pagado es 60 y el compromiso todavía no aparece cubierto.

#### UT-27 · Pago de otra tarjeta

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Dos tarjetas y un pago asociado solo a la primera.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** El pago no cambia el estado de la segunda tarjeta.

#### UT-28 · Pago de otra deuda

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Dos deudas y un pago asociado solo a la primera.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** El pago no cambia el estado de la segunda deuda.

#### UT-29 · Formato compacto del importe

**HU-24** · Unitaria · Prioridad baja

- **Preparación:** Importe 1234.5 y configuración de moneda conocida.
- **Acción:** Invocar fmtCompact.

> **Resultado esperado:** El resultado usa el símbolo configurado y no muestra decimales.

#### UT-30 · Fecha relativa de hoy y ayer

**HU-07** · Unitaria · Prioridad baja

- **Preparación:** Fechas calculadas a partir del día de ejecución.
- **Acción:** Invocar fmtRelative para hoy y ayer.

> **Resultado esperado:** Devuelve las etiquetas relativas correspondientes al idioma activo.

### 4.2 Resumen mensual, permisos y casos límite

#### UT-31 · Fecha dentro del mes

**HU-08** · Unitaria · Prioridad alta

- **Preparación:** Fecha 2026-10-09 y mes octubre 2026.
- **Acción:** Invocar isInMonth.

> **Resultado esperado:** Devuelve verdadero.

#### UT-32 · Mismo mes de otro año

**HU-08** · Unitaria · Prioridad alta

- **Preparación:** Fecha 2025-10-09 y mes octubre 2026.
- **Acción:** Invocar isInMonth.

> **Resultado esperado:** Devuelve falso; también compara el año.

#### UT-33 · Fecha mal formada

**HU-08** · Unitaria · Prioridad media

- **Preparación:** Cadena de fecha inválida.
- **Acción:** Invocar isInMonth.

> **Resultado esperado:** Devuelve falso sin lanzar una excepción.

#### UT-34 · Resumen mensual vacío

**HU-09** · Unitaria · Prioridad alta

- **Preparación:** Listas vacías de ingresos y movimientos.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** Ingresos, gastos, pagos y balance son cero.

#### UT-35 · Ingreso de la tabla de ingresos

**HU-02** · Unitaria · Prioridad alta

- **Preparación:** Ingreso de 500 dentro del mes elegido.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** El total de ingresos aumenta en 500.

#### UT-36 · Gasto ordinario en resumen

**HU-01** · Unitaria · Prioridad alta

- **Preparación:** Movimiento de compra por -50 en el mes elegido.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** Los gastos aumentan en 50 y el balance disminuye en 50.

#### UT-37 · Ingreso como movimiento

**HU-03** · Unitaria · Prioridad alta

- **Preparación:** Movimiento de tipo income por 200.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** El ingreso aumenta en 200 sin sumarse como gasto.

#### UT-38 · Pago de tarjeta separado

**HU-16** · Unitaria · Prioridad alta

- **Preparación:** Movimiento de tipo payment por -100.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** El pago aparece en cardPayments; no se suma a expenses.

#### UT-39 · Gastos por categoría

**HU-10** · Unitaria · Prioridad media

- **Preparación:** Dos compras de Comida por -30 y -20.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** La categoría Comida acumula 50.

#### UT-40 · Orden de categorías

**HU-09** · Unitaria · Prioridad media

- **Preparación:** Gastos de 20 en Salud y 80 en Comida.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** La primera categoría del desglose es Comida.

#### UT-41 · Exclusión de otro mes

**HU-08** · Unitaria · Prioridad alta

- **Preparación:** Ingreso y gasto del mes anterior.
- **Acción:** Calcular MonthSummary.of para el mes actual.

> **Resultado esperado:** Esos registros no alteran los totales del mes actual.

#### UT-42 · Balance del mes

**HU-09** · Unitaria · Prioridad alta

- **Preparación:** Ingresos 500, compras 120 y pagos de tarjeta 30.
- **Acción:** Calcular MonthSummary.of y consultar balance.

> **Resultado esperado:** El balance es 350.

#### UT-43 · Ingreso legado sin doble conteo

**HU-02** · Unitaria · Prioridad alta

- **Preparación:** Ingreso guardado en la tabla `incomes` y mostrado en el historial con `toMovement()` (categoría Ingreso), sin copia en `movements`.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** El ingreso se suma una sola vez.

#### UT-44 · Entrada positiva no clasificada

**HU-03** · Unitaria · Prioridad media

- **Preparación:** Movimiento positivo de 75 con categoría Otros (no es un pago).
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** Se suma una sola vez como ingreso; no se suma como gasto.

Actualizado en #14: el modelo real no tiene un tipo `income`. HU-03 exige que una entrada positiva se incluya una sola vez en el resumen.

#### UT-45 · Movimiento de monto cero

**HU-09** · Unitaria · Prioridad baja

- **Preparación:** Movimiento de compra con monto cero.
- **Acción:** Calcular MonthSummary.of.

> **Resultado esperado:** No modifica ingresos, gastos ni pagos.

#### UT-46 · Límite entre dos meses

**HU-08** · Unitaria · Prioridad alta

- **Preparación:** Registros del último día de un mes y del primero del siguiente.
- **Acción:** Calcular MonthSummary.of para cada mes.

> **Resultado esperado:** Cada registro afecta solo a su mes.

#### UT-47 · Rol de usuario normal

**HU-37** · Unitaria · Prioridad alta

- **Preparación:** AuthUser con role user.
- **Acción:** Consultar isAccountant.

> **Resultado esperado:** Devuelve falso.

#### UT-48 · Rol de contador

**HU-37** · Unitaria · Prioridad alta

- **Preparación:** AuthUser con role accountant.
- **Acción:** Consultar isAccountant.

> **Resultado esperado:** Devuelve verdadero.

#### UT-49 · Conversión de cuenta

**HU-30** · Unitaria · Prioridad media

- **Preparación:** Mapa de cuenta con id, name, email, role y createdAt.
- **Acción:** Armar un AuthUser con fromMap y consultar sus campos e isAccountant. Después convertirlo con toMap y volver a armarlo con fromMap.

> **Resultado esperado:** AuthUser.fromMap conserva id, name, email, role y createdAt. isAccountant es verdadero con role `accountant` y falso con `user`. toMap devuelve el mismo mapa y `fromMap(toMap())` es la misma cuenta.

Actualizado en S3-16: el contador se autoriza por correo (S3-14). Extendido en S4-08: la app guarda la cuenta en el dispositivo con toMap (`test/session_store_test.dart`).

#### UT-50 · Enlace pendiente

**HU-38** · Unitaria · Prioridad media

- **Preparación:** AccountantLink con status pending.
- **Acción:** Consultar isPending, isActive e isOpen.

> **Resultado esperado:** Solo isPending e isOpen son verdaderos.

#### UT-51 · Enlace activo

**HU-38** · Unitaria · Prioridad alta

- **Preparación:** AccountantLink con status active.
- **Acción:** Consultar isPending, isActive e isOpen.

> **Resultado esperado:** Solo isActive e isOpen son verdaderos.

#### UT-52 · Enlace terminado

**HU-41** · Unitaria · Prioridad alta

- **Preparación:** AccountantLink con status ended.
- **Acción:** Consultar isPending, isActive e isOpen.

> **Resultado esperado:** Los tres indicadores son falsos.

#### UT-53 · Datos del enlace

**HU-39** · Unitaria · Prioridad media

- **Preparación:** Respuesta con cliente, contador, permisos y fechas.
- **Acción:** Construir AccountantLink.fromMap.

> **Resultado esperado:** Se conservan identidades, permisos y estado.

#### UT-54 · Revisión marcada

**HU-40** · Unitaria · Prioridad media

- **Preparación:** MovementReview con status flagged.
- **Acción:** Consultar isFlagged.

> **Resultado esperado:** Devuelve verdadero.

#### UT-55 · Revisión aprobada

**HU-40** · Unitaria · Prioridad media

- **Preparación:** MovementReview con status ok.
- **Acción:** Consultar isFlagged.

> **Resultado esperado:** Devuelve falso.

#### UT-56 · Moneda predeterminada del cliente

**HU-40** · Unitaria · Prioridad media

- **Preparación:** Respuesta de cliente sin ajuste currency.
- **Acción:** Construir ClientData.fromMap.

> **Resultado esperado:** La moneda resultante es MXN.

#### UT-57 · Orden de movimientos del contador

**HU-40** · Unitaria · Prioridad media

- **Preparación:** Respuesta con movimientos en fechas desordenadas.
- **Acción:** Construir ClientData.fromMap.

> **Resultado esperado:** Los movimientos quedan del más reciente al más antiguo.

#### UT-58 · Datos no compartidos

**HU-39** · Unitaria · Prioridad alta

- **Preparación:** Respuesta del contador con una lista de recurso en null.
- **Acción:** Construir ClientData.fromMap.

> **Resultado esperado:** La lista permanece null y no se inventan registros.

#### UT-59 · Valor absoluto del importe

**HU-24** · Unitaria · Prioridad media

- **Preparación:** Importe negativo de -123.45.
- **Acción:** Invocar fmtCurrency.

> **Resultado esperado:** El texto muestra el importe absoluto con dos decimales.

#### UT-60 · Moneda explícita del cliente

**HU-40** · Unitaria · Prioridad media

- **Preparación:** Moneda global MXN e importe del cliente en EUR.
- **Acción:** Invocar fmtCurrency con currency EUR.

> **Resultado esperado:** Se muestra el símbolo de EUR sin cambiar la moneda global.

#### UT-61 · Fecha de pantalla inválida

**HU-07** · Unitaria · Prioridad baja

- **Preparación:** Cadena de fecha que no puede interpretarse.
- **Acción:** Invocar fmtDate.

> **Resultado esperado:** Devuelve el texto original.

#### UT-62 · Fecha relativa inválida

**HU-07** · Unitaria · Prioridad baja

- **Preparación:** Cadena de fecha que no puede interpretarse.
- **Acción:** Invocar fmtRelative.

> **Resultado esperado:** Devuelve el texto original.

#### UT-63 · Emoji por coincidencia parcial

**HU-10** · Unitaria · Prioridad baja

- **Preparación:** Texto Compra de comida.
- **Acción:** Invocar categoryEmoji.

> **Resultado esperado:** Devuelve el emoji de comida.

#### UT-64 · Deuda con fecha inválida

**HU-23** · Unitaria · Prioridad media

- **Preparación:** Deuda pendiente con dueDate inválida.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** No genera un vencimiento ficticio.

#### UT-65 · Deuda liquidada fuera de próximos

**HU-21** · Unitaria · Prioridad media

- **Preparación:** Deuda con status paid.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** No aparece entre los compromisos próximos.

#### UT-66 · Tarjeta sin pagos registrados

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Tarjeta vigente sin movimientos de pago.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** Aparece pendiente y el importe pagado es cero.

#### UT-67 · Movimiento de tipo incorrecto

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Tarjeta y movimiento asociado cuyo tipo no es payment.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** No se cuenta como abono a la tarjeta.

#### UT-68 · Pago fuera del periodo

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Tarjeta con pago posterior al vencimiento actual.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** El pago no cubre el periodo actual.

#### UT-69 · Identificadores de pagos

**HU-18** · Unitaria · Prioridad media

- **Preparación:** Dos pagos válidos con identificadores conocidos.
- **Acción:** Invocar computeUpcoming.

> **Resultado esperado:** paidMovementIds contiene ambos identificadores.

#### UT-70 · Identificador del ingreso legado

**HU-02** · Unitaria · Prioridad media

- **Preparación:** IncomeModel con id 7.
- **Acción:** Invocar toMovement.

> **Resultado esperado:** El id derivado es negativo y no coincide con el id original.

### 4.3 Lógica de cuentas y servicios

#### FUT-01 · Validar datos de cuenta

**HU-30** · Unitaria · Prioridad media

- **Preparación:** Se definieron reglas de correo y contraseña.
- **Acción:** Probar el validador con datos válidos, vacíos y mal formados.

> **Resultado esperado:** Solo los datos que cumplen la regla se aceptan; no se presume aún una regla concreta.

#### FUT-07 · Mapeo de respuesta externa

**HU-35** · Unitaria · Prioridad baja

- **Preparación:** Se definió proveedor y formato de respuesta.
- **Acción:** Entregar al adaptador una respuesta válida y otra incompleta.

> **Resultado esperado:** La válida se convierte al modelo acordado; la incompleta produce un error controlado.

#### FUT-10 · Configuración por ambiente

**Función técnica futura** · Unitaria · Prioridad media

- **Preparación:** Configuración de desarrollo y producción definida.
- **Acción:** Cargar cada conjunto de configuración de forma aislada.

> **Resultado esperado:** Cada ambiente selecciona sus propios valores requeridos sin mezclar credenciales ni direcciones.

#### FUT-13 · Formato de identificador de cuenta

**HU-30** · Unitaria · Prioridad media

- **Preparación:** Reglas de identificador definidas por el equipo.
- **Acción:** Probar valores válidos, vacíos y mal formados en el validador aislado.

> **Resultado esperado:** Solo los valores permitidos pasan la validación acordada.

#### FUT-14 · Reglas de contraseña

**HU-30** · Unitaria · Prioridad media

- **Preparación:** Política de contraseña definida.
- **Acción:** Probar longitud y caracteres límite en el validador aislado.

> **Resultado esperado:** El resultado coincide con la política documentada.

#### FUT-17 · Respuesta incompleta de la API

**HU-35** · Unitaria · Prioridad baja

- **Preparación:** Contrato de respuesta definido.
- **Acción:** Entregar al adaptador una respuesta con campo requerido ausente.

> **Resultado esperado:** Produce un error controlado según el contrato, sin datos inventados.

#### FUT-20 · Configuración incompleta de ambiente

**HU-35** · Unitaria · Prioridad media

- **Preparación:** Validador de configuración implementado.
- **Acción:** Omitir un valor requerido en ambiente de prueba.

> **Resultado esperado:** La validación detecta el valor faltante antes de usar el servicio.

#### FUT-21 · Rol de contador reconocido

**HU-37** · Unitaria · Prioridad alta

- **Preparación:** Función de permisos con roles usuario y contador.
- **Acción:** Evaluar ambos roles con el mismo permiso de lectura contable.

> **Resultado esperado:** Solo contador recibe ese permiso; usuario no adquiere permisos ajenos.

#### FUT-22 · Autorización vigente

**HU-38** · Unitaria · Prioridad alta

- **Preparación:** Regla de acceso con relaciones activas y revocadas.
- **Acción:** Evaluar una relación vigente y una revocada.

> **Resultado esperado:** Solo la relación vigente permite consultar.

## 5. Casos de interfaz

Se conserva una muestra de tres pantallas: captura de gasto, validación de pago de deuda y entrada a la vista de contador. Las demás pantallas mantienen criterios de aceptación en sus historias, pero no tienen caso de interfaz en este plan reducido.

#### UI-02 · Validación de gasto

**HU-04** · Interfaz · Prioridad alta

- **Preparación:** Formulario de movimiento abierto.
- **Acción:** Intentar guardar con monto vacío, cero y descripción vacía.

> **Resultado esperado:** El formulario permanece abierto y no se añade un gasto inválido.

#### UI-07 · Pago inválido de deuda

**HU-22** · Interfaz · Prioridad alta

- **Preparación:** Deuda con saldo restante 300.
- **Acción:** Intentar pagar 0 y después 301.

> **Resultado esperado:** Se muestra la validación correspondiente y no se registra el pago.

#### FUT-25 · Entrada a vista de contador

**HU-37** · Interfaz · Prioridad alta

- **Preparación:** Dos cuentas de prueba con roles distintos.
- **Acción:** Iniciar sesión con cada cuenta.

> **Resultado esperado:** El contador ve su navegación; el usuario ve la suya.

## 6. Casos de integración

Se conservan tres recorridos entre capas: gasto y resumen, inicio de sesión, y revocación de acceso del contador. Los demás recorridos requieren verificación al cerrar sus Issues, aunque no figuren como casos formales de integración en este plan.

#### INT-01 · Registrar gasto y actualizar resumen

**HU-01** · Integración · Prioridad alta

- **Preparación:** Mes actual y saldos iniciales anotados.
- **Acción:** Guardar gasto Prueba café de 50; abrir Inicio y Movimientos.

> **Resultado esperado:** El gasto aparece en ambas vistas; los gastos suben 50 y el saldo baja 50.

#### FUT-03 · Inicio de sesión

**HU-31** · Integración · Prioridad media

- **Preparación:** Cuenta de prueba existente.
- **Acción:** Ingresar credenciales correctas y después incorrectas.

> **Resultado esperado:** Solo las correctas abren la sesión; el error no revela datos sensibles.

#### FUT-30 · Revocación bloquea API

**HU-41** · Integración · Prioridad alta

- **Preparación:** Contador autorizado y sesión activa.
- **Acción:** Revocar permiso como usuario y repetir consulta como contador.

> **Resultado esperado:** La siguiente petición se rechaza; no usa acceso obsoleto.

## 7. Cobertura por módulo

- **Resumen, fechas y movimientos:** modelos y cálculos UT-01 a UT-03, UT-15, UT-30 a UT-46; UI-02 e INT-01 como muestras visibles.
- **Tarjetas, deudas y pagos:** modelos, pagos próximos y casos límite UT-04 a UT-12, UT-16, UT-17, UT-22 a UT-28, UT-64 a UT-69; UI-07 para un pago inválido.
- **Categorías, moneda e idioma:** UT-13, UT-14, UT-20, UT-21, UT-29, UT-59 a UT-63. La persistencia de ajustes no tiene caso formal de integración en esta versión reducida.
- **Cuentas, acceso y servicio externo:** UT-47 a UT-49, FUT-01, FUT-07, FUT-10, FUT-13, FUT-14, FUT-17 y FUT-20; FUT-03 como muestra de inicio de sesión.
- **Contador y datos compartidos:** UT-50 a UT-58, FUT-21, FUT-22; FUT-25 muestra la vista y FUT-30 la revocación en la API.
- **Respaldo, sincronización, base administrada y APK:** las historias y los Issues conservan sus criterios de aceptación. Este plan reducido no incluye un caso formal de interfaz o integración para esos entregables; la evidencia real de su verificación deberá registrarse al cerrar cada tarea.

La cobertura unitaria es amplia en lógica y modelos, pero las seis pruebas de interfaz e integración son una **muestra**, no una comprobación completa de la aplicación.

## 8. Registro y evidencia

Salvo los registrados en las subsecciones siguientes, los casos están **pendientes de ejecución**. Al ejecutar uno, usar la ficha de la [guía de evidencias](guia-de-evidencias.md) con caso, fecha, responsable, versión, datos, resultado observado y enlace a captura o registro. Los resultados posibles son **Aprobado**, **Fallido** y **Bloqueado**. Las historias e Issues que no tienen caso formal en este plan también requieren evidencia de aceptación cuando se den por terminados.

### 8.1 Ejecución S1-16: pruebas unitarias de modelos y formatos

| Campo | Valor |
| :--- | :--- |
| Tarjeta | S1-16 · [#31](https://github.com/JanettheMillan/KoPay/issues/31) |
| Fecha | 2026-11-05 |
| Responsable | `GleipM` |
| Versión | `develop` en `0e7b734` |
| Entorno | Flutter 3.47.6 (stable), macOS, `flutter test` sin dispositivo |
| Archivo | `test/unit_models_formats_test.dart` |
| Comando | `flutter test test/unit_models_formats_test.dart -r expanded` |
| Salida | `00:00 +13 ~4: All tests passed!` (13 pruebas aprobadas y 4 omitidas, que corresponden a los casos fallidos o bloqueados) |

Los casos que encontraron un defecto o que dependen de algo que todavía no existe se dejaron en el archivo de pruebas con `skip` y el motivo, para que la suite siga en verde sin ocultar el resultado. Al corregir el defecto se quita el `skip`.

| Caso | Resultado | Observado |
| :--- | :--- | :--- |
| UT-01 · Copia de movimiento | **Aprobado** | `copyWith` cambia monto y descripción, conserva id, categoría, fecha y nota; el original no cambia. |
| UT-02 · Conversión de movimiento a mapa | **Aprobado** | `toMap` → `fromMap` devuelve un objeto igual, con fecha y hora. El tipo se deduce del signo del monto. |
| UT-03 · Ingreso representado como movimiento | **Fallido** (D-02) | Monto 500 positivo, descripción Nómina, fecha y categoría Ingreso correctos. No existe el campo de tipo `legacy_income`. |
| UT-14 · Formato de importe | **Bloqueado** | En MXN, `1234.5` → `$1,234.50` (aprobado). USD y EUR dependen de la moneda configurable (HU-24). |
| UT-15 · Formato de fecha | **Bloqueado** | El mapa guarda `2026-10-08T00:00:00.000`, cuyos primeros 10 caracteres son `2026-10-08`. `fullDate` → `08/10/2026`, `shortDate` → `8 oct`. El formato por idioma depende de HU-25. |
| UT-18 · Copia parcial de ingreso | **Aprobado** | El importe cambia a 650 y se conservan nombre y fecha. |
| UT-19 · Conversión de ingreso a mapa | **Aprobado** | Se conservan nombre, importe, fecha, nota e id. |
| UT-20 · Emoji de categoría conocida | **Fallido** (D-01) | `Comida` → 🛒 y `Transporte` → 🚌 con texto exacto. `' comida '` y `TRANSPORTE` devuelven 🏷️; `Ingreso` no tiene emoji. |
| UT-21 · Emoji de categoría desconocida | **Aprobado** | `Mascotas` → 🏷️. |
| UT-29 · Formato compacto del importe | **Aprobado** | `1234.5` → `$1,235`: símbolo y sin decimales. Redondea hacia arriba. |
| UT-30 · Fecha relativa de hoy y ayer | **Bloqueado** | No existe una función de fecha relativa. El historial muestra la fecha corta. |
| UT-31 · Fecha dentro del mes | **Aprobado** | `isSameMonth(2026-10-09, octubre 2026)` → verdadero. |
| UT-32 · Mismo mes de otro año | **Aprobado** | `isSameMonth(2025-10-09, octubre 2026)` → falso. |
| UT-33 · Fecha mal formada | **Fallido** (D-03) | `abc` lanza `FormatException`. `2026-13-45` se acepta como `2027-02-14` y `2026-02-30` como `2026-03-02`, sin error. |

**Resumen:** 8 aprobados, 3 fallidos y 3 bloqueados, de 14 casos.

#### Defectos encontrados

| Id | Severidad | Defecto | Dónde | Propuesta |
| :--- | :--- | :--- | :--- | :--- |
| D-01 | Baja | `categoryEmoji` no ignora espacios ni mayúsculas y no tiene emoji para `Ingreso`. Una categoría escrita distinto se ve con el icono genérico. | `lib/widgets/category_picker_sheet.dart` | **Corregido** en S2-04 ([#140](https://github.com/JanettheMillan/KoPay/pull/140)). Verificado en la sección 8.4 ([#132](https://github.com/JanettheMillan/KoPay/issues/132)). |
| D-02 | Baja | El plan (UT-03) espera un campo de tipo `legacy_income`, pero el modelo distingue los ingresos por la categoría `Ingreso` y el historial por `HistoryEntry.isIncome`. | `docs/plan-de-pruebas.md` o `lib/models/` | **Corregido en el plan** ([#133](https://github.com/JanettheMillan/KoPay/issues/133)): UT-03 y UT-43 describen el modelo real. Reejecución en la sección 8.6. |
| D-03 | Media | `Movement.fromMap` e `Income.fromMap` aceptan fechas imposibles y las convierten en otra fecha sin avisar. Un dato corrupto o importado por CSV (HU-27) quedaría en otro mes. | `lib/models/movement_model.dart`, `lib/models/income_model.dart` | **Corregido** en `fix/d-03-fechas-imposibles` ([#130](https://github.com/JanettheMillan/KoPay/issues/130)): `parseStoredDate` (`lib/utils/date_utils.dart`) rechaza mes, día u hora fuera de rango. Reejecución en la sección 8.7. |

### 8.2 Ejecución S1-17: pruebas de interfaz de formularios y navegación

#### A. Widget tests automáticos

| Campo | Valor |
| :--- | :--- |
| Tarjeta | S1-17 · [#9](https://github.com/JanettheMillan/KoPay/issues/9) |
| Fecha | 2026-11-05 |
| Responsable | `GleipM` |
| Versión | `develop` en `2c107e0`, más la corrección D-04 de este PR |
| Entorno | Flutter 3.47.6 (stable), `flutter test` en macOS, superficie de 600 × 844 pt, tema oscuro |
| Archivo | `test/ui_forms_navigation_test.dart` |
| Comando | `flutter test test/ui_forms_navigation_test.dart -r expanded` |
| Salida | `00:01 +7 ~2: All tests passed!` (7 aprobadas y 2 bloqueadas) |

La prueba monta la app completa (`KopayApp`) con providers en memoria que aplican las mismas validaciones (`Validators`) que los reales, sin SQLite.

| Caso | Datos usados | Resultado | Observado |
| :--- | :--- | :--- | :--- |
| NAV-01 · Las tres pestañas cambian de pantalla | Sin registros | **Aprobado** | Inicio muestra el balance, Movimientos el mensaje vacío y el botón +, y Ajustes no tiene botón +. |
| NAV-02 · El botón + ofrece gasto o ingreso | — | **Aprobado** (tras D-04) | Muestra "Gasto o movimiento" e "Ingreso" y se cierra sin elegir. |
| UI-02 · Validación de gasto | Vacío; monto `0`; monto `50` con descripción de solo espacios | **Aprobado** | Aparecen "Escribe un monto", "Escribe una descripción", "Elige una categoría" y "El monto debe ser mayor que cero". El formulario sigue abierto y no se guarda nada. |
| UI-02b · Gasto válido | `50`, "Café", Comida | **Aprobado** | Se cierra, muestra "Gasto guardado" y se guarda como `-50`. En Movimientos aparece "Café" con `−$50.00`. |
| UI-ING-01 · Ingreso incompleto | Vacío; solo nombre "Nómina" | **Aprobado** | Aparecen "Escribe el nombre del ingreso" y "Escribe un monto". Sigue abierto y no se guarda nada. |
| UI-ING-02 · Ingreso válido | "Nómina", `500`, hoy; gasto previo de 2020 | **Aprobado** | Muestra "Ingreso guardado". En Movimientos, "Nómina" `+$500.00` aparece antes que el gasto de 2020. |
| UI-HIS-01 · Editar desde el historial | Gasto "Café" | **Aprobado** | Tocar la fila abre "Editar movimiento". Al cambiar a "Desayuno" la lista se actualiza. |
| UI-07 · Pago inválido de deuda | — | **Bloqueado** | Las deudas no existen en el Sprint 1 (HU-22). |
| FUT-25 · Entrada a vista de contador | — | **Bloqueado** | No hay inicio de sesión ni vista de contador (HU-37). |

#### B. Recorrido en dispositivo

Se ejecutó la app nativa de macOS en esta computadora con `integration_test`: proceso real, SQLite real en el contenedor de la app, fuentes reales y ventana de 390 × 844 pt (ancho de teléfono). No se usó un teléfono físico. La prueba escribe en los campos, toca los botones y guarda una captura por paso. El paso 8 se ejecutó en un **proceso nuevo**, que solo lee lo que quedó guardado.

| Campo | Valor |
| :--- | :--- |
| Fecha | 2026-11-05 17:37 |
| Dispositivo y sistema | macOS 27.0.1 (darwin-arm64), app de escritorio en modo debug, 390 × 844 pt |
| Versión | `develop` en `2c107e0`, más la corrección D-04 de este PR |
| Archivo | `integration_test/s1_17_recorrido_test.dart` |
| Comandos | `flutter test integration_test/s1_17_recorrido_test.dart -d macos --dart-define=FASE=A`, y después `--dart-define=FASE=B` |
| Salida | A: `00:13 +1: All tests passed!` · B: `00:01 +1: All tests passed!` · desbordes registrados: ninguno |

| Paso | Acción | Esperado | Resultado real | Captura |
| :--- | :--- | :--- | :--- | :--- |
| 1 | Abrir la app con la base vacía | Inicio sin errores; el balance cabe en una línea | **Aprobado.** Sin desbordes a 390 pt. Inicio muestra los datos de ejemplo de S1-06. | [captura](evidencias/s1-17/paso1-inicio.png) |
| 2 | Movimientos y luego Ajustes | Cambia la pantalla; en Ajustes no hay + | **Aprobado.** Movimientos muestra "Aún no hay movimientos"; Ajustes no tiene +. | [captura](evidencias/s1-17/paso2a-movimientos-vacio.png) · [captura](evidencias/s1-17/paso2b-ajustes.png) |
| 3 | + → Gasto → Guardar vacío | Tres errores; la hoja sigue abierta | **Aprobado.** Aparecen "Escribe un monto", "Escribe una descripción" y "Elige una categoría". | [captura](evidencias/s1-17/paso3a-menu-agregar.png) · [captura](evidencias/s1-17/paso3b-gasto-vacio.png) |
| 4 | Monto `0` → Guardar | "El monto debe ser mayor que cero" | **Aprobado.** | [captura](evidencias/s1-17/paso4-monto-cero.png) |
| 5 | `50`, "Café", Comida → Guardar | Se guarda; aparece con `−$50.00` | **Aprobado.** La hoja se cierra y "Café" aparece con `−$50.00`. | [captura](evidencias/s1-17/paso5a-gasto-lleno.png) · [captura](evidencias/s1-17/paso5b-gasto-guardado.png) |
| 6 | + → Ingreso → Guardar vacío | Errores de nombre y monto | **Aprobado.** | [captura](evidencias/s1-17/paso6-ingreso-vacio.png) |
| 7 | "Nómina", `500` → Guardar | Se guarda; aparece con `+$500.00` | **Aprobado.** | [captura](evidencias/s1-17/paso7-ingreso-guardado.png) |
| 8 | Proceso nuevo; abrir Movimientos | "Café" y "Nómina" siguen guardados | **Aprobado.** Ambos se leen de SQLite con sus montos. | [captura](evidencias/s1-17/paso8-reabrir.png) |

Observación para S1-18: después del paso 7, Inicio sigue mostrando los datos de ejemplo (balance $9,509.50) y no incluye "Café" ni "Nómina" ([captura](evidencias/s1-17/paso7b-inicio-despues.png)). Se registra en S1-18.

Para repetir el recorrido en un teléfono, usar `-d <id del dispositivo>` en lugar de `-d macos`.

#### Defectos y observaciones

| Id | Severidad | Descripción | Estado |
| :--- | :--- | :--- | :--- |
| D-04 | Baja | En la hoja del botón +, cada opción era un `ListTile` sin `Material` propio: el fondo de la hoja tapaba el efecto al tocar, y en modo debug Flutter lanzaba una aserción al abrir el menú. | **Corregido** en este PR (`lib/main.dart`, `Material` transparente). |
| OBS-01 | Descartado | A 390 pt, la fila del balance de Inicio se desborda 12 px en el widget test. | **Falso positivo.** La fuente de prueba es más ancha que la real; con fuentes reales a 390 pt no hubo desbordes (paso 1). |

### 8.3 Ejecución S1-18: flujo completo de gasto e ingreso hasta el resumen

| Campo | Valor |
| :--- | :--- |
| Caso | INT-01 · Registrar gasto y actualizar resumen, ampliado con un ingreso |
| Historia de usuario | HU-01, HU-02, HU-09 |
| Tarjeta / Issue | S1-18 · [#7](https://github.com/JanettheMillan/KoPay/issues/7) |
| Tipo | Integración |
| Fecha y hora | 2026-11-05 17:56 |
| Responsable | `GleipM` |
| Versión o commit | `develop` en `850ecf4` |
| Entorno | Flutter 3.47.6 (stable), macOS 27.0.1 (darwin-arm64), app de escritorio en debug, 390 × 844 pt, SQLite real |
| Datos usados | Base vacía. Gasto "Prueba café" de 50 en Comida; ingreso "Nómina" de 500; ambos con fecha de hoy (noviembre 2026) |
| Comando | `flutter test integration_test/s1_18_flujo_completo_test.dart -d macos` |

| Campo | Valor |
| :--- | :--- |
| Pasos realizados | 1. Abrir la app con la base vacía y anotar los totales de Inicio. 2. + → Gasto: 50, "Prueba café", Comida → Guardar. 3. + → Ingreso: "Nómina", 500 → Guardar. 4. Abrir Movimientos. 5. Abrir Inicio y anotar los totales. |
| Resultado esperado | El gasto y el ingreso aparecen en Movimientos y en Inicio. Con la base vacía, Inicio muestra ingresos `$500`, gastos `$50` y balance `$450.00` para noviembre 2026. |
| Resultado observado | **Movimientos:** correcto; aparecen "Prueba café" `−$50.00` y "Nómina" `+$500.00`. **Inicio:** no cambia. Antes y después muestra balance `$9,509.50`, ingresos `$12,000` y gastos `$2,491`, y lista Luz, Cine, Transporte, Súper y Salario. No aparecen "Prueba café" ni "Nómina". |
| Estado | **Fallido** |
| Evidencia | [1-inicio-antes](evidencias/s1-18/1-inicio-antes.png) · [2-gasto-guardado](evidencias/s1-18/2-gasto-guardado.png) · [4-movimientos](evidencias/s1-18/4-movimientos.png) · [5-inicio-despues](evidencias/s1-18/5-inicio-despues.png). Salida: `Expected: '$500'  Actual: '$12,000'` (Ingresos del mes) · `Some tests failed.` |
| Defecto | D-05 |

La primera verificación que falla es la de ingresos; las de gastos, balance y filas de Inicio fallarían igual (los valores observados están arriba). El paso 3 no tiene captura propia; su resultado se ve en la captura 4.

#### Defectos encontrados

| Id | Severidad | Defecto | Dónde | Propuesta |
| :--- | :--- | :--- | :--- | :--- |
| D-05 | Alta | Inicio muestra datos de ejemplo fijos (`_sampleMoves()` de S1-06) y no escucha `MovementProvider` ni `IncomeProvider`. El resumen del mes y sus movimientos no reflejan lo que el usuario guarda. Bloquea HU-01, HU-02 y HU-09 ("aparece en Inicio; el saldo del mes se actualiza"). | `lib/screens/home_screen.dart` | **Corregido** en [#131](https://github.com/JanettheMillan/KoPay/issues/131): Inicio lee `MovementProvider` e `IncomeProvider`. Reejecución en la sección 8.5. |

---

### 8.4 Reejecución de UT-20 tras corregir D-01

| Campo | Valor |
| :--- | :--- |
| Tarjeta | D-01 · [#132](https://github.com/JanettheMillan/KoPay/issues/132) |
| Fecha | 2026-11-24 |
| Responsable | `JanettheMillan` |
| Versión | `develop` en `b18a57a` |
| Entorno | Flutter 3.47.6 (stable), macOS, `flutter test` sin dispositivo |
| Archivo | `test/unit_models_formats_test.dart` (grupo 4.1 Categorías) |
| Comando | `flutter test test/unit_models_formats_test.dart --plain-name "UT-2" -r expanded` |
| Salida | `00:00 +4: All tests passed!` (UT-20 en sus dos pruebas, UT-21 y UT-29) |

La corrección llegó con S2-04 ([#140](https://github.com/JanettheMillan/KoPay/pull/140)). `categoryEmoji` ahora quita espacios, compara sin mayúsculas, reconoce la palabra clave dentro del texto e incluye `ingreso` → 💼. En el mismo PR se quitó el `skip` de UT-20. El resultado de la sección 8.1 se conserva como registro de la primera ejecución.

| Caso | Resultado | Observado |
| :--- | :--- | :--- |
| UT-20 · Emoji de categoría conocida | **Aprobado** | `Comida` → 🛒 y `Transporte` → 🚌. `' comida '` → 🛒, `TRANSPORTE` → 🚌 e `Ingreso` → 💼. |
| UT-21 · Emoji de categoría desconocida | **Aprobado** | `Mascotas` → 🏷️. La corrección no cambió el icono genérico. |

**Resumen:** UT-20 pasa de Fallido a Aprobado. D-01 queda cerrado.

### 8.5 Reejecución de INT-01 tras corregir D-05

| Campo | Valor |
| :--- | :--- |
| Tarjeta | D-05 · [#131](https://github.com/JanettheMillan/KoPay/issues/131), dentro de S2-01 · [#33](https://github.com/JanettheMillan/KoPay/issues/33) |
| Fecha y hora | 2026-11-24 18:44 |
| Responsable | `RuAbogado` |
| Versión | rama `fix/d-05-inicio-providers` sobre `develop` en `13d652a` |
| Entorno | Flutter 3.47.4 (stable), macOS 27.2.1 (darwin-arm64), app de escritorio en debug, 390 × 844 pt, SQLite real |
| Datos usados | Los mismos de 8.3: base vacía, gasto "Prueba café" de 50 en Comida e ingreso "Nómina" de 500, con fecha de hoy |
| Comando | `flutter test integration_test/s1_18_flujo_completo_test.dart -d macos` |
| Salida | `ANTES={balance: $0.00, ingresos: $0, gastos: $0}` · `DESPUES={balance: $450.00, ingresos: $500, gastos: $50}` · `INICIO={Prueba café: true, Nómina: true}` · `00:07 +1: All tests passed!` |

| Caso | Resultado | Observado |
| :--- | :--- | :--- |
| INT-01 · Registrar gasto y actualizar resumen | **Aprobado** | Con la base vacía, Inicio muestra `$0.00` y "Sin movimientos este mes.". Después de guardar, muestra ingresos `$500`, gastos `$50`, balance `$450.00` y las filas "Prueba café" y "Nómina". Movimientos sigue correcto. |

Evidencia: [1-inicio-antes](evidencias/d-05/1-inicio-antes.png) · [2-gasto-guardado](evidencias/d-05/2-gasto-guardado.png) · [4-movimientos](evidencias/d-05/4-movimientos.png) · [5-inicio-despues](evidencias/d-05/5-inicio-despues.png).

Pruebas nuevas que no están en el plan, en `test/home_screen_test.dart`:

| Caso | Resultado | Qué verifica |
| :--- | :--- | :--- |
| HOME-01 · D-05 | **Aprobado** | Con la base vacía no aparecen los datos de ejemplo ("Salario") y los totales están en cero. |
| HOME-02 · HU-09 | **Aprobado** | Solo se muestran los registros del mes elegido; el balance suma ingresos y entradas y resta gastos (`$11,849.50`). Al ir al mes anterior se ve solo ese mes (`−$999.00`). |
| HOME-03 · HU-01 · HU-02 | **Aprobado** | Guardar un gasto y un ingreso desde los providers actualiza Inicio sin reabrir (`$500`, `$50`, `$450.00`). |

**Resumen:** INT-01 pasa de Fallido a Aprobado. D-05 queda cerrado. El resultado de 8.3 se conserva como registro de la primera ejecución.

### 8.6 Reejecución de UT-03 tras resolver D-02

| Campo | Valor |
| :--- | :--- |
| Tarjeta | D-02 · [#133](https://github.com/JanettheMillan/KoPay/issues/133) |
| Fecha | 2026-11-24 |
| Responsable | `RuAbogado` |
| Decisión | Se ajusta el plan, no el modelo. Los ingresos viven en su propia tabla (`incomes`) y se muestran en el historial con `toMovement()`. Un tipo `legacy_income` duplicaría lo que ya indican la categoría Ingreso y `HistoryEntry.isIncome`. El campo `type` de `Movement` (S2-09) solo distingue gastos y entradas normales de los pagos. |
| Archivo | `test/unit_models_formats_test.dart` (grupo de modelos) |
| Comando | `flutter test test/unit_models_formats_test.dart --plain-name "UT-03"` |

| Caso | Resultado | Observado |
| :--- | :--- | :--- |
| UT-03 · Ingreso representado como movimiento | **Aprobado** | Monto 500 positivo, descripción Nómina, fecha y categoría Ingreso; tipo `regular` y `isPayment` falso. |

**Resumen:** UT-03 pasa de Fallido a Aprobado. D-02 queda cerrado. El resultado de 8.1 se conserva como registro de la primera ejecución.

### 8.7 Reejecución de UT-33 tras corregir D-03

| Campo | Valor |
| :--- | :--- |
| Tarjeta | D-03 · [#130](https://github.com/JanettheMillan/KoPay/issues/130) |
| Fecha | 2026-11-26 |
| Responsable | `EnriqueLanda2` |
| Cambio | `Movement.fromMap`, `Income.fromMap` y `DebtModel.fromMap` leen la fecha con `parseStoredDate` (`lib/utils/date_utils.dart`). Primero valida el formato con `DateTime.parse`; después rechaza con `FormatException` un mes fuera de 1 a 12, un día que no existe en ese mes o una hora, minuto o segundo fuera de rango. La importación CSV ya validaba sus fechas con `BackupService.parseDate`. |
| Archivo | `test/unit_models_formats_test.dart` (grupo 4.2 Fechas del mes) |
| Comando | `flutter test test/unit_models_formats_test.dart --plain-name "UT-33"` |

| Caso | Resultado | Observado |
| :--- | :--- | :--- |
| UT-33 · Texto que no es fecha | **Aprobado** | `abc` lanza `FormatException`. |
| UT-33 · Día o mes fuera de rango | **Aprobado** | `2026-13-45`, `2026-02-30`, `2026-00-10` y `2026-04-31` lanzan `FormatException`. |
| UT-33 · Hora fuera de rango | **Aprobado** | `2026-10-08T25:00:00.000` lanza `FormatException`. |
| UT-33 · Ingreso y deuda | **Aprobado** | `Income.fromMap` y `DebtModel.fromMap` rechazan `2026-02-30`. |
| UT-33 · Fechas válidas | **Aprobado** | Fecha con hora y milisegundos, 29 de febrero de 2028, 31 de diciembre y hora UTC con `Z` se leen igual que antes. |

**Resumen:** UT-33 pasa de Fallido a Aprobado (6 de 6). La suite completa: 229 aprobadas, 3 omitidas, 0 fallidas. D-03 queda corregido; el resultado de 8.1 se conserva como registro de la primera ejecución.

### 8.8 Ejecución S2-18: pruebas de ajustes y respaldo

| Campo | Valor |
| :--- | :--- |
| Tarjeta | S2-18 · [#16](https://github.com/JanettheMillan/KoPay/issues/16) |
| Fecha | 2026-11-26 |
| Responsable | `Leonardo-20233tn223` |
| Versión | rama `test/s2-18-ajustes-respaldo` sobre `develop` en `3b9fc23` |
| Entorno | Flutter 3.47.5 (stable), Windows 11, `flutter test` sin dispositivo |
| Archivos | `test/settings_provider_test.dart`, `test/settings_screen_test.dart`, `test/backup_service_test.dart`, `test/backup_database_test.dart`, `test/settings_backup_test.dart`, `test/delete_data_test.dart`, `test/delete_data_screen_test.dart` |
| Comando | `flutter test --no-pub --concurrency=1 <los siete archivos> -r expanded` |
| Salida | `00:11 +50: All tests passed!` |
| Suite completa | `flutter test --no-pub` → `00:27 +393 ~3: All tests passed!` |

| Área | Casos | Resultado | Observado |
| :--- | :--- | :--- | :--- |
| Moneda | INT-SET-01/02/04/05/06, UI-SET-01/02/04, UT-29, UT-59 | **Aprobado** | El símbolo cambia en Inicio, se guarda y se conserva al reabrir; un valor inválido no cambia el ajuste. |
| Idioma | INT-SET-01/03, UI-SET-03 | **Aprobado** | Los textos cambian a inglés y la selección persiste. |
| XLSX | RES-01 a RES-04, UI-RES-01/02 | **Aprobado** | Tres hojas, columnas en orden, celdas numéricas y de fecha, archivo sin registros y error de compartición. |
| CSV | IMP-01 a IMP-09 y variantes de interfaz | **Aprobado** | Confirmar reemplaza, cancelar conserva, una fila inválida cancela todo y un fallo de escritura revierte. |
| Borrado | BOR-01 a BOR-04, UI-BOR | **Aprobado** | Cancelar conserva; confirmar borra movimientos, ingresos, tarjetas y deudas; se conservan categorías, moneda e idioma. |

`BOR-03` se reforzó con tarjeta y deuda reales: antes solo comprobaba la lista de tablas. El detalle está en [casos-s2-18.md](casos-s2-18.md).

**Resumen:** 50 pruebas del bloque aprobadas, 393 de la suite aprobadas, 3 omitidas y 0 fallidas. Sin defectos nuevos.

### 8.9 Reejecución de los casos que seguían Bloqueados (S5-15)

Los casos UT-03, UT-20 y UT-33 ya tienen su reejecución en §8.4, §8.6 y §8.7. Esta sección cubre los que el plan todavía marca como **Bloqueado** en §8.1 y §8.2 porque la función de la que dependían no existía. Los resultados de §8.1 y §8.2 se conservan como registro de la primera ejecución.

| Campo | Valor |
| :--- | :--- |
| Tarjeta | S5-15 · [#101](https://github.com/JanettheMillan/KoPay/issues/101) |
| Fecha | 2026-12-01 |
| Responsable | `GleipM` |
| Versión o commit | `develop` en `90fdfb6` |
| Entorno | Windows 11, Flutter 3.50.1, `flutter test` sin dispositivo |
| Comando | `flutter test test/unit_models_formats_test.dart test/cards_debts_payments_flows_test.dart test/authenticated_app_test.dart` |

| Caso | Antes | Ahora | Observado |
| :--- | :--- | :--- | :--- |
| UT-14 · Formato de importe | Bloqueado (HU-24) | **Aprobado** | `UT-14 · HU-24` comprueba MXN, USD y EUR; `UT-14 (parcial)` conserva la comprobación en MXN. |
| UT-15 · Formato de fecha | Bloqueado (HU-25) | **Aprobado en español; sin caso en inglés** | Pasa lo que se comprobó en §8.1: el mapa guarda `2026-10-08T00:00:00.000`, `fullDate` da `08/10/2026` y `shortDate` da `8 oct`. La app ya cambia los nombres de mes con el idioma (`FormatUtils.monthNamesEn`), pero UT-15 no lo comprueba. |
| UI-07 · Pago inválido de deuda | Bloqueado (HU-22) | **Aprobado** | Con los datos del plan (saldo 300; pagos de 0 y 301) no se guarda nada; está en `test/cards_debts_payments_flows_test.dart` (S2-17, [#215](https://github.com/JanettheMillan/KoPay/pull/215)). |
| FUT-25 · Entrada a vista de contador | Bloqueado (HU-37) | **Aprobado** | Con una cuenta de usuario y con una de contador, cada una ve su navegación; está en `test/authenticated_app_test.dart` (S4-18, [#240](https://github.com/JanettheMillan/KoPay/pull/240)). |
| UT-30 · Fecha relativa de hoy y ayer | Bloqueado | **Sigue Bloqueado** | No existe una función de fecha relativa; la prueba está omitida. |

**Resumen:** 42 pruebas de estos tres archivos aprobadas, 1 omitida (UT-30) y 0 fallidas. UT-14, UI-07 y FUT-25 pasan de Bloqueado a Aprobado; UT-15 queda aprobado solo en español y UT-30 sigue bloqueado.

## 9. Alineación con el Manual de Estilo

Esta sección **agrega** pruebas y evidencia para cumplir la Definition of Done (DoD, sección 5.2) del *Manual de Estilo de Trabajo: KoPay V2*. No modifica las historias de usuario, sus criterios ni los casos de las secciones 4 a 6; los casos nuevos se enlazan a historias que ya existen.

### 9.1 Qué pide el DoD y dónde se cubre

| Punto del DoD | Cómo se cubre | Estado |
| :--- | :--- | :--- |
| Compila y ejecuta sin errores ni advertencias críticas | `flutter analyze` y `flutter test` en cada PR | Se cumple en los PR del Sprint 1 |
| Prueba manual en **un iPhone y un Android**: diseño responsive, teclado, botones y ausencia de `RenderFlex overflow` | Casos DISP-01 a DISP-03 (9.2) | iPhone: por confirmar. Android: **pendiente** |
| Precisión financiera exacta, validada con pruebas de los cálculos | Casos PF-01 a PF-04 (9.3) | **Pendiente** |
| Revisión aprobada por un compañero y merge a la rama base | Pull Request revisado antes de cada merge | Se cumple |

### 9.2 Casos de dispositivo (iPhone y Android)

Se ejecutan con la app en modo `release` o `debug` en un teléfono físico o emulador, con la base vacía. Anotar cada ejecución con [plantilla-registro-pruebas.md](plantilla-registro-pruebas.md) y guardar capturas en `docs/evidencias/`.

#### DISP-01 · Formularios en iPhone

- **Historias:** HU-01, HU-02.
- **Acción:** Abrir **+** → Gasto, luego **+** → Ingreso. En cada formulario tocar un campo para abrir el teclado, tocar un área vacía y cerrar con la **X**.
- **Resultado esperado:** El teclado se oculta al tocar un área vacía o al arrastrar. La **X** cierra el formulario. Los botones responden y no aparece `RenderFlex overflow`.
- **Estado:** Pendiente de confirmar por quien lo ejecute.

#### DISP-02 · Formularios en Android

- **Historias:** HU-01, HU-02.
- **Acción:** La misma de DISP-01 en un dispositivo o emulador Android.
- **Resultado esperado:** El mismo de DISP-01.
- **Estado:** **Pendiente.** No hay un Android disponible hasta ahora.

#### DISP-03 · Navegación y diseño responsive

- **Historias:** HU-01, HU-02, HU-09.
- **Acción:** En iPhone y en Android, recorrer Inicio, Movimientos y Ajustes, y registrar un gasto y un ingreso que aparezcan en Movimientos. Revisar la consola en busca de `RenderFlex overflow`.
- **Resultado esperado:** Cada pantalla cabe sin cortes ni desbordes y los datos guardados aparecen en Movimientos.
- **Estado:** Pendiente. El recorrido de S1-17 (8.2) se hizo en macOS a 390 × 844 pt, no en teléfono.

### 9.3 Precisión financiera

La app representa los montos con `double`. El Manual acepta migrar a enteros en centavos como **mejora futura**; mientras tanto se prueba que los cálculos y su presentación con dos decimales no muestren errores visibles de punto flotante.

#### PF-01 · Suma de montos decimales

- **Historias:** HU-09.
- **Acción:** Sumar tres gastos de `0.10`.
- **Resultado esperado:** El total mostrado es `$0.30`, no `$0.30000000000000004` ni un redondeo distinto.
- **Estado:** Pendiente.

#### PF-02 · Balance con ingresos y gastos decimales

- **Historias:** HU-09.
- **Acción:** Registrar un ingreso de `1000.10` y gastos de `0.20` y `0.10`.
- **Resultado esperado:** El balance mostrado es `$999.80`.
- **Estado:** Pendiente.

#### PF-03 · Formato con dos decimales

- **Historias:** HU-01, HU-02.
- **Acción:** Formatear `1234.5`, `0.005` y `0.015`.
- **Resultado esperado:** Siempre dos decimales y separador de miles, sin errores de redondeo visibles.
- **Estado:** Pendiente.

#### PF-04 · Monto escrito con comas

- **Historias:** HU-01, HU-02.
- **Acción:** Interpretar `12,000.50` como monto.
- **Resultado esperado:** El valor guardado es `12000.5`.
- **Estado:** Pendiente.

### 9.4 Evidencia que pide el Manual fuera del código

| Evidencia | Dónde | Estado |
| :--- | :--- | :--- |
| Captura del tablero de GitHub Projects al cierre de cada sprint | Carpeta de evidencias del sprint | Pendiente para el cierre del Sprint 1 |
| Historial de commits y Pull Requests vinculados a su Issue | GitHub | Se cumple |
| Carpeta de Google Drive con fecha y participantes de las dailys | Drive del equipo | Pendiente de acordar quién la lleva |
