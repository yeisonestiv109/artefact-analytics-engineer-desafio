# Documento de decisiones — Desafío Analytics Engineer (Masterplop)

> Registro de decisiones de diseño, metodología y supuestos de negocio. Cada decisión sigue un formato ADR
> ligero (Contexto → Decisión → Alternativas → Consecuencias) inspirado en Nygard (2011) [S9].
> Los números citados se obtuvieron del perfilamiento (`scripts/profile_raw.py`) y de los modelos (`kpis.*`) y se verifican en la
> reconciliación independiente (`tests/python/test_reconciliation.py`).

## 0. Metodología usada

| Fase | Qué se hizo | Fuente / marco |
|---|---|---|
| 1. Entender el negocio | Leer el brief, diccionario y maestro; traducir cada indicador a una pregunta con **grano**, **filtro**, **métrica** y **denominador** explícitos. | Kimball, proceso de 4 pasos (proceso → grano → dimensiones → hechos) [S1][S2] |
| 2. Perfilar antes de modelar | Perfil columna a columna de los 2,4 M registros *antes* de escribir un solo modelo. | DAMA-DMBOK, dimensiones de calidad: completitud, validez, consistencia, unicidad, exactitud, oportunidad [S4] |
| 3. Diseñar en capas | `raw → staging → intermediate → marts`, con contratos por capa. | dbt Labs, *How we structure our dbt projects* [S3]; Medallion (bronze/silver/gold) [S5] |
| 4. Probar los datos y la lógica | Tests de datos (dbt `data_tests`), tests unitarios de la lógica de cashback (dbt `unit_tests`) y reconciliación independiente en pandas. | Reis & Housley, *undercurrents* DataOps / ingeniería de software [S6] |
| 5. Comunicar | Dashboard con identidad de marca y README con justificación de negocio. | Guía de visualización (validador de paleta, ver §7) |

## 1. Hallazgos del perfilamiento (calidad de datos)

| # | Hallazgo | Magnitud | Dimensión DAMA | Tratamiento |
|---|---|---|---|---|
| H1 | `product_type` con 6 grafías: `Credit/Credito/Crédito`, `Debit/Debito/Débito`. No hay Prepago. | 100 % de filas | Consistencia | Normalizar con tabla de mapeo (seed) → `Crédito` / `Débito`. |
| H2 | Países con variantes: `Brasil/Brazil`, `México/Mexico`, `Perú/Peru`, `Panamá/Panama`, `República/Republica Dominicana`. | 22 grafías → 17 países | Consistencia | Seed `country_mapping` (grafía → país canónico, ISO-3166 alfa-2, región UN M49). |
| H3 | Fechas en dos formatos: `dd/mm/aaaa` (80 %) y `dd-mm-aaaa` (20 %). Verificado: el primer componente llega a 31 y el segundo a 6 en ambos → **día primero**, no hay ambigüedad. Rango: 2024-01-01 a 2024-06-30 (Q1 y Q2). | 480.896 filas | Validez | Parseo con `try_strptime` sobre ambos formatos + test `not_null` en la fecha parseada. |
| H4 | Horas en `hh:mm:ss` y `hh.mm.ss`. | 480.350 filas | Validez | Normalizar separador. |
| H5 | **Montos negativos**: 2.400 filas (0,1 %), ninguna con una compra positiva espejo (misma tarjeta, comercio y monto). | −427.447 USD | Validez / exactitud | Excluir de los indicadores de gasto (ver D4). Se conservan y se reportan en el modelo de calidad. |
| H6 | **`mcg_id = 35` no existe en el maestro** (maestro = 1..25). | 12.000 filas (0,5 %), 2,17 M USD | Integridad referencial | `LEFT JOIN` + etiqueta "No catalogado (MCG 35)"; nunca `INNER JOIN` (ver D5). |
| H7 | **`is_xb` no es confiable**: 1.296.187 filas con `is_xb = 0` tienen país de tarjeta ≠ país de comercio, y 144.264 con `is_xb = 1` tienen el mismo país. | ~60 % de filas incoherentes | Exactitud | No se usa `is_xb`; "fuera de Chile" se deriva de `ctry_mrch` (como pide el brief). |
| H8 | Atributos de tarjeta consistentes: cada `card_id` tiene un único tipo, producto y país. | 59.997 tarjetas | Consistencia | Permite una `dim_cards` limpia (1 fila por tarjeta) testeada con `unique`. |
| H9 | Sin nulos, sin duplicados exactos. 4 pares de transacciones con misma tarjeta+fecha+hora pero distinto monto/comercio. | 8 filas | Unicidad | Se consideran legítimas (no son duplicados). |

