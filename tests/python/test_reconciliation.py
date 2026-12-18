"""Reconciliación independiente: cada indicador se recalcula en pandas desde el CSV crudo, sin seeds
ni SQL, y se compara contra las tablas que produce dbt. Si ambas implementaciones coinciden, el
resultado no depende de un error de una sola implementación.
"""
from __future__ import annotations

from decimal import ROUND_HALF_UP, Decimal

import pandas as pd
import pytest

from conftest import SOUTH_AMERICA

TOL = 0.01  # tolerancia de 1 centavo (los marts redondean a 2 decimales)


def _q(db, sql: str) -> pd.DataFrame:
    return db.sql(sql).df()


def test_row_and_amount_conservation(raw, db):
    fct = _q(db, "select count(*) n, sum(amount_usd)::double s from core.fct_transactions").iloc[0]
    assert fct.n == len(raw) == 2_400_000
    assert fct.s == pytest.approx(raw["amt"].sum(), abs=TOL)


def test_kpi1_volumen(raw, db):
    v = raw[raw.valid]
    expected = v.groupby(["ptype", "quarter"])["card_id"].nunique()
    got = _q(db, "select * from kpis.kpi_volumen_tarjetas")
    got["ptype"] = got["product_type"].map({"Crédito": "credit", "Débito": "debit"})
    got = got.set_index(["ptype", "purchase_year_quarter"])["active_cards"]
    assert len(got) == len(expected) == 4
    for key, value in expected.items():
        assert got[key] == value, key


def test_kpi2_ticket_trimestral(raw, db):
    c = raw[raw.valid & (raw.ptype == "credit")]
    g = c.groupby("quarter").agg(spend=("amt", "sum"), cards=("card_id", "nunique"))
    got = _q(db, "select * from kpis.kpi_ticket_trimestral").set_index("purchase_year_quarter")
    for q, row in g.iterrows():
        assert got.loc[q, "active_credit_cards"] == row.cards
        assert float(got.loc[q, "avg_spend_per_card_usd"]) == pytest.approx(row.spend / row.cards, abs=TOL)


@pytest.mark.parametrize("basis,col", [("card", "cc"), ("merchant", "cm")])
def test_kpi3_ticket_regional(raw, db, basis, col):
    c = raw[raw.valid & (raw.ptype == "credit") & raw[col].isin(SOUTH_AMERICA)]
    expected = c.groupby("product_name")["amt"].mean()
    got = _q(db, f"select * from kpis.kpi_ticket_regional where country_basis = '{basis}'").set_index("product_name")
    assert set(got.index) == set(expected.index)
    for p, avg in expected.items():
        assert float(got.loc[p, "avg_ticket_usd"]) == pytest.approx(avg, abs=TOL), p


def test_kpi4_top_comercios(raw, db):
    v = raw[raw.valid]
    share = v.groupby(v["mcg_id"].astype(int))["amt"].sum() / v["amt"].sum() * 100
    top10 = share.sort_values(ascending=False).head(10)
    got = _q(db, "select * from kpis.kpi_top_comercios where is_top_10 order by spend_rank")
    assert list(got["mcg_id"]) == list(top10.index)
    for mcg, pct in top10.items():
        assert float(got.set_index("mcg_id").loc[mcg, "spend_share_pct"]) == pytest.approx(pct, abs=TOL)
    # El MCG 35 no catalogado está en el denominador y fuera del Top 10.
    assert 35 not in set(got["mcg_id"])


@pytest.mark.parametrize("basis,col", [("card", "cc"), ("merchant", "cm")])
def test_kpi5_adopcion_contactless(raw, db, basis, col):
    v = raw[raw.valid]
    g = v.groupby(col).apply(lambda d: d.loc[d.contactless, "amt"].sum() / d["amt"].sum() * 100, include_groups=False)
    got = _q(db, f"select * from kpis.kpi_adopcion_contactless where country_basis = '{basis}' order by adoption_rank")
    assert len(got) == len(g) == 17
    # Mismo orden (ranking) y mismos porcentajes.
    assert got["contactless_share_pct"].is_monotonic_decreasing
    got_pct = sorted(got["contactless_share_pct"].astype(float), reverse=True)
    exp_pct = sorted(g.round(2), reverse=True)
    assert got_pct == pytest.approx(exp_pct, abs=TOL)


def test_cashback(raw, db):
    seg = raw[(raw.ptype == "credit") & (raw.cc == "chile") & (raw.date.dt.year == 2024) & (raw.date.dt.month == 5)]
    elig = seg[seg.valid & (seg.cm != "chile")]
    # Aritmética Decimal exacta (como en SQL), sin errores de punto flotante.
    spend = elig.groupby("card_id")["amt"].apply(lambda s: sum(Decimal(str(x)) for x in s))
    per_card = spend.map(lambda x: min(x * Decimal("0.07"), Decimal("50")))
    got = _q(db, "select * from kpis.kpi_cashback_resumen").iloc[0]
    assert got.cards_impacted == (per_card > 0).sum() == 4029
    assert got.cards_capped == (per_card >= 50).sum()
    assert Decimal(str(got.total_cost_unrounded_usd)) == sum(per_card)
    # Monto pagado = suma de premios redondeados a centavos, mitad hacia arriba (exacto, sin tolerancia).
    paid = sum(x.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP) for x in per_card)
    assert Decimal(str(got.total_cost_usd)) == paid == Decimal("178608.88")
