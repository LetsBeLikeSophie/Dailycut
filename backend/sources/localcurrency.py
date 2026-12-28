# -*- coding: utf-8 -*-
"""혜택 탭 "지역화폐"(2026-10-31): 한국조폐공사 지역사랑상품권 가맹점 업종별 결제정보(공공데이터포털 15149767, 이용허락범위 제한 없음).

 - 엔드포인트: apis.data.go.kr/B190001/localGiftsKsciPaymentV1/paymentsV1 (신청서의 "요청 주소"에 오퍼레이션 이름이 따로 있음 — 베이스만 부르면 NO_OPENAPI_SERVICE_ERROR 12).
   파라미터는 odcloud식: page·perPage(≤1000)·returnType=JSON·`cond[usage_rgn_cd::EQ]`(사용처 시군구 5자리)·`cond[crtr_ym::EQ]`(기준연월).
   **응답의 totalCount는 전체 데이터(약 2,580만 행) 건수이고 필터가 걸린 건수는 matchCount** — 처음에 totalCount가 안 줄어서 필터가 안 먹는 줄 착각했음.
   한 지역·한 달이 읍면동×업종×성별×연령 행으로 수백~5천 행, 호출 한 번(1,000행)에 5~6초 → 1쪽으로 matchCount를 보고 나머지 쪽은 병렬로 받고, 결과는 하루 캐시.
 - 운영대행사 14곳(코나아이·간편결제진흥원·신한카드·조폐공사·KT·농협 …) 자료를 모은 것이라 지역 구분 없이 전국이 옴. 자료가 없는 지역(상품권이 없는 곳)은 `empty`.
 - 이번 달은 아직 덜 찬 달(10월 중 춘천 73억 vs 9월 117억) → **지난달 이전의 완결된 달**만 씀. 지난달 자료가 아직 없으면 한 달씩 더 거슬러 올라감.
 - 가맹점 기본정보(카드 15108279·모바일 15108285)는 활용신청·호출까지 확인했지만 안 씀: 모바일은 전부 2022-10-30 기준이고 폐업자가 절반 가까이, 카드는 2022~2026 섞여 있어 "쓸 수 있는 가게"로 보여 주기엔 낡음.
   결제정보(15108292)는 업종 구분이 없어 업종별 자료로 충분.
 - 연령대 코드: 01 ~19세, 02 20대, 03 30대, 04 40대, 05 50대, 06 60대 이상(포털 설명은 "01: ~19세 02: 20~29세 03: 30~39세 …"까지만 있고 06은 자료에서 가장 큰 코드라 60세 이상으로 읽음 — 확실하지 않음).
"""

from __future__ import annotations

import json
import os
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta

import config
import geo
import jobs
import store
from sources import _cache, _http, _kst, outing

URL = "https://apis.data.go.kr/B190001/localGiftsKsciPaymentV1/paymentsV1"
PAGE = 1000
MAX_PAGES = 12  # 한 지역·달 최대 약 5천 행 — 넉넉히 12쪽
LOOKBACK = 4  # 지난달부터 최대 4달을 거슬러 "자료가 있는 가장 최근 달"을 찾음
AGE_LABELS = {"01": "19세 이하", "02": "20대", "03": "30대", "04": "40대", "05": "50대", "06": "60대 이상"}


def available() -> bool:
    return bool(config.get_key(_http.KEY_ENV))


def _prev_months(today) -> list[str]:
    """['202609', '202608', …] — 지난달부터 거슬러(이번 달은 덜 찬 달이라 뺌)."""
    y, m = today.year, today.month
    out = []
    for _ in range(LOOKBACK):
        m -= 1
        if m == 0:
            y, m = y - 1, 12
        out.append(f"{y}{m:02d}")
    return out


_BLOCK_FOR = timedelta(minutes=30)
_blocked_at: datetime | None = None  # 마지막으로 "접근이 불가능한 페이지"를 받은 때
_warm_error: str | None = None  # 지난 미리 받기가 전부 실패했으면 그 이유 — /status에 보이게


