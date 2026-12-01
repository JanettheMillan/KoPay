# Documentación de KoPay

Este directorio reúne el alcance, diseño, planificación, historias, pruebas y evidencias previstas para desarrollar KoPay en el repositorio de entrega. Un caso escrito no equivale a una prueba ejecutada ni una tarea propuesta equivale a un avance realizado.

## Orden de lectura

0. [Manual del sistema](manual-del-sistema.md): resumen de todo KoPay en un solo lugar (uso, instalación, API, datos, seguridad, pruebas y entrega), con enlaces a cada documento.
1. [Plan del proyecto](plan-del-proyecto.md): producto completo, alcance, calendario y entregables.
2. [Backlog de desarrollo](backlog-desarrollo-desde-cero.md) y [cronograma](cronograma-y-trazabilidad.md): 97 actividades de cinco sprints, desde la base Flutter hasta la vista de contador y el APK.
3. [Arquitectura](arquitectura.md): módulos, flujo de datos, persistencia y patrones propuestos. La [navegación de usuario y contador](navegacion-usuario-contador.md) detalla las pantallas y recorridos de cada vista.
4. [Historias de usuario](historias-de-usuario.md): necesidades, criterios de aceptación, sprint, actividades y responsables propuestos.
5. [Plan de pruebas](plan-de-pruebas.md): casos unitarios, de interfaz e integración, más registro de ejecución.
6. [Guía de evidencias](guia-de-evidencias.md): cómo guardar pruebas, capturas, tablero y cambios de Git sin confundir planificación con resultados.
7. [Plantilla de registro de pruebas](plantilla-registro-pruebas.md): ficha para registrar cada caso ejecutado con fecha, responsable, resultado y evidencia.
8. [Criterios de respaldo, importación y borrado](criterios-respaldo-importacion-borrado.md): reglas de exportar XLSX, importar CSV y borrar datos locales (S2-03).
9. [Contrato de la API de acceso](contrato-api-acceso.md): rutas de registro e inicio de sesión y forma de los errores de la API (S3-13).
10. [Reglas de roles y consentimiento del contador](reglas-roles-contador.md): quién autoriza, qué ve el contador y cómo se revoca (S3-14).
11. [Guía de la API](../backend/README.md): cómo iniciar la API Node.js en local, comprobar que responde y el contrato de `GET /api/health` (S3-03).

## Gestión y cierre del proyecto

Para revisar el análisis y la gestión del software:

12. [Matriz de trazabilidad](matriz-trazabilidad.md): cada una de las 42 historias con sus tarjetas, PRs, pruebas y estado.
13. [Requisitos no funcionales](requisitos-no-funcionales.md): seguridad, confiabilidad, rendimiento, usabilidad y mantenibilidad, con dónde se implementan y cómo se comprueban.
14. [Gestión de riesgos](gestion-riesgos.md): registro de riesgos con probabilidad, impacto, respuesta y lo que pasó.
15. [Métricas del proyecto](metricas-del-proyecto.md): avance por sprint, ritmo semanal, defectos y participación, con datos de GitHub.
16. [Control de cambios](control-de-cambios.md): cambios aprobados, descartados y pendientes conocidos.
17. [Retrospectiva](retrospectiva-final.md): lo que dicen los datos y la opinión de cada integrante.
18. Trazabilidad y revisiones por sprint: [Sprint 1](trazabilidad-sprint-1.md), [Sprint 2](trazabilidad-sprint-2.md), [S3-15](revision-integracion-s3-15.md), [Sprint 4](trazabilidad-sprint-4.md), [S4-13](revision-seguridad-s4-13.md) y [S4-14](revision-contrato-s4-14.md).
19. Pruebas de QA: [S4-16](pruebas-s4-16.md), [S4-17](pruebas-s4-17.md), [S4-18](pruebas-s4-18.md), [S5-13](regresion-s5-13.md), [S5-14](pruebas-s5-14.md) y [S5-20](pruebas-s5-20.md).
20. [Evidencias por tarjeta](evidencias-por-tarjeta.md), [registro del APK](evidencias/s5-16/registro-instalacion.md) y [guion de la demo](guion-demo.md).

## Destino de entrega indicado por el equipo

- Repositorio: [JanettheMillan/KoPay](https://github.com/JanettheMillan/KoPay).
- Tablero: [KoPay Project 3](https://github.com/users/JanettheMillan/projects/3).

Las 97 actividades planificadas tienen Issues asignados y aparecen en el Project; el [backlog](backlog-desarrollo-desde-cero.md) enlaza cada una. El tablero registra el avance real y sustituye las copias de estado fechadas. Una tarjeta creada no acredita trabajo realizado.

## Estado documental

Los documentos describen el trabajo previsto para construir la aplicación por módulos en el repositorio de entrega. Los responsables, fechas y criterios pueden ajustarse en el Project mediante acuerdos del equipo. Los resultados de implementación, pruebas, despliegue y APK se registrarán únicamente cuando se hayan realizado y cuenten con evidencia.
