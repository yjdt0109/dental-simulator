import 'dart:ui';

import 'package:dental_app/ai/treatment_region.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const face = FaceMarks(
  eyeL: Offset(0.38, 0.40),
  eyeR: Offset(0.62, 0.40),
  nose: Offset(0.50, 0.55),
  mouthL: Offset(0.40, 0.68),
  mouthR: Offset(0.60, 0.68),
  mouthB: Offset(0.50, 0.75),
);

void main() {
  test('🎯 상악 6전치(13~23): 정중선 중심 견치까지 폭 · 코 아래~입꼬리(교합) 조금 아래, 아랫니 제외', () {
    final r = regionForTeeth(face, {13, 12, 11, 21, 22, 23}, aspect: 0.75)!;
    expect(r.center.dx, closeTo(0.5, 0.01));
    expect(r.width, closeTo(2 * 0.34 * 0.24, 0.01)); // 눈동자 사이의 약 0.68 배
    expect(r.top, greaterThan(0.55)); // 코 아래
    expect(r.bottom, lessThan(0.72)); // 아랫니 대부분 제외
    expect(r.bottom, greaterThan(0.68)); // 윗니 절단끝까지는 포함
  });

  test('🎯 소구치까지 고르면 더 넓게, 아랫니를 고르면 아래로, 대구치면 제한 안 함', () {
    final six = regionForTeeth(face, {13, 12, 11, 21, 22, 23}, aspect: 0.75)!;
    final ten = regionForTeeth(face, {
      15,
      14,
      13,
      12,
      11,
      21,
      22,
      23,
      24,
      25,
    }, aspect: 0.75)!;
    expect(ten.width, greaterThan(six.width * 1.3));
    final both = regionForTeeth(face, {
      13,
      12,
      11,
      21,
      22,
      23,
      33,
      32,
      31,
      41,
      42,
      43,
    }, aspect: 0.75)!;
    expect(both.bottom, greaterThan(six.bottom + 0.05));
    expect(regionForTeeth(face, {16, 11}, aspect: 0.75), isNull);
    expect(regionForTeeth(face, {}, aspect: 0.75), isNull);
  });

  test('🎯 범위 밖은 원본, 안은 AI', () {
    final o = img.Image(width: 200, height: 100)
      ..clear(img.ColorRgb8(100, 100, 100));
    final a = img.Image(width: 200, height: 100)
      ..clear(img.ColorRgb8(250, 250, 250));
    final out = img.decodeJpg(
      restrictToRegion((
        img.encodeJpg(o),
        img.encodeJpg(a),
        const Rect.fromLTRB(0.4, 0.3, 0.6, 0.7),
      )),
    )!;
    expect(out.getPixel(100, 50).r, greaterThan(240)); // 가운데 = AI
    expect(out.getPixel(20, 50).r, closeTo(100, 4)); // 소구치 자리 = 원본
    expect(out.getPixel(100, 95).r, closeTo(100, 4)); // 아랫니 자리 = 원본
  });

  test('🦷 미백만: AI 가 치아 모양을 바꿔도 원본 모양 그대로, 색만 밝게', () {
    // 원본: 어두운 입 안(40,20,20)에 누런 치아 두 개(170,150,110) 사이 틈
    final o = img.Image(width: 200, height: 100)
      ..clear(img.ColorRgb8(40, 20, 20));
    img.fillRect(
      o,
      x1: 40,
      y1: 20,
      x2: 95,
      y2: 80,
      color: img.ColorRgb8(170, 150, 110),
    );
    img.fillRect(
      o,
      x1: 105,
      y1: 20,
      x2: 160,
      y2: 80,
      color: img.ColorRgb8(170, 150, 110),
    );
    // AI: 하얗게 + 틈을 메우고 치아를 길게(모양 바뀜)
    final a = img.Image(width: 200, height: 100)
      ..clear(img.ColorRgb8(40, 20, 20));
    img.fillRect(
      a,
      x1: 40,
      y1: 20,
      x2: 160,
      y2: 95,
      color: img.ColorRgb8(235, 230, 220),
    );
    final out = img.decodeJpg(
      colorOnlyFromAi((img.encodeJpg(o), img.encodeJpg(a), null)),
    )!;
    expect(out.getPixel(70, 50).b, greaterThan(140), reason: '치아는 덜 누렇고 밝게');
    expect(out.getPixel(100, 50).r, lessThan(70), reason: '치아 사이 틈은 그대로');
    expect(out.getPixel(70, 90).r, lessThan(70), reason: '길어진 부분 없음');
  });

  test('🦷 미백 상·하악: AI 가 아랫니를 빠뜨려도 윗니만큼 밝게', () {
    final o = img.Image(width: 200, height: 200)
      ..clear(img.ColorRgb8(40, 20, 20));
    img.fillRect(
      o,
      x1: 40,
      y1: 20,
      x2: 160,
      y2: 80,
      color: img.ColorRgb8(170, 150, 110),
    ); // 윗니
    img.fillRect(
      o,
      x1: 40,
      y1: 120,
      x2: 160,
      y2: 180,
      color: img.ColorRgb8(170, 150, 110),
    ); // 아랫니
    final a = o.clone();
    img.fillRect(
      a,
      x1: 40,
      y1: 20,
      x2: 160,
      y2: 80,
      color: img.ColorRgb8(225, 215, 195),
    ); // 윗니만 미백
    final oj = img.encodeJpg(o), aj = img.encodeJpg(a);
    final no = img.decodeJpg(colorOnlyFromAi2((oj, aj, null, false)))!;
    final yes = img.decodeJpg(colorOnlyFromAi2((oj, aj, null, true)))!;
    expect(no.getPixel(100, 150).b, lessThan(125), reason: '예전: 아랫니 그대로');
    expect(yes.getPixel(100, 150).b, greaterThan(150), reason: '아랫니도 밝게');
    expect(yes.getPixel(100, 100).r, lessThan(70), reason: '입 안 어두운 곳은 그대로');
  });
}
