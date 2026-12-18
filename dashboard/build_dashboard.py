"""Genera dashboard/index.html: un tablero autocontenido (sin CDNs, abre offline) a partir de los marts.

Decisiones de visualización (docs/decisiones.md §7):
- Paleta de marca validada: azul #1A56DB = serie base; morado #7C3AED = énfasis (no como 2.ª categoría,
  se confunde con el azul); amarillo #FBBF24 = 2.ª categoría junto al azul, siempre con etiqueta directa.
- Un eje por gráfico, barras ≤ 24 px con extremo redondeado de 4 px, tooltip al pasar el mouse
  y tabla de datos bajo cada gráfico (accesibilidad).

Uso: make dashboard  (requiere haber corrido `make build`)
"""
from __future__ import annotations

import base64
import html
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / "masterplop.duckdb"
OUT = ROOT / "dashboard" / "index.html"
LOGO = ROOT / "dashboard" / "masterplop_logo_small.png"

BLUE, YELLOW, PURPLE = "#1A56DB", "#FBBF24", "#7C3AED"
INK, INK2, GRID, SURFACE = "#111827", "#4B5563", "#E5E7EB", "#FFFFFF"
BLUE_RAMP = ["#EBF2FE", "#C3D7FB", "#8AB0F5", "#4C83EC", "#1A56DB", "#133F9E"]  # secuencial 1 tono


# ---------- formato numérico es-CL (miles con punto, decimales con coma) ----------
def fnum(x: float, dec: int = 0) -> str:
    s = f"{x:,.{dec}f}"
    return s.replace(",", "§").replace(".", ",").replace("§", ".")


def fusd(x: float, dec: int = 0) -> str:
    return f"USD {fnum(x, dec)}"


def fcompact(x: float) -> str:
    if abs(x) >= 1e6:
        return f"{fnum(x / 1e6, 1)} M"
    if abs(x) >= 1e3:
        return f"{fnum(x / 1e3, 0)} mil"
    return fnum(x)


def esc(s: object) -> str:
    return html.escape(str(s), quote=True)


# ---------- primitivas SVG ----------
def bar_path_h(x0: float, y: float, w: float, h: float, r: float = 4) -> str:
    """Barra horizontal: cuadrada en la base (x0), redondeada 4 px en el extremo del dato."""
    r = min(r, w / 2, h / 2)
    x1 = x0 + w
    return (f"M{x0:.1f},{y:.1f} H{x1 - r:.1f} Q{x1:.1f},{y:.1f} {x1:.1f},{y + r:.1f} "
            f"V{y + h - r:.1f} Q{x1:.1f},{y + h:.1f} {x1 - r:.1f},{y + h:.1f} H{x0:.1f} Z")


def bar_path_v(x: float, y_base: float, w: float, h: float, r: float = 4) -> str:
    """Columna: cuadrada en la base, redondeada 4 px arriba."""
    r = min(r, w / 2, h / 2)
    y1 = y_base - h
    return (f"M{x:.1f},{y_base:.1f} V{y1 + r:.1f} Q{x:.1f},{y1:.1f} {x + r:.1f},{y1:.1f} "
            f"H{x + w - r:.1f} Q{x + w:.1f},{y1:.1f} {x + w:.1f},{y1 + r:.1f} V{y_base:.1f} Z")


def hbars(rows: list[dict], *, label_w: int = 210, width: int = 640, bar_h: int = 18, gap: int = 12,
          value_fmt=lambda v: fnum(v, 2), max_value: float | None = None, aria: str = "") -> str:
    """Barras horizontales ordenadas. rows: {label, value, color?, tip}."""
    vmax = max_value or max(r["value"] for r in rows)
    plot_w = width - label_w - 90
    height = len(rows) * (bar_h + gap) + gap
    out = [f'<svg viewBox="0 0 {width} {height}" role="img" aria-label="{esc(aria)}" class="chart">']
    out.append(f'<line x1="{label_w}" y1="0" x2="{label_w}" y2="{height}" stroke="{GRID}" stroke-width="1"/>')
    for i, r in enumerate(rows):
        y = gap + i * (bar_h + gap)
        w = max(r["value"] / vmax * plot_w, 1)
        color = r.get("color", BLUE)
        out.append(f'<text x="{label_w - 10}" y="{y + bar_h / 2}" class="lbl" text-anchor="end" '
                   f'dominant-baseline="central">{esc(r["label"])}</text>')
        out.append(f'<path d="{bar_path_h(label_w, y, w, bar_h)}" fill="{color}" class="mark" '
                   f'data-tip="{esc(r["tip"])}"/>')
        out.append(f'<text x="{label_w + w + 8}" y="{y + bar_h / 2}" class="val" '
                   f'dominant-baseline="central">{esc(value_fmt(r["value"]))}</text>')
    out.append("</svg>")
    return "".join(out)


