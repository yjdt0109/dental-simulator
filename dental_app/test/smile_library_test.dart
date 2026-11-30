import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:dental_app/app_theme.dart';
import 'package:dental_app/library/library_screen.dart';
import 'package:dental_app/library/smile_library.dart';
import 'package:dental_app/library/smile_library_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List face() {
  final im = img.Image(width: 400, height: 300)
    ..clear(img.ColorRgb8(200, 160, 140));
  img.fillRect(
    im,
    x1: 110,
    y1: 115,
    x2: 290,
    y2: 195,
    color: img.ColorRgb8(170, 70, 80),
  ); // 입술
  img.fillRect(
    im,
    x1: 120,
    y1: 125,
    x2: 280,
    y2: 185,
    color: img.ColorRgb8(40, 15, 20),
  ); // 입 안
  return img.encodeJpg(im);
}

Future<void> waitFor(
  WidgetTester t,
  bool Function() ok, {
  int tries = 40,
}) async {
  for (var n = 0; n < tries && !ok(); n++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  test('📷 사진 조명 맞추기: 환자 치아가 어두우면 라이브러리도 어둡게(미백 조금 남김)', () {
    // 환자: 입술 안 전체가 누런 치아(150,135,115)
    final pw = 40, ph = 40;
    final pr = Uint8List(pw * ph * 4);
    for (var i = 0; i < pw * ph; i++) {
      pr[i * 4] = 150;
      pr[i * 4 + 1] = 135;
      pr[i * 4 + 2] = 115;
      pr[i * 4 + 3] = 255;
    }
    final st = patientTeethStats((
      pr,
      pw,
      ph,
      const [
        Offset(0.1, 0.1),
        Offset(0.9, 0.1),
        Offset(0.9, 0.9),
        Offset(0.1, 0.9),
      ],
    ))!;
    expect(st.lum, closeTo(138, 3));
    // 라이브러리: 아주 흰 치아(245,245,248)
    final lb = Uint8List(100 * 4);
    for (var i = 0; i < 100; i++) {
      lb[i * 4] = 245;
      lb[i * 4 + 1] = 245;
      lb[i * 4 + 2] = 248;
      lb[i * 4 + 3] = 255;
    }
    final o = toneMatch((lb, st, 0.15));
    final l = 0.3 * o[0] + 0.59 * o[1] + 0.11 * o[2];
    expect(l, greaterThan(st.lum)); // 원래보다 조금 밝게(미백)
    expect(l, lessThan(200)); // 하지만 스튜디오처럼 하얗지는 않게
    expect(o[0], greaterThan(o[2])); // 환자처럼 약간 따뜻한 색
  });

  test('🤖 자동 맞춤: 잇몸 비율(채도로 구분, 누런 치아도 치아) · 원래 윗니 절단끝 찾기', () {
    // 입술 안: 위 40% 누런 윗니(140,122,108) · 그 아래 그늘 줄 · 아랫니(170,145,125) — 잇몸 없음
    const w = 200, h = 200;
    final im = img.Image(width: w, height: h, numChannels: 4)
      ..clear(img.ColorRgba8(210, 170, 150, 255));
    img.fillRect(
      im,
      x1: 40,
      y1: 60,
      x2: 160,
      y2: 140,
      color: img.ColorRgba8(150, 75, 78, 255),
    ); // 입술
    img.fillRect(
      im,
      x1: 50,
      y1: 70,
      x2: 150,
      y2: 100,
      color: img.ColorRgba8(140, 122, 108, 255),
    ); // 윗니
    img.fillRect(
      im,
      x1: 50,
      y1: 101,
      x2: 150,
      y2: 104,
      color: img.ColorRgba8(70, 55, 50, 255),
    ); // 그늘
    img.fillRect(
      im,
      x1: 50,
      y1: 105,
      x2: 150,
      y2: 130,
      color: img.ColorRgba8(170, 145, 125, 255),
    ); // 아랫니
    const poly = [
      Offset(0.25, 0.35),
      Offset(0.75, 0.35),
      Offset(0.75, 0.65),
      Offset(0.25, 0.65),
    ];
    final rgba = im.getBytes(order: img.ChannelOrder.rgba);
    expect(gumRatio((rgba, w, h, poly)), lessThan(0.1)); // 잇몸 없음 → 치아만
    final e = upperIncisalEdge((rgba, w, h, poly, 0.5));
    expect(e * h, closeTo(101, 3)); // 윗니 끝
    // 잇몸이 보이는 사진: 위쪽에 진한 분홍 잇몸
    img.fillRect(
      im,
      x1: 50,
      y1: 70,
      x2: 150,
      y2: 84,
      color: img.ColorRgba8(200, 95, 105, 255),
    );
    expect(
      gumRatio((im.getBytes(order: img.ChannelOrder.rgba), w, h, poly)),
      greaterThan(0.1),
    );
  });

  test('🦷 잇몸 빼고 치아만: 잇몸은 투명, 치아는 그대로, 작은 반사 점도 지움', () {
    // 왼쪽 반 치아, 오른쪽 반 잇몸 (+ 잇몸 위 작은 반사 점 하나)
    const w = 60, h = 40;
    final im = img.Image(width: w, height: h, numChannels: 4);
    img.fillRect(
      im,
      x1: 0,
      y1: 0,
      x2: 29,
      y2: h - 1,
      color: img.ColorRgba8(235, 228, 215, 255),
    );
    img.fillRect(
      im,
      x1: 30,
      y1: 0,
      x2: w - 1,
      y2: h - 1,
      color: img.ColorRgba8(205, 115, 125, 255),
    );
    im.setPixelRgba(48, 20, 240, 235, 225, 255); // 반사 점
    final out = removeGums((im.getBytes(order: img.ChannelOrder.rgba), w, h));
    int a(int x, int y) => out[(y * w + x) * 4 + 3];
    expect(a(10, 20), greaterThan(245)); // 치아
    expect(a(50, 10), 0); // 잇몸
    expect(a(48, 20), lessThan(40)); // 작은 반사 점
  });

  test('🕳 절단끝 아래 어두운 입 안은 투명 (환자 아랫니가 보이게), 치아 사이 틈·치아·잇몸은 그대로', () {
    const w = 120, h = 100;
    final im = img.Image(width: w, height: h, numChannels: 4)
      ..clear(img.ColorRgba8(15, 8, 8, 255)); // 어두운 입 안
    img.fillRect(
      im,
      x1: 0,
      y1: 0,
      x2: w - 1,
      y2: 25,
      color: img.ColorRgba8(215, 140, 145, 255),
    ); // 잇몸
    for (var x0 = 10; x0 < 110; x0 += 25) {
      img.fillRect(
        im,
        x1: x0,
        y1: 20,
        x2: x0 + 20,
        y2: 60,
        color: img.ColorRgba8(235, 228, 215, 255),
      ); // 치아
    }
    final out = clearBelowTeeth((
      im.getBytes(order: img.ChannelOrder.rgba),
      w,
      h,
    ));
    int a(int x, int y) => out[(y * w + x) * 4 + 3];
    expect(a(20, 90), 0); // 치아 아래 입 안 → 투명
    expect(a(20, 40), 255); // 치아
    expect(a(20, 10), 255); // 잇몸
    expect(a(32, 40), 255); // 치아 사이 어두운 틈 (위가 잇몸으로 막힘) → 그대로
  });

  test('🎨 쉐이드: 치아만 목표 색으로, 잇몸·입 안은 그대로', () {
    // 픽셀 3개: 치아(225,220,205) · 잇몸(210,120,130) · 입 안(20,10,10)
    final rgba = Uint8List.fromList([
      225,
      220,
      205,
      255,
      210,
      120,
      130,
      255,
      20,
      10,
      10,
      255,
    ]);
    final out = recolorTeeth((rgba, (246, 244, 237), 1.0)); // BL1
    expect(out[0], greaterThan(240)); // 치아 → 밝은 BL1
    expect(out[1], greaterThan(238));
    expect(out.sublist(4, 8), [210, 120, 130, 255]); // 잇몸 그대로
    expect(out.sublist(8, 12), [20, 10, 10, 255]); // 입 안 그대로
    final half = recolorTeeth((rgba, (229, 214, 185), 0.5)); // A2 50%
    expect(half[2], inInclusiveRange(186, 204)); // 원래 205 와 185 사이
    expect(libShadeRgb('A3'), isNotNull);
    expect(libShadeRgb(null), isNull);
  });

  testWidgets('😁 쉐이드 버튼·폭 막대 + PC 명령(고르기·쉐이드·폭·점·완성)', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    debugLibraryLips = () => const [
      Offset(0.30, 0.4167),
      Offset(0.70, 0.4167),
      Offset(0.70, 0.6167),
      Offset(0.30, 0.6167),
    ];
    addTearDown(() => debugLibraryLips = null);
    LibraryResult? got;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  got = await Navigator.of(ctx).push<LibraryResult>(
                    MaterialPageRoute(
                      builder: (_) => SmileLibraryScreen(
                        image: face(),
                        imageSize: const Size(400, 300),
                      ),
                    ),
                  ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('열기'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await waitFor(t, () => SmileRemote.open);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await t.pump();
    expect(SmileRemote.open, isTrue);
    await t.scrollUntilVisible(
      find.text('쉐이드 (치아 색만)'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.widgetWithText(ChoiceChip, '원래 색'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'A3'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('폭'),
      80,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('폭'), findsOneWidget);
    // PC 명령
    await t.runAsync(() async {
      expect(SmileRemote.handle('libPick', '04'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 2500));
    });
    await t.pump();
    expect(SmileRemote.handle('libShade', 'BL1'), isTrue);
    expect(SmileRemote.handle('libWidth', 1.1), isTrue);
    expect(
      SmileRemote.handle('libPoint', {'i': 1, 'x': 0.36, 'y': 0.5}),
      isTrue,
    );
    expect(SmileRemote.handle('libMove', {'dx': 0.0, 'dy': -0.01}), isTrue);
    expect(SmileRemote.handle('libAi', false), isTrue);
    expect(SmileRemote.handle('libGums', false), isTrue);
    expect(SmileRemote.handle('모르는명령', 1), isFalse);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3000)),
    );
    await t.pump();
    expect(find.text('쉐이드 강도'), findsOneWidget); // BL1 고르면 강도 막대
    expect(find.text('110%'), findsOneWidget);
    await t.runAsync(() async {
      SmileRemote.handle('libDone', null);
      await Future<void>.delayed(const Duration(milliseconds: 2000));
    });
    await t.pumpAndSettle();
    expect(got, isNotNull);
    expect(got!.form, '스마일 난원형 · A1');
    expect(got!.aiBlend, isFalse);
    expect(SmileRemote.open, isFalse); // 닫히면 PC 조작도 끝
    expect(t.takeException(), isNull);
  });

  test('😁 두 점 맞춤: 라이브러리 기준점 a·b 가 환자 점 p·q 로, 길이는 기준선에 수직으로만', () {
    final m = Matrix4Lite.identity();
    m.storage.setAll(
      0,
      smileMatrix(
        a: const Offset(100, 200),
        b: const Offset(500, 200),
        p: const Offset(50, 80),
        q: const Offset(250, 100),
      ),
    );
    final pa = m.apply(const Offset(100, 200)),
        pb = m.apply(const Offset(500, 200));
    expect(pa.dx, closeTo(50, 1e-6));
    expect(pa.dy, closeTo(80, 1e-6));
    expect(pb.dx, closeTo(250, 1e-6));
    expect(pb.dy, closeTo(100, 1e-6));
    // 길이 1.3: 기준선 위의 점은 그대로, 기준선에서 떨어진 점은 1.3 배 더 멀리
    final l = Matrix4Lite.identity();
    l.storage.setAll(
      0,
      smileMatrix(
        a: const Offset(0, 0),
        b: const Offset(100, 0),
        p: const Offset(0, 0),
        q: const Offset(100, 0),
        length: 1.3,
      ),
    );
    expect(l.apply(const Offset(50, 0)).dy, closeTo(0, 1e-9));
    expect(l.apply(const Offset(50, 40)).dy, closeTo(52, 1e-9));
    expect(l.apply(const Offset(50, 40)).dx, closeTo(50, 1e-9));
  });

  test('😁 기본 스마일 라이브러리 20장: 사진 파일이 있고 기준점이 왼쪽→오른쪽', () {
    expect(kSmileLibs.length, 20);
    for (final s in kSmileLibs) {
      expect(File(s.asset!).existsSync(), isTrue, reason: s.asset);
      expect(s.a.dx, lessThan(s.b.dx));
      expect(s.b.dx - s.a.dx, greaterThan(0.4));
    }
  });

  testWidgets('😁 스마일 라이브러리 화면: 고르기 · 점 끌기 · 길이 · 완성 → 입 안에 치아, 입술 밖 그대로', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    debugLibraryLips = () => const [
      Offset(0.30, 0.4167),
      Offset(0.70, 0.4167),
      Offset(0.70, 0.6167),
      Offset(0.30, 0.6167),
    ];
    addTearDown(() => debugLibraryLips = null);
    LibraryResult? got;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  got = await Navigator.of(ctx).push<LibraryResult>(
                    MaterialPageRoute(
                      builder: (_) => SmileLibraryScreen(
                        image: face(),
                        imageSize: const Size(400, 300),
                      ),
                    ),
                  ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('열기'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await waitFor(t, () => find.text('😁 스마일 라이브러리').evaluate().isNotEmpty);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await t.pump();
    expect(find.text('😁 스마일 라이브러리'), findsOneWidget);
    expect(find.text('난원형 · A1'), findsOneWidget);
    expect(find.text('＋ 케이스 사진'), findsOneWidget);
    await t.tap(find.text('난원형 · A1'));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await t.pump();
    // 확대 버튼 · 점 밖 끌기(전체 이동)
    await t.tap(find.byTooltip('사진 전체'));
    await t.pump();
    expect(find.textContaining('확대 100%'), findsOneWidget);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('완성'));
      await Future<void>.delayed(const Duration(milliseconds: 2000));
    });
    await t.pumpAndSettle();
    expect(got, isNotNull);
    expect(got!.form, '스마일 난원형 · A1');
    final o = img.decodeJpg(got!.image)!;
    expect(o.width, 400);
    // 입 안(원래 어두움) 위쪽에 밝은 치아·잇몸, 입술 밖 피부는 그대로
    var bright = 0;
    for (var x = 150; x < 250; x += 5) {
      final p = o.getPixel(x, 150);
      if (p.r > 120) bright++;
    }
    expect(bright, greaterThan(10));
    expect(o.getPixel(20, 20).r, closeTo(200, 10));
    final mk = img.decodePng(got!.mask)!;
    expect(mk.getPixel(20, 20).r, 0);
    expect(mk.getPixel(100, 150).r, 0); // 입술 밖
    expect(t.takeException(), isNull);
  });

  testWidgets('😁 케이스 사진 추가: 기준점 2개 찍고 이름 → 라이브러리에 저장·선택', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('smile_lib');
    SmileLibStore.debugDir = dir;
    debugSmileImport = face();
    addTearDown(() {
      SmileLibStore.debugDir = null;
      debugSmileImport = null;
      dir.deleteSync(recursive: true);
    });
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SmileLibraryScreen(
          image: face(),
          imageSize: const Size(400, 300),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await t.pump();
    await t.tap(find.text('＋ 케이스 사진'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await waitFor(t, () => find.textContaining('견치 끝').evaluate().isNotEmpty);
    await waitFor(t, () => find.byType(GestureDetector).evaluate().length > 3);
    final pic = find.byType(Image).last;
    final r = t.getRect(pic);
    await t.tapAt(r.centerLeft + Offset(r.width * 0.25, 0));
    await t.pump();
    await t.tapAt(r.centerLeft + Offset(r.width * 0.75, 0));
    await t.pump();
    await t.enterText(find.byType(TextField), '라미네이트 A형');
    await t.tap(find.text('저장'));
    await waitFor(t, () => find.text('📁 라미네이트 A형').evaluate().isNotEmpty);
    expect(find.text('📁 라미네이트 A형'), findsOneWidget);
    final saved = await t.runAsync(() => SmileLibStore.list());
    expect(saved!.single.name, '라미네이트 A형');
    expect(saved.single.a.dx, closeTo(0.25, 0.02));
    expect(saved.single.b.dx, closeTo(0.75, 0.02));
    expect(t.takeException(), isNull);
  });
}