## 2. Decisiones de arquitectura

### D1 — Motor: DuckDB (in-process, columnar)
- **Contexto:** 207 MB / 2,4 M filas, evaluación local, el brief sugiere DuckDB.
- **Decisión:** DuckDB como motor; el CSV se lee directo (`read_csv`) sin carga previa.
- **Alternativas:** Postgres/MySQL (instalación y permisos innecesarios), pandas puro (sin SQL, no es lo pedido).
- **Consecuencias:** el pipeline completo corre en segundos en un portátil. El SQL es ANSI casi en su totalidad,
  portable a BigQuery/Snowflake cambiando el adaptador de dbt (escalabilidad).

### D2 — Orquestación de transformaciones: dbt (dbt-duckdb)
- **Contexto:** el cargo es Analytics Engineer; se evalúa estructura, buenas prácticas y entender cada línea SQL.
- **Decisión:** proyecto dbt con capas `staging / intermediate / marts`, tests y documentación en YAML.
- **Alternativas:** scripts `.sql` sueltos ejecutados desde Python. Más simple, pero sin linaje (`ref()`),
  sin tests declarativos ni documentación generada.
- **Consecuencias:** cada archivo `.sql` es un `SELECT` legible. Para quien no use dbt, `sql/` trae
  el mismo pipeline en SQL puro de DuckDB (lo regenera `make sql` y `tests/python/test_plain_sql.py` comprueba que da las mismas tablas).

### D3 — Capas y contratos (dbt [S3] ≈ Medallion [S5])

| Capa | Materialización | Responsabilidad | Regla |
|---|---|---|---|
| `staging` (silver) | view | Tipar, renombrar, normalizar grafías vía seeds. 1:1 con la fuente. | Sin joins de negocio, sin filtros. |
| `intermediate` | view | Enriquecer (MCG, región, trimestre), marcar validez, lógica de cashback por tarjeta. | Sin agregados de presentación. |
| `marts/core` (gold) | table | Modelo dimensional: `fct_transactions` (grano: 1 fila por transacción), `dim_cards`, `dim_mcg`, `dim_countries`. | Grano declarado y testeado. |
| `marts/kpis` (gold) | table | Un modelo por indicador, listo para el dashboard. | Solo lee de `core`. |

**Grano de `fct_transactions`:** una fila por transacción de compra registrada en `db_transac.csv` [S2].
Como la fuente no trae ID, se genera `transaction_id = md5(todas las columnas crudas)`. El perfil confirmó
0 duplicados exactos, y un test `unique` lo protege.

### D4 — Montos negativos: excluir del gasto (no netear)
- **Contexto:** 2.400 filas negativas (0,1 %) sin compra original identificable.
- **Decisión:** `is_valid_purchase = amt > 0`. Todos los indicadores de **gasto** y el cashback ("compras")
  usan solo compras válidas. Las filas negativas no se borran: quedan en `fct_transactions` con su flag y
  se cuantifican en `mart_data_quality`.
- **Alternativas:** (a) netear como devoluciones. No es trazable: no hay compra espejo. (b) valor absoluto.
  Inventa datos.
- **Impacto medido:** en el cashback, netear daría 178.471,62 USD en vez de 178.608,88 USD (−0,08 %) y las
  mismas 4.029 tarjetas. La decisión no altera conclusiones; se documenta la sensibilidad.

### D5 — MCG 35 (huérfano): conservar, etiquetar, no esconder
- **Decisión:** `LEFT JOIN` a `dim_mcg`; `mcg_name = 'No catalogado (MCG 35)'`. En el Top 10 el
  **denominador es el gasto total** (incluido el no catalogado), así los porcentajes no se inflan.
- **Por qué:** un `INNER JOIN` eliminaría en silencio 0,5 % del gasto y movería todos los porcentajes.
  Se recomienda a Masterplop dar de alta el MCG 35 en el maestro (acción de gobierno de datos).

### D6 — Configuración como datos: seeds de mapeo y `vars` de campaña (flexibilidad)
- Mapeos de grafías (`product_type_mapping`, `country_mapping`) y el maestro de MCG viven en `seeds/`.
  Una grafía nueva se agrega como una fila, no como un cambio de código. Un test de `relationships`
  falla si aparece una grafía sin mapear (*fail loud*).
- Los parámetros de la campaña (`cashback_rate = 0.07`, `cashback_cap_usd = 50`, mes, país, tipo de
  tarjeta) son `vars` de dbt en `dbt_project.yml`. Una campaña nueva se corre con
  `dbt build --vars '{cashback_month: "2024-06-01"}'` sin tocar SQL.

