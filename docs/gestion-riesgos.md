# Gestión de riesgos

Amplía la sección 7 del [plan del proyecto](plan-del-proyecto.md). Cada riesgo tiene su probabilidad, su impacto y la respuesta planeada. Además dice **qué pasó en realidad**, con su evidencia. La revisión se hizo el 1 de diciembre de 2026.

**Escala:**
- **Probabilidad e impacto:** Baja, Media o Alta.
- **Exposición:** Alta cuando las dos son Altas, o una Alta y la otra Media.

## 1. Registro

| ID | Riesgo | Prob. | Impacto | Exposición | Respuesta planeada | Qué pasó | Estado |
| :--- | :--- | :---: | :---: | :---: | :--- | :--- | :--- |
| R-01 | **Sprint 5 sobrecargado:** se juntan API financiera, contador, integración, pruebas y APK, todo antes del 15 de diciembre | Alta | Alto | Alta | Adelantar el trabajo dependiente y revisar capacidad en cada cierre ([cronograma](cronograma-y-trazabilidad.md) §4) | Se materializó en parte. Las tarjetas de código del Sprint 5 se adelantaron a la semana del 23 de noviembre y al 1 de diciembre quedaban 3 de 21 abiertas, todas de cierre (§2) | Mitigado |
| R-02 | **Retraso en los primeros sprints:** el trabajo de los sprints 1 a 3 no se cierra dentro de sus fechas | Media | Alto | Alta | Seguimiento en el tablero y límite de una tarea activa por persona | **Se materializó.** La documentación inicial se subió el 27 de octubre, los primeros PRs se mergearon la semana del 2 de noviembre, y las tarjetas de los sprints 1 a 3 se cerraron después de su fecha, casi todas en la semana del 23 de noviembre ([métricas](metricas-del-proyecto.md) §2) | Recuperado: el Sprint 4 cerró a tiempo y el 5 va adelantado |
| R-03 | **Interfaz y API desalineadas:** la app espera una respuesta distinta de la que da la API | Media | Alto | Alta | Escribir el contrato antes del código y probar de punta a punta | El contrato existió desde S3-13 (#158). La revisión S4-14 encontró 77 de 77 respuestas iguales al contrato | Cerrado |
| R-04 | **Fuga de datos entre cuentas o contador con más permisos de los debidos** | Media | Alto | Alta | Dueño tomado de la sesión, RBAC, revisión de seguridad y pruebas de aislamiento | S4-13 (#202) agregó límite de intentos y CORS en producción. S4-17 (#192) probó el aislamiento. Se corrigió D-07 (#183) | Cerrado |
| R-05 | **Fuga de secretos:** tokens, llaves o contraseñas en el repositorio o en el grupo | Media | Alto | Alta | Variables de ambiente, `.gitignore` y reglas en CLAUDE.md | El token de Banxico se pasó por imagen y solo está en Railway. Ninguna llave está en el repo. D-13 (#249): el token se reenviaba en redirecciones y se corrigió en #250 | Cerrado |
| R-06 | **Integrante sin disponibilidad o con tarjeta bloqueada** | Media | Medio | Media | Responsable por tarjeta y dependencias explícitas en el backlog | Hubo bloqueos por dependencias (#80, #81, #102), registrados en sus tarjetas y liberados al cerrarse lo previo | Cerrado |
| R-07 | **Pérdida de trabajo local:** repositorio o base de datos dañados en una máquina | Baja | Medio | Baja | Todo en GitHub por PR; nada vive solo en una máquina | Pasó a finales de noviembre: un clon local se corrompió. Se volvió a clonar de GitHub sin perder nada | Cerrado |
| R-08 | **Servicio externo (Banxico) caído o que cambia** | Media | Medio | Media | Caché de una hora, tiempo límite de 5 s y `503` sin bloquear la app (§3.11) | FXN-01 a FXN-09 probaron caídas, respuestas cortadas y redirecciones ([pruebas-s5-14.md](pruebas-s5-14.md)) | Cerrado |
| R-09 | **El APK no instala o no conecta en un teléfono real** | Media | Alto | Alta | Identidad y firma antes del primer release, `prod.json` con HTTPS, prueba de instalación | Se instaló en un emulador Android 15 y conectó con Railway ([registro](evidencias/s5-16/registro-instalacion.md)). Falta un teléfono físico | Abierto: se cierra en la demo (P-1) |
| R-10 | **Pérdida de la llave de firma:** ya no se podría actualizar la app | Baja | Alto | Media | Guardar el `.jks` fuera del repo, con respaldo, y las contraseñas en un gestor | La llave la tiene Rubén. El respaldo con Janette está pendiente ([manual](manual-del-sistema.md) §12, paso 4) | Abierto |
| R-11 | **Alcance que crece:** el profesor pide algo nuevo (por ejemplo, escritura del contador o informes) | Media | Medio | Media | Agregar historia, prueba y tarjeta antes de prometerlo (plan §7) | No se agregó alcance nuevo. Lo que cambió está en el [control de cambios](control-de-cambios.md) | Cerrado |
| R-12 | **El correo de recuperación no llega en producción** | Media | Medio | Media | SMTP obligatorio en producción; el código se prueba en local | El envío con SMTP real no se ha comprobado ([pruebas-s5-20.md](pruebas-s5-20.md)) | Abierto: se cierra en la demo (DEMO-22) |

## 2. Riesgos abiertos

| ID | Qué falta | Responsable | Cuándo |
| :--- | :--- | :--- | :--- |
| R-09 | Instalar el APK final en un teléfono físico | Rubén | Antes de la demo |
| R-10 | Respaldar la llave de firma con Janette, por un medio privado | Rubén y Janette | Antes del 15 de diciembre |
| R-12 | Pedir un código de recuperación en Railway y comprobar que llega el correo | Rubén y GleipM | Antes de la demo |

## 3. Lecciones

- **Arrancar el código antes.** El retraso de los sprints 1 a 3 (R-02) obligó a cerrar mucho trabajo en una sola semana. El contrato y las pruebas evitaron que eso rompiera la integración.
- **Probar contra la API real paga.** Varios defectos no salían con datos simulados, por ejemplo D-13 (#249) y los de la revisión S3-15.
- **Registrar el defecto antes de corregirlo.** Cada D-xx tiene su issue, su prueba que falla y su PR. Eso deja la trazabilidad sin esfuerzo extra.
