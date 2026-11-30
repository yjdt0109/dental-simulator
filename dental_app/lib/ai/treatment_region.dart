import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

// -----------------------------------------------------------------------------
// 🎯 치료 부위 밖은 원본으로 (2026.11.27-r)
//   나노바나나 '단독'처럼 사진 전체를 바꾸는 엔진은 "상악 6전치만" 이라고 해도 소구치·아랫니까지 바꿈.
//   → 덴탈 차트에서 고른 치아 범위를 얼굴 인식(눈·코·입꼬리)으로 계산해 그 밖은 원본 픽셀로 되돌림.
//   (🪄 로 치아를 직접 고른 경우는 그 윤곽으로 이미 보호되므로 쓰지 않음)
// -----------------------------------------------------------------------------

/// 얼굴 위치 (0~1)
class FaceMarks {
  const FaceMarks({
    required this.eyeL,
    required this.eyeR,
    required this.nose,
    required this.mouthL,
    required this.mouthR,
    this.mouthB,
  });
  final ui.Offset eyeL, eyeR, nose, mouthL, mouthR;
  final ui.Offset? mouthB;
}

/// 정중선에서 그 번호 치아(1 중절치 … 8)의 바깥 끝까지, 눈동자 사이 거리 대비 (정면 사진 평균, 여유 포함)
const _halfByTooth = {
  1: 0.13,
  2: 0.23,
  3: 0.34,
  4: 0.43,
  5: 0.51,
}; // 대구치(6~)는 제한 안 함

/// 고른 치아 → 바꿔도 되는 범위 (0~1). 범위를 정할 수 없으면 null (= 제한 안 함)
ui.Rect? regionForTeeth(FaceMarks f, Set<int> teeth, {double aspect = 1}) {
  if (teeth.isEmpty) return null;
  final upper = teeth.where((t) => t ~/ 10 == 1 || t ~/ 10 == 2).toList();
  final lower = teeth.where((t) => t ~/ 10 == 3 || t ~/ 10 == 4).toList();
  final maxN = teeth.map((t) => t % 10).reduce(math.max);
  final half = _halfByTooth[maxN];
  if (half == null) return null; // 대구치까지면 제한 안 함
  // 눈동자 사이 거리 (가로 비율 기준), aspect = 사진 가로/세로
  final ipdX = (f.eyeR - f.eyeL).distance;
  final ipdY = ipdX * aspect; // 세로 비율로 바꾼 같은 길이
  final mid = (f.mouthL.dx + f.mouthR.dx) / 2 * 0.5 + f.nose.dx * 0.5;
  final occ = (f.mouthL.dy + f.mouthR.dy) / 2; // 입꼬리 높이 ≈ 교합평면
  final top = upper.isNotEmpty ? f.nose.dy + 0.12 * ipdY : occ - 0.05 * ipdY;
  final bottom = lower.isNotEmpty
      ? math.max(occ + 0.45 * ipdY, (f.mouthB?.dy ?? 0) + 0.1 * ipdY)
      : occ + 0.10 * ipdY; // 윗니 절단끝이 입꼬리보다 조금 아래까지 오므로 여유
  return ui.Rect.fromLTRB(
    (mid - half * ipdX).clamp(0.0, 1.0),
    top.clamp(0.0, 1.0),
    (mid + half * ipdX).clamp(0.0, 1.0),
    bottom.clamp(0.0, 1.0),
  );
}

/// 테스트용: 얼굴 위치를 바로 넣기
FaceMarks? Function()? debugFaceMarks;

