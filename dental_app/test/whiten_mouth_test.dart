import 'dart:ui';

import 'package:dental_app/simulator/sim_models.dart';
import 'package:dental_app/simulator/whitening.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('🦷 미백만(AI 없이): 입 안 치아만 밝게, 얼굴 그대로, 상악만 고르면 아랫니 그대로', () {
    // 피부(200,160,140) 얼굴 · 입 안 어둠 · 윗니/아랫니 누런색
    final o = img.Image(width: 300, height: 300)
      ..clear(img.ColorRgb8(200, 160, 140));
    img.fillRect(
      o,
      x1: 80,
      y1: 100,
      x2: 220,
      y2: 200,
      color: img.ColorRgb8(40, 20, 20),
    );
    img.fillRect(
      o,
      x1: 90,
      y1: 105,
      x2: 210,
      y2: 140,
      color: img.ColorRgb8(175, 155, 115),
    );
    img.fillRect(
      o,
      x1: 90,
      y1: 160,
      x2: 210,
      y2: 195,
      color: img.ColorRgb8(175, 155, 115),
    );
    const poly = [
      Offset(80 / 300, 100 / 300),
      Offset(220 / 300, 100 / 300),
      Offset(220 / 300, 200 / 300),
      Offset(80 / 300, 200 / 300),
    ];
    final s = shadeById('A1');
    final b = img.encodePng(o);
    final both = img.decodeJpg(
      whitenMouthJob((b, poly, s.targetL, s.targetB, 0.9, 0))!,
    )!;
    final up = img.decodeJpg(
      whitenMouthJob((b, poly, s.targetL, s.targetB, 0.9, 1))!,
    )!;
    expect(both.getPixel(150, 120).b, greaterThan(130), reason: '윗니 덜 누렇게');
    expect(both.getPixel(150, 178).b, greaterThan(130), reason: '아랫니도');
    expect(both.getPixel(30, 30).r, closeTo(200, 6), reason: '얼굴 그대로');
    expect(both.getPixel(150, 150).r, lessThan(70), reason: '입 안 어둠 그대로');
    expect(up.getPixel(150, 120).b, greaterThan(130));
    expect(up.getPixel(150, 185).b, lessThan(128), reason: '상악만 → 아랫니 그대로');
  });
}
