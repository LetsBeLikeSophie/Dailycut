import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_client.dart';
import '../analytics.dart';
import '../local_prefs.dart';
import '../theme.dart';
import 'components.dart';
import 'swipe.dart';
import 'zoom_image.dart';

String _md(String iso) {
  final d = DateTime.parse(iso);
  return '${d.month}.${d.day}';
}

String periodText(Map<String, dynamic> e) {
  final s = e['start'] as String, en = e['end'] as String;
  if (s == en) return _md(s);
  // 해를 넘기는 행사는 연도까지(2022년부터 하는 공연이 "3.5~12.31"로 보였음, 2026-12-28)
  final a = DateTime.parse(s).year, b = DateTime.parse(en).year;
  return a == b ? '${_md(s)}~${_md(en)}' : '$a.${_md(s)}~$b.${_md(en)}';
}

/// 한 달 안에 끝나는 행사인지. 달력 점과 날짜 목록 순서에 씀 — 몇 달·몇 년씩 하는 공연까지 점을 찍으면 모든 날짜에 네 색이 다 찍혔음(2026-12-28).
bool isShortEvent(Map<String, dynamic> e) => DateTime.parse(e['end'] as String).difference(DateTime.parse(e['start'] as String)).inDays <= 31;

/// 행사 종류(서버 kind: 축제 / 전시 / 연극 / 뮤지컬·오페라 / 음악·콘서트 / 교육·체험 …)를 4묶음으로.
/// 알약·아이콘·달력 점의 색이 이 묶음을 따라가서, 한눈에 종류를 구분함.
String kindGroup(String kind) {
  if (kind.contains('축제')) return '축제';
  if (kind.contains('전시') || kind.contains('미술')) return '전시';
  if (kind.contains('연극') || kind.contains('뮤지컬') || kind.contains('오페라') || kind.contains('무용') || kind.contains('음악') || kind.contains('콘서트') || kind.contains('공연') || kind.contains('국악')) return '공연';
  if (kind.contains('교육') || kind.contains('체험')) return '체험';
  return '기타';
}

({IconData icon, Color color}) kindStyle(String kind) => switch (kindGroup(kind)) {
      '축제' => (icon: Icons.celebration_outlined, color: const Color(0xFFC4472B)),
      '전시' => (icon: Icons.palette_outlined, color: const Color(0xFF2F6FB0)),
      '공연' => (icon: Icons.theater_comedy_outlined, color: const Color(0xFF7B4FA3)),
      '체험' => (icon: Icons.extension_outlined, color: const Color(0xFF2E8B57)),
      _ => (icon: Icons.event_outlined, color: AppColors.inkSoft),
    };

/// 행사 목록 한 줄(달력 아래 목록·목록 구간 공통). 누르면 상세.
Widget eventLine(BuildContext context, ApiClient api, Map<String, dynamic> e) {
  final bits = [e['kind'], if ((e['place'] as String?)?.isNotEmpty ?? false) e['place'], periodText(e)];
  final st = kindStyle(e['kind'] as String);
  return ListLine(
    leading: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(color: st.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
      child: Icon(st.icon, size: 19, color: st.color),
    ),
    name: e['title'] as String,
    badge: e['local'] == true ? '우리 동네' : null,
    sub: bits.join(' · '),
    onTap: () => showEventSheet(context, api, e),
  );
}

/// 이번 달·다음 달 행사 달력. 날짜마다 점(그날 열리는 행사 수, 최대 3개, 선택한 시군구 행사가 있으면 진하게)을
/// 찍고, 날짜를 누르면 그날 행사가 아래에 나와요. 처음엔 오늘이 선택돼 있어요.
class CultureCalendar extends StatefulWidget {
  const CultureCalendar({
    super.key,
    required this.api,
    required this.events,
  });

  final ApiClient api;
  final List<Map<String, dynamic>> events; // 이미 범위(우리 동네 / 시도 전체)로 걸러진 행사

  @override
  State<CultureCalendar> createState() => _CultureCalendarState();
}

class _CultureCalendarState extends State<CultureCalendar> {
  static const _limit = kListLimit;
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _selected = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  bool _showAll = false;
  // 마지막으로 고른 종류(축제·전시 등)를 기억해서 다음에도 그 종류로 첫 프레임부터 열어 줌
  late String _kind = () {
    final v = LocalPrefs.stringSync('culture_kind');
    return v != null && _kinds.contains(v) ? v : '전체';
  }();

  String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  List<Map<String, dynamic>> _on(DateTime d) {
    final k = _iso(d);
    final on = _filtered.where((e) => (e['start'] as String).compareTo(k) <= 0 && (e['end'] as String).compareTo(k) >= 0).toList();
    // 한 달 안에 끝나는 행사를 먼저(오래 하는 공연은 언제든 볼 수 있어서 뒤로). 각 묶음 안의 순서는 서버가 준 그대로
    return [...on.where(isShortEvent), ...on.where((e) => !isShortEvent(e))];
  }

  List<Map<String, dynamic>> get _filtered =>
      _kind == '전체' ? widget.events : widget.events.where((e) => kindGroup(e['kind'] as String) == _kind).toList();

  /// 지금 범위에 실제로 있는 묶음만 칩으로(순서 고정)
  List<String> get _kinds {
    final present = {for (final e in widget.events) kindGroup(e['kind'] as String)};
    return ['전체', for (final k in const ['축제', '전시', '공연', '체험', '기타']) if (present.contains(k)) k];
  }

  void _goNext() {
    if (_hasNext) _showMonth(DateTime(_month.year, _month.month + 1));
  }

  void _goPrev() {
    final now = DateTime.now();
    final isThisMonth = _month.year == now.year && _month.month == now.month;
    if (!isThisMonth) _showMonth(DateTime(_month.year, _month.month - 1)); // 지난 달은 끝난 행사라 데이터가 없어 이번 달까지만
  }

  /// 2026-12-28: 달만 바꾸고 고른 날짜를 그대로 둬서 1월 달력 아래에 12월 목록이 남았음 → 이번 달이면 오늘, 아니면 1일을 고름
  void _showMonth(DateTime m) {
    final now = DateTime.now();
    setState(() {
      _month = m;
      _selected = m.year == now.year && m.month == now.month ? DateTime(now.year, now.month, now.day) : m;
      _showAll = false;
    });
  }

  /// 이 달에 걸치는(지금 칩 기준) 행사 수
  int get _monthCount {
    final a = _iso(DateTime(_month.year, _month.month));
    final b = _iso(DateTime(_month.year, _month.month + 1, 0));
    return _filtered.where((e) => (e['start'] as String).compareTo(b) <= 0 && (e['end'] as String).compareTo(a) >= 0).length;
  }

  bool get _hasNext {
    final next = DateTime(_month.year, _month.month + 1);
    final k = _iso(next);
    return _filtered.any((e) => (e['end'] as String).compareTo(k) >= 0);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(_month.year, _month.month);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = first.weekday % 7; // 일요일 시작
    final rows = ((lead + days) / 7).ceil();
    final isThisMonth = _month.year == today.year && _month.month == today.month;
    final dayEvents = _on(_selected);
    final shown = _showAll ? dayEvents : dayEvents.take(_limit).toList();

    return ListSection(
      title: '행사 달력',
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final k in _kinds)
                PillChip(
                  label: k,
                  dotColor: k == '전체' ? null : kindStyle(k).color,
                  selected: _kind == k,
                  onTap: () => setState(() {
                    _kind = k;
                    LocalPrefs.setString('culture_kind', k);
                    Analytics.instance.track('culture_kind', k);
                    _showAll = false;
                  }),
                ),
            ],
          ),
        ),
        // 달력 위에서 옆으로 밀면 달이 넘어감(가장 안쪽이 이기므로 탭·구분 이동은 일어나지 않음). 이번 달 이전·마지막 달 이후는 그대로
        SwipeDetector(
          onSwipe: (step) => step > 0 ? _goNext() : _goPrev(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                _NavButton(label: '‹', enabled: !isThisMonth, onTap: _goPrev),
                Expanded(
                  child: Center(
                    child: Text('${_month.year}년 ${_month.month}월', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                _NavButton(label: '›', enabled: _hasNext, onTap: _goNext),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final w in const ['일', '월', '화', '수', '목', '금', '토'])
                Expanded(
                  child: Center(
                    child: Text(w, style: TextStyle(fontSize: 11, color: w == '일' ? AppColors.up : AppColors.inkSoft)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (var r = 0; r < rows; r++)
            Row(
              children: [
                for (var c = 0; c < 7; c++) Expanded(child: _cell(r * 7 + c - lead + 1, days, today)),
              ],
            ),
            ],
          ),
        ),
        if (_monthCount < 5)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('이 달은 아직 등록된 행사가 적어요', style: TextStyle(fontSize: 11, color: AppColors.inkSoft)),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            const Text('점 = 한 달 안에 끝나는 행사', style: TextStyle(fontSize: 11, color: AppColors.inkSoft)),
            for (final k in _kinds.where((k) => k != '전체'))
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: kindStyle(k).color)),
                  const SizedBox(width: 4),
                  Text(k, style: const TextStyle(fontSize: 11, color: AppColors.inkSoft)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),
        Container(height: 1, color: AppColors.ink),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            '${_selected.month}월 ${_selected.day}일 · 행사 ${dayEvents.length}개',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        if (dayEvents.isEmpty)
          const EmptyNote('이 날 열리는 행사가 없어요.', vertical: 24),
        for (final e in shown) eventLine(context, widget.api, e),
        if (!_showAll && dayEvents.length > _limit)
          ShowMoreButton(count: dayEvents.length - _limit, onTap: () => setState(() => _showAll = true)),
      ],
    );
  }

  Widget _cell(int day, int days, DateTime today) {
    // 큰 글자에서 날짜가 동그라미 밖으로 삐져나가지 않게 칸도 같이 키움(폭은 7칸이라 42까지만)
    final height = textScaled(context, 52).clamp(52.0, 68.0);
    final circle = textScaled(context, 30).clamp(30.0, 42.0);
    if (day < 1 || day > days) return SizedBox(height: height);
    final d = DateTime(_month.year, _month.month, day);
    final evs = _on(d);
    final selected = d == _selected;
    final isToday = d == today;
    // 점 = 그날 열리는 행사 중 한 달 안에 끝나는 것의 종류별 색(축제·전시·공연·체험) — 개수가 아니라 "무슨 종류가 있는지"를 보여줌
    final groups = [for (final g in const ['축제', '전시', '공연', '체험', '기타']) if (evs.any((e) => isShortEvent(e) && kindGroup(e['kind'] as String) == g)) g];
    final dots = groups.length.clamp(0, 4);
    return GestureDetector(
      onTap: () => setState(() {
        _selected = d;
        _showAll = false;
      }),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: height,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: circle,
              height: circle,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? AppColors.ink : null,
                border: isToday && !selected ? Border.all(color: AppColors.ink, width: 1.5) : null,
              ),
              child: Text(
                '$day',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected || isToday ? FontWeight.w700 : FontWeight.w400,
                  color: selected ? Colors.white : (d.weekday == DateTime.sunday ? AppColors.up : AppColors.ink),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 5,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < dots; i++)
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: kindStyle(groups[i]).color),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.label, required this.enabled, required this.onTap});

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 44,
        height: 36,
        child: Center(
          child: Text(label, style: TextStyle(fontSize: 24, color: enabled ? AppColors.ink : AppColors.line)),
        ),
      ),
    );
  }
}

