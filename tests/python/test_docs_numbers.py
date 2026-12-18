"""Los números escritos en el README deben coincidir con los marts.

Si cambian los datos o la lógica, este test obliga a actualizar la documentación: así el README no puede
quedar desactualizado en silencio.
"""
from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
README = (ROOT / "README.md").read_text(encoding="utf-8")


def es(x: float, dec: int = 2) -> str:
    """Formato es-CL: 178608.88 → '178.608,88'."""
    return f"{x:,.{dec}f}".replace(",", "§").replace(".", ",").replace("§", ".")


def test_cashback_numbers_in_readme(db):
    r = db.sql("select * from kpis.kpi_cashback_resumen").df().iloc[0]
    for text in (
        es(float(r.total_cost_usd)),
        es(float(r.total_cost_unrounded_usd)),
        es(int(r.cards_impacted), 0),
        es(int(r.cards_capped), 0),
        es(float(r.avg_cashback_per_impacted_card_usd)),
    ):
        assert text in README, f"README no contiene {text}"


def test_sensitivity_numbers_in_readme(db):
    s = db.sql("select * from kpis.kpi_cashback_sensibilidad order by scenario_order").df()
    assert es(float(s.loc[1, "diff_vs_correct_pct"]), 1).lstrip("-") in README      # 24,2
    assert es(float(s.loc[2, "total_cost_usd"])) in README                          # sin tope
    assert es(float(s.loc[2, "total_cost_usd"]) - float(s.loc[0, "total_cost_usd"]), 0) in README  # ahorro


def test_kpi_numbers_in_readme(db):
    tt = db.sql("select * from kpis.kpi_ticket_trimestral order by 1").df()
    for v in tt["avg_spend_per_card_usd"]:
        assert es(float(v)) in README
    vol = db.sql("select * from kpis.kpi_volumen_tarjetas").df()
    for v in vol["active_cards"]:
        assert es(int(v), 0) in README
    reg = db.sql("select * from kpis.kpi_ticket_regional where country_basis = 'card'").df()
    for v in reg["avg_ticket_usd"]:
        assert es(float(v)) in README
    top = db.sql("select * from kpis.kpi_top_comercios where spend_rank <= 3").df()
    for v in top["spend_share_pct"]:
        assert es(float(v)) in README
    ado = db.sql("select * from kpis.kpi_adopcion_contactless where country_basis = 'card' and adoption_rank <= 5").df()
    for v in ado["contactless_share_pct"]:
        assert es(float(v)) in README
