// 공용 부품 — 안내 시트(showNoteSheet)·ⓘ 버튼(InfoIconButton)·상세 시트 틀(SheetFrame)
// (2026-10-29: 1,787줄짜리 components.dart를 주제별로 나눔. 불러오는 쪽은 그대로 `widgets/components.dart` 하나만 import 하면 됨.)
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';

/// 작은 ⓘ 안내 시트(2026-10-16): 출처·기준·설명 같은 부가 글을 본문 아래에 늘어놓지 않고 ⓘ를 누르면 보이게 함.
Future<void> showNoteSheet(
  BuildContext context, {
  required String title,
  required List<String> lines,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.background,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        // 내용이 짧아도 시트 폭은 항상 같게(2026-11-01: 글이 짧은 ⓘ만 좁게 뜬다는 의견)
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTheme.subheading),
              const SizedBox(height: 12),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    l,
                    style: const TextStyle(fontSize: 13, height: 1.6),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 이 화면의 섹션을 아래 부품에 알려 줌(ⓘ 말풍선 테두리 색). 시트처럼 화면 밖에서 열리는 곳에는 없어서 회색.
class SectionScope extends InheritedWidget {
  const SectionScope({super.key, required this.section, required super.child});

  final Section section;

  static Section? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SectionScope>()?.section;

  @override
  bool updateShouldNotify(SectionScope old) => old.section != section;
}

/// 제목·캡션 옆에 붙이는 ⓘ 버튼.
/// 2026-12-30(사용자: 짧은 안내에 시트가 올라오는 건 불필요): 글이 짧으면 ⓘ 바로 아래 말풍선, 길면 예전처럼 시트([showNoteSheet]).
/// 말풍선은 흰 바탕 + 섹션 색 테두리 + 기본 글자색(노랑 면에 흰 글자는 안 읽힘). 바깥을 누르거나(스크롤 포함) 5초가 지나면 사라짐.
class InfoIconButton extends StatefulWidget {
  const InfoIconButton({super.key, required this.title, required this.lines});

  final String title; // 시트로 열릴 때만 보임
  final List<String> lines;

  static const bubbleMaxChars = 100; // 모든 줄을 합쳐 이보다 길면 시트

  @override
  State<InfoIconButton> createState() => _InfoIconButtonState();
}

class _InfoIconButtonState extends State<InfoIconButton> {
  static const _iconCenter = 8 + 15 / 2; // 왼쪽 여백 8 + 아이콘 15의 가운데
  static const _margin = 16.0; // 화면 양옆에 남길 여백

  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _timer;
  double _width = 0;
  double _tailX = 0; // 말풍선 왼쪽 끝에서 꼬리(ⓘ 가운데)까지

  void _hide() {
    _timer?.cancel();
    if (_portal.isShowing) _portal.hide();
  }

  void _tap() {
    if (_portal.isShowing) return _hide();
    if (widget.lines.fold<int>(0, (a, l) => a + l.length) > InfoIconButton.bubbleMaxChars) {
      showNoteSheet(context, title: widget.title, lines: widget.lines);
      return;
    }
    // 화면 끝에 가까우면 말풍선만 안쪽으로 밀고 꼬리는 ⓘ를 계속 가리킴
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final box = context.findRenderObject() as RenderBox;
    final x = box.localToGlobal(const Offset(_iconCenter, 0), ancestor: overlay).dx;
    setState(() {
      _width = math.min(260, overlay.size.width - _margin * 2);
      final left = math.max(_margin, math.min(x - _width / 2, overlay.size.width - _margin - _width));
      _tailX = x - left;
    });
    _portal.show();
    _timer = Timer(const Duration(seconds: 5), _hide);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final section = SectionScope.maybeOf(context);
    final border = section == null ? AppColors.inkSoft : sectionThemes[section]!.color;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => Positioned(
        left: 0,
        top: 0,
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomLeft,
          offset: Offset(_iconCenter - _tailX, 0),
          child: TapRegion(groupId: _link, child: _bubble(border)),
        ),
      ),
      child: TapRegion(
        groupId: _link,
        onTapOutside: (_) => _hide(),
        child: CompositedTransformTarget(
          link: _link,
          child: GestureDetector(
            onTap: _tap,
            behavior: HitTestBehavior.opaque,
            child: const Padding(
              padding: EdgeInsets.fromLTRB(8, 4, 0, 4),
              child: Icon(Icons.info_outline, size: 15, color: AppColors.inkSoft),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bubble(Color border) {
    return SizedBox(
      width: _width,
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: AppColors.background,
              border: Border.all(color: border, width: 1.5),
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 10, offset: Offset(0, 3))],
            ),
            // 시트 안·위젯 밖 어디서 열려도 같은 글꼴이 되게 기본 스타일을 다시 지정
            child: Text(
              widget.lines.join('\n'),
              style: const TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 13,
                height: 1.6,
                fontWeight: FontWeight.w400,
                color: AppColors.ink,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          Positioned(
            left: _tailX - 6,
            top: 0,
            child: CustomPaint(size: const Size(12, 7.5), painter: _BubbleTail(border)),
          ),
        ],
      ),
    );
  }
}

/// 말풍선 꼬리: 흰 삼각형으로 상자 윗선을 덮고 양 옆선만 테두리 색으로 그림.
class _BubbleTail extends CustomPainter {
  const _BubbleTail(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0.75)
      ..lineTo(size.width, size.height);
    canvas.drawPath(path, Paint()..color = AppColors.background);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_BubbleTail old) => old.color != color;
}

/// 상세 시트의 공용 틀(2026-10-16): 안전 영역 + 스크롤 + 세리프 24 제목 + 13 회색 부제 + 내용. 혜택·장소·정부 지원·시장 상세가 같이 씀.
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.title,
    this.sub,
    required this.children,
    this.gapAfterHeader = 22,
    this.infoLines,
  });

  final String title;
  final String? sub;
  final List<String>? infoLines; // 있으면 제목 오른쪽에 ⓘ(출처·기준 설명)
  final List<Widget> children;
  final double gapAfterHeader; // 제목 묶음과 내용 사이

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: AppTheme.displaySerif(
                      size: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (infoLines != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: InfoIconButton(title: '출처·안내', lines: infoLines!),
                  ),
              ],
            ),
            if (sub != null && sub!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                sub!,
                style: const TextStyle(fontSize: 13, color: AppColors.inkSoft),
              ),
            ],
            SizedBox(height: gapAfterHeader),
            ...children,
          ],
        ),
      ),
    );
  }
}
