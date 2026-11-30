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
