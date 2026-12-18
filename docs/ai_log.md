# AI Log — Cómo usé la IA en este desafío

**Herramienta:** Claude Code (modelo Claude Opus 5.5) como agente en terminal, con acceso al repositorio, a
DuckDB local y a la documentación vigente de dbt/dbt-duckdb (Context7).
**Principio de trabajo:** la IA propone y ejecuta; **nada se da por bueno sin una verificación contra los datos**
(query, test o reconciliación). Las decisiones de negocio están fundamentadas en `docs/decisiones.md`, y cada
línea SQL está comentada con su *por qué*.

---

## 1. Context engineering: qué contexto le di al modelo y por qué

| Pieza de contexto | Para qué |
|---|---|
| El brief completo, el diccionario y el maestro MCG | Que el modelo razonara sobre el negocio real y no sobre supuestos genéricos. |
| **Perfiles agregados del CSV**, no el CSV completo | El modelo vio el encabezado, 6 filas de muestra y estadísticas (conteos por grafía, patrones de fecha, nulos, rangos). Los 2,4 M de filas se procesaron siempre localmente en DuckDB: menos ruido en el contexto y ningún dato masivo del cliente fuera de la máquina. |
| [`CLAUDE.md`](../CLAUDE.md) | Memoria persistente del proyecto: comandos, arquitectura, **reglas de negocio que no se deben romper** y resultados de referencia (si cambian, algo se rompió). Cualquier sesión nueva de IA parte con el mismo contexto mínimo y de alta señal. |
| [`docs/decisiones.md`](decisiones.md) escrito **antes** del código | Contrato semántico de cada KPI (grano, filtro, métrica, denominador). El código se escribió contra ese contrato, no al revés. |
| Documentación vigente vía Context7 | Evitar sintaxis desactualizada: confirmó que en dbt ≥ 1.10.5 los argumentos de tests van bajo `arguments:` y cómo declarar un CSV externo en dbt-duckdb (`external_location`). |

Referencia: Anthropic, *Effective context engineering for AI agents* (2025): tratar el contexto como un recurso
finito y preferir pocos tokens de alta señal.

## 2. Loop engineering: ciclos de verificación automáticos

```
escribir modelo ─► dbt build (63 data tests + unit test) ─► pytest (reconciliación independiente)
       ▲                                                              │
       └──────────── si algo falla o un número "se ve raro" ◄─────────┘
```

- **Reconciliación independiente:** cada KPI se recalcula en pandas con lógica distinta (normalización con
  `unicodedata` en vez de seeds, lista de Sudamérica escrita a mano). Dos implementaciones que coinciden al
  centavo es evidencia fuerte de que ninguna tiene un error.
- **Mutation testing del cashback:** se rompió la lógica a propósito (tope 1.000 en vez de 50; `is_xb` en vez de
  `ctry_mrch`) para confirmar que el unit test **falla**. Un test que nunca falla no protege nada.
- **Loop visual del dashboard:** generar → captura de pantalla con Playwright → revisar → corregir. Así se
  detectaron gráficos sobredimensionados en secciones de ancho completo y porcentajes partidos en dos líneas.
- **Validador de paleta:** los colores de marca se validaron con un script de daltonismo y contraste antes de
  usarlos. Así se descubrió que el azul y el morado de Masterplop no se distinguen bien como categorías.

## 3. Prompts que me resultaron útiles

> El trabajo fue agéntico (el modelo ejecuta pasos), así que algunos prompts son instrucciones de trabajo.
> Se presentan reformulados como plantillas reutilizables.

| # | Prompt | Cómo ayudó |
|---|---|---|
| P1 | *"Antes de escribir código: perfila cada columna de `db_transac.csv` leyendo todo como texto (`all_varchar`). Para cada columna dame conteo por valor distinto, patrones (dígitos → 9), nulos, rangos y duplicados. Luego revisa consistencia entre columnas: ¿una tarjeta tiene siempre el mismo tipo y país? ¿`is_xb` coincide con `ctry_card ≠ ctry_mrch`?"* | **Destrabó el desafío.** Aparecieron las 6 grafías de tipo, los países con y sin tilde, los 2 formatos de fecha y hora, los 2.400 negativos, el MCG 35 huérfano y, sobre todo, que `is_xb` contradice a los países en el 60 % de las filas. |
| P2 | *"Para cada indicador del brief, escribe el contrato: pregunta exacta, grano del resultado, filtro, métrica y denominador. Señala cada ambigüedad del enunciado, propone una interpretación con su justificación y una vista alternativa como sensibilidad."* | Hizo explícitas decisiones que se toman sin darse cuenta: qué "país" usar, qué es "gasto promedio por tarjeta" o "monto promedio". Resultado: la columna `country_basis` y la tabla §3 de decisiones. |
| P3 | *"Diseña los casos borde mínimos que romperían una implementación ingenua del cashback (tope por transacción vs por tarjeta, compras fuera del mes por 1 día, compras en Chile con `is_xb = 1`, negativos, débito, tarjetas no chilenas) y escríbelos como unit test de dbt con given/expect."* | Generó el unit test `test_cashback_rules`. Cada fila documenta una regla. |
| P4 | *"Calcula el cashback con cada decisión alternativa (usar `is_xb`, sin tope, neteando negativos) y cuantifica la diferencia contra el escenario correcto."* | Convirtió la justificación en números: `is_xb` → −24,2 %, sin tope → +187 %. Es el argumento central para la gerencia. |
| P5 | *"Antes de afirmar una conclusión en el dashboard, escribe la query que la confirmaría o la refutaría y ejecútala."* | **Evitó publicar un insight falso** (ver §4, error 1). |
| P6 | *"Actúa como revisor adversarial del SQL: busca fan-out en joins, filas perdidas por INNER JOIN, sumas de dinero en DOUBLE, divisiones por cero y filtros de fecha con bordes mal puestos. Por cada hallazgo propone un test que lo detecte."* | Generó los tests singulares de conservación de filas y de montos fuente → hechos, el `nullif` en divisiones y el rango semiabierto `[inicio, inicio + 1 mes)` para las fechas. |
| P7 | *"Valida la paleta de marca (#1A56DB, #FBBF24, #7C3AED) para gráficos: daltonismo, separación en visión normal y contraste sobre blanco. Si falla, propone qué rol darle a cada color."* | Reveló que azul y morado se confunden (ΔE 2,9 en protanopía). Se decidió: azul = base, morado = énfasis, amarillo = 2.ª categoría con etiqueta directa. |

## 4. Dónde se equivocó la IA y cómo se detectó

Esta es la parte más importante: la IA acelera mucho, pero **se equivoca con seguridad**.

| # | Error del modelo | Cómo se detectó | Corrección |
|---|---|---|---|
| 1 | Redactó en el dashboard que la brecha contactless "está en la infraestructura local" porque los clientes pagan ~64 % contactless en el exterior. **Era falso:** el 64 % era una mezcla de perfiles. | Antes de publicar se ejecutó la query que lo confirmaría (P5): por tramo de país emisor y si la compra es local o en el extranjero. | Las tarjetas de países rezagados pagan ~20 % contactless **también en el extranjero**: la brecha está en la tarjeta o el cliente. El insight correcto es más accionable (reemplazo o activación de plásticos). |
| 2 | El primer chequeo de "fechas con guiones" en `mart_data_quality` era una query sin sentido que siempre devolvía 0. | Revisión línea por línea del modelo antes de ejecutarlo. | Se agregó `purchase_date_raw` en staging para contar el formato real (480.896 filas). |
| 3 | Afirmó en el documento de decisiones que `0,07 × base` era exacto a 4 decimales y que el redondeo no cambiaba el total. | Al ver el resultado: pagado 178.608,88 vs exacto 178.608,19. | Los montos tienen 1 decimal, así que `0,07 × base` tiene 3. El redondeo por tarjeta suma +0,69 USD. Se reportan ambos y el test exige igualdad exacta con aritmética `Decimal`. |
| 4 | Referenció en YAML un test genérico que no existía (`dbt_utils_free_row_count_matches_source`). | Se detectó al revisar el YAML. | Se reemplazó por tests singulares SQL explícitos. |
| 5 | `sqlfluff fix` (herramienta automática sugerida por el modelo) rompió la indentación de 3 modelos. | Inspección del diff después del fix. | Corrección manual, re-lint limpio y re-ejecución de los tests. |
| 6 | El README decía "86 tests", pero dbt cuenta modelos y seeds en ese total. | Conteo con `dbt ls --resource-type test`. | 63 tests de datos + 1 unit test. |
| 7 | El "ahorro por el tope" mezclaba un costo sin redondear con uno redondeado (334.297 vs 334.299). | Test automático que compara los números del README con los marts (`test_docs_numbers.py`). | Ambos costos se calculan con premios redondeados por tarjeta. |
| 8 | El dashboard incluía la hora de generación, así que `make all` dejaba el repo modificado en cada corrida. | Clon limpio + `make all` + `git status` en la revisión de reproducibilidad. | Build determinístico (fecha de corte de los datos en vez de la hora). El HTML es idéntico byte a byte entre corridas. |

## 5. Lo que verifiqué para poder defender cada línea
- Ejecuté y leí cada modelo en orden del DAG (`staging → intermediate → core → kpis`) y comparé los resultados
  con el perfil crudo.
- La reconciliación en pandas usa lógica independiente y coincide al centavo en los 5 KPIs y el cashback.
- Puedo explicar sin la IA: por qué `LEFT JOIN` con el maestro MCG, por qué `DECIMAL` y no `DOUBLE`, por qué
  el tope se aplica después de sumar por tarjeta, por qué `[inicio, inicio + 1 mes)` y por qué no se usa `is_xb`.
