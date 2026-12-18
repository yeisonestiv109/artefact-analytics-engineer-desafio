<p align="center"><img src="dashboard/masterplop_logo_small.png" alt="Masterplop" height="90"></p>

# Masterplop · Indicadores de tarjetas H1 2024 — Desafío Analytics Engineer (Artefact)

Pipeline **dbt + DuckDB** que limpia 2,4 M transacciones de tarjetas, calcula los 5 indicadores pedidos y
responde el reto del **cashback de mayo 2024**. Incluye tests de datos, tests unitarios, reconciliación
independiente y un dashboard con la identidad de Masterplop.

| Entregable | Dónde |
|---|---|
| 1 · Código SQL | [`sql/`](sql/): **SQL puro de DuckDB**, listo para DBeaver. [`sql/masterplop_completo.sql`](sql/masterplop_completo.sql) reconstruye todo de punta a punta y un archivo por paso (`01_` … `19_`). Fuente: [`models/`](models/) (dbt, un `SELECT` por archivo); un test comprueba que ambos dan las mismas tablas |
| 2 · Justificación de negocio | Este README (§3–§4) y el detalle en [`docs/decisiones.md`](docs/decisiones.md) |
| 3 · Dashboard | [`dashboard/index.html`](dashboard/index.html): archivo autocontenido, se abre offline en el navegador · enlace público: [https://yeisonestiv109.github.io/artefact-analytics-engineer-desafio/dashboard/](https://yeisonestiv109.github.io/artefact-analytics-engineer-desafio/dashboard/) |
| Bonus · AI Log | [`docs/ai_log.md`](docs/ai_log.md) |

---

## 1. Resultados

### 🔥 Reto principal — Campaña de cashback mayo 2024

| Pregunta | Respuesta |
|---|---|
| **¿Costo total del cashback?** | **USD 178.608,88** (premio de cada tarjeta redondeado a centavos; USD 178.608,19 sin redondear) |
| **¿A cuántas tarjetas impactó realmente?** | **4.029 tarjetas de crédito chilenas** |
| ¿Cuántas topan los USD 50? | 2.681 (66,5 %). El tope ahorra USD 334.299 (sin tope costaría USD 512.908,27) |
| Premio promedio por tarjeta impactada | USD 44,33 |

### Indicadores clave

| KPI | Resultado (Q1 → Q2 2024) |
|---|---|
| **Volumen** (tarjetas activas por tipo) | Crédito 46.747 → 51.037 (+9,2 %) · Débito 8.224 → 8.960 (+8,9 %) |
| **Ticket Trimestral** (gasto por tarjeta de crédito) | USD 3.232,46 → **USD 5.024,57** (+55,4 %) |
| **Ticket Regional** (crédito, Sudamérica, monto promedio por transacción) | P1 USD 67,72 · P2 USD 118,46 · P3 USD 187,15 · P4 USD 593,29 · **P5 USD 1.010,47** |
| **Top Comercios** (% del gasto por MCG) | 1. Groceries 22,16 % · 2. Restaurants 17,12 % · 3. Entertainment 13,40 % · … El Top 10 concentra el 91,5 % |
| **Adopción Tecnológica** (% gasto contactless) | México 70,28 % · Colombia 70,24 % · Brasil 70,13 % · Argentina 70,05 % · Chile 70,01 % · resto de los países ≈ 19–21 % |

Tablas completas: dashboard o `kpis.*` en `masterplop.duckdb` tras `make build`.

### Hallazgos para la gerencia
1. **El tope de USD 50 define el costo de la campaña:** 2 de cada 3 tarjetas lo alcanzan. Sin tope el costo
   casi se triplica. Para una próxima campaña, el tope es la palanca de presupuesto más sensible.
2. **Contactless avanza a dos velocidades, y la brecha está en la tarjeta, no en el comercio.** Las tarjetas de
   los 12 países rezagados pagan ~20 % contactless *incluso en el extranjero*, en los mismos países donde las de
   los 5 grandes pagan ~70 %. Hipótesis a validar: plásticos sin NFC o falta de activación.
3. **Escalera de producto marcada:** el ticket de P5 es 15× el de P1. El ticket también se divide en dos
   grupos de países: Argentina, Brasil, Chile y Colombia tienen tickets ~2,5× mayores que Bolivia, Ecuador,
   Paraguay, Perú y Uruguay en todos los productos.
4. **Q2 crece más en gasto que en clientes:** las tarjetas activas suben 9 %, pero el gasto por tarjeta sube 55 %.
5. **Concentración del gasto:** supermercados y restaurantes suman el 39 % del gasto, un buen foco para alianzas.

---

## 2. Cómo ejecutar (≈ 35 s más la instalación)

Requisitos: Python 3.11+ y `make`. Copie los archivos del desafío a `data/raw/` (no se versionan, ver
[`data/README.md`](data/README.md)).

```bash
make setup        # venv + dependencias con versiones fijadas
make all          # verifica SHA-256 → dbt build (19 modelos + 63 tests de datos + 1 unit test) → SQL puro → reconciliación pytest → dashboard
open dashboard/index.html
```

**Sin Python (DBeaver + DuckDB en memoria, como sugiere el anexo del desafío):** abra
[`sql/masterplop_completo.sql`](sql/masterplop_completo.sql) y ejecútelo como script. Usa rutas relativas a la
raíz del repo (`data/raw/` y `seeds/`); si DBeaver corre desde otra carpeta, reemplácelas por la ruta absoluta.
La última consulta devuelve la respuesta del cashback.

Otros comandos: `make profile` (perfil de calidad del CSV) · `make lint` (sqlfluff + ruff) · `make sql` (regenera el SQL puro de `sql/`) ·
`make help`.

**Cambiar la campaña sin tocar SQL** (configuración como datos):
```bash
.venv/bin/dbt build --profiles-dir . --vars '{cashback_month_start: "2024-06-01", cashback_cap_usd: 30}'
```

---

## 3. Justificación de negocio: reto del cashback

La campaña premia a **tarjetas de crédito chilenas** con **7 % de las compras del mes realizadas en comercios
fuera de Chile**, con un **tope de USD 50 por tarjeta**. Cada instrucción del SQL
([`int_cashback_by_card.sql`](models/intermediate/int_cashback_by_card.sql)) y su impacto:

| Instrucción | Por qué | Impacto si se hiciera distinto |
|---|---|---|
| `product_type = 'Crédito'` tras **normalizar** `Credit/Credito/Crédito` | La fuente trae 3 grafías por tipo. Filtrar solo `'Crédito'` en crudo tomaría el 18 % de las filas de crédito. | Sin normalizar se perdería la mayoría de las tarjetas elegibles. |
| `card_country = 'Chile'` | La campaña es para tarjetas *chilenas* (país de emisión). | — |
| `purchase_date >= '2024-05-01' and < + interval 1 month`, tras **parsear dos formatos** (`dd/mm/aaaa`, `dd-mm-aaaa`) | El 20 % de las fechas viene con guiones. Un parseo de un solo formato las dejaría en NULL y las excluiría en silencio. | Se subestimaría el costo. |
| `merchant_country <> 'Chile'` (**`ctry_mrch`**, normalizado) | El brief lo pide. Además, el flag `is_xb` **no es confiable**: contradice a los países en el 60 % de las filas. | Usar `is_xb = 1` da **USD 135.321 (−24,2 %)** y 3.958 tarjetas. |
| `is_valid_purchase` (`amount_usd > 0`) | Son "compras". Los 2.400 montos negativos (0,1 %) no tienen una compra espejo que permita tratarlos como devolución. | Netearlos: USD 178.472 (−0,08 %). No cambia la conclusión, y se documenta. |
| `SUM(...)` **por tarjeta y mes**, luego `LEAST(0.07 × suma, 50)` | El tope es *por tarjeta* sobre el premio del mes, no por transacción. | Sin tope: **USD 512.908 (+187 %)**. Topar por transacción también sobreestimaría. |
| `DECIMAL` en vez de `DOUBLE`, `ROUND(premio, 2)` por tarjeta | Dinero: sin errores de punto flotante. Se paga en centavos. | El redondeo por tarjeta suma +USD 0,69 al total. Se reportan ambos montos. |
| "Impactadas" = tarjetas con premio > 0 | Responde "realmente": de las 4.156 tarjetas de crédito chilenas, 4.029 compraron en mayo y todas tuvieron alguna compra en el extranjero. | — |

Todas estas variantes se calculan en [`kpi_cashback_sensibilidad`](models/marts/kpis/kpi_cashback_sensibilidad.sql)
y se ven en el dashboard.

## 4. Justificación de negocio: indicadores y decisiones principales

| Decisión | Justificación |
|---|---|
| **Normalizar con seeds** (`seeds/*_mapping.csv`), no con `CASE WHEN` | Una grafía nueva se agrega como fila, sin tocar código. Si aparece una sin mapear, un test `not_null` falla (*fail loud*). |
| **Compras válidas = monto > 0** en todos los KPIs de gasto | Los negativos no son devoluciones trazables. Se conservan en `fct_transactions` con su flag. |
| **MCG 35 (no está en el maestro): `LEFT JOIN` + "No catalogado"** | Un `INNER JOIN` borraría en silencio 0,5 % del gasto e inflaría los % del Top 10. Queda en el denominador (puesto 17). |
| **Volumen** = tarjetas distintas con ≥ 1 compra válida en el trimestre | "Que han realizado transacciones en cada trimestre". |
| **Ticket Trimestral** = gasto de crédito ÷ tarjetas de crédito **activas** | "Gasto promedio por tarjeta": las tarjetas sin uso no tienen gasto observable. |
| **Ticket Regional** = `AVG(monto)` de crédito por producto; Sudamérica según ONU M49 | "Monto de transacción promedio". Panamá y Centroamérica quedan fuera. |
| **"País" = país de emisión** (salvo en el cashback) | Masterplop gestiona su cartera por mercado emisor. El brief solo indica `ctry_mrch` para el cashback. Ambas vistas están en los modelos (`country_basis`) y en el dashboard (selector). |
| **Top Comercios**: % sobre el gasto válido total, `rank()` | Ranking estable ante empates. Se entregan los 26 MCG con `is_top_10`. |
| **Adopción** ordenada por % descendente | El orden alfabético no aporta lectura. El rank se entrega como columna. |

Detalle completo, alternativas descartadas y fuentes: [`docs/decisiones.md`](docs/decisiones.md).

---

## 5. Arquitectura

```
data/raw/db_transac.csv ──► staging ──────────────► intermediate ─────────────► marts/core ──────────► marts/kpis ──► dashboard
 (source, all_varchar)      tipar, parsear,          enriquecer (MCG, región,    fct_transactions       1 modelo por    index.html
 seeds/ (mapeos, MCG) ───►  normalizar con seeds     trimestre), flags,          dim_cards · dim_mcg    indicador +
                            (views)                  cashback por tarjeta        dim_countries          calidad de datos
```

- **Capas** según *How we structure our dbt projects* (dbt Labs) ≈ Medallion bronze/silver/gold.
  **Grano declarado** en cada modelo (Kimball): `fct_transactions` = 1 fila por transacción.
- **Calidad en 3 niveles:** (1) 63 tests de datos dbt: `unique`/`not_null`/`relationships`/`accepted_values`, granos
  con `unique_combination` y conservación de filas y montos fuente → hechos. (2) **Unit test** de las reglas del
  cashback con casos borde; se verificó que falla si se rompe el tope o se usa `is_xb` (*mutation testing*).
  (3) **Reconciliación independiente:** cada KPI se recalcula en pandas desde el CSV, sin seeds ni SQL,
  y debe coincidir al centavo.
- **Escalabilidad:** la corrida completa (`make all`, 2,4 M filas) toma ~35 s en DuckDB. El mismo proyecto corre en BigQuery o Snowflake
  cambiando el adaptador. Siguiente paso a mayor volumen: `fct_transactions` incremental por fecha.

```
├── models/{staging,intermediate,marts/core,marts/kpis}/   SQL + YAML (docs y tests)
├── seeds/          mapeos de grafías, maestro MCG
├── tests/sql/      tests singulares (conservación, tope, % = 100)
├── tests/python/   reconciliación independiente (pytest)
├── macros/         schema naming, test genérico unique_combination
├── scripts/        verificación SHA-256 y perfil de calidad del CSV
├── dashboard/      generador + index.html
├── docs/           decisiones.md (ADRs + fuentes), ai_log.md
└── CLAUDE.md       memoria del proyecto para agentes de IA
```

## 6. Seguridad y gobierno
Los datos del cliente no se versionan (`.gitignore`; integridad verificada por SHA-256). Sin secretos en el
repo. Telemetría de dbt desactivada. El dashboard publica solo agregados (sin `card_id`).

## 7. Uso de IA
La solución se construyó con **Claude Code** como asistente, bajo dirección y revisión propias. Cada
decisión está fundamentada en este README y en `docs/decisiones.md`. El registro de prompts, qué aportó el
modelo y qué hubo que corregir está en [`docs/ai_log.md`](docs/ai_log.md).