## 3. Definición de cada indicador (contrato semántico)

| Indicador | Pregunta exacta | Filtro | Métrica | Grano del resultado |
|---|---|---|---|---|
| **Volumen** | ¿Cuántas tarjetas distintas de cada tipo hicieron ≥ 1 compra válida en el trimestre? | compras válidas | `COUNT(DISTINCT card_id)` | tipo × trimestre |
| **Ticket Trimestral** | ¿Cuánto gasta en promedio cada tarjeta de crédito activa en el trimestre? | crédito, válidas | `SUM(amt) / COUNT(DISTINCT card_id)` | trimestre |
| **Ticket Regional** | ¿Cuál es el monto promedio por transacción de tarjetas de crédito, por producto, en Sudamérica? | crédito, válidas, país de emisión ∈ Sudamérica (UN M49) | `AVG(amt)` = `SUM(amt)/COUNT(*)` | producto (+ detalle producto × país) |
| **Top Comercios** | ¿Qué % del gasto total se concentra en cada MCG? Top 10. | válidas, todos los tipos | `SUM(amt) MCG / SUM(amt) total` | MCG (rank 1..10) |
| **Adopción Tecnológica** | ¿Qué % del gasto de cada país es contactless? | válidas, todos los tipos | `SUM(amt) contactless / SUM(amt)` | país, ordenado de mayor a menor |
| **Cashback mayo 2024** | ¿Costo total y tarjetas impactadas? | crédito, emitidas en Chile, mayo 2024, válidas, `ctry_mrch` ≠ Chile | por tarjeta `LEAST(0,07 × SUM(amt), 50)` | tarjeta → total |

### D7 — "Ticket Trimestral" = gasto por tarjeta activa (no ticket por transacción)
El brief dice "gasto promedio **por tarjeta**". Se divide por tarjetas **activas** en el trimestre (las que
compraron), no por todo el parque, porque las tarjetas sin uso no tienen gasto observable en la fuente.

### D8 — "País" = país de emisión (`ctry_card`) salvo en el cashback
- **Contexto:** "Ticket Regional ... en países de Sudamérica" y "Adopción ... por país" no dicen qué país.
- **Decisión:** se usa el **país de emisión de la tarjeta**, porque Masterplop gestiona su cartera por
  mercado emisor ("operaciones en varios países"). El brief solo indica `ctry_mrch` explícitamente para el
  cashback. Esa instrucción explícita sugiere que en los demás indicadores el país por defecto es el de la cartera.
- **Sensibilidad:** el modelo `kpi_*` expone ambos cortes (`country_basis = 'card' | 'merchant'`) y el
  README reporta las diferencias.
- **Sudamérica** = subregión UN M49 "South America" [S7]: Argentina, Bolivia, Brasil, Chile, Colombia,
  Ecuador, Paraguay, Perú, Uruguay (Venezuela, Guyana y Surinam no aparecen en los datos). Panamá y
  Centroamérica/Caribe quedan fuera.

### D9 — "Ordenado por país" en Adopción
Se ordena por % contactless descendente (ranking) y se entrega el rank. El orden alfabético no aporta
lectura de negocio. La tabla del dashboard permite ambos órdenes.

## 4. Reto del cashback — reglas aplicadas

1. **Elegibilidad de la tarjeta:** `product_type = Crédito` **y** `ctry_card = Chile` (tras normalizar grafías).
2. **Elegibilidad de la compra:** fecha en mayo 2024 (`2024-05-01 ≤ fecha < 2024-06-01`), `amt > 0`,
   `ctry_mrch ≠ Chile` (normalizado). **No** se usa `is_xb` (H7).
3. **Base por tarjeta:** suma de compras elegibles del mes ("cashback del mes").
4. **Premio por tarjeta:** `LEAST(0,07 × base, 50)`. El tope se aplica **por tarjeta y sobre el total del
   mes**, no por transacción.
5. **Redondeo:** se calcula en `DECIMAL` exacto (sin punto flotante) y el premio de cada tarjeta se
   redondea a centavos (`ROUND(...,2)`, mitad hacia arriba), porque eso es lo que se abona. Como los montos
   tienen 1 decimal, `0,07 × base` tiene 3 decimales y el redondeo por tarjeta suma +0,69 USD al total:
   **178.608,88 USD pagados** vs 178.608,19 USD sin redondear. Se reportan ambos.
6. **"Tarjetas impactadas realmente":** tarjetas con premio > 0. Se reporta también cuántas topan los 50 USD.

**Por qué importa (impacto en resultados):**