/// 사진에서 얼굴 위치 찾기 (안드로이드 ML Kit). 못 찾으면 null
Future<FaceMarks?> findFaceMarks(Uint8List bytes) async {
  if (debugFaceMarks != null) return debugFaceMarks!();
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  File? tmp;
  final det = FaceDetector(
    options: FaceDetectorOptions(
      enableLandmarks: true,
      performanceMode: FaceDetectorMode.accurate,
      minFaceSize: 0.1,
    ),
  );
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final fr = await codec.getNextFrame();
    final w = fr.image.width, h = fr.image.height;
    final raw = await fr.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    fr.image.dispose();
    final jpg = await compute(
      (a) => img.encodeJpg(
        img.Image.fromBytes(
          width: a.$1,
          height: a.$2,
          bytes: a.$3.buffer,
          numChannels: 4,
        ),
        quality: 90,
      ),
      (w, h, raw!),
    );
    tmp = File(
      '${Directory.systemTemp.path}/region_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await tmp.writeAsBytes(jpg, flush: true);
    final faces = await det.processImage(InputImage.fromFilePath(tmp.path));
    if (faces.isEmpty) return null;
    final f = faces.reduce(
      (a, b) => a.boundingBox.width >= b.boundingBox.width ? a : b,
    );
    ui.Offset? p(FaceLandmarkType t) {
      final q = f.landmarks[t]?.position;
      return q == null ? null : ui.Offset(q.x / w, q.y / h);
    }

    final eL = p(FaceLandmarkType.leftEye), eR = p(FaceLandmarkType.rightEye);
    final n = p(FaceLandmarkType.noseBase);
    final mL = p(FaceLandmarkType.leftMouth),
        mR = p(FaceLandmarkType.rightMouth);
    if (eL == null || eR == null || n == null || mL == null || mR == null)
      return null;
    return FaceMarks(
      eyeL: eL.dx <= eR.dx ? eL : eR,
      eyeR: eL.dx <= eR.dx ? eR : eL,
      nose: n,
      mouthL: mL.dx <= mR.dx ? mL : mR,
      mouthR: mL.dx <= mR.dx ? mR : mL,
      mouthB: p(FaceLandmarkType.bottomMouth),
    );
  } catch (e) {
    debugPrint('face marks: $e');
    return null;
  } finally {
    try {
      await det.close();
    } catch (_) {}
    try {
      await tmp?.delete();
    } catch (_) {}
  }
}

/// [r](0~1) 밖은 원본 [orig], 안은 AI [ai] (가장자리 부드럽게). 크기가 다르면 AI 를 원본 크기로
Uint8List restrictToRegion((Uint8List, Uint8List, ui.Rect) a) {
  final (ob, ab, r) = a;
  final o = img.decodeImage(ob)!;
  var ai = img.decodeImage(ab)!;
  if (ai.width != o.width || ai.height != o.height) {
    ai = img.copyResize(
      ai,
      width: o.width,
      height: o.height,
      interpolation: img.Interpolation.cubic,
    );
  }
  final w = o.width, h = o.height;
  final x0 = r.left * w, x1 = r.right * w, y0 = r.top * h, y1 = r.bottom * h;
  final fe = math.max(4.0, (x1 - x0) * 0.06); // 경계 부드럽게
  double ramp(double v, double a0, double a1) {
    if (v <= a0 - fe || v >= a1 + fe) return 0;
    if (v < a0 + fe) return ((v - (a0 - fe)) / (2 * fe)).clamp(0.0, 1.0);
    if (v > a1 - fe) return (((a1 + fe) - v) / (2 * fe)).clamp(0.0, 1.0);
    return 1;
  }

  final out = o.clone();
  for (
    var y = math.max(0, (y0 - fe).floor());
    y < math.min(h, (y1 + fe).ceil());
    y++
  ) {
    final ty = ramp(y.toDouble(), y0, y1);
    if (ty <= 0) continue;
    for (
      var x = math.max(0, (x0 - fe).floor());
      x < math.min(w, (x1 + fe).ceil());
      x++
    ) {
      final t = ty * ramp(x.toDouble(), x0, x1);
      if (t <= 0) continue;
      final s = o.getPixel(x, y), q = ai.getPixel(x, y);
      out.setPixelRgb(
        x,
        y,
        (s.r * (1 - t) + q.r * t).round(),
        (s.g * (1 - t) + q.g * t).round(),
        (s.b * (1 - t) + q.b * t).round(),
      );
    }
  }
  return img.encodeJpg(out, quality: 93);
}

/// 🦷 미백만 할 때 (2026.11.30-d): AI 가 치아를 새로 그리면 모양·배열이 바뀜 → **원본 픽셀을 그대로 두고**
/// AI 결과의 '색·밝기'만 옮김. 원본에서 치아처럼 보이는(밝고 채도 낮은) 픽셀에만, 흐린(저주파) 차이를 더함.
/// [r](0~1) 이 있으면 그 범위 안에서만
Uint8List colorOnlyFromAi((Uint8List, Uint8List, ui.Rect?) a) =>
    colorOnlyFromAi2((a.$1, a.$2, a.$3, false));

