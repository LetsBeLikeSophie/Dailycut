// 공용 부품 — 로딩·빈 목록 안내, 라이선스 점검 표시
// (2026-10-29: 1,787줄짜리 components.dart를 주제별로 나눔. 불러오는 쪽은 그대로 `widgets/components.dart` 하나만 import 하면 됨.)
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../analytics.dart';
import '../../theme.dart';
import 'controls.dart';
import 'hero.dart';

/// 받는 중 표시(작은 원 + 문구). 목록 자리에서 쓰는 공용 모양.
class LoadingNote extends StatelessWidget {
  const LoadingNote({super.key, this.label = '불러오는 중이에요'});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.ink)),
        if (label != null) ...[
          const SizedBox(height: 14),
          Text(label!, style: const TextStyle(fontSize: 13, color: AppColors.inkSoft)),
        ],
      ],
    );
  }
}

/// 화면 전체를 받는 동안 보이는 뼈대(2026-11-03): 빈 화면에 큰 로딩 원만 돌면 오래 걸리는 것처럼 느껴져서,
/// 맨 위 큰 도형·날짜·지역 줄은 바로 그리고 내용 자리에 옅은 줄만 천천히 깜빡임. 데이터가 오면 그 자리가 내용으로 바뀜.
class ScreenSkeleton extends StatefulWidget {
  const ScreenSkeleton({super.key, required this.section, this.eyebrow});

  final Section section;
  final String? eyebrow;

  @override
  State<ScreenSkeleton> createState() => _ScreenSkeletonState();
}

class _ScreenSkeletonState extends State<ScreenSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  late final CurvedAnimation _curve = CurvedAnimation(parent: _pulse, curve: Curves.easeInOut); // build마다 만들지 않음(2026-11-08)
  late final Animation<double> _opacity = Tween<double>(begin: 0.45, end: 1).animate(_curve);

  @override
  void dispose() {
    _curve.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Widget _bar(double widthFactor, {double height = 14}) => FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor,
        child: Container(height: height, color: AppColors.hair),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        PageHero(
          section: widget.section,
          eyebrow: widget.eyebrow,
          headline: ' ',
          headlineLines: 1,
          body: const [SizedBox(height: 40)],
        ),
        const SizedBox(height: 20),
        FadeTransition(
          opacity: _opacity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _bar(0.3, height: 16),
              const SizedBox(height: 12),
              Container(height: 1, color: AppColors.ink),
              for (final w in const [0.62, 0.48, 0.7, 0.4, 0.56]) ...[
                const SizedBox(height: 22),
                _bar(w),
                const SizedBox(height: 22),
                Container(height: 1, color: AppColors.hair),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 목록이 비었거나 못 받았을 때의 한 줄 안내(가운데, 회색 13). onTap이 있으면 눌러서 다시 시도하는 안내로 쓰임.
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key, this.onTap, this.vertical = 40});

  final String text;
  final VoidCallback? onTap;
  final double vertical;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: vertical),
        child: Center(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.inkSoft, height: 1.6))),
      ),
    );
  }
}

/// 개발자 점검용: 광고(상업 이용)를 켰을 때 라이선스 문제가 되는 구역에 테두리·꼬리표를 씌움.
/// 주소 뒤에 `?license=1`을 붙였을 때만 보이고, 평소엔 아무 일도 안 함(자식 그대로).
///  - block(빨강): 상업적 이용·제3자 제공이 약관/이용허락으로 막힌 데이터
///  - check(주황): 광고를 켜기 전에 허락·확인이 필요한 데이터
bool get kShowLicenseFlags => Uri.base.queryParameters['license'] == '1';

enum LicenseLevel { block, check }

class LicenseFlag extends StatelessWidget {
  const LicenseFlag({super.key, required this.label, required this.child, this.level = LicenseLevel.block});

  final String label;
  final Widget child;
  final LicenseLevel level;

