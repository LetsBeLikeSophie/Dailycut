# 지역사랑상품권 API 접근 차단 문의 (2026-12-28 작성, 보내는 건 직접)

보낼 곳: https://www.data.go.kr/data/15149767/openapi.do 의 "오류신고 및 문의", 또는 한국조폐공사 지역화폐운영부 042-870-1480.

---

제목: 지역사랑상품권 OpenAPI 호출 시 "접근이 불가능한 페이지" 응답 (특정 서버 IP)

안녕하세요. 공공데이터포털에서 활용신청(자동승인)한 한국조폐공사 지역사랑상품권 OpenAPI를 앱 서비스에서 사용하고 있습니다.

서버에서 호출하면 JSON 대신 "접근이 불가능한 페이지입니다. 보안 정책 또는 접근 권한 제한으로 인해…" HTML(HTTP 200, text/html)이 돌아옵니다.

- 해당 API (B190001): localGiftsKsciPaymentV1/paymentsV1, mobileFranchisesV4/mobileV4, cardFranchisesV4/cardV4, paperSale/v2/saleV2, paperStock/v2/stockV2
- 호출 서버 IP: 168.110.25.49 (일본 도쿄 리전)
- 새 결제정보 API(localGiftsPaymentV3/paymentsV3)도 서버에서는 같은 화면이 나옵니다.
- 확인 시각: 2026-12-28 17시 무렵 (한국 시간)
- 같은 인증키로 국내의 다른 PC에서 호출하면 정상(JSON) 응답입니다.
- 인증키 없이 서버에서 호출하면 정상적인 인증 오류(SERVICE_KEY_IS_NULL)가 돌아옵니다.

확인 부탁드립니다.
1. 이 서버 IP가 차단된 것인지, 차단 사유가 무엇인지(호출 빈도, 해외 IP 등)
2. 해제할 수 있는지, 지켜야 할 호출 기준이 있는지

감사합니다.