def grouped_columns(groups: list[str], series: list[dict], *, width: int = 560, height: int = 280,
                    value_fmt=fnum, aria: str = "") -> str:
    """Columnas agrupadas (1 eje). series: {name, color, values[], tips[]}."""
    pad_l, pad_b, pad_t = 56, 34, 28
    plot_h = height - pad_b - pad_t
    vmax = max(max(s["values"]) for s in series) * 1.12
    band = (width - pad_l - 10) / len(groups)
    col_w = min(24 * 2, (band * 0.5) / len(series))
    col_w = min(col_w, 48)
    base = height - pad_b
    out = [f'<svg viewBox="0 0 {width} {height}" role="img" aria-label="{esc(aria)}" class="chart">']
    # grilla: 4 líneas recesivas con ticks redondos
    step = nice_step(vmax / 4)
    t = 0.0
    while t <= vmax:
        y = base - t / vmax * plot_h
        out.append(f'<line x1="{pad_l}" x2="{width - 10}" y1="{y:.1f}" y2="{y:.1f}" stroke="{GRID}"/>')
        out.append(f'<text x="{pad_l - 8}" y="{y:.1f}" class="tick" text-anchor="end" '
                   f'dominant-baseline="central">{esc(fcompact(t))}</text>')
        t += step
    for gi, g in enumerate(groups):
        cx = pad_l + band * gi + band / 2
        total_w = len(series) * col_w + (len(series) - 1) * 2  # 2 px de gap entre columnas contiguas
        x = cx - total_w / 2
        for s in series:
            v = s["values"][gi]
            h = v / vmax * plot_h
            out.append(f'<path d="{bar_path_v(x, base, col_w, h)}" fill="{s["color"]}" class="mark" '
                       f'data-tip="{esc(s["tips"][gi])}"/>')
            out.append(f'<text x="{x + col_w / 2:.1f}" y="{base - h - 7:.1f}" class="val" '
                       f'text-anchor="middle">{esc(value_fmt(v))}</text>')
            x += col_w + 2
        out.append(f'<text x="{cx:.1f}" y="{base + 20}" class="lbl" text-anchor="middle">{esc(g)}</text>')
    out.append(f'<line x1="{pad_l}" x2="{width - 10}" y1="{base}" y2="{base}" stroke="{INK2}" stroke-width="1"/>')
    out.append("</svg>")
    return "".join(out)


def nice_step(raw: float) -> float:
    import math
    mag = 10 ** math.floor(math.log10(raw))
    for m in (1, 2, 2.5, 5, 10):
        if raw <= m * mag:
            return m * mag
    return 10 * mag


def legend(items: list[tuple[str, str]]) -> str:
    return '<div class="legend">' + "".join(
        f'<span><i style="background:{c}"></i>{esc(n)}</span>' for n, c in items) + "</div>"


def table(headers: list[str], rows: list[list[str]], num_cols: set[int] | None = None,
          caption: str = "Ver tabla de datos") -> str:
    num_cols = num_cols or set()
    th = "".join(f'<th class="{"num" if i in num_cols else ""}">{esc(h)}</th>' for i, h in enumerate(headers))
    trs = "".join("<tr>" + "".join(
        f'<td class="{"num" if i in num_cols else ""}">{esc(c)}</td>' for i, c in enumerate(r)) + "</tr>"
        for r in rows)
    return f"<details><summary>{esc(caption)}</summary><table><thead><tr>{th}</tr></thead><tbody>{trs}</tbody></table></details>"


# ---------- datos ----------
def load(con: duckdb.DuckDBPyConnection, sql: str) -> list[dict]:
    rel = con.sql(sql)
    cols = rel.columns
    return [dict(zip(cols, row, strict=True)) for row in rel.fetchall()]


