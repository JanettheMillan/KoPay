# Métricas del proyecto

Seguimiento con datos reales de GitHub: Issues y Pull Requests del repositorio, y el Project 3. Los datos se consultaron el **1 de diciembre de 2026**. No se estimaron ni se completaron a mano.

## 1. Resumen

| Métrica | Valor |
| :--- | ---: |
| Tarjetas (Issues) | 121 |
| Tarjetas cerradas | 118 (97 %) |
| Tarjetas abiertas | 3: #101, #103 y #104, del cierre del Sprint 5 |
| Pull Requests mergeados | 131 |
| Líneas agregadas / borradas (suma de PRs) | 68,502 / 1,490 |
| Historias de usuario cumplidas | 41 de 42; HU-35 parcial ([matriz](matriz-trazabilidad.md)) |
| Pruebas automatizadas en Flutter | 649: 619 pasan sin la API y 30 se omiten sin ella |
| Pruebas de la API | 371 en memoria y 102 contra PostgreSQL |
| Defectos registrados (D-xx) | 13, todos corregidos (§4) |

## 2. Avance por sprint

Cada tarjeta se cuenta en el sprint de su título o descripción. "Después" significa que se cerró pasada la fecha de fin de su sprint.

| Sprint | Fechas | Tarjetas | Cerradas | Antes | Dentro | Después |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| 1 · Base y finanzas personales | 8–23 oct | 20 | 20 | 0 | 0 | 20 |
| 2 · Tarjetas, deudas, ajustes y respaldo | 24 oct–6 nov | 22 | 22 | 0 | 0 | 22 |
| 3 · Backend y acceso | 7–20 nov | 18 | 18 | 0 | 0 | 18 |
| 4 · Sesión, roles y contador | 21 nov–4 dic | 20 | 20 | 0 | 20 | 0 |
| 5 · API financiera, contador y entrega | 5–15 dic | 21 | 18 | 18 | 0 | 0 |
| Defectos y tareas extra | — | 20 | 20 | — | — | — |

**Lectura:**
- Los sprints 1 a 3 se cerraron tarde: el trabajo empezó a entrar por PR hasta la semana del 2 de noviembre (riesgo R-02 en [gestion-riesgos.md](gestion-riesgos.md)).
- Desde el Sprint 4 el equipo recuperó el ritmo. El Sprint 4 cerró dentro de sus fechas y el Sprint 5 se adelantó: 18 de 21 tarjetas cerradas antes de que empezara.

## 3. Ritmo semanal

Tarjetas cerradas y PRs mergeados por semana (semanas que empiezan en lunes):

```mermaid
xychart-beta
    title "Tarjetas cerradas y PRs mergeados por semana"
    x-axis ["5 oct", "12 oct", "19 oct", "26 oct", "2 nov", "9 nov", "16 nov", "23 nov", "30 nov"]
    y-axis "Cantidad" 0 --> 80
    bar [0, 0, 0, 3, 21, 0, 0, 74, 20]
    line [0, 0, 0, 0, 28, 0, 0, 79, 24]
```

| Semana | 5 oct | 12 oct | 19 oct | 26 oct | 2 nov | 9 nov | 16 nov | 23 nov | 30 nov* |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Tarjetas cerradas (barras) | 0 | 0 | 0 | 3 | 21 | 0 | 0 | 74 | 20 |
| PRs mergeados (línea) | 0 | 0 | 0 | 0 | 28 | 0 | 0 | 79 | 24 |

\* Semana en curso, con corte al 1 de diciembre.

El trabajo llegó en dos bloques: la semana del 2 de noviembre y la del 23 de noviembre. En las semanas del 9 y del 16 de noviembre no se cerró ninguna tarjeta. Para el siguiente proyecto conviene integrar cambios pequeños cada semana (§6).

## 4. Defectos

