
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analytics.dart';
import '../api_client.dart';
import '../region.dart';
import '../theme.dart';
import 'components.dart';
import 'support_profile.dart';

/// 머니 탭 "정부 지원·혜택"(행정안전부 공공서비스 정보). 지역으로 거르고, 원하면 "내 조건"(나이·성별·소득·해당 특성)으로 더 좁힘.
/// 예시 데이터는 보여주지 않음 — 못 받았으면 못 받았다고 알림.
class GovSupportSection extends StatefulWidget {
  const GovSupportSection({super.key, required this.api});

  final ApiClient api;

  // 같은 조건의 요청은 ApiClient가 10분 동안 다시 보내지 않음 — 구역 전환·탭 이동 때 빈 화면 없이 바로 보임.
  static Future<Map<String, dynamic>> fetch(ApiClient api, Region region, String scope, SupportProfile prof, {String q = '', int offset = 0}) {
    final body = prof.isSet ? prof.toRequest() : null;
    return body == null && q.isEmpty
        ? api.support(sido: region.code, sgg: region.sgg, scope: scope, offset: offset)
        : api.supportSearch(sido: region.code, sgg: region.sgg, scope: scope, profile: body ?? const {}, q: q, offset: offset);
  }

  /// 머니 탭이 열릴 때 미리 받아 둠(혜택 구역을 눌렀을 때 바로 보이게).
  static Future<void> prefetch(ApiClient api) async {
    try {
      await fetch(api, RegionStore.instance.current, 'all', SupportProfile.instance);
    } catch (_) {}
  }

  @override
  State<GovSupportSection> createState() => _GovSupportSectionState();
}

class _GovSupportSectionState extends State<GovSupportSection> {
  String _scope = 'all'; // all | local | central
  // 2026-12-28: 3,000건이 넘는데 앞의 30건만 볼 수 있었음 → 찾기 + "더 보기"로 이어 받기
  static const _step = 20;
  final _search = TextEditingController();
  String _q = '';
  int _shown = kListLimit;
  final List<Map<String, dynamic>> _more = []; // 첫 응답 뒤에 이어 받은 것
  bool _loadingMore = false;
  int _generation = 0; // 조건이 바뀐 뒤 도착한 예전 "더 보기" 응답을 버림
  late Future<Map<String, dynamic>> _future = _load();

  Region get _region => RegionStore.instance.current;
  SupportProfile get _prof => SupportProfile.instance;

  Future<Map<String, dynamic>> _load() => GovSupportSection.fetch(widget.api, _region, _scope, _prof, q: _q);

  @override
  void initState() {
    super.initState();
    RegionStore.instance.addListener(_reload); // 지역을 바꾸면 그 지역 기준으로 다시 받음
    _prof.addListener(_reload); // "내 조건"을 바꾸면 그 조건으로 다시 받음
    // 저장된 "내 조건"은 main에서 먼저 읽어 둬서(SupportProfile.loadSync) 첫 요청부터 반영됨 — 따로 다시 받지 않음
  }