| Variante (incorrecta) | Costo | Tarjetas | Error |
|---|---|---|---|
| **Correcta** (`ctry_mrch`, tope por tarjeta, solo compras) | **178.608,88 USD** | **4.029** | — |
| Usar `is_xb = 1` en vez de `ctry_mrch` | 135.321,01 USD | 3.958 | −24,2 % |
| Sin tope de 50 USD | 512.908,27 USD | 4.029 | +187,2 % |
| Netear negativos como devoluciones | 178.471,62 USD | 4.029 | −0,08 % |

## 5. Escalabilidad, flexibilidad y procesos

- **Escala:** DuckDB procesa los 2,4 M de filas en segundos. A 100× el volumen, el mismo proyecto dbt
  corre sobre BigQuery/Snowflake cambiando el `profile` (el SQL usa funciones estándar; las específicas
  de DuckDB, `try_strptime` y `md5`, tienen equivalentes directos). El siguiente paso natural sería
  materializar `fct_transactions` como incremental particionada por `purchase_date`.
- **Flexibilidad:** grafías nuevas → seed. Campaña nueva → `vars`. Nuevo indicador → nuevo modelo en
  `marts/kpis` leyendo de `core`, sin repetir limpieza (DRY).
- **Proceso:** `make all` = verificar SHA-256 de los datos → `dbt build` (seeds + modelos + tests en orden de
  DAG) → reconciliación pytest → dashboard. Falla rápido si un test falla.

## 6. Seguridad y gobierno de datos
- Los datos del cliente **no se versionan** (`data/raw/` en `.gitignore`; el CSV además supera el límite
  de 100 MB de GitHub). Se versiona solo el SHA-256 esperado para verificar integridad.
- El maestro MCG (25 categorías genéricas) se versiona como seed: es referencia no sensible y necesaria
  para reproducir.
- `card_id` es un identificador seudónimo. El dashboard publica solo agregados (sin `card_id`).
- Sin credenciales: DuckDB local, `profiles.yml` sin secretos.

## 7. Visualización
- Paleta de marca validada con un validador de daltonismo y contraste: **azul #1A56DB y morado #7C3AED no se
  distinguen bien como categorías** (ΔE 12,9 en visión normal y 2,9 en protanopía). Por eso el azul es la serie base,
  el morado se usa solo como **énfasis** (resaltar el hallazgo clave) y el amarillo #FBBF24, que tiene bajo contraste sobre
  blanco (1,67:1), se usa siempre con **etiqueta directa** o sobre fondo oscuro. Crédito vs Débito = azul vs amarillo
  (ΔE 50, pasa CVD).
- Un solo eje por gráfico, etiquetas directas selectivas y una tabla de datos bajo cada gráfico (accesibilidad).

## Fuentes
- [S1] Kimball, R. & Ross, M. (2013). *The Data Warehouse Toolkit*, 3.ª ed. Wiley. Cap. 2–3 (proceso de diseño en 4 pasos). https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/four-4-step-design-process/
- [S2] Kimball, R. (2003). *Declaring the Grain*. Kimball Group. https://www.kimballgroup.com/2003/03/declaring-the-grain/
- [S3] dbt Labs. *How we structure our dbt projects* (staging / intermediate / marts). https://docs.getdbt.com/best-practices/how-we-structure/1-guide-overview
- [S4] DAMA International (2017). *DAMA-DMBOK: Data Management Body of Knowledge*, 2.ª ed., cap. 13 (Data Quality). Resumen de las 6 dimensiones: https://www.ibm.com/think/topics/data-quality-dimensions
- [S5] Databricks. *What is the medallion lakehouse architecture?* https://docs.databricks.com/aws/en/lakehouse/medallion
- [S6] Reis, J. & Housley, M. (2022). *Fundamentals of Data Engineering*. O'Reilly. Cap. 2 (ciclo de vida y *undercurrents*). https://www.oreilly.com/library/view/fundamentals-of-data/9781098108298/ch02.html
- [S7] Naciones Unidas, División de Estadística. *Standard country or area codes for statistical use (M49)*. https://unstats.un.org/unsd/methodology/m49/
- [S8] dbt Labs. *Add data tests to your DAG* (sintaxis `data_tests` / `arguments`, dbt ≥ 1.10.5) y *Unit tests*. https://docs.getdbt.com/docs/build/data-tests
- [S9] Nygard, M. (2011). *Documenting Architecture Decisions*. https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions
- [S10] DuckDB. *CSV import* y *dbt-duckdb* (`external_location`). https://duckdb.org/docs/data/csv/overview · https://github.com/duckdb/dbt-duckdb
- [S11] Anthropic (2025). *Effective context engineering for AI agents*. https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents
