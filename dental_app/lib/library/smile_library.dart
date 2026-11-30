import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

// -----------------------------------------------------------------------------
// 😁 스마일 라이브러리 (DTS PRO 'Instant Smiles' 방식, 2026.11.27-m)
//   라이브러리 = 잘 된 스마일(윗니 + 잇몸, 아래는 어두운 입 안) 사진 한 장 통째로.
//   사진마다 기준점 2개(양쪽 견치 끝) → 환자 사진에 찍은 두 점에 맞춰 크기·기울기 자동.
//   기본 10장은 AI(fal 나노바나나)로 만든 사진 (환자 사진 아님). 실제 케이스 사진도 추가 가능.
// -----------------------------------------------------------------------------

class SmileLib {
  const SmileLib({
    required this.id,
    required this.name,
    required this.a,
    required this.b,
    this.asset,
    this.file,
  });
  final String id, name;

  /// 기준점 (0~1): 화면 왼쪽 견치 끝 [a], 오른쪽 견치 끝 [b]
  final Offset a, b;
  final String? asset; // 앱에 들어 있는 사진
  final String? file; // 내가 추가한 사진 (태블릿 안)

  bool get custom => file != null;

  Future<Uint8List> bytes() async {
    if (file != null) return File(file!).readAsBytes();
    final d = await rootBundle.load(asset!);
    return d.buffer.asUint8List();
  }
}

const _dir = 'assets/smile_library';

/// 기본 라이브러리 (AI 로 만든 이상적인 스마일, 견치 끝 위치는 사진마다 확인해 넣음). 11~20 = 라운드형 (2026.11.27-n)
const kSmileLibs = [
  SmileLib(
    id: '01',
    name: '사각형 · A1',
    asset: '$_dir/01_square_A1.jpg',
    a: Offset(0.21, 0.59),
    b: Offset(0.80, 0.59),
  ),
  SmileLib(
    id: '02',
    name: '사각형 · 밝은 BL1',
    asset: '$_dir/02_square_BL1.jpg',
    a: Offset(0.20, 0.54),
    b: Offset(0.80, 0.54),
  ),
  SmileLib(
    id: '03',
    name: '긴 직사각형',
    asset: '$_dir/03_rect_long.jpg',
    a: Offset(0.21, 0.56),
    b: Offset(0.79, 0.56),
  ),
  SmileLib(
    id: '04',
    name: '난원형 · A1',
    asset: '$_dir/04_oval_A1.jpg',
    a: Offset(0.15, 0.62),
    b: Offset(0.85, 0.62),
  ),
  SmileLib(
    id: '05',
    name: '난원형 · B1',
    asset: '$_dir/05_oval_B1.jpg',
    a: Offset(0.16, 0.58),
    b: Offset(0.84, 0.58),
  ),
  SmileLib(
    id: '06',
    name: '삼각형',
    asset: '$_dir/06_triangle.jpg',
    a: Offset(0.21, 0.54),
    b: Offset(0.79, 0.54),
  ),
  SmileLib(
    id: '07',
    name: '삼각형 · 젊은',
    asset: '$_dir/07_triangle_young.jpg',
    a: Offset(0.20, 0.50),
    b: Offset(0.81, 0.50),
  ),
  SmileLib(
    id: '08',
    name: '사각-난원 · A2',
    asset: '$_dir/08_squareoval_A2.jpg',
    a: Offset(0.19, 0.55),
    b: Offset(0.82, 0.55),
  ),
  SmileLib(
    id: '09',
    name: '젊은 여성형',
    asset: '$_dir/09_youthful.jpg',
    a: Offset(0.21, 0.54),
    b: Offset(0.79, 0.54),
  ),
  SmileLib(
    id: '10',
    name: '볼드 · BL1',
    asset: '$_dir/10_bold_BL1.jpg',
    a: Offset(0.17, 0.53),
    b: Offset(0.84, 0.53),
  ),
  SmileLib(
    id: '11',
    name: '라운드 · A1',
    asset: '$_dir/11_round_A1.jpg',
    a: Offset(0.18, 0.53),
    b: Offset(0.82, 0.53),
  ),
  SmileLib(
    id: '12',
    name: '라운드 · 밝은 BL1',
    asset: '$_dir/12_round_BL1.jpg',
    a: Offset(0.15, 0.52),
    b: Offset(0.85, 0.52),
  ),
  SmileLib(
    id: '13',
    name: '라운드 · 짧고 넓은',
    asset: '$_dir/13_round_wide.jpg',
    a: Offset(0.21, 0.53),
    b: Offset(0.79, 0.53),
  ),
  SmileLib(
    id: '14',
    name: '라운드 · 젊은',
    asset: '$_dir/14_round_young.jpg',
    a: Offset(0.20, 0.50),
    b: Offset(0.80, 0.50),
  ),
  SmileLib(
    id: '15',
    name: '라운드 · 여성형',
    asset: '$_dir/15_round_feminine.jpg',
    a: Offset(0.17, 0.53),
    b: Offset(0.83, 0.53),
  ),
  SmileLib(
    id: '16',
    name: '라운드 · A2',
    asset: '$_dir/16_round_A2.jpg',
    a: Offset(0.22, 0.51),
    b: Offset(0.78, 0.51),
  ),
  SmileLib(
    id: '17',
    name: '긴 난원(오보이드)',
    asset: '$_dir/17_ovoid_long.jpg',
    a: Offset(0.20, 0.58),
    b: Offset(0.81, 0.58),
  ),
  SmileLib(
    id: '18',
    name: '라운드 · 자연스러운',
    asset: '$_dir/18_round_natural.jpg',
    a: Offset(0.21, 0.51),
    b: Offset(0.80, 0.51),
  ),
  SmileLib(
    id: '19',
    name: '라운드 · 광택 BL2',
    asset: '$_dir/19_round_gloss.jpg',
    a: Offset(0.21, 0.54),
    b: Offset(0.79, 0.54),
  ),
  SmileLib(
    id: '20',
    name: '라운드 사각-난원',
    asset: '$_dir/20_round_squareoval.jpg',
    a: Offset(0.15, 0.52),
    b: Offset(0.85, 0.52),
  ),
];

/// 라이브러리 사진(픽셀) → 환자 사진(픽셀) 변환: 기준점 a→p, b→q (확대·회전·이동) + 길이(세로) 배율
/// [length] 는 두 기준점을 잇는 선에 수직 방향으로만 늘임 (선 위는 잇몸 쪽, 아래는 절단 쪽)
Float64List smileMatrix({
  required Offset a,
  required Offset b,
  required Offset p,
  required Offset q,
  double length = 1,
}) {
  final v = b - a, w = q - p;
  final s = w.distance / math.max(1e-6, v.distance);
  final ang = math.atan2(w.dy, w.dx) - math.atan2(v.dy, v.dx);
  // 라이브러리 좌표를 a 기준·기준선 방향으로 맞춘 뒤 세로만 length 배
  final base = math.atan2(v.dy, v.dx);
  final m = Matrix4Lite.identity()
    ..translate(p.dx, p.dy)
    ..rotate(ang + base)
    ..scale(s, s * length)
    ..rotate(-base)
    ..translate(-a.dx, -a.dy);
  return m.storage;
}

/// 작은 4x4 행렬 (2D 변환만, vector_math 없이)
class Matrix4Lite {
  Matrix4Lite.identity() : storage = Float64List(16) {
    storage[0] = storage[5] = storage[10] = storage[15] = 1;
  }
  final Float64List storage;

  void _mul(List<double> o) {
    // this = this × o (열 우선)
    final r = Float64List(16);
    for (var c = 0; c < 4; c++) {
      for (var rr = 0; rr < 4; rr++) {
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          sum += storage[k * 4 + rr] * o[c * 4 + k];
        }
        r[c * 4 + rr] = sum;
      }
    }
    storage.setAll(0, r);
  }

  void translate(double x, double y) =>
      _mul([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, 0, 1]);
  void scale(double x, double y) =>
      _mul([x, 0, 0, 0, 0, y, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
  void rotate(double t) {
    final c = math.cos(t), s = math.sin(t);
    _mul([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
  }

  Offset apply(Offset o) => Offset(
    storage[0] * o.dx + storage[4] * o.dy + storage[12],
    storage[1] * o.dx + storage[5] * o.dy + storage[13],
  );
}

/// 📁 내가 추가한 스마일 라이브러리 ([앱 문서]/smile_library/<id>.jpg + .json)
class SmileLibStore {
  static Directory? debugDir;

  static Future<Directory> _root() async {
    final base = debugDir ?? await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/smile_library');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<List<SmileLib>> list() async {
    try {
      final r = await _root();
      final out = <SmileLib>[];
      for (final f in r.listSync().whereType<File>()) {
        if (!f.path.endsWith('.json')) continue;
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final img = f.path.replaceFirst(RegExp(r'\.json$'), '.jpg');
        if (!File(img).existsSync()) continue;
        out.add(
          SmileLib(
            id: j['id'] as String,
            name: j['name'] as String,
            a: Offset((j['ax'] as num).toDouble(), (j['ay'] as num).toDouble()),
            b: Offset((j['bx'] as num).toDouble(), (j['by'] as num).toDouble()),
            file: img,
          ),
        );
      }
      out.sort((x, y) => x.id.compareTo(y.id));
      return out;
    } catch (_) {
      return const [];
    }
  }

  static Future<SmileLib> add(
    String name,
    Uint8List jpg,
    Offset a,
    Offset b,
  ) async {
    final r = await _root();
    final id = 'c${DateTime.now().millisecondsSinceEpoch}';
    await File('${r.path}/$id.jpg').writeAsBytes(jpg, flush: true);
    await File('${r.path}/$id.json').writeAsString(
      jsonEncode({
        'id': id,
        'name': name,
        'ax': a.dx,
        'ay': a.dy,
        'bx': b.dx,
        'by': b.dy,
      }),
    );
    return SmileLib(id: id, name: name, a: a, b: b, file: '${r.path}/$id.jpg');
  }

  static Future<void> delete(SmileLib s) async {
    final f = s.file;
    if (f == null) return;
    for (final p in [f, f.replaceFirst(RegExp(r'\.jpg$'), '.json')]) {
      final x = File(p);
      if (x.existsSync()) x.deleteSync();
    }
  }
}

/// 디코드된 사진 캐시용
Future<ui.Image> decodeUi(Uint8List b) async {
  final c = await ui.instantiateImageCodec(b);
  return (await c.getNextFrame()).image;
}

// -----------------------------------------------------------------------------
// 🎨 쉐이드 (치아 색만 바꾸기, 2026.11.27-o): 잇몸(붉은 곳)·입 안(어두운 곳)은 그대로
// -----------------------------------------------------------------------------

/// 라이브러리용 쉐이드 (VITA 대략 색). null = 원래 색
const kLibShades = <(String, int, int, int)>[
  ('BL1', 246, 244, 237),
  ('BL2', 241, 238, 229),
  ('A1', 236, 227, 206),
  ('A2', 229, 214, 185),
  ('A3', 220, 202, 168),
  ('B1', 241, 235, 216),
  ('B2', 233, 223, 193),
];

(int, int, int)? libShadeRgb(String? id) {
  for (final s in kLibShades) {
    if (s.$1 == id) return (s.$2, s.$3, s.$4);
  }
  return null;
}

double _ss(double v, double a, double b) {
  final t = ((v - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// 치아다움 (0~1): 밝고, 색이 옅고, 붉지 않음
double toothWeight(int r, int g, int b) {
  final lum = 0.3 * r + 0.59 * g + 0.11 * b;
  final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
  final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
  final red = r - (g + b) / 2;
  return _ss(lum, 105, 155) *
      (1 - _ss(sat, 0.22, 0.42)) *
      (1 - _ss(red, 22, 48));
}

/// RGBA 바이트의 치아만 [target] 쉐이드 쪽으로 (강도 [k] 0~1). 치아 평균색과 목표색의 **차이를 더해서**
/// 치아 안의 밝고 어두운 결(반사·반투명)은 그대로 살리고 밝은 곳이 하얗게 날아가지 않게 (2026.11.27-o)
Uint8List recolorTeeth((Uint8List, (int, int, int), double) a) {
  final (rgba, target, k) = a;
  var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final w = toothWeight(rgba[i], rgba[i + 1], rgba[i + 2]);
    if (w < 0.5) continue;
    sr += rgba[i] * w;
    sg += rgba[i + 1] * w;
    sb += rgba[i + 2] * w;
    sw += w;
  }
  final out = Uint8List.fromList(rgba);
  if (sw < 1) return out;
  final dr = target.$1 - sr / sw,
      dg = target.$2 - sg / sw,
      db = target.$3 - sb / sw;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final w = toothWeight(rgba[i], rgba[i + 1], rgba[i + 2]) * k;
    if (w <= 0.001) continue;
    out[i] = (rgba[i] + dr * w).round().clamp(0, 255);
    out[i + 1] = (rgba[i + 1] + dg * w).round().clamp(0, 255);
    out[i + 2] = (rgba[i + 2] + db * w).round().clamp(0, 255);
  }
  return out;
}

// -----------------------------------------------------------------------------
// 🕳 절단끝 아래 어두운 입 안을 투명하게 (2026.11.27-p): 환자의 원래 아랫니·입 안이 보이게.
//   세로줄마다 위에서부터 내려가며 치아·잇몸(밝은 곳)을 지난 뒤 어두운 곳이 이어지면 그 아래는 모두 투명.
//   치아 사이 어두운 틈(위아래가 밝은 곳에 막힌 곳)은 그대로. 밝은 곳이 없는 줄(가장자리)은 어두운 곳만 투명.
// -----------------------------------------------------------------------------

double _lumAt(Uint8List p, int i) =>
    0.3 * p[i] + 0.59 * p[i + 1] + 0.11 * p[i + 2];

/// RGBA → 절단끝 아래 어두운 곳의 알파를 0 으로 (경계 몇 픽셀은 부드럽게).
/// 세로줄마다 찾은 높이를 옆 줄들의 가운데값으로 고르게 (치아 사이 어두운 틈 때문에 줄이 튀지 않게)
Uint8List clearBelowTeeth((Uint8List, int, int) a) {
  final (src, w, h) = a;
  final out = Uint8List.fromList(src);
  const dark = 55.0, bright = 95.0;
  final run = math.max(3, (h * 0.03).round()); // 이만큼 어두운 곳이 이어지면 '입 안'
  final feather = math.max(2, (h * 0.012).round());
  final raw = List<int>.filled(w, -1);
  for (var x = 0; x < w; x++) {
    var seenBright = false, darkRun = 0;
    for (var y = 0; y < h; y++) {
      final l = _lumAt(src, (y * w + x) * 4);
      if (l > bright) {
        seenBright = true;
        darkRun = 0;
      } else if (l < dark) {
        darkRun++;
        if (seenBright && darkRun >= run) {
          raw[x] = y - darkRun + 1;
          break;
        }
      } else {
        darkRun = 0;
      }
    }
  }
  // 옆 줄들의 가운데값 (튀는 줄 없애기)
  final r = math.max(3, (w * 0.05).round());
  final cut = List<int>.filled(w, -1);
  for (var x = 0; x < w; x++) {
    final v = <int>[
      for (var i = math.max(0, x - r); i <= math.min(w - 1, x + r); i++)
        if (raw[i] >= 0) raw[i],
    ];
    if (v.length >= 3) {
      v.sort();
      cut[x] = v[v.length ~/ 2];
    }
  }
  // 치아를 못 찾은 줄(가장자리): 가까운 줄의 높이를 이어 씀 (사진 폭 10% 안), 아니면 어두운 곳만
  final reach = (w * 0.10).round();
  for (var x = 0; x < w; x++) {
    if (cut[x] >= 0) continue;
    for (var d = 1; d <= reach; d++) {
      if (x - d >= 0 && cut[x - d] >= 0 && raw[x - d] >= 0) {
        cut[x] = cut[x - d];
        break;
      }
      if (x + d < w && cut[x + d] >= 0 && raw[x + d] >= 0) {
        cut[x] = cut[x + d];
        break;
      }
    }
  }
  for (var x = 0; x < w; x++) {
    final c = cut[x];
    if (c >= 0) {
      for (var y = c; y < h; y++) {
        final i = (y * w + x) * 4 + 3;
        final t = (y - c) / feather;
        out[i] = t >= 1 ? 0 : (src[i] * (1 - t)).round();
      }
    }
    // 사진 맨 위에서부터 이어지는 검은 띠도 투명 (잇몸 위에 검게 보이지 않게)
    for (var y = 0; y < h; y++) {
      final i = (y * w + x) * 4;
      if (_lumAt(src, i) >= dark) break;
      out[i + 3] = 0;
    }
    if (raw[x] < 0) {
      // 치아가 없는 줄 (가장자리 어두운 벽): 어두운 곳은 모두 투명
      for (var y = 0; y < (c >= 0 ? c : h); y++) {
        final i = (y * w + x) * 4;
        if (_lumAt(src, i) < dark) out[i + 3] = 0;
      }
    }
  }
  return out;
}

/// 🦷 잇몸 빼고 치아만 (2026.11.27-q): 미소 사진처럼 잇몸이 안 보이는 환자에게 잇몸을 만들지 않게.
/// 치아다움이 낮은 곳(잇몸·입술·어두운 곳)은 투명, 잇몸 위 작은 반사 점은 흐려서 지움, 치아 가장자리는 부드럽게
Uint8List removeGums((Uint8List, int, int) a) {
  final (rgba, w, h) = a;
  final m = img.Image(width: w, height: h, numChannels: 1);
  for (var i = 0, p = 0; i + 3 < rgba.length; i += 4, p++) {
    if (rgba[i + 3] == 0) continue;
    final t = _ss(toothWeight(rgba[i], rgba[i + 1], rgba[i + 2]), 0.15, 0.45);
    m.setPixelR(p % w, p ~/ w, (255 * t).round());
  }
  // 작은 점은 흐리면 옅어져서 아래 문턱에서 사라짐 (치아처럼 큰 곳은 그대로)
  final r = math.max(2, (w * 0.004).round());
  final b = img.gaussianBlur(m, radius: r);
  final out = Uint8List.fromList(rgba);
  for (var i = 0, p = 0; i + 3 < rgba.length; i += 4, p++) {
    final v = b.getPixel(p % w, p ~/ w).r / 255.0;
    final keep = _ss(v, 0.35, 0.65) * (m.getPixel(p % w, p ~/ w).r / 255.0);
    out[i + 3] = (rgba[i + 3] * keep).round();
  }
  return out;
}

// -----------------------------------------------------------------------------
// 🤖 자동 맞춤 (2026.11.27-t): 환자 사진에 잇몸이 보이는지 · 라이브러리 길이
// -----------------------------------------------------------------------------

bool _inPoly(double x, double y, List<Offset> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.dy > y) != (b.dy > y) &&
        x < (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

/// 환자 사진 입술 안쪽(0~1 다각형)에서 잇몸 색이 차지하는 비율 (치아+잇몸 중).
/// 입술 경계에 걸린 입술 색을 빼려고 다각형을 위아래로 입 높이의 12% 만큼 줄여서 봄
double gumRatio((Uint8List, int, int, List<Offset>) a) {
  final (rgba, w, h, poly) = a;
  var minY = 1.0, maxY = 0.0;
  for (final p in poly) {
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }
  final shrink = (maxY - minY) * 0.12;
  var gum = 0, tooth = 0;
  final step = math.max(1, (w / 600).round());
  for (var y = 0; y < h; y += step) {
    final ny = y / h;
    if (ny < minY || ny > maxY) continue;
    for (var x = 0; x < w; x += step) {
      final nx = x / w;
      if (!_inPoly(nx, ny, poly) ||
          !_inPoly(nx, ny - shrink, poly) ||
          !_inPoly(nx, ny + shrink, poly)) {
        continue;
      }
      final i = (y * w + x) * 4;
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      final lum = 0.3 * r + 0.59 * g + 0.11 * b;
      final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
      final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
      // 채도로 구분: 치아는 누렇거나 어두워도 색이 옅음(채도 < 0.34), 잇몸은 진한 분홍·빨강
      if (sat < 0.34 && lum > 70) {
        tooth++;
      } else if (sat > 0.40 && r - (g + b) / 2 > 40 && lum > 50 && lum < 215) {
        gum++;
      }
    }
  }
  return gum / math.max(1, gum + tooth);
}

/// 라이브러리 사진(투명 처리 뒤)의 가운데(중절치) 절단끝 높이 (픽셀). 못 찾으면 -1
int incisalY((Uint8List, int, int) a) {
  final (rgba, w, h) = a;
  var best = -1;
  for (var x = (w * 0.45).round(); x <= (w * 0.55).round(); x++) {
    for (var y = h - 1; y >= 0; y--) {
      if (rgba[(y * w + x) * 4 + 3] > 128) {
        if (y > best) best = y;
        break;
      }
    }
  }
  return best;
}

/// 환자 사진에서 윗니 절단끝 높이 찾기 (0~1). 입 가운데 세로 띠의 줄별 밝기를 위에서부터 보며,
/// 밝은 치아를 지난 뒤 밝기가 뚝 떨어지는 첫 줄(윗니·아랫니 사이 그늘 또는 입 안) = 절단끝. 못 찾으면 -1
double upperIncisalEdge((Uint8List, int, int, List<Offset>, double) a) {
  final (rgba, w, h, poly, midX) = a;
  var minY = 1.0, maxY = 0.0;
  for (final p in poly) {
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }
  final y0 = (minY * h).floor(), y1 = (maxY * h).ceil();
  final x0 = ((midX - 0.025) * w).round(), x1 = ((midX + 0.025) * w).round();
  final rows = <double>[];
  for (var y = y0; y <= y1; y++) {
    var s = 0.0, n = 0;
    for (var x = x0; x <= x1; x++) {
      if (x < 0 || x >= w || y < 0 || y >= h) continue;
      if (!_inPoly(x / w, y / h, poly)) continue;
      final i = (y * w + x) * 4;
      s += 0.3 * rgba[i] + 0.59 * rgba[i + 1] + 0.11 * rgba[i + 2];
      n++;
    }
    rows.add(n == 0 ? -1 : s / n);
  }
  var peak = 0.0;
  var sawTooth = false;
  for (var i = 0; i < rows.length; i++) {
    final l = rows[i];
    if (l < 0) continue;
    if (l > peak) peak = l;
    if (l > 95) sawTooth = true; // 누렇고 어두운 치아도 (실제 사진에서 110~150)
    if (sawTooth &&
        i + 1 < rows.length &&
        l < peak * 0.82 &&
        rows[i + 1] >= 0 &&
        rows[i + 1] < peak * 0.85) {
      final y = (y0 + i) / h;
      // 입 높이의 25~85% 안에서만 믿음
      final t = (y - minY) / math.max(1e-6, maxY - minY);
      return (t > 0.25 && t < 0.85) ? y : -1;
    }
  }
  return -1;
}

// -----------------------------------------------------------------------------
// 📷 사진 조명에 맞추기 (2026.11.27-w): 라이브러리(스튜디오 플래시 사진)를 환자 사진의 밝기·대비·색감에
//   맞춰서 '붙인 티'를 줄임. 미백 느낌은 [whiten] 만큼 남김.
// -----------------------------------------------------------------------------

typedef ToothStats = ({double r, double g, double b, double lum, double sd});

/// 환자 사진 입술 안 치아(채도 낮고 밝은 곳)의 평균색·밝기·밝기 퍼짐. 치아가 거의 없으면 null
ToothStats? patientTeethStats((Uint8List, int, int, List<Offset>) a) {
  final (rgba, w, h, poly) = a;
  var minY = 1.0, maxY = 0.0;
  for (final p in poly) {
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }
  var sr = 0.0, sg = 0.0, sb = 0.0, sl = 0.0, sl2 = 0.0;
  var n = 0;
  final step = math.max(1, (w / 600).round());
  for (var y = (minY * h).floor(); y <= (maxY * h).ceil() && y < h; y += step) {
    for (var x = 0; x < w; x += step) {
      if (!_inPoly(x / w, y / h, poly)) continue;
      final i = (y * w + x) * 4;
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      final lum = 0.3 * r + 0.59 * g + 0.11 * b;
      final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
      final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
      if (sat >= 0.34 || lum <= 70) continue;
      sr += r;
      sg += g;
      sb += b;
      sl += lum;
      sl2 += lum * lum;
      n++;
    }
  }
  if (n < 30) return null;
  final m = sl / n;
  return (
    r: sr / n,
    g: sg / n,
    b: sb / n,
    lum: m,
    sd: math.sqrt(math.max(0, sl2 / n - m * m)),
  );
}

/// 라이브러리 RGBA 를 환자 사진 조명에 맞춤: 치아 밝기 평균 = 환자 치아 × (1+[whiten]) (최대 232),
/// 밝기 퍼짐(대비) = 환자 쪽에 가깝게, 색감은 환자 쪽으로 60%. 잇몸 등 치아 아닌 곳은 밝기만 절반 맞춤
Uint8List toneMatch((Uint8List, ToothStats, double) a) {
  final (rgba, pat, whiten) = a;
  var sl = 0.0, sl2 = 0.0, sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final w = toothWeight(rgba[i], rgba[i + 1], rgba[i + 2]);
    if (w < 0.5) continue;
    final l = 0.3 * rgba[i] + 0.59 * rgba[i + 1] + 0.11 * rgba[i + 2];
    sl += l * w;
    sl2 += l * l * w;
    sr += rgba[i] * w;
    sg += rgba[i + 1] * w;
    sb += rgba[i + 2] * w;
    sw += w;
  }
  final out = Uint8List.fromList(rgba);
  if (sw < 1) return out;
  final mL = sl / sw, sdL = math.sqrt(math.max(1, sl2 / sw - mL * mL));
  final tL = math.min(232.0, pat.lum * (1 + whiten) + 8);
  final kC = (pat.sd / sdL).clamp(0.7, 1.1); // 대비
  // 색감: 환자 치아 색 비율 쪽으로 60%
  double ratio(double c, double l) => c / math.max(1, l);
  final tr = 1 + (ratio(pat.r, pat.lum) / ratio(sr / sw, mL) - 1) * 0.6;
  final tg = 1 + (ratio(pat.g, pat.lum) / ratio(sg / sw, mL) - 1) * 0.6;
  final tb = 1 + (ratio(pat.b, pat.lum) / ratio(sb / sw, mL) - 1) * 0.6;
  final gainOther = 1 + (tL / mL - 1) * 0.5;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] == 0) continue;
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final l = math.max(1.0, 0.3 * r + 0.59 * g + 0.11 * b);
    final w = toothWeight(r, g, b);
    final lt = (l - mL) * kC + tL; // 치아로 맞춘 밝기
    final kT = lt / l;
    final k = kT * w + gainOther * (1 - w);
    out[i] = (r * k * (1 + (tr - 1) * w)).round().clamp(0, 255);
    out[i + 1] = (g * k * (1 + (tg - 1) * w)).round().clamp(0, 255);
    out[i + 2] = (b * k * (1 + (tb - 1) * w)).round().clamp(0, 255);
  }
  return out;
}
