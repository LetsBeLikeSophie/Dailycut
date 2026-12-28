import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analytics.dart';
import '../local_prefs.dart';
import '../theme.dart';
import '../widget_bridge.dart';
import 'components.dart';

class _StoreLink extends StatelessWidget {
  const _StoreLink();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => launchUrl(Uri.parse('https://play.google.com/store/apps/details?id=com.dailycut.dailycut'), mode: LaunchMode.externalApplication),
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('안드로이드 앱 받기 (Google Play)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, decoration: TextDecoration.underline)),
        ),
      ),
    );
  }
}

/// 투데이 화면의 "아침 날씨 알림" 줄(안드로이드 앱에서만). 2026-12-28 사용자 테스트: 켜는 곳이 ⓘ "데이터 출처" 안에 있어서
/// 알림 기능이 있는지 알 수가 없었음 → 날씨 바로 아래에 두고 누르면 설정 창이 열림.
class BriefingEntry extends StatefulWidget {
  const BriefingEntry({super.key});

  @override
  State<BriefingEntry> createState() => _BriefingEntryState();
}

class _BriefingEntryState extends State<BriefingEntry> {
  Future<void> _open() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      showDragHandle: true,
      builder: (_) => const SheetFrame(
        title: '아침 날씨 알림',
        sub: '정한 시각에 지금 지역의 날씨·옷차림·미세먼지를 알려 줘요.',
        gapAfterHeader: 16,
        children: [
          Text(
            '이 기기 안에서 예약하는 알림이라 서버에 기기 정보를 보내지 않아요. 폰의 배터리 절약 상태에 따라 몇 분 늦을 수 있어요.',
            style: TextStyle(fontSize: 13, color: AppColors.inkSoft, height: 1.6),
          ),
          SizedBox(height: 8),
          _BriefingSetting(),
        ],
      ),
    );
    if (mounted) setState(() {}); // 창에서 바꾼 시각을 줄에도 반영
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const _StoreLink(); // 웹에는 알림이 없으니 그 자리에 앱 받기(2026-12-28: 웹에 Play 링크가 아예 없었음)
    if (!WidgetBridge.supported) return const SizedBox.shrink();
    final time = LocalPrefs.stringSync('brief_time');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GestureDetector(
        onTap: _open,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(time == null ? Icons.notifications_none : Icons.notifications_active_outlined, size: 17),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  time == null ? '아침 날씨 알림 받기' : '아침 날씨 알림 $time',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 아침 날씨 알림 켜기·끄기와 시각(2026-10-31). 저장값 `brief_time`("07:30", 없으면 꺼짐)을 안드로이드 쪽(Briefing.kt)이 읽음.
const kBriefTimes = ['06:30', '07:00', '07:30', '08:00', '08:30', '09:00'];

class _BriefingSetting extends StatefulWidget {
  const _BriefingSetting();

  @override
  State<_BriefingSetting> createState() => _BriefingSettingState();
}

class _BriefingSettingState extends State<_BriefingSetting> {
  String? _time = LocalPrefs.stringSync('brief_time');
  String? _note;

  Future<void> _toggle() async {
    if (_time != null) {
      setState(() {
        _time = null;
        _note = null;
      });
      await LocalPrefs.remove('brief_time');
      await WidgetBridge.briefApply();
      Analytics.instance.track('brief', 'off');
      return;
    }
    final ok = await WidgetBridge.notifRequest();
    if (!mounted) return;
    if (!ok) {
      setState(() => _note = '알림이 꺼져 있어요. 폰 설정 > 앱 > 데일리컷 > 알림에서 켜 주세요.');
      return;
    }
    setState(() {
      _time = '07:30';
      _note = null;
    });
    await LocalPrefs.setString('brief_time', '07:30');
    await WidgetBridge.briefApply();
    Analytics.instance.track('brief', 'on');
  }

  Future<void> _pick(String t) async {
    setState(() => _time = t);
    await LocalPrefs.setString('brief_time', t);
    await WidgetBridge.briefApply();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckToggle(label: '아침 날씨 알림 받기', on: _time != null, onTap: _toggle),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Text(_note!, style: const TextStyle(fontSize: 11, color: AppColors.inkSoft, height: 1.5)),
          ),
        if (_time != null) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final t in kBriefTimes) PillChip(label: t, selected: t == _time, onTap: () => _pick(t))],
          ),
        ],
      ],
    );
  }
}