/// 행사 상세 시트: 서버에서 상세(설명·요금·누리집·전화)를 받아 보여주고, 받는 동안엔 목록의 기본 정보만 보여줌.
Future<void> showEventSheet(BuildContext context, ApiClient api, Map<String, dynamic> e) {
  Analytics.instance.track('culture_open', kindGroup((e['kind'] as String?) ?? ''));
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    showDragHandle: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
    builder: (_) => _EventSheet(api: api, event: e),
  );
}

class _EventSheet extends StatelessWidget {
  const _EventSheet({required this.api, required this.event});

  final ApiClient api;
  final Map<String, dynamic> event;

  Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final t = sectionThemes[Section.culture]!;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        // 정보가 위, 사진은 맨 아래(스크롤해서 보기). 상세가 도착해도 시트가 다시 커지지 않게 처음부터 넉넉한 높이로 엶.
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height * 0.62),
          child: FutureBuilder<Map<String, dynamic>>(
          future: api.cultureDetail(event['id'] as String),
          builder: (context, snap) {
            final d = snap.data;
            final ok = d != null && d['found'] == true;
            final image = ok ? d['image'] as String? : null;
            Widget row(String label, String? value) {
              if (value == null || value.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: textScaled(context, 56), child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.inkSoft))),
                    Expanded(child: SelectableText(value, style: const TextStyle(fontSize: 16, height: 1.5))),
                  ],
                ),
              );
            }

            final period = ok ? (d['period'] as String? ?? '') : '${event['start']} ~ ${event['end']}';
            final place = ok ? (d['place'] as String?) ?? (event['place'] as String?) : event['place'] as String?;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: kindStyle(event['kind'] as String).color, borderRadius: BorderRadius.circular(999)),
                      child: Text(event['kind'] as String, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                    if (event['local'] == true) ...[
                      const SizedBox(width: 6),
                      const Text('우리 동네', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(child: Text(ok ? (d['title'] as String) : event['title'] as String, style: AppTheme.displaySerif(size: 24, fontWeight: FontWeight.w700))),
                    if (ok)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: InfoIconButton(title: '출처', lines: [if (image != null) '사진: ${d['credit']}', '정보: ${d['credit']}']),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                row('기간', period),
                if (ok) row('시간', d['time'] as String?),
                row('장소', place),
                if (ok) row('주소', d['address'] as String?),
                if (ok) row('요금', d['price'] as String?),
                if (ok) row('문의', d['tel'] as String?),
                if (snap.connectionState != ConnectionState.done)
                  const Padding(padding: EdgeInsets.only(top: 24), child: Center(child: CircularProgressIndicator()))
                else if (!ok)
                  const Padding(
                    padding: EdgeInsets.only(top: 22),
                    child: Text('자세한 설명을 불러오지 못했어요.', style: TextStyle(fontSize: 13, color: AppColors.inkSoft)),
                  ),
                if (ok && (d['text'] as String?) != null) ...[
                  const SizedBox(height: 22),
                  Text('소개', style: AppTheme.subheading),
                  const SizedBox(height: 6),
                  SelectableText(d['text'] as String, style: const TextStyle(fontSize: 16, height: 1.7)),
                ],
                if (ok && (d['homepage'] as String?) != null) ...[
                  const SizedBox(height: 22),
                  ActionButton(vertical: 12, label: '누리집에서 자세히 보기', onTap: () => _open(d['homepage'] as String)),
                ],
                if (image != null) ...[
                  const SizedBox(height: 22),
                  ZoomImage(
                    provider: NetworkImage('${api.baseUrl}$image'),
                    background: t.highlight,
                    onError: ColoredBox(color: t.highlight, child: SizedBox(height: 140, child: Center(child: Image.asset(t.shapeAsset, width: 72, height: 72)))),
                  ),
                ],
              ],
            );
          },
          ),
        ),
      ),
    );
  }
}