| Defecto | Issue | Abierto | Cerrado | Días |
| :--- | :--- | :--- | :--- | ---: |
| D-01 · emoji de categoría con mayúsculas y espacios | [#132](https://github.com/JanettheMillan/KoPay/issues/132) | 5 nov | 25 nov | 20 |
| D-02 · plan de pruebas con un campo que no existe | [#133](https://github.com/JanettheMillan/KoPay/issues/133) | 6 nov | 25 nov | 19 |
| D-03 · `fromMap` acepta fechas imposibles | [#130](https://github.com/JanettheMillan/KoPay/issues/130) | 5 nov | 26 nov | 21 |
| D-05 · Inicio mostraba datos de ejemplo | [#131](https://github.com/JanettheMillan/KoPay/issues/131) | 5 nov | 25 nov | 20 |
| D-06 · pagos con centavos fallan por redondeo | [#153](https://github.com/JanettheMillan/KoPay/issues/153) | 25 nov | 25 nov | 0 |
| D-07 · `can()` falla con roles como `__proto__` | [#183](https://github.com/JanettheMillan/KoPay/issues/183) | 26 nov | 27 nov | 1 |
| D-09 · editar un pago lo vuelve movimiento normal | [#205](https://github.com/JanettheMillan/KoPay/issues/205) | 26 nov | 26 nov | 0 |
| D-10 · no se podía anular un pago | [#207](https://github.com/JanettheMillan/KoPay/issues/207) | 26 nov | 26 nov | 0 |
| D-11 · el respaldo XLSX no incluía tarjetas ni deudas | [#216](https://github.com/JanettheMillan/KoPay/issues/216) | 26 nov | 27 nov | 1 |
| D-12 · el botón seguía activo después de un 429 | [#220](https://github.com/JanettheMillan/KoPay/issues/220) | 26 nov | 26 nov | 0 |
| D-13 · el token de Banxico se reenviaba en redirecciones | [#249](https://github.com/JanettheMillan/KoPay/issues/249) | 1 dic | 1 dic | 0 |

- D-04 y D-08 se registraron y corrigieron dentro del plan de pruebas, sin issue propio. D-04 está en [plan-de-pruebas.md](plan-de-pruebas.md) (NAV-02) y D-08 en [casos-hu-05-06.md](casos-hu-05-06.md).
- Los defectos del Sprint 1 (D-01 a D-05) tardaron unos 20 días porque el trabajo se detuvo del 9 al 22 de noviembre. Desde el Sprint 4, todos se corrigieron en 0 o 1 día.
- Cada defecto tiene una prueba que fallaba antes del arreglo y pasa después.

## 5. Participación

Se cuentan las tarjetas cerradas donde la persona es responsable y los PRs de los que es autora. Los PRs de revisión y documentación también cuentan.

| Integrante | Tarjetas cerradas | PRs mergeados | Líneas agregadas |
| :--- | ---: | ---: | ---: |
| RuAbogado | 22 | 35 | 6,259 |
| JanettheMillan | 20 | 20 | 17,761 |
| RichartM | 17 | 14 | 17,679 |
| CiscoPaquitoTracer | 17 | 20 | 11,471 |
| EnriqueLanda2 | 16 | 18 | 6,948 |
| GleipM | 14 | 15 | 6,013 |
| Leonardo-20233tn223 | 10 | 9 | 2,371 |

Las líneas no miden calidad: un PR de pruebas o de revisión puede ser corto y valer mucho. Se incluyen solo como referencia.

## 6. Qué mejoraríamos

- **Integrar cada semana.** Evitar las semanas sin PRs reduce los bloques grandes de revisión y los defectos que esperan 20 días.
- **Tomar la captura del tablero al cierre de cada sprint**, como pide la [guía de evidencias](guia-de-evidencias.md). No hay ninguna de los sprints 1 a 4; se toma al cierre final (#103).
- **Medir con datos desde el inicio**, por ejemplo con un burndown por sprint en el Project.
