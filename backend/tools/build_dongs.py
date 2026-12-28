# -*- coding: utf-8 -*-
"""지역 고르기에서 "동 이름"으로 찾을 수 있게 data/dongs.json을 만듦(2026-12-28 사용자 테스트: "역삼"으로는 지역이 안 찾아졌음).

 - 자료: 이미 쓰고 있는 국토교통부 아파트 전월세 실거래가의 법정동 이름(umdNm). 시군구마다 최근 완결된 3개월을 한 번씩 부름(약 750번, 개발계정 하루 한도 안).
 - 전월세 거래가 없었던 읍·면은 빠질 수 있음 → 앱은 못 찾으면 시군구 이름이나 현재 위치를 쓰라고 안내함.
 - 행정동이 바뀌는 일은 드물어서 1년에 한 번쯤 다시 돌리면 충분: `cd backend && python tools/build_dongs.py`
"""

import json
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import geo  # noqa: E402
from sources import _kst, outing, rentmarket  # noqa: E402


def dongs_of(pair):
    sido, sgg = pair
    area, targets = outing._targets(sido, sgg)
    names, failed = set(), 0
    for t in targets:
        for ym in rentmarket._months(_kst.today())[1:]:  # 이번 달(덜 찬 달)은 빼고 지난 3개월
            try:
                for row in rentmarket._fetch("apt", area + t["code"], ym):
                    umd = row["umd"].split()
                    if umd:
                        names.add(umd[0])  # "○○읍 ○○리"는 읍 이름만
            except Exception:
                failed += 1
    return sido, sgg, sorted(names), failed


def main():
    pairs = [(s["code"], g["name"]) for s in geo.regions_tree() for g in s["sigungu"]]
    out, empty, failures = {}, [], 0
    with ThreadPoolExecutor(max_workers=4) as ex:
        for sido, sgg, names, failed in ex.map(dongs_of, pairs):
            failures += failed
            if names:
                out[f"{sido} {sgg}"] = names
            else:
                empty.append(f"{sido} {sgg}")
    (ROOT / "data" / "dongs.json").write_text(
        json.dumps({"source": "국토교통부 아파트 전월세 실거래가의 법정동 이름", "made": _kst.today().isoformat(), "dongs": out}, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(f"시군구 {len(out)}/{len(pairs)}, 동 {sum(map(len, out.values()))}개, 실패 {failures}, 빈 곳 {len(empty)}: {empty[:12]}")


if __name__ == "__main__":
    main()
