# -*- coding: utf-8 -*-
"""장보기 시세의 단위 환산 점검: python backend/test_market.py"""

from sources import market


def row(name, size, unit, price, vrty="", week=None):
    return {
        "item_nm": name, "unit_sz": size, "unit": unit, "vrty_nm": vrty, "se_cd": "01",
        "exmn_ymd": "20261224", "ctgry_nm": "채소류", "exmn_dd_prc": str(price), "ww1_bfr_prc": str(week or price),
    }


data = market._collect([
    row("오이", "10", "개", 30000, "가시계통"),
    row("오이", "10", "개", 21000, "다다기계통", week=17000),
    row("쌀", "10", "kg", 35000, "10kg"),
    row("쌀", "20", "kg", 64000, "20kg"),
    row("고등어", "1", "마리", 4700, "국산(냉장)"),
    row("고등어", "1", "손", 11700, "수입(염장)"),
    row("양파", "1", "kg", 2400),
    row("파", "1", "kg", 7000, "쪽파"),  # 대파가 없는 날은 있는 값으로
])

assert data["오이"]["unit"] == "개" and round(data["오이"]["now"]) == 2100 and round(data["오이"]["w1"]) == 1700
assert data["쌀"]["unit"] == "20kg" and round(data["쌀"]["now"]) == 64000  # 20kg 상품 값만
assert data["고등어"]["unit"] == "마리" and round(data["고등어"]["now"]) == 4700
assert data["양파"]["unit"] == "100g" and round(data["양파"]["now"]) == 240
assert data["파"]["unit"] == "100g" and data["파"]["variety"] is None
assert market._per_unit("고등어", "1", "손") == (0.5, "마리")

catalog = {r["name"]: r for r in market._catalog(data, 12, data["오이"]["day"])}
assert catalog["오이"]["sub"] == "1개당 · 다다기" and catalog["오이"]["price"] == 2100
assert catalog["양파"]["sub"] == "100g당" and catalog["쌀"]["sub"] == "20kg당"
print("ok")