  @override
  Widget build(BuildContext context) {
    if (!kShowLicenseFlags) return child;
    final color = level == LicenseLevel.block ? const Color(0xFFE5231B) : const Color(0xFFF08A00);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
            decoration: BoxDecoration(border: Border.all(color: color, width: 2), borderRadius: BorderRadius.circular(6)),
            child: child,
          ),
          Positioned(
            top: -9,
            left: 10,
            right: 10,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: color,
                child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 20261101 / 2026-11-01 / 202611 / 2026 → "2026.11.01" / "2026.11" / "2026년" (못 읽으면 빈 문자열).
String dotDate(String? raw) {
  final d = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (d.length == 4) return '$d년'; // 공식 페이지에 연도만 적힌 기준일
  if (d.length == 8) return '${d.substring(0, 4)}.${d.substring(4, 6)}.${d.substring(6)}';
  if (d.length == 6) return '${d.substring(0, 4)}.${d.substring(4)}';
  return '';
}

/// 기준일 몇 개 → 하나면 "2026.10", 여러 개면 가장 오래된 달~가장 최근 달 "2025.03 ~ 2026.10".
String dateRange(Iterable<String> ymds) {
  final months = {for (final v in ymds) if (v.replaceAll(RegExp(r'[^0-9]'), '').length >= 6) v.replaceAll(RegExp(r'[^0-9]'), '').substring(0, 6)}.toList()..sort();
  if (months.isEmpty) return '';
  return months.length == 1 ? dotDate(months.first) : '${dotDate(months.first)} ~ ${dotDate(months.last)}';
}

/// 눌러서 외부(브라우저)로 여는 밑줄 링크 한 줄(출처 시트·ⓘ·화면 맨 아래 "원본 확인"이 같이 씀).
class SourceLink extends StatelessWidget {
  const SourceLink(this.label, this.url, {super.key, this.size = 13, this.bold = false});

  final String label;
  final String url;
  final double size;
  final bool bold;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Analytics.instance.track('life_open', 'source-link');
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(label, style: TextStyle(fontSize: size, color: AppColors.ink, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, decoration: TextDecoration.underline, height: 1.4)),
        ),
      );
}

/// 탭 화면을 못 불러왔을 때. 2026-12-28: 예전엔 `SocketException…` 같은 개발용 문구가 그대로 보였고 다시 시도할 방법이 없어서,
/// 인터넷이 돌아와도 앱을 껐다 켜야 했음 → 안내와 "다시 시도" 버튼을 두고, 앱으로 돌아오거나 그 탭을 다시 열면 스스로 한 번 더 받음.
class LoadError extends StatefulWidget {
  const LoadError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  State<LoadError> createState() => _LoadErrorState();
}

class _LoadErrorState extends State<LoadError> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(onResume: () => widget.onRetry());
  bool? _active; // 지금 앞에 보이는 탭인지(main.dart의 TickerMode)

  @override
  void initState() {
    super.initState();
    _lifecycle; // late 필드라 한 번 건드려야 듣기 시작함
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (_active == false && active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRetry();
      });
    }
    _active = active;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          children: [
            const Text('불러오지 못했어요', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('인터넷 연결을 확인하거나 잠시 뒤에 다시 시도해 주세요.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.inkSoft, height: 1.5)),
            const SizedBox(height: 20),
            ActionButton(label: '다시 시도', expand: false, onTap: widget.onRetry),
          ],
        ),
      ),
    );
  }
}

/// "시도 전체"에서는 보여 줄 수 없는 화면(전월세·지역화폐). 2026-12-28: 작은 회색 글씨뿐이라 빈 화면처럼 보였음 → 고르기 버튼.
class SggPrompt extends StatelessWidget {
  const SggPrompt({super.key, required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.6)),
        const SizedBox(height: 16),
        ActionButton(label: '시군구 고르기', filled: true, expand: false, onTap: onTap),
      ],
    );
  }
}