/// [fillMissed] = true (상·하악을 모두 골랐을 때): AI 가 밝혀 준 치아들의 평균 변화량을 재서,
/// AI 가 빠뜨린(거의 안 바꾼) 치아에도 그만큼 적용 (2026.11.30-e: AI 가 아랫니를 미백 안 해 주는 문제)
Uint8List colorOnlyFromAi2((Uint8List, Uint8List, ui.Rect?, bool) a) {
  final (ob, ab, r, fillMissed) = a;
  final o = img.decodeImage(ob)!;
  var ai = img.decodeImage(ab)!;
  final w = o.width, h = o.height;
  if (ai.width != w || ai.height != h) {
    ai = img.copyResize(
      ai,
      width: w,
      height: h,
      interpolation: img.Interpolation.cubic,
    );
  }
  // 흐린 차이 (치아 한 개보다 조금 작은 정도로)
  final k = math.max(1, (math.max(w, h) / 160).round());
  final sw = math.max(4, w ~/ k), sh = math.max(4, h ~/ k);
  img.Image low(img.Image im) => img.copyResize(
    img.gaussianBlur(
      img.copyResize(
        im,
        width: sw,
        height: sh,
        interpolation: img.Interpolation.average,
      ),
      radius: 1,
    ),
    width: w,
    height: h,
    interpolation: img.Interpolation.linear,
  );
  final lo = low(o), la = low(ai);
  final x0 = ((r?.left ?? 0) * w).floor(), x1 = ((r?.right ?? 1) * w).ceil();
  final y0 = ((r?.top ?? 0) * h).floor(), y1 = ((r?.bottom ?? 1) * h).ceil();
  // 치아 같은 정도: 밝고(>75) 채도 낮음(<0.45), 붉은 잇몸·입술 제외
  double toothT(img.Pixel s) {
    final l = 0.3 * s.r + 0.59 * s.g + 0.11 * s.b;
    final mx = math.max(s.r, math.max(s.g, s.b)),
        mn = math.min(s.r, math.min(s.g, s.b));
    final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
    if (s.r - s.g > 45) return 0;
    return ((l - 75) / 40).clamp(0.0, 1.0) *
        ((0.5 - sat) / 0.15).clamp(0.0, 1.0);
  }

  // AI 가 그 자리를 어둡게(모양을 바꿔서) 그렸으면 밝아지는 쪽만 반영
  double d(num pa, num qa) => (pa - qa).clamp(-12, 60).toDouble();
  final xs = math.max(0, x0), xe = math.min(w, x1);
  final ys = math.max(0, y0), ye = math.min(h, y1);
  // ① AI 가 실제로 밝힌 치아 픽셀의 평균 변화량
  var gR = 0.0, gG = 0.0, gB = 0.0, gN = 0.0;
  if (fillMissed) {
    for (var y = ys; y < ye; y += 2) {
      for (var x = xs; x < xe; x += 2) {
        final s = o.getPixel(x, y);
        final t = toothT(s);
        if (t < 0.6) continue;
        final p = la.getPixel(x, y), q = lo.getPixel(x, y);
        final dr = d(p.r, q.r), dg = d(p.g, q.g), db = d(p.b, q.b);
        if (0.3 * dr + 0.59 * dg + 0.11 * db < 8) continue; // 안 바뀐 곳은 빼고
        gR += dr;
        gG += dg;
        gB += db;
        gN++;
      }
    }
  }
  final hasG = gN >= 50;
  if (hasG) {
    gR /= gN;
    gG /= gN;
    gB /= gN;
  }
  final gL = 0.3 * gR + 0.59 * gG + 0.11 * gB;
  final out = o.clone();
  for (var y = ys; y < ye; y++) {
    for (var x = xs; x < xe; x++) {
      final s = o.getPixel(x, y);
      final t = toothT(s);
      if (t <= 0) continue;
      final p = la.getPixel(x, y), q = lo.getPixel(x, y);
      var dr = d(p.r, q.r), dg = d(p.g, q.g), db = d(p.b, q.b);
      if (hasG && gL > 0) {
        // ② AI 가 덜 밝힌 치아는 평균 변화량 쪽으로 채움
        final lL = 0.3 * dr + 0.59 * dg + 0.11 * db;
        final k = ((0.7 * gL - lL) / (0.7 * gL)).clamp(0.0, 1.0);
        dr += (gR - dr) * k;
        dg += (gG - dg) * k;
        db += (gB - db) * k;
      }
      out.setPixelRgb(
        x,
        y,
        (s.r + dr * t).round().clamp(0, 255),
        (s.g + dg * t).round().clamp(0, 255),
        (s.b + db * t).round().clamp(0, 255),
      );
    }
  }
  return img.encodeJpg(out, quality: 93);
}