  @override
  void dispose() {
    RegionStore.instance.removeListener(_reload);
    _prof.removeListener(_reload);
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _generation++;
      _shown = kListLimit;
      _more.clear();
      _loadingMore = false;
      _future = _load();
    });
  }

  void _submit(String text) {
    final q = text.trim();
    if (q == _q) return;
    _q = q;
    if (q.isNotEmpty) Analytics.instance.track('life_open', 'support'); // 찾는 말은 통계에도 보내지 않음
    _reload();
  }

  Future<void> _showMore(int loaded, int total) async {
    final next = _shown + _step;
    if (next > loaded && loaded < total) {
      if (_loadingMore) return;
      final generation = _generation;
      setState(() => _loadingMore = true);
      try {
        final d = await GovSupportSection.fetch(widget.api, _region, _scope, _prof, q: _q, offset: loaded);
        if (!mounted || generation != _generation) return;
        _more.addAll((d['items'] as List).cast<Map<String, dynamic>>());
      } catch (_) {
        if (mounted && generation == _generation) setState(() => _loadingMore = false);
        return; // 버튼이 그대로라 다시 누르면 됨
      }
    }
    setState(() {
      _shown = next;
      _loadingMore = false;
    });
  }

  Widget _searchField() => TextField(
        controller: _search,
        textInputAction: TextInputAction.search,
        onSubmitted: _submit,
        style: const TextStyle(fontSize: 16),
        decoration: InputDecoration(
          hintText: '혜택 찾기 (예: 청년 월세, 출산)',
          hintStyle: const TextStyle(fontSize: 13, color: AppColors.inkSoft),
          prefixIcon: const Icon(Icons.search, size: 20, color: AppColors.inkSoft),
          suffixIcon: _q.isEmpty
              ? null
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _search.clear();
                    _submit('');
                  },
                  child: const Icon(Icons.close, size: 18, color: AppColors.inkSoft),
                ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.line)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.line)),
        ),
      );


  Widget _message(Widget child, {VoidCallback? onTap}) => ListSection(
        title: '정부 지원·혜택',
        children: [
          GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 56), child: Center(child: child)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        final d = snap.data;
        if (snap.hasError || (d != null && d['live'] != true)) {
          return _message(
            const Text('지원 정보를 불러오지 못했어요. 눌러서 다시 시도', style: TextStyle(fontSize: 13, color: AppColors.inkSoft)),
            onTap: _reload,
          );
        }
        if (d == null) {
          // 처음 받는 중: 빈 화면 대신 자리를 잡고 불러오는 중임을 보여줌
          return _message(
            const LoadingNote(label: '지원 정보를 불러오는 중이에요'),
          );
        }
        final items = [...(d['items'] as List).cast<Map<String, dynamic>>(), ..._more];
        final total = (d['total'] as num?)?.toInt() ?? items.length;
        final set = _prof.isSet;
        return ListSection(
          title: '정부 지원·혜택',
          info: const InfoIconButton(title: '안내', lines: ['받을 수 있는지는 대상·조건을 확인하고\n해당 기관에 문의해 주세요.']),
          action: GestureDetector(
            onTap: () => showSupportProfileSheet(context),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text.rich(
                const TextSpan(children: [
                  WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(Icons.tune, size: 15)),
                  TextSpan(text: ' 내 조건'),
                ]),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: set ? AppColors.ink : AppColors.inkSoft),
              ),
            ),
          ),
          children: [
            const SizedBox(height: 16),
            _searchField(),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (k, label) in const [('all', '전체'), ('local', '우리 지역'), ('central', '중앙부처')])
                  PillChip(
                    label: label,
                    selected: _scope == k,
                    onTap: () {
                      _scope = k;
                      _reload();
                    },
                  ),
              ],
            ),
            if (set) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(child: Text(_prof.summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
                  const SizedBox(width: 10),
                  Text('${d['total']}개', style: const TextStyle(fontSize: 13, color: AppColors.inkSoft)),
                  GestureDetector(
                    onTap: () => _prof.clear(),
                    behavior: HitTestBehavior.opaque,
                    child: const Padding(
                      padding: EdgeInsets.only(left: 14, top: 4, bottom: 4),
                      child: Text('지우기', style: TextStyle(fontSize: 13, color: AppColors.inkSoft, decoration: TextDecoration.underline)),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Container(height: 1, color: AppColors.hair),
            if (_q.isNotEmpty && items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('"$_q" $total건', style: const TextStyle(fontSize: 13, color: AppColors.inkSoft)),
              ),
            if (items.isEmpty)
              EmptyNote(_q.isEmpty ? '맞는 지원이 없어요. 조건을 조금 넓혀 보세요.' : '"$_q"에 맞는 지원이 없어요.\n더 짧은 낱말로 찾아보세요', vertical: 40),
            for (final it in items.take(_shown)) _line(context, it),
            if (_loadingMore)
              const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: LoadingNote(label: null)))
            else if (_shown < total)
              ShowMoreButton(count: total - _shown < _step ? total - _shown : _step, onTap: () => _showMore(items.length, total)),
          ],
        );
      },
    );
  }

  Widget _line(BuildContext context, Map<String, dynamic> it) {
    final summary = (it['summary'] as String?)?.isNotEmpty == true ? it['summary'] as String : (it['support'] as String? ?? '');
    return ListLine(
      name: it['name'] as String,
      sub: [if ((it['org'] as String).isNotEmpty) it['org'], if (summary.isNotEmpty) summary].join(' · '),
      value: it['dday'] == null ? null : (it['dday'] == 0 ? '오늘 마감' : '${it['dday']}일 남음'), // 신청기한이 한 달 안일 때만
      valueWeight: FontWeight.w700,
      onTap: () => showSupportSheet(context, it),
    );
  }
}

Future<void> showSupportSheet(BuildContext context, Map<String, dynamic> it) {
  Analytics.instance.track('life_open', 'support');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    showDragHandle: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
    builder: (_) => _SupportSheet(item: it),
  );
}

class _SupportSheet extends StatelessWidget {
  const _SupportSheet({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    Widget block(String title, String? body) {
      if (body == null || body.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTheme.subheading),
            const SizedBox(height: 8),
            Text(body, style: const TextStyle(fontSize: 16, height: 1.6)),
          ],
        ),
      );
    }

    final url = item['url'] as String?;
    return SheetFrame(
      title: item['name'] as String,
      sub: [item['org'], item['field']].where((e) => (e as String?)?.isNotEmpty ?? false).join(' · '),
      gapAfterHeader: 0,
      infoLines: const ['행정안전부 대한민국 공공서비스(혜택) 정보'],
      children: [
            block('지원 내용', item['support'] as String?),
            block('지원 대상', item['target'] as String?),
            block('신청 방법', item['method'] as String?),
            block('신청 기한', item['deadline'] as String?),
            block('문의', item['phone'] as String?),
            if (url != null && url.isNotEmpty) ...[
              const SizedBox(height: 28),
              ActionButton(label: '정부24에서 자세히 보기', onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
            ],
      ],
    );
  }
}