def _blocked() -> bool:
    return _blocked_at is not None and datetime.now() - _blocked_at < _BLOCK_FOR


def _get(url: str, params: dict, timeout: int = 60):
    """2026-12-28: 조폐공사가 우리 서버에는 JSON 대신 "접근이 불가능한 페이지" HTML(200)을 돌려줬는데, 오류로 안 남고 계속 다시 불렀음 →
    HTML이 오면 차단으로 보고 30분 동안 부르지 않음(docs/data-sources.md 맨 아래)."""
    global _blocked_at
    if _blocked():
        raise RuntimeError("조폐공사 API 접근 차단")
    r = _http.get(url, params, timeout=timeout)
    if "text/html" in r.headers.get("content-type", ""):
        _blocked_at = datetime.now()
        raise RuntimeError("조폐공사 API 접근 차단")
    _blocked_at = None
    return r


def _page(rgn: str, ym: str, page: int) -> dict:
    return _get(
        URL,
        {"page": page, "perPage": PAGE, "returnType": "JSON", "cond[usage_rgn_cd::EQ]": rgn, "cond[crtr_ym::EQ]": ym},
        timeout=60,
    ).json()


def _month_rows(rgn: str, ym: str) -> list[dict]:
    first = _page(rgn, ym, 1)
    rows = list(first.get("data") or [])
    match = int(first.get("matchCount") or 0)
    pages = min((match + PAGE - 1) // PAGE, MAX_PAGES)
    if pages > 1:
        with ThreadPoolExecutor(max_workers=6) as ex:
            for part in ex.map(lambda p: _page(rgn, ym, p).get("data") or [], range(2, pages + 1)):
                rows.extend(part)
    return rows


def _months_rows(codes: list[str], months: list[str]) -> dict[str, list[dict]]:
    """여러 달·여러 구 코드를 한꺼번에(호출 하나가 5~6초라 순서대로 받으면 구가 4개인 수원시는 100초가 넘음)."""
    jobs = [(c, ym) for ym in months for c in codes]
    out: dict[str, list[dict]] = {ym: [] for ym in months}
    with ThreadPoolExecutor(max_workers=4) as ex:
        for (c, ym), rows in zip(jobs, ex.map(lambda j: _month_rows(*j), jobs)):
            out[ym].extend(rows)
    return out


def _totals(rows: list[dict]) -> dict:
    return {"amt": sum(int(r.get("stlm_amt") or 0) for r in rows), "nocs": sum(int(r.get("stlm_nocs") or 0) for r in rows)}


def _build(sido: str | None, sgg: str | None) -> dict:
    area, targets = outing._targets(sido, sgg)
    if not targets:
        raise RuntimeError("지역사랑상품권 지역 코드를 못 찾음")
    codes = [area + t["code"] for t in targets]
    months = _prev_months(_kst.today())
    # 지난달·그 전 달을 먼저 받고, 지난달이 비었으면 더 거슬러 올라감
    got: list[tuple[str, list[dict]]] = []
    for i in range(0, len(months), 2):
        part = _months_rows(codes, months[i:i + 2])
        got.extend((ym, part[ym]) for ym in months[i:i + 2] if part[ym])
        if got:
            break  # 자료가 있는 달을 찾았으면 거기서 멈춤(지난달·그 전 달 둘 다 받아 둔 상태)
    got = got[:2]
    if not got:
        return {"live": True, "empty": True, "asof": _kst.now().isoformat(timespec="minutes")}
    ym, rows = got[0]
    now = {"ym": ym, **_totals(rows)}
    prev = None
    pct = None
    if len(got) > 1:
        pym, prows = got[1]
        prev = {"ym": pym, **_totals(prows)}
        if prev["amt"] > 0:
            pct = round((now["amt"] / prev["amt"] - 1) * 100, 1)
            if abs(pct) > 100:  # 상품권을 막 시작한 곳 등은 배로 뛰어서 비교가 의미 없음
                pct = None

    ind: dict[str, list[int]] = {}  # 업종 → [금액, 건수]
    age: dict[str, int] = {}
    age_combo: dict[str, dict[tuple, list[int]]] = {}  # 나이대 → (읍면동코드, 읍면동, 업종코드, 업종) → [금액, 건수]
    dong: dict[str, int] = {}
    dong_code: dict[str, str] = {}
    for r in rows:
        amt = int(r.get("stlm_amt") or 0)
        if amt <= 0:
            continue
        nocs = int(r.get("stlm_nocs") or 0)
        name = (r.get("ksic_nm") or "").strip()
        code = r.get("par_ag")
        if name:
            v = ind.setdefault(name, [0, 0])
            v[0] += amt
            v[1] += nocs
        if code in AGE_LABELS:
            age[code] = age.get(code, 0) + amt
            emd_n = (r.get("emd_nm") or "").strip()
            ksic_c = str(r.get("ksic") or "")
            if name and emd_n and ksic_c:
                v = age_combo.setdefault(code, {}).setdefault((str(r.get("emd_cd") or ""), emd_n, ksic_c, name), [0, 0])
                v[0] += amt
                v[1] += nocs
        emd = (r.get("emd_nm") or "").strip()
        if emd:
            dong[emd] = dong.get(emd, 0) + amt
            dong_code.setdefault(emd, str(r.get("emd_cd") or ""))
    total = now["amt"] or 1
    industries = [
        {"name": n, "amt": v[0], "share": round(v[0] / total * 100, 1), "avg": round(v[0] / v[1]) if v[1] else None}
        for n, v in sorted(ind.items(), key=lambda x: -x[1][0])[:6]
    ]
    age_total = sum(age.values()) or 1
    ages = [{"code": c, "label": AGE_LABELS[c], "share": round(age.get(c, 0) / age_total * 100, 1)} for c in AGE_LABELS if age.get(c)]
    # 나이대별 "어느 동네의 어떤 업종에서 많이 쓰나" TOP 6(2026-11-01). 가게별 결제액은 자료에 없어서 가장 잘게 쪼갠 단위가 동네×업종 —
    # 앱에서 줄을 누르면 그 동네·업종의 실제 가맹점 목록(stores)으로 이어짐.
    by_age = {}
    for c, combos in age_combo.items():
        t = age.get(c) or 1
        by_age[c] = [
            {"dong": k[1], "emd": k[0], "ksic": k[2], "cat": k[3], "share": round(v[0] / t * 100, 1), "avg": round(v[0] / v[1]) if v[1] else None}
            for k, v in sorted(combos.items(), key=lambda x: -x[1][0])[:6]
        ]
    dongs = [{"name": n, "code": dong_code.get(n, ""), "share": round(a / total * 100, 1)} for n, a in sorted(dong.items(), key=lambda x: -x[1])[:5]] if len(dong) > 1 else []
    # 가게 찾기의 "동네" 고르기용 전체 목록(결제금액 많은 순, 최대 80곳)
    dong_all = [{"name": n, "code": dong_code.get(n, "")} for n, _ in sorted(dong.items(), key=lambda x: -x[1])[:80] if len(dong_code.get(n, "")) == 8]
    return {
        "live": True, "empty": False, "now": now, "prev": prev, "pct": pct,
        "industries": industries, "ages": ages, "by_age": by_age, "dongs": dongs, "dong_all": dong_all,
        "asof": _kst.now().isoformat(timespec="minutes"),
    }


_TTL = 1440
# 2026-11-08: 결제 자료는 달 단위(crtr_ym)라 며칠 묵은 값도 숫자가 같음 → 만료돼도 7일까지는 옛 값을 바로 주고 새 값은 뒤에서 받음.
# (예전엔 3시간뿐이라 하루 넘게 아무도 안 열면 다음 방문자가 공공 API 5~50초를 기다렸음 — 사용자 의견 "너무 걸린다")
_STALE_MIN = 7 * 1440
_inflight: set[str] = set()
_failed: dict[str, datetime] = {}
_lock = threading.Lock()


def _start(key: str, sido: str | None, sgg: str | None) -> None:
    """캐시가 없는 지역은 뒤에서 계산(큰 도시는 30~50초라 한 요청에 묶어 두면 앱이 먼저 포기함) — 앱이 몇 초마다 다시 물어봄."""
    with _lock:
        if key in _inflight:
            return
        _inflight.add(key)

    def work() -> None:
        try:
            _cache.cached("localcur", key, _TTL, lambda: _build(sido, sgg), shared=True)
            _failed.pop(key, None)
        except Exception:
            _failed[key] = datetime.now()
        finally:
            with _lock:
                _inflight.discard(key)

    threading.Thread(target=work, daemon=True).start()


def get(sido: str | None, sgg: str | None = None) -> dict:
    place = geo.place(sido, sgg)
    base = {"region": place["label"], "need_sgg": False, "source": "한국조폐공사 지역사랑상품권 가맹점 업종별 결제정보"}
    if not sgg:
        return {**base, "live": False, "need_sgg": True}
    if not available():
        return {**base, "live": False}
    key = f"lc5:{place['key']}"  # lc1 → lc2(나이대별 업종·평균 결제·읍면동 순위) → lc3(읍면동 코드, 가맹점 찾기의 동네 필터용) — 응답 모양이 바뀔 때마다 올림(2026-11-01)
    hit = store.load_cache(key, True)
    if hit and datetime.now() - datetime.fromisoformat(hit[1]) < timedelta(minutes=_TTL + _STALE_MIN):
        # 신선하거나 만료 직후(_STALE_MIN 안)면 바로 — 만료 직후는 cached()가 옛 값을 주고 새 값은 뒤에서 받음
        try:
            return {**base, **_cache.cached("localcur", key, _TTL, lambda: _build(sido, sgg), shared=True, stale_min=_STALE_MIN)}
        except Exception:
            return {**base, "live": False}
    if _blocked():
        return {**base, "live": False, "blocked": True}
    failed = _failed.get(key)
    if failed and datetime.now() - failed < timedelta(minutes=5):
        return {**base, "live": False}  # 방금 실패한 지역은 5분 동안 다시 시도하지 않음
    _start(key, sido, sgg)
    return {**base, "live": True, "pending": True}


# ───────── 미리 데워 두기(2026-11-08) ─────────
# 방문자가 없어도 서버가 뒤에서 ①이미 받아 둔 지역을 만료 전에 새로 받고 ②아직 한 번도 안 받은 지역을 조금씩 채움 →
# 앱은 거의 항상 저장된 값을 바로 받음(처음 보는 지역 한 곳에 공공 API를 5~50초 부르던 것이 사라짐).
# 호출 수: 한 지역에 대략 6~10번(2개월 × 1~5쪽). 시군구 약 230곳을 3일쯤에 한 바퀴 채우고 이후엔 12시간마다 새로 받아도 하루 수백 번이라 한도(개발계정 하루 1만 회)에 한참 못 미침.
_REFRESH_AFTER = timedelta(hours=12)  # 이보다 오래된 지역은 다시 받음(캐시 수명 24시간보다 짧게)
_SEED_PER_RUN = 25  # 한 번에 새로 채울 지역 수
_RETRY_FAILED = timedelta(hours=24)  # 실패한 지역(상품권 코드 없음 등)은 하루 뒤에 다시
_warm_lock = threading.Lock()


def _all_regions() -> list[tuple[str, str]]:
    return [(s["code"], g["name"]) for s in geo.regions_tree() for g in s["sigungu"]]


def _warm_run() -> None:
    global _warm_error
    done, errors = 0, []
    try:
        stamps = store.cache_stamps("lc5:")
        now = datetime.now()
        stale: list[tuple[str, str, str, str]] = []  # (저장 시각, 시도, 시군구, 키)
        missing: list[tuple[str, str, str]] = []
        for code, name in _all_regions():
            key = f"lc5:{geo.place(code, name)['key']}"
            at = stamps.get(key)
            failed = _failed.get(key)
            if failed and now - failed < _RETRY_FAILED:
                continue
            if at is None:
                missing.append((code, name, key))
            elif now - datetime.fromisoformat(at) > _REFRESH_AFTER:
                stale.append((at, code, name, key))
        stale.sort()
        todo = [(c, n, k) for _, c, n, k in stale] + missing[:_SEED_PER_RUN]
        for code, name, key in todo:
            if _blocked():
                break  # 차단된 동안 남은 지역을 계속 부르지 않음
            with _lock:
                if key in _inflight:  # 방문자가 지금 받는 중이면 건너뜀
                    continue
                _inflight.add(key)
            try:
                store.save_cache(key, _build(code, name))
                store.set_status("localcur", ok=True)
                _failed.pop(key, None)
                done += 1
            except Exception as e:
                errors.append(f"{type(e).__name__}: {e}")
                _failed[key] = datetime.now()
                store.set_status("localcur", ok=False, error=f"{type(e).__name__}: {e}")
            finally:
                with _lock:
                    _inflight.discard(key)
            time.sleep(1.5)  # 1코어급 서버와 공공 API에 숨 쉴 틈
        if done:
            _warm_error = None
        elif errors:
            _warm_error = errors[-1]
    finally:
        _warm_lock.release()


def _warm() -> dict:
    """스케줄러(한 줄로 차례대로 도는 스레드)를 오래 붙잡지 않게 따로 스레드를 띄우고 바로 돌아옴. 이미 도는 중이면 아무것도 안 함."""
    started = _warm_lock.acquire(blocking=False)
    if started:
        threading.Thread(target=_warm_run, daemon=True, name="localcur-warm").start()
    if _warm_error:
        raise RuntimeError(f"지난 미리 받기가 모두 실패: {_warm_error}")  # 성공으로만 기록돼 일주일 넘게 모르고 지났음(2026-12-28)
    return {"started": started}


jobs.register(jobs.Job(name="localcur_warm", run=_warm, env_keys=[_http.KEY_ENV], interval_min=360))


# ───────── 가맹점 찾기(2026-11-01) ─────────
# 한국조폐공사 가맹점 기본정보(모바일 15108285·카드 15108279)로 "내 동네에서 상품권 쓸 수 있는 가게". 처음엔 "낡았다"고 접었지만
# 맨 앞 몇 줄(2022년·폐업자)만 보고 한 판단이었음 — 춘천은 모바일 3.7만 건 중 2026년 기준이 3.1만, 계속사업자 2.5만(카드는 152건뿐).
# 필터가 서버에서 먹음: usage_rgn_cd(시군구)·emd_cd(읍면동)·ksic_cd(업종 3자리)·bzmn_stts(01 계속 / 03 폐업)·crtr_ymd(GTE)·frcs_nm(LIKE=포함). 호출 하나 2~3초.
# 정렬 옵션이 없어 순서는 서버 기준(무작위처럼 보임). 기준일이 지난 뒤 문을 닫았을 수 있어서 앱에서 "가기 전에 전화로" 안내.
MOBILE_URL = "https://apis.data.go.kr/B190001/mobileFranchisesV4/mobileV4"
CARD_URL = "https://apis.data.go.kr/B190001/cardFranchisesV4/cardV4"
CATS = {  # 앱 칩 → KSIC 3자리(한 칩에 한 코드: 코드마다 호출이 따로라 늘리면 느려짐)
    "food": "561", "cafe": "562", "mart": "471", "grocery": "472", "pharm": "477",
    "beauty": "961", "clinic": "862", "academy": "856", "stay": "551",
}
CAT_NAMES = {"561": "음식점", "562": "카페·주점", "471": "마트·편의점", "472": "식료품", "477": "약국·화장품", "961": "미용·세탁", "862": "병원·의원", "856": "학원", "551": "숙박"}
STORE_PER = 24
_STORE_TTL = timedelta(minutes=30)
_store_memo: dict[str, tuple[datetime, dict]] = {}


def _phone(raw) -> str | None:
    """'0331234567' → '033-123-4567'. 자리표시(0310000000 같은 뒤가 전부 0)는 없는 걸로."""
    d = "".join(c for c in str(raw or "") if c.isdigit())
    if len(d) < 9 or not d.startswith("0") or d[3:].strip("0") == "" or d[2:].strip("0") == "":
        return None
    if d.startswith("02"):
        return f"02-{d[2:-4]}-{d[-4:]}"
    return f"{d[:3]}-{d[3:-4]}-{d[-4:]}"


def _store_item(r: dict, kind: str) -> dict:
    addr = (r.get("frcs_addr") or "").strip()
    return {
        "name": (r.get("frcs_nm") or "").strip(), "addr": addr, "dong": (r.get("emd_nm") or "").strip(),
        "phone": _phone(r.get("frcs_rprs_telno")), "kind": kind,
        "cat": CAT_NAMES.get(str(r.get("ksic_cd") or ""), (r.get("ksic_cd_nm") or "").split(";")[0]),
        "asof": str(r.get("crtr_ymd") or ""),
        "lat": r.get("lat") if isinstance(r.get("lat"), (int, float)) else None,
        "lng": r.get("lot") if isinstance(r.get("lot"), (int, float)) else None,
    }


def stores(sido: str | None, sgg: str | None, q: str = "", cat: str = "", emd: str = "", page: int = 1) -> dict:
    if not sgg:
        return {"live": False, "need_sgg": True}
    if not available():
        return {"live": False}
    q = (q or "").strip()[:20]
    # 업종은 쉼표로 여러 개(칩 키 또는 3자리 업종 코드 — 숫자는 내 또래 줄에서 넘어옴). 없으면 전체
    ksics = []
    for c in (cat or "").split(",")[:6]:
        k = CATS.get(c.strip()) or (c.strip() if c.strip().isdigit() and len(c.strip()) == 3 else None)
        if k and k not in ksics:
            ksics.append(k)
    emd = emd if emd.isdigit() and len(emd) == 8 else ""
    page = max(1, min(page, 50))
    place = geo.place(sido, sgg)
    mkey = f"{place['key']}|{q}|{','.join(sorted(ksics))}|{emd}|{page}"
    hit = _store_memo.get(mkey)
    if hit and datetime.now() - hit[0] < _STORE_TTL:
        return hit[1]
    area, targets = outing._targets(sido, sgg)
    if not targets:
        return {"live": False}
    codes = [area + t["code"] for t in targets][:6]
    cutoff = (_kst.today() - timedelta(days=548)).strftime("%Y%m%d")  # 1년 반보다 오래 갱신 안 된 가게는 뺌
    jobs = [(url, kind, code, k) for url, kind in ((MOBILE_URL, "모바일"), (CARD_URL, "카드")) for code in codes for k in (ksics or [None])]
    per = max(4, -(-STORE_PER // len(jobs)))

    def call(job):
        url, kind, code, ksic = job
        params = {"page": page, "perPage": per, "returnType": "JSON",
                  "cond[usage_rgn_cd::EQ]": code, "cond[bzmn_stts::EQ]": "01", "cond[crtr_ymd::GTE]": cutoff}
        if ksic:
            params["cond[ksic_cd::EQ]"] = ksic
        if emd:
            params["cond[emd_cd::EQ]"] = emd
        if q:
            params["cond[frcs_nm::LIKE]"] = q
        d = _get(url, params).json()
        return kind, int(d.get("matchCount") or 0), d.get("data") or []

    items: list[dict] = []
    total = 0
    more = False
    ok = 0
    with ThreadPoolExecutor(max_workers=8) as ex:
        for res in ex.map(lambda j: _safe(call, j), jobs):
            if res is None:
                continue
            ok += 1
            kind, match, rows = res
            total += match
            more = more or match > page * per
            items.extend(_store_item(r, kind) for r in rows)
    if not ok:
        return {"live": False, "blocked": _blocked()}
    seen: set[tuple[str, str]] = set()
    out = []
    for it in sorted(items, key=lambda x: x["name"]):  # 모바일·카드에 같이 올라온 가게는 한 번만
        k = (it["name"], it["addr"])
        if it["name"] and k not in seen:
            seen.add(k)
            out.append(it)
    result = {"live": True, "total": total, "items": out, "page": page, "has_more": more}
    if len(_store_memo) > 300:
        _store_memo.clear()
    _store_memo[mkey] = (datetime.now(), result)
    return result


def _safe(fn, arg):
    try:
        return fn(arg)
    except Exception:
        return None


# ───────── 종이(지류) 상품권 판매처·재고(2026-11-01) ─────────
# 한국조폐공사 지류 판매지점정보(15125218, `paperSale/v2/saleV2`)·지점별 재고정보(15125382, `paperStock/v2/stockV2`) — 활용신청 승인 2026-11-01(만료 2028-11-01).
# 오퍼레이션 이름이 베이스 뒤에 또 붙어야 함(마이페이지 "상세기능"의 /saleV2·/stockV2). 재고 수량(gt_type_stc_qty)은 **0/1 표시**(있음/없음)이고 권종은 5천·1만·5만원.
# 자료가 있는 지역은 일부뿐(춘천 92곳·군산 78곳·강릉 4곳, 서울·부산·수원·광주·대전·제주·청주는 0건 — 운영대행사가 지류를 올리지 않음). 있는 곳은 재고 기준일이 최근(2026-10).
# 모바일·카드 상품권의 예산 소진은 이걸로도 알 수 없음.
SALE_URL = "https://apis.data.go.kr/B190001/paperSale/v2/saleV2"
STOCK_URL = "https://apis.data.go.kr/B190001/paperStock/v2/stockV2"
_paper_memo: dict[str, tuple[datetime, dict]] = {}


def paper(sido: str | None, sgg: str | None) -> dict:
    if not sgg:
        return {"live": False, "need_sgg": True}
    if not available():
        return {"live": False}
    place = geo.place(sido, sgg)
    hit = _paper_memo.get(place["key"])
    if hit and datetime.now() - hit[0] < timedelta(minutes=20):
        return hit[1]
    area, targets = outing._targets(sido, sgg)
    if not targets:
        return {"live": False}
    codes = [area + t["code"] for t in targets][:6]

    def fetch(job):
        url, code = job
        params = {"page": 1, "perPage": 1000, "returnType": "JSON", "cond[usage_rgn_cd::EQ]": code}
        if url == SALE_URL:
            params["cond[ntsl_yn::EQ]"] = "Y"
        return url, (_get(url, params).json().get("data") or [])

    sale: list[dict] = []
    stock: dict[str, dict[int, bool]] = {}
    stock_day = ""
    ok = 0
    jobs = [(u, c) for c in codes for u in (SALE_URL, STOCK_URL)]
    with ThreadPoolExecutor(max_workers=6) as ex:
        for res in ex.map(lambda j: _safe(fetch, j), jobs):
            if res is None:
                continue
            ok += 1
            url, rows = res
            if url == SALE_URL:
                sale.extend(rows)
            else:
                for r in rows:
                    try:
                        denom = int(r.get("gt_type_dnmn") or 0)
                        have = int(r.get("gt_type_stc_qty") or 0) > 0
                    except ValueError:
                        continue
                    if denom:
                        stock.setdefault(str(r.get("brnch_id") or ""), {})[denom] = have
                    stock_day = max(stock_day, str(r.get("crtr_ymd") or ""))
    if not ok:
        return {"live": False}
    items = []
    seen = set()
    for r in sale:
        bid = str(r.get("brnch_id") or "")
        name = (r.get("brnch_nm") or "").strip().replace("<출>", "").strip()
        if not name or (bid, r.get("gt_nm")) in seen:
            continue
        seen.add((bid, r.get("gt_nm")))
        st = stock.get(bid)
        items.append({
            "name": name, "addr": ((r.get("brnch_addr") or "").strip() + " " + (r.get("brnch_daddr") or "").strip()).strip(),
            "phone": _phone(r.get("brnch_rprs_telno")), "gt": (r.get("gt_nm") or "").strip(), "dong": (r.get("emd_nm") or "").strip(),
            "lat": r.get("lat") if isinstance(r.get("lat"), (int, float)) else None, "lng": r.get("lot") if isinstance(r.get("lot"), (int, float)) else None,
            "stock": [{"denom": d, "have": h} for d, h in sorted(st.items())] if st else None,
        })
    # 재고 있는 곳 → 재고 정보 없는 곳 → 재고 없는 곳 순, 같으면 이름순
    def rank(it):
        st = it["stock"]
        return (0 if st and any(x["have"] for x in st) else (1 if st is None else 2), it["name"])
    items.sort(key=rank)
    result = {
        "live": True, "empty": not items, "items": items[:200], "total": len(items),
        "with_stock": sum(1 for it in items if it["stock"] and any(x["have"] for x in it["stock"])),
        "asof": stock_day,
    }
    if len(_paper_memo) > 200:
        _paper_memo.clear()
    _paper_memo[place["key"]] = (datetime.now(), result)
    return result


# ───────── 상품권 사는 법(2026-11-01) ─────────
# 발행 일정·할인율·한도·신청 앱은 지자체가 각자 공지해서 공공데이터가 없음 → 공식 페이지를 직접 열어 확인한 값만
# data/localcurrency_guide.json에 손으로 모아 두고, 항목마다 출처 URL과 확인일(checked)을 붙여 내려줌.
# 확인일이 오래된 항목은 앱이 "오래됨"으로 표시하고 tools/check_guide_age.py가 다시 확인할 목록을 뽑아 줌.
GUIDE_FILE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data", "localcurrency_guide.json")
_guide_cache: tuple[float, dict] | None = None
PER_SGG = {"43", "44", "46", "47", "48", "51", "52"}  # 충북·충남·전남·경북·경남·강원·전북


def _guide_data() -> dict:
    global _guide_cache
    try:
        mtime = os.path.getmtime(GUIDE_FILE)
    except OSError:
        return {}
    if _guide_cache is None or _guide_cache[0] != mtime:
        with open(GUIDE_FILE, encoding="utf-8") as f:
            _guide_cache = (mtime, json.load(f))
    return _guide_cache[1]


def _guide_sgg(table: dict, sgg: str | None) -> dict | None:
    if not sgg or not table:
        return None
    if sgg in table:
        return table[sgg]
    for k, v in table.items():  # "수원시 영통구"처럼 구가 붙은 이름은 앞의 시로 찾음
        if sgg.startswith(k):
            return v
    return None


def guide(sido: str | None, sgg: str | None = None) -> dict:
    """그 지역 상품권 안내. 시군구 항목이 있으면 시도 항목 위에 덮어씀. 없으면 {found: False}."""
    if sido == "46" and sgg in ("광산구", "남구", "동구", "북구", "서구"):
        sido = "29"  # 행정구역 개편으로 광주 5개 구가 전남 코드 아래 들어 있음 → 광주상생카드 안내를 씀
    entry = (_guide_data().get("regions") or {}).get(sido or "")
    if not entry:
        return {"found": False}
    sub = _guide_sgg(entry.get("sigungu") or {}, sgg)
    if sido in PER_SGG:  # 시군이 각자 운영하는 도: 시군 자료가 있을 때만(도 단위 자료를 다른 시군에 끌어다 쓰지 않음)
        return {**sub, "scope": "sgg", "found": True} if sub else {"found": False}
    merged = {k: v for k, v in entry.items() if k != "sigungu"}
    if sub:
        merged.update(sub)
        if sido == "41":  # 경기: 31개 시군 공통 앱(경기지역화폐) 줄 + 그 시만의 판매처 줄
            seen, chans = set(), []
            for c in (entry.get("channels") or []) + (sub.get("channels") or []):
                if (c.get("name"), c.get("url")) not in seen:
                    seen.add((c.get("name"), c.get("url"))); chans.append(c)
            merged["channels"] = chans
        merged["scope"] = "sgg"
    else:
        merged["scope"] = "sido"
        if entry.get("sigungu") and not merged.get("name"):
            return {"found": False}  # 시군마다 다른 도인데 이 시군 자료가 없음 → 도 전체 안내를 시군 것처럼 보이지 않게
    if not (merged.get("name") or merged.get("channels") or merged.get("official")):
        return {"found": False}
    merged["found"] = True
    return merged