def build() -> str:
    con = duckdb.connect(str(DB), read_only=True)
    cb = load(con, "select * from kpis.kpi_cashback_resumen")[0]
    sens = load(con, "select * from kpis.kpi_cashback_sensibilidad order by scenario_order")
    vol = load(con, "select * from kpis.kpi_volumen_tarjetas order by purchase_year_quarter, product_type")
    tt = load(con, "select * from kpis.kpi_ticket_trimestral order by purchase_year_quarter")
    reg = load(con, "select * from kpis.kpi_ticket_regional order by country_basis, product_name")
    regp = load(con, "select * from kpis.kpi_ticket_regional_pais order by card_country, product_name")
    top = load(con, "select * from kpis.kpi_top_comercios order by spend_rank")
    ado = load(con, "select * from kpis.kpi_adopcion_contactless order by country_basis, adoption_rank")
    dq = load(con, "select * from kpis.mart_data_quality order by check_order")
    totals = load(con, """select count(*) n, sum(amount_usd) filter (where is_valid_purchase) spend,
                                 count(distinct card_id) cards, min(purchase_date) d0, max(purchase_date) d1
                          from core.fct_transactions""")[0]
    con.close()

    sections: list[str] = []

    # ---- Hero: campaña de cashback ----
    capped_pct = cb["cards_capped"] / cb["cards_impacted"] * 100
    # Ahorro del tope = costo sin tope − costo con tope, ambos con premios redondeados a centavos por tarjeta.
    no_cap = next(float(s["total_cost_usd"]) for s in sens if s["scenario_order"] == 3)
    cap_saving = no_cap - float(cb["total_cost_usd"])
    sens_rows = []
    for s in sens:
        correct = s["scenario_order"] == 1
        sens_rows.append({
            "label": s["scenario"].split(":")[0] if correct else s["scenario"],
            "value": float(s["total_cost_usd"]),
            "color": PURPLE if correct else "#9CA3AF",
            "tip": f'{s["scenario"]} · {fusd(float(s["total_cost_usd"]), 2)} · {fnum(s["cards_impacted"])} tarjetas'
                   + ("" if correct else f' · {fnum(float(s["diff_vs_correct_pct"]), 1)} % vs escenario elegido'),
        })
    sections.append(f"""
<section class="card hero" id="cashback">
  <div class="eyebrow">Reto principal · Campaña mayo 2024</div>
  <h2>¿Cuánto le cuesta a Masterplop el cashback y a cuántas tarjetas impactó?</h2>
  <div class="hero-grid">
    <div>
      <div class="hero-label">Costo total del cashback</div>
      <div class="hero-value">{fusd(float(cb["total_cost_usd"]), 2)}</div>
      <div class="hero-sub">7 % de las compras fuera de Chile de tarjetas de crédito chilenas, con tope de USD 50 por tarjeta.</div>
      <div class="tiles">
        <div class="tile"><div class="tile-label">Tarjetas impactadas</div><div class="tile-value">{fnum(cb["cards_impacted"])}</div></div>
        <div class="tile"><div class="tile-label">Topan USD 50</div><div class="tile-value">{fnum(cb["cards_capped"])} <small>({fnum(capped_pct, 1)} %)</small></div></div>
        <div class="tile"><div class="tile-label">Premio promedio</div><div class="tile-value">{fusd(float(cb["avg_cashback_per_impacted_card_usd"]), 2)}</div></div>
        <div class="tile"><div class="tile-label">Ahorro por el tope</div><div class="tile-value">{fusd(cap_saving)}</div></div>
      </div>
    </div>
    <div>
      <h3>¿Qué pasa si se calcula distinto?</h3>
      <p class="note">El costo del escenario elegido (morado) frente a errores comunes. Usar el flag <code>is_xb</code> subestima el costo 24 %, y olvidar el tope lo casi triplica.</p>
      {hbars(sens_rows, label_w=250, width=620, value_fmt=lambda v: fusd(v), aria="Costo del cashback por escenario")}
    </div>
  </div>
  {table(["Escenario", "Tarjetas", "Costo USD", "Dif. vs elegido"],
         [[s["scenario"], fnum(s["cards_impacted"]), fnum(float(s["total_cost_usd"]), 2),
           f'{fnum(float(s["diff_vs_correct_pct"]), 2)} %'] for s in sens], {1, 2, 3})}
</section>""")

    # ---- KPI 1 Volumen ----
    quarters = sorted({r["purchase_year_quarter"] for r in vol})
    def vol_of(pt: str) -> list[int]:
        return [next(r["active_cards"] for r in vol if r["product_type"] == pt and r["purchase_year_quarter"] == q)
                for q in quarters]
    cred, deb = vol_of("Crédito"), vol_of("Débito")
    series = [
        {"name": "Crédito", "color": BLUE, "values": cred,
         "tips": [f"Crédito · {q} · {fnum(v)} tarjetas activas" for q, v in zip(quarters, cred, strict=True)]},
        {"name": "Débito", "color": YELLOW, "values": deb,
         "tips": [f"Débito · {q} · {fnum(v)} tarjetas activas" for q, v in zip(quarters, deb, strict=True)]},
    ]
    growth_c = (cred[-1] / cred[0] - 1) * 100
    growth_d = (deb[-1] / deb[0] - 1) * 100
    sections.append(f"""
<section class="card" id="volumen">
  <div class="eyebrow">KPI 1 · Volumen</div>
  <h2>Tarjetas activas por tipo y trimestre</h2>
  <p class="note">Tarjetas distintas con al menos una compra válida en el trimestre. Crédito crece {fnum(growth_c, 1)} % y débito {fnum(growth_d, 1)} % de Q1 a Q2; crédito es el {fnum(cred[-1] / (cred[-1] + deb[-1]) * 100, 0)} % del parque activo.</p>
  {legend([("Crédito", BLUE), ("Débito", YELLOW)])}
  {grouped_columns(quarters, series, aria="Tarjetas activas por tipo y trimestre")}
  {table(["Tipo", "Trimestre", "Tarjetas activas"],
         [[r["product_type"], r["purchase_year_quarter"], fnum(r["active_cards"])] for r in vol], {2})}
</section>""")

    # ---- KPI 2 Ticket trimestral ----
    tt_growth = (float(tt[-1]["avg_spend_per_card_usd"]) / float(tt[0]["avg_spend_per_card_usd"]) - 1) * 100
    tt_series = [{"name": "Gasto por tarjeta", "color": BLUE,
                  "values": [float(r["avg_spend_per_card_usd"]) for r in tt],
                  "tips": [f'{r["purchase_year_quarter"]} · {fusd(float(r["avg_spend_per_card_usd"]), 2)} por tarjeta · '
                           f'{fnum(r["active_credit_cards"])} tarjetas · {fusd(float(r["total_spend_usd"]))} gasto total'
                           for r in tt]}]
    sections.append(f"""
<section class="card" id="ticket-trimestral">
  <div class="eyebrow">KPI 2 · Ticket Trimestral</div>
  <h2>Gasto promedio por tarjeta de crédito</h2>
  <p class="note">Gasto total de crédito ÷ tarjetas de crédito activas en el trimestre. Sube <b>{fnum(tt_growth, 1)} %</b> en Q2: crecen las transacciones por tarjeta y el gasto total ({fusd(float(tt[0]["total_spend_usd"]) / 1e6, 1)} M → {fusd(float(tt[-1]["total_spend_usd"]) / 1e6, 1)} M).</p>
  {grouped_columns([r["purchase_year_quarter"] for r in tt], tt_series, value_fmt=lambda v: fusd(v), aria="Gasto promedio por tarjeta de crédito por trimestre")}
  {table(["Trimestre", "Tarjetas crédito activas", "Transacciones", "Gasto total USD", "Gasto por tarjeta USD"],
         [[r["purchase_year_quarter"], fnum(r["active_credit_cards"]), fnum(r["transactions"]),
           fnum(float(r["total_spend_usd"]), 2), fnum(float(r["avg_spend_per_card_usd"]), 2)] for r in tt], {1, 2, 3, 4})}
</section>""")

    # ---- KPI 3 Ticket regional (toggle card / merchant) ----
    def reg_chart(basis: str) -> str:
        rows = [{"label": r["product_name"], "value": float(r["avg_ticket_usd"]),
                 "tip": f'{r["product_name"]} · ticket promedio {fusd(float(r["avg_ticket_usd"]), 2)} · '
                        f'{fnum(r["transactions"])} transacciones'}
                for r in reg if r["country_basis"] == basis]
        return hbars(rows, label_w=60, width=1100, bar_h=20, value_fmt=lambda v: fusd(v, 2), aria=f"Ticket regional ({basis})")
    countries = sorted({r["card_country"] for r in regp})
    products = sorted({r["product_name"] for r in regp})
    vals = [float(r["avg_ticket_usd"]) for r in regp]
    lo, hi = min(vals), max(vals)
    def heat(v: float) -> tuple[str, str]:
        # escala logarítmica (P5 ≈ 15× P1): 6 pasos de un solo tono
        import math
        t = (math.log(v) - math.log(lo)) / (math.log(hi) - math.log(lo))
        idx = min(int(t * len(BLUE_RAMP)), len(BLUE_RAMP) - 1)
        return BLUE_RAMP[idx], ("#FFFFFF" if idx >= 4 else INK)
    heat_rows = []
    for c in countries:
        cells = []
        for p in products:
            r = next(x for x in regp if x["card_country"] == c and x["product_name"] == p)
            bg, fg = heat(float(r["avg_ticket_usd"]))
            cells.append(f'<td class="num heat" style="background:{bg};color:{fg}" '
                         f'data-tip="{esc(c)} · {p} · {esc(fusd(float(r["avg_ticket_usd"]), 2))} · '
                         f'{esc(fnum(r["transactions"]))} transacciones">{fnum(float(r["avg_ticket_usd"]), 0)}</td>')
        heat_rows.append(f"<tr><th>{esc(c)}</th>{''.join(cells)}</tr>")
    p5 = next(float(r["avg_ticket_usd"]) for r in reg if r["country_basis"] == "card" and r["product_name"] == "P5")
    p1 = next(float(r["avg_ticket_usd"]) for r in reg if r["country_basis"] == "card" and r["product_name"] == "P1")
    sections.append(f"""
<section class="card" id="ticket-regional">
  <div class="eyebrow">KPI 3 · Ticket Regional</div>
  <h2>Monto promedio por transacción de crédito en Sudamérica, por producto</h2>
  <p class="note">Los productos forman una escalera de valor: el ticket de P5 es {fnum(p5 / p1, 0)}× el de P1. Sudamérica = subregión ONU M49 (Panamá y Centroamérica quedan fuera).</p>
  <div class="toggle" role="group" aria-label="Base de país">
    <button class="on" data-show="reg-card" data-group="reg">País de emisión (principal)</button>
    <button data-show="reg-merchant" data-group="reg">País del comercio</button>
  </div>
  <div class="panel" id="reg-card" data-group="reg">{reg_chart("card")}</div>
  <div class="panel hidden" id="reg-merchant" data-group="reg">{reg_chart("merchant")}</div>
  <h3>Detalle por país de emisión (USD por transacción)</h3>
  <div class="scroll"><table class="heatmap"><thead><tr><th>País</th>{''.join(f'<th class="ctr">{p}</th>' for p in products)}</tr></thead>
  <tbody>{''.join(heat_rows)}</tbody></table></div>
  <p class="note small">Color: escala secuencial azul (logarítmica), más oscuro = ticket mayor.</p>
  {table(["Base", "Producto", "Transacciones", "Gasto USD", "Ticket promedio USD"],
         [["Emisión" if r["country_basis"] == "card" else "Comercio", r["product_name"], fnum(r["transactions"]),
           fnum(float(r["total_spend_usd"]), 2), fnum(float(r["avg_ticket_usd"]), 2)] for r in reg], {2, 3, 4})}
</section>""")

    # ---- KPI 4 Top comercios ----
    top10 = [r for r in top if r["is_top_10"]]
    top10_cum = float(top10[-1]["cumulative_share_pct"])
    orphan = next((r for r in top if not r["is_catalogued"]), None)
    top_rows = [{"label": f'{r["spend_rank"]}. {r["mcg_name"]}', "value": float(r["spend_share_pct"]),
                 "color": PURPLE if r["spend_rank"] == 1 else BLUE,
                 "tip": f'{r["mcg_name"]} · {fnum(float(r["spend_share_pct"]), 2)} % del gasto · '
                        f'{fusd(float(r["total_spend_usd"]))} · acumulado {fnum(float(r["cumulative_share_pct"]), 1)} %'}
                for r in top10]
    orphan_note = (f' El MCG 35 (no catalogado en el maestro) suma {fnum(float(orphan["spend_share_pct"]), 2)} % del gasto: '
                   f'se mantiene en el denominador y queda en el puesto {orphan["spend_rank"]}.') if orphan else ""
    sections.append(f"""
<section class="card" id="top-comercios">
  <div class="eyebrow">KPI 4 · Top Comercios</div>
  <h2>Top 10 de categorías (MCG) por % del gasto total</h2>
  <p class="note">Las 10 primeras categorías concentran el <b>{fnum(top10_cum, 1)} %</b> del gasto; solo Supermercados y Restaurantes suman {fnum(float(top10[1]["cumulative_share_pct"]), 1)} %.{orphan_note}</p>
  {hbars(top_rows, label_w=280, width=1100, value_fmt=lambda v: f"{fnum(v, 2)} %", aria="Top 10 MCG por porcentaje de gasto")}
  {table(["Rank", "MCG", "Gasto USD", "% del gasto", "% acumulado"],
         [[r["spend_rank"], r["mcg_name"], fnum(float(r["total_spend_usd"]), 2), fnum(float(r["spend_share_pct"]), 2),
           fnum(float(r["cumulative_share_pct"]), 2)] for r in top], {0, 2, 3, 4}, "Ver tabla completa (26 MCG)")}
</section>""")

    # ---- KPI 5 Adopción contactless ----
    def ado_chart(basis: str) -> str:
        rows = [{"label": r["country_name"], "value": float(r["contactless_share_pct"]),
                 "tip": f'{r["country_name"]} · {fnum(float(r["contactless_share_pct"]), 2)} % contactless · '
                        f'{fusd(float(r["contactless_spend_usd"]))} de {fusd(float(r["total_spend_usd"]))}'}
                for r in ado if r["country_basis"] == basis]
        return hbars(rows, label_w=180, width=1100, bar_h=16, gap=9, max_value=100,
                     value_fmt=lambda v: f"{fnum(v, 1)} %", aria=f"Adopción contactless ({basis})")
    card_rows = [r for r in ado if r["country_basis"] == "card"]
    high = [r["country_name"] for r in card_rows if float(r["contactless_share_pct"]) > 50]
    low = [r for r in card_rows if float(r["contactless_share_pct"]) <= 50]
    sections.append(f"""
<section class="card" id="adopcion">
  <div class="eyebrow">KPI 5 · Adopción Tecnológica</div>
  <h2>% del gasto pagado con contactless, por país</h2>
  <p class="note">Por país de emisión hay <b>dos velocidades</b>: {", ".join(high)} rondan el 70 %, y los otros {len(low)} países se quedan cerca del 20 %. La brecha está en la <b>tarjeta o el cliente, no en los comercios</b>: las tarjetas de los países rezagados pagan ~20 % contactless incluso en el extranjero, en los mismos países donde las de los 5 grandes pagan ~70 %. Hipótesis a validar: plásticos sin NFC o falta de activación, lo que haría útil una campaña de reemplazo o activación. Por eso la vista "país del comercio" (~64 % en todos lados) mezcla ambos perfiles y esconde la brecha.</p>
  <div class="toggle" role="group" aria-label="Base de país">
    <button class="on" data-show="ado-card" data-group="ado">País de emisión (principal)</button>
    <button data-show="ado-merchant" data-group="ado">País del comercio</button>
  </div>
  <div class="panel" id="ado-card" data-group="ado">{ado_chart("card")}</div>
  <div class="panel hidden" id="ado-merchant" data-group="ado">{ado_chart("merchant")}</div>
  {table(["Base", "Rank", "País", "Gasto USD", "Gasto contactless USD", "% contactless"],
         [["Emisión" if r["country_basis"] == "card" else "Comercio", r["adoption_rank"], r["country_name"],
           fnum(float(r["total_spend_usd"]), 2), fnum(float(r["contactless_spend_usd"]), 2),
           fnum(float(r["contactless_share_pct"]), 2)] for r in ado], {1, 3, 4, 5})}
</section>""")

    # ---- Calidad de datos ----
    dq_rows = "".join(
        f'<tr><td>{esc(r["check_name"])}</td><td>{esc(r["dq_dimension"])}</td><td class="num">{fnum(r["affected_rows"])}</td>'
        f'<td class="num">{fnum(float(r["affected_pct"]), 2)} %</td><td>{esc(r["treatment"])}</td></tr>'
        for r in dq if r["check_order"] > 1)
    sections.append(f"""
<section class="card" id="calidad">
  <div class="eyebrow">Confiabilidad</div>
  <h2>Calidad de datos: qué se encontró y cómo se trató</h2>
  <p class="note">Base: {fnum(totals["n"])} transacciones de {fnum(totals["cards"])} tarjetas, del {totals["d0"]:%d-%m-%Y} al {totals["d1"]:%d-%m-%Y}. Ninguna fila se descarta en silencio: cada hallazgo se cuantifica en cada corrida.</p>
  <div class="scroll"><table><thead><tr><th>Hallazgo</th><th>Dimensión</th><th class="num">Filas</th><th class="num">%</th><th>Tratamiento</th></tr></thead>
  <tbody>{dq_rows}</tbody></table></div>
</section>""")

    logo_b64 = base64.b64encode(LOGO.read_bytes()).decode()
    # Build determinístico: sin hora de generación, así el HTML solo cambia si cambian los datos o el código.
    data_cutoff = totals["d1"].strftime("%d-%m-%Y")
    return TEMPLATE.format(
        logo=logo_b64, sections="\n".join(sections), data_cutoff=data_cutoff,
        spend=fusd(float(totals["spend"]) / 1e6, 1) + " M", n=fnum(totals["n"]), cards=fnum(totals["cards"]),
        BLUE=BLUE, YELLOW=YELLOW, PURPLE=PURPLE, INK=INK, INK2=INK2, GRID=GRID, SURFACE=SURFACE,
    )


TEMPLATE = """<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Masterplop · Dashboard de indicadores H1 2024</title>
<style>
  :root {{ --blue:{BLUE}; --yellow:{YELLOW}; --purple:{PURPLE}; --ink:{INK}; --ink2:{INK2}; --grid:{GRID}; }}
  * {{ box-sizing: border-box; }}
  body {{ margin:0; font-family: Inter, "Segoe UI", system-ui, -apple-system, Roboto, sans-serif; color:var(--ink);
         background:#F5F7FB; line-height:1.45; }}
  header {{ background: linear-gradient(110deg, #0F2A6B 0%, var(--blue) 55%, var(--purple) 100%); color:#fff; }}
  .wrap {{ max-width: 1180px; margin: 0 auto; padding: 0 20px; }}
  .head {{ display:flex; align-items:center; gap:22px; padding: 22px 0 18px; }}
  .head img {{ height:72px; background:#fff; border-radius:14px; padding:6px 10px; }}
  .head h1 {{ margin:0; font-size: 26px; font-weight: 700; letter-spacing:-.01em; }}
  .head p {{ margin:4px 0 0; opacity:.9; }}
  .bar-accent {{ height:5px; background: var(--yellow); }}
  nav {{ display:flex; flex-wrap:wrap; gap:6px 18px; padding: 10px 0 14px; font-size:14px; }}
  nav a {{ color:#fff; text-decoration:none; opacity:.85; border-bottom: 2px solid transparent; }}
  nav a:hover {{ opacity:1; border-color: var(--yellow); }}
  .summary {{ display:grid; grid-template-columns: repeat(3, 1fr); gap:14px; margin: 18px 0 4px; }}
  .summary div {{ background:#fff; border-radius:12px; padding:12px 16px; border:1px solid var(--grid); }}
  .summary b {{ display:block; font-size:22px; }}
  .summary span {{ color:var(--ink2); font-size:13px; }}
  main {{ display:grid; grid-template-columns: 1fr 1fr; gap: 18px; padding: 18px 0 30px; }}
  .card {{ background:#fff; border-radius:16px; padding: 22px 24px; border:1px solid var(--grid);
          box-shadow: 0 1px 2px rgba(17,24,39,.04); min-width:0; }}
  .card.hero, #ticket-regional, #top-comercios, #adopcion, #calidad {{ grid-column: 1 / -1; }}
  .hero {{ border-top: 5px solid var(--purple); }}
  .eyebrow {{ text-transform: uppercase; font-size: 12px; letter-spacing:.08em; color: var(--purple); font-weight:700; }}
  h2 {{ font-size: 20px; margin: 4px 0 8px; }}
  h3 {{ font-size: 15px; margin: 14px 0 6px; }}
  .note {{ color: var(--ink2); margin: 0 0 10px; font-size: 14.5px; }}
  .note.small {{ font-size: 12.5px; }}
  .hero-grid {{ display:grid; grid-template-columns: 1fr 1.25fr; gap: 28px; align-items:start; }}
  .hero-label {{ color:var(--ink2); font-size:14px; margin-top:8px; }}
  .hero-value {{ font-size: 52px; font-weight: 700; letter-spacing:-.02em; color: var(--ink); line-height:1.1; }}
  .hero-sub {{ color: var(--ink2); font-size: 14px; margin: 6px 0 14px; }}
  .tiles {{ display:grid; grid-template-columns: 1fr 1fr; gap:10px; }}
  .tile {{ border:1px solid var(--grid); border-left: 4px solid var(--yellow); border-radius:10px; padding:10px 12px; }}
  .tile-label {{ color: var(--ink2); font-size: 13px; }}
  .tile-value {{ font-size: 20px; font-weight: 650; }}
  .tile-value small {{ font-size: 13px; color: var(--ink2); font-weight: 500; }}
  .chart {{ width:100%; height:auto; display:block; overflow:visible; }}
  .chart .lbl {{ font-size: 13px; fill: var(--ink); }}
  .chart .val {{ font-size: 12.5px; fill: var(--ink); font-variant-numeric: tabular-nums; }}
  .chart .tick {{ font-size: 11.5px; fill: var(--ink2); font-variant-numeric: tabular-nums; }}
  .chart .mark {{ cursor: default; transition: opacity .12s; }}
  .chart:hover .mark {{ opacity: .55; }}
  .chart .mark:hover {{ opacity: 1; }}
  .legend {{ display:flex; gap:18px; font-size:13px; color:var(--ink); margin: 4px 0 2px; }}
  .legend i {{ display:inline-block; width:12px; height:12px; border-radius:3px; margin-right:6px; vertical-align:-1px; }}
  .toggle {{ display:inline-flex; border:1px solid var(--grid); border-radius:999px; padding:3px; margin: 4px 0 8px; }}
  .toggle button {{ border:0; background:transparent; padding:6px 14px; border-radius:999px; font: inherit; font-size:13px;
                   color: var(--ink2); cursor:pointer; }}
  .toggle button.on {{ background: var(--blue); color:#fff; }}
  .hidden {{ display:none; }}
  details {{ margin-top: 10px; }}
  summary {{ cursor:pointer; color: var(--blue); font-size: 13.5px; font-weight: 600; }}
  table {{ border-collapse: collapse; width: 100%; font-size: 13px; margin-top: 8px; }}
  th, td {{ text-align:left; padding: 6px 8px; border-bottom: 1px solid var(--grid); vertical-align: top; }}
  th {{ color: var(--ink2); font-weight: 600; }}
  td.num, th.num {{ text-align:right; font-variant-numeric: tabular-nums; white-space: nowrap; }}
  th.ctr {{ text-align:center; }}
  .heatmap td.heat {{ border: 2px solid #fff; border-radius: 4px; text-align:center; font-weight:600; }}
  .scroll {{ overflow-x:auto; }}
  code {{ background:#EEF2FF; padding: 1px 5px; border-radius: 4px; font-size: 90%; }}
  #tip {{ position: fixed; pointer-events:none; background: var(--ink); color:#fff; font-size: 12.5px; padding: 7px 10px;
         border-radius: 8px; max-width: 320px; opacity:0; transition: opacity .1s; z-index: 10; }}
  footer {{ color: var(--ink2); font-size: 12.5px; padding: 0 0 30px; }}
  @media (max-width: 860px) {{ main, .hero-grid, .summary {{ grid-template-columns: 1fr; }} .card {{ grid-column: 1 / -1; }} }}
  @media print {{ .toggle, nav, #tip {{ display:none; }} details {{ display:block; }} .card {{ break-inside: avoid; }} }}
</style>
</head>
<body>
<header>
  <div class="wrap">
    <div class="head">
      <img src="data:image/png;base64,{logo}" alt="Logo Masterplop">
      <div>
        <h1>Indicadores clave de tarjetas · Enero–Junio 2024</h1>
        <p>Volumen, ticket, comercios, adopción contactless y el costo de la campaña de cashback de mayo.</p>
      </div>
    </div>
    <nav aria-label="Secciones">
      <a href="#cashback">Cashback mayo</a><a href="#volumen">Volumen</a><a href="#ticket-trimestral">Ticket trimestral</a>
      <a href="#ticket-regional">Ticket regional</a><a href="#top-comercios">Top comercios</a><a href="#adopcion">Adopción contactless</a>
      <a href="#calidad">Calidad de datos</a>
    </nav>
  </div>
  <div class="bar-accent"></div>
</header>
<div class="wrap">
  <div class="summary">
    <div><b>{spend}</b><span>Gasto válido total (USD)</span></div>
    <div><b>{n}</b><span>Transacciones analizadas</span></div>
    <div><b>{cards}</b><span>Tarjetas</span></div>
  </div>
  <main>
{sections}
  </main>
  <footer>
    Definiciones y supuestos: README.md y docs/decisiones.md del repositorio. Montos en USD, solo compras válidas (monto &gt; 0).
    "País" = país de emisión de la tarjeta, salvo en el cashback (país del comercio, como pide la campaña).
    Generado automáticamente desde los marts dbt · datos al {data_cutoff}.
  </footer>
</div>
<div id="tip" role="tooltip"></div>
<script>
  // Tooltip: se muestra sobre cualquier marca con data-tip (barras, columnas, celdas del heatmap).
  const tip = document.getElementById('tip');
  document.addEventListener('mousemove', (e) => {{
    const t = e.target.closest('[data-tip]');
    if (!t) {{ tip.style.opacity = 0; return; }}
    tip.textContent = t.getAttribute('data-tip');
    const x = Math.min(e.clientX + 14, window.innerWidth - tip.offsetWidth - 8);
    tip.style.left = x + 'px'; tip.style.top = (e.clientY + 14) + 'px'; tip.style.opacity = 1;
  }});
  // Alternar base de país (emisión / comercio) sin recargar.
  document.querySelectorAll('.toggle button').forEach((b) => b.addEventListener('click', () => {{
    const g = b.dataset.group;
    document.querySelectorAll(`.toggle button[data-group="${{g}}"]`).forEach((x) => x.classList.toggle('on', x === b));
    document.querySelectorAll(`.panel[data-group="${{g}}"]`).forEach((p) => p.classList.toggle('hidden', p.id !== b.dataset.show));
  }}));
</script>
</body>
</html>
"""


if __name__ == "__main__":
    OUT.write_text(build(), encoding="utf-8")
    print(f"OK → {OUT.relative_to(ROOT)} ({OUT.stat().st_size / 1024:.0f} KB)")
