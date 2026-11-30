import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../app_theme.dart';
import '../privacy/mouth_finder.dart';
import 'library_screen.dart' show LibraryResult, debugLibraryLips;
import '../cast/cast_service.dart';
import 'smile_library.dart';

// -----------------------------------------------------------------------------
// 😁 스마일 라이브러리로 만들기 (DTS PRO Instant Smiles 방식)
//   ① 라이브러리 사진 고르기  ② 초록·파란 점을 환자의 양쪽 견치 끝에 끌어 놓기 → 자동으로 크기·기울기
//   ③ 길이·투명도 막대, 두 손가락 확대  ④ 입술 안쪽만 보이게  ⑤ [완성] (+ 선택: AI 로 조명만)
// -----------------------------------------------------------------------------

/// 테스트용: 추가할 사진 (null 이면 갤러리)
Uint8List? debugSmileImport;

class SmileLibraryScreen extends StatefulWidget {
  const SmileLibraryScreen({
    super.key,
    required this.image,
    required this.imageSize,
    this.gums = true,
  });
  final Uint8List image;
  final Size imageSize;

  /// 잇몸도 넣을지 (미소 사진처럼 잇몸이 안 보이는 사진이면 false 로 시작)
  final bool gums;
  @override
  State<SmileLibraryScreen> createState() => _SmileLibraryScreenState();
}

class _SmileLibraryScreenState extends State<SmileLibraryScreen> {
  ui.Image? _img;
  List<Offset>? _lips;
  bool _clip = true,
      _ai = true,
      _busy = false; // 스마일 라이브러리는 실제 사진이라 AI 다듬기 기본 끔
  double _opacity = 1, _length = 1, _width = 1;
  String? _shade; // null = 원래 색
  double _shadeK = 0.8;
  ui.Image? _shown; // 쉐이드를 입힌 라이브러리 사진 (없으면 원래 사진)
  String _shownKey = '';
  int _recolorSeq = 0;
  List<SmileLib> _libs = kSmileLibs;
  SmileLib _lib = kSmileLibs.first;
  final Map<String, ui.Image> _libImg = {};
  final Map<String, ui.Image> _libNoGum = {}; // 잇몸 뺀 (치아만)
  late bool _gums = widget.gums;
  bool _fitDone = false, _userMoved = false;
  bool _real = true; // 📷 사진 조명에 맞추기 (밝기·대비·색감·흐림·입꼬리 그늘)
  ToothStats? _pat; // 환자 치아 밝기
  String _fitNote = '';
  late Offset _p, _q; // 환자 사진 위 기준점 (픽셀): 화면 왼쪽·오른쪽 견치 끝
  // 보기
  double _z = 1;
  Offset _pan = Offset.zero;
  Size _vw = Size.zero;
  bool _autoZoomed = false;

  @override
  void initState() {
    super.initState();
    final s = widget.imageSize;
    _p = Offset(s.width * 0.42, s.height * 0.55);
    _q = Offset(s.width * 0.58, s.height * 0.55);
    decodeImageFromList(widget.image).then((v) {
      if (mounted) setState(() => _img = v);
      _publish();
      _autoFit();
    });
    SmileRemote._live = this;
    _loadLib(_lib);
    _findLips();
    SmileLibStore.list().then((c) {
      if (mounted && c.isNotEmpty)
        setState(() => _libs = [...kSmileLibs, ...c]);
    });
  }

  @override
  void dispose() {
    if (identical(SmileRemote._live, this)) SmileRemote._live = null;
    SmileRemote.onClose?.call();
    CastService.instance.put('libView', null); // PC 창 닫기
    _pubTimer?.cancel();
    _shown?.dispose();
    _img?.dispose();
    for (final i in [..._libImg.values, ..._libNoGum.values]) {
      i.dispose();
    }
    super.dispose();
  }

  /// 스마일 고르기: 아직 손으로 옮기지 않았으면 그 사진에 맞춰 길이를 다시 자동으로
  void _pickLib(SmileLib l) {
    setState(() {
      _lib = l;
      if (!_userMoved) {
        _fitDone = false;
        _length = 1;
      }
    });
    _loadLib(l);
  }

  Future<void> _loadLib(SmileLib l) async {
    if (_libImg.containsKey(l.id)) {
      _recolor();
      _publish();
      _autoFit();
      return;
    }
    final raw = await decodeUi(await l.bytes());
    // 절단끝 아래 어두운 입 안 → 투명 (환자 원래 아랫니가 보이게)
    final bd = await raw.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = raw.width, h = raw.height;
    raw.dispose();
    final px = await compute(clearBelowTeeth, (bd!.buffer.asUint8List(), w, h));
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, c.complete);
    final im = await c.future;
    if (!mounted) return;
    setState(() => _libImg[l.id] = im);
    _recolor();
    _publish();
    _autoFit();
  }

  Future<void> _findLips() async {
    final poly = debugLibraryLips != null
        ? debugLibraryLips!()
        : await MouthFinder.lips(widget.image);
    if (!mounted) return;
    if (poly == null || poly.length < 3) {
      setState(() => _clip = false);
      return;
    }
    var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
    for (final p in poly) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    final s = widget.imageSize;
    final w = maxX - minX, h = maxY - minY;
    setState(() {
      _lips = poly;
      // 견치 끝 첫 자리: 입 폭의 20%·80%, 입 높이의 55%
      _p = Offset((minX + w * 0.15) * s.width, (minY + h * 0.55) * s.height);
      _q = Offset((minX + w * 0.85) * s.width, (minY + h * 0.55) * s.height);
    });
    _zoomToMouth(Rect.fromLTRB(minX, minY, maxX, maxY));
    _autoFit();
  }

  /// 🤖 처음 한 번: 잇몸이 안 보이는 사진이면 치아만, 중절치 끝이 아랫입술에 잘리지 않게 길이 줄이기
  Future<void> _autoFit() async {
    final im = _img, lips = _lips, li = _libImg[_lib.id];
    if (_fitDone || _userMoved || im == null || lips == null || li == null)
      return;
    _fitDone = true;
    final notes = <String>[];
    // ① 잇몸이 보이는지
    final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
    _pat = await compute(patientTeethStats, (
      bd!.buffer.asUint8List(),
      im.width,
      im.height,
      lips,
    ));
    if (!mounted) return;
    final gr = await compute(gumRatio, (
      bd.buffer.asUint8List(),
      im.width,
      im.height,
      lips,
    ));
    if (!mounted) return;
    // 입 모양: 옆으로 길고 위아래가 좁으면(세로/가로 < 0.42) 미소 사진, 크게 벌어지면 개구기 사진
    final sz = widget.imageSize;
    var lx0 = 1.0, lx1 = 0.0, ly0 = 1.0, ly1 = 0.0;
    for (final q in lips) {
      lx0 = math.min(lx0, q.dx);
      lx1 = math.max(lx1, q.dx);
      ly0 = math.min(ly0, q.dy);
      ly1 = math.max(ly1, q.dy);
    }
    final openRatio =
        (ly1 - ly0) * sz.height / math.max(1, (lx1 - lx0) * sz.width);
    final smileShape = openRatio < 0.42;
    // 미소 사진은 잇몸이 아주 많이 보일 때(25%↑, 거미 스마일)만 잇몸 넣기 — 입술 색이 섞여 잘못 세는 것 방지
    final gums = smileShape ? gr >= 0.25 : gr >= 0.10;
    if (gums != _gums) setState(() => _gums = gums);
    notes.add(
      gums
          ? '잇몸이 보이는 사진 → 잇몸 넣기'
          : (smileShape ? '미소 사진 → 치아만 (잇몸은 원래대로)' : '잇몸이 안 보이는 사진 → 치아만'),
    );
    await _recolor();
    // ② 길이: 라이브러리 중절치 끝을 환자 원래 윗니 절단끝(+입 높이 5%)에 맞춤.
    //    못 찾으면 아랫입술 안쪽선보다 입 높이 8% 위까지 (넘으면 줄임) — 아랫입술에 잘리지 않게
    final lb = await li.toByteData(format: ui.ImageByteFormat.rawRgba);
    final iy = await compute(incisalY, (
      lb!.buffer.asUint8List(),
      li.width,
      li.height,
    ));
    if (!mounted || iy < 0) return;
    final s = widget.imageSize;
    var minY = 1.0, maxY = 0.0;
    var lowAtMid = 0.0;
    final midX = ((_p.dx + _q.dx) / 2) / s.width;
    for (final p in lips) {
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
      if ((p.dx - midX).abs() < 0.06 && p.dy > lowAtMid) lowAtMid = p.dy;
    }
    if (lowAtMid <= 0) lowAtMid = maxY;
    final openH = maxY - minY;
    final edge = await compute(upperIncisalEdge, (
      bd.buffer.asUint8List(),
      im.width,
      im.height,
      lips,
      midX,
    ));
    if (!mounted) return;
    final limit = (lowAtMid - openH * 0.08) * s.height;
    final target = edge > 0
        ? math.min(limit, (edge + openH * 0.05) * s.height)
        : limit;
    final anchorLibY = (_lib.a.dy + _lib.b.dy) / 2 * li.height;
    final dLib = iy - anchorLibY;
    final libDist = ((_lib.b - _lib.a).dx * li.width).abs();
    final sc = (_q - _p).distance / math.max(1, libDist) * _width;
    final anchorY = (_p.dy + _q.dy) / 2;
    if (dLib > 0) {
      if (edge > 0) {
        // 원래 윗니 끝을 찾음 → 길이는 그대로, 라이브러리를 위아래로 옮겨 중절치 끝을 거기에 (잇몸 쪽은 윗입술 밑으로)
        final dy = (target - dLib * sc * _length) - anchorY;
        if (dy.abs() > 1) {
          setState(() {
            _p = _p.translate(0, dy);
            _q = _q.translate(0, dy);
          });
        }
        notes.add('원래 윗니 끝 높이에 맞춤');
      } else if (anchorY + dLib * sc * _length > limit) {
        // 못 찾음 → 아랫입술에 잘리지 않게 길이 줄이기
        final len = ((limit - anchorY) / (dLib * sc)).clamp(0.7, 1.0);
        setState(() => _length = len);
        notes.add('아랫입술에 잘리지 않게 길이 ${(len * 100).round()}%');
      }
    }
    if (mounted) setState(() => _fitNote = '🤖 자동: ${notes.join(' · ')}');
    _publish();
  }

  // ---- 보기 ----
  double get _k {
    final s = widget.imageSize;
    if (_vw.isEmpty) return 1;
    return math.min(_vw.width / s.width, _vw.height / s.height);
  }

  Offset get _o0 {
    final s = widget.imageSize;
    return Offset(
      (_vw.width - s.width * _k) / 2,
      (_vw.height - s.height * _k) / 2,
    );
  }

  Offset _toImage(Offset sc) => ((sc - _pan) / _z - _o0) / _k;
  Offset _toScreen(Offset ip) => _pan + (_o0 + ip * _k) * _z;

  void _zoomToMouth(Rect b) {
    if (_vw.isEmpty || _autoZoomed) return;
    _autoZoomed = true;
    final s = widget.imageSize;
    final z = (0.7 * _vw.width / math.max(1, b.width * s.width * _k)).clamp(
      1.0,
      6.0,
    );
    final mc = Offset(b.center.dx * s.width, b.center.dy * s.height);
    setState(() {
      _z = z;
      _pan = Offset(_vw.width / 2, _vw.height / 2) - (_o0 + mc * _k) * _z;
    });
  }

  void _zoomAt(Offset f, double z) {
    final ip = _toImage(f);
    _z = z.clamp(1.0, 10.0);
    _pan = f - (_o0 + ip * _k) * _z;
  }

  Path? _clipPath() {
    final l = _lips;
    if (!_clip || l == null) return null;
    final s = widget.imageSize;
    return Path()..addPolygon([
      for (final p in l) Offset(p.dx * s.width, p.dy * s.height),
    ], true);
  }

  Float64List? _matrix() {
    final li = _libImg[_lib.id];
    if (li == null) return null;
    final w = li.width.toDouble(), h = li.height.toDouble();
    // 폭: 두 점의 가운데를 기준으로 좌우로만 넓히거나 좁힘
    final mid = (_p + _q) / 2, half = (_q - _p) / 2 * _width;
    return smileMatrix(
      a: Offset(_lib.a.dx * w, _lib.a.dy * h),
      b: Offset(_lib.b.dx * w, _lib.b.dy * h),
      p: mid - half,
      q: mid + half,
      length: _length,
    );
  }

  /// 쉐이드 입히기 (치아만, 따로 계산 → 바뀔 때마다)
  /// 지금 그릴 라이브러리 바탕 (잇몸 넣기 / 치아만)
  ui.Image? get _base => _gums ? _libImg[_lib.id] : _libNoGum[_lib.id];

  /// 치아만 사진 만들기 (처음 한 번)
  Future<void> _ensureNoGum() async {
    if (_gums || _libNoGum.containsKey(_lib.id)) return;
    final src = _libImg[_lib.id];
    if (src == null) return;
    final id = _lib.id;
    final bd = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
    final px = await compute(removeGums, (
      bd!.buffer.asUint8List(),
      src.width,
      src.height,
    ));
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      px,
      src.width,
      src.height,
      ui.PixelFormat.rgba8888,
      c.complete,
    );
    final im = await c.future;
    if (!mounted) {
      im.dispose();
      return;
    }
    setState(() => _libNoGum[id] = im);
  }

  Future<void> _recolor() async {
    await _ensureNoGum();
    if (!mounted) return;
    final li = _base;
    final pat = _real ? _pat : null;
    final key =
        '${_lib.id}|$_gums|$_shade|${_shadeK.toStringAsFixed(2)}|${pat != null}';
    if (li == null || key == _shownKey) return;
    final seq = ++_recolorSeq;
    final target = libShadeRgb(_shade);
    if ((target == null || _shadeK <= 0.01) && pat == null) {
      setState(() {
        _shown?.dispose();
        _shown = null;
        _shownKey = key;
      });
      _publish();
      return;
    }
    final bd = await li.toByteData(format: ui.ImageByteFormat.rawRgba);
    var out = bd!.buffer.asUint8List();
    // 📷 먼저 환자 사진 조명에 맞추고(미백 15% 남김), 쉐이드를 고르면 그 위에 색
    if (pat != null) out = await compute(toneMatch, (out, pat, 0.15));
    if (target != null && _shadeK > 0.01) {
      out = await compute(recolorTeeth, (out, target, _shadeK));
    }
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      out,
      li.width,
      li.height,
      ui.PixelFormat.rgba8888,
      c.complete,
    );
    final im = await c.future;
    if (!mounted || seq != _recolorSeq) {
      im.dispose();
      return;
    }
    setState(() {
      _shown?.dispose();
      _shown = im;
      _shownKey = key;
    });
    _publish();
  }

  void _paintLib(Canvas c, {double opacity = 1, bool onBlack = false}) {
    final li = (_shown != null && _shownKey.startsWith('${_lib.id}|$_gums|'))
        ? _shown
        : _base;
    final m = _matrix();
    if (li == null || m == null) return;
    c.save();
    final clip = _clipPath();
    if (clip != null) c.clipPath(clip);
    final real = _real && !onBlack;
    if (real) c.saveLayer(null, Paint());
    c.save();
    c.transform(m);
    // 환자 사진만큼 아주 살짝 흐리게 (사진 픽셀로 0.7 → 라이브러리 픽셀로 바꿔서)
    final sc = m[0].abs() + m[1].abs();
    final sigma = real ? (0.7 / math.max(0.02, sc)) : 0.0;
    c.drawImage(
      li,
      Offset.zero,
      Paint()
        ..filterQuality = FilterQuality.high
        ..imageFilter = sigma > 0.05
            ? ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)
            : null
        ..color = Color.fromRGBO(0, 0, 0, onBlack ? 1 : opacity),
    );
    c.restore();
    if (real) {
      // 입꼬리 쪽(볼 그늘)·윗입술 아래 그늘 — 그려진 치아 위에만 (srcATop)
      final b = _mouthRect();
      if (b != null) {
        c.drawRect(
          b.inflate(4),
          Paint()
            ..blendMode = BlendMode.srcATop
            ..shader = ui.Gradient.linear(
              b.centerLeft,
              b.centerRight,
              const [
                Color(0x8C000000),
                Color(0x38000000),
                Color(0x00000000),
                Color(0x00000000),
                Color(0x38000000),
                Color(0x8C000000),
              ],
              const [0, 0.17, 0.34, 0.66, 0.83, 1],
            ),
        );
        c.drawRect(
          b.inflate(4),
          Paint()
            ..blendMode = BlendMode.srcATop
            ..shader = ui.Gradient.linear(
              b.topCenter,
              Offset(b.center.dx, b.top + b.height * 0.3),
              const [Color(0x59000000), Color(0x00000000)],
            ),
        );
      }
      c.restore();
    }
    c.restore();
  }

  /// 입술 안쪽 사각형 (사진 픽셀)
  Rect? _mouthRect() {
    final l = _lips;
    if (l == null) return null;
    final s = widget.imageSize;
    var x0 = 1.0, x1 = 0.0, y0 = 1.0, y1 = 0.0;
    for (final p in l) {
      x0 = math.min(x0, p.dx);
      x1 = math.max(x1, p.dx);
      y0 = math.min(y0, p.dy);
      y1 = math.max(y1, p.dy);
    }
    return Rect.fromLTRB(
      x0 * s.width,
      y0 * s.height,
      x1 * s.width,
      y1 * s.height,
    );
  }

  Future<Uint8List> _render(bool mask) async {
    final im = _img!;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    if (mask) {
      c.drawRect(
        Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
        Paint()..color = Colors.black,
      );
      _paintLib(c, onBlack: true);
    } else {
      c.drawImage(im, Offset.zero, Paint());
      _paintLib(c);
    }
    final out = await rec.endRecording().toImage(im.width, im.height);
    final bd = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
    out.dispose();
    return compute((a) {
      final m = img.Image.fromBytes(
        width: a.$1,
        height: a.$2,
        bytes: a.$3.buffer,
        numChannels: 4,
      );
      if (!a.$4) return img.encodeJpg(m, quality: 93);
      // 마스크: 라이브러리의 치아·잇몸(어둡지 않은 곳)만 흰색 → AI 가 어두운 입 안으로 치아를 늘리지 못하게
      final g = img.Image(width: a.$1, height: a.$2, numChannels: 1);
      for (final p in m) {
        final l = 0.3 * p.r + 0.59 * p.g + 0.11 * p.b;
        if (l > 45) g.setPixelR(p.x, p.y, 255);
      }
      return img.encodePng(g);
    }, (im.width, im.height, bd!, mask));
  }

  Future<void> _done() async {
    if (_img == null || _libImg[_lib.id] == null || _busy) return;
    setState(() => _busy = true);
    try {
      final jpg = await _render(false);
      final mask = await _render(true);
      if (!mounted) return;
      Navigator.pop<LibraryResult>(context, (
        image: jpg,
        mask: mask,
        aiBlend: _ai,
        lips: _lips, // AI 다듬기 때 입술 안 전체를 AI 로 (입술 밖은 그대로)
        form: '스마일 ${_lib.name}',
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('합성하지 못했습니다 ($e)')));
      }
    }
  }

  // ---- 🖥 PC 에서 조작 (태블릿이 계산, PC 에는 입 주변 미리보기를 보냄) ----
  Timer? _pubTimer;
  bool _thumbsSent = false;

  /// 지금 상태를 PC 로 (0.25초에 한 번만)
  void _publish() {
    if (!CastService.instance.connected) return;
    _pubTimer?.cancel();
    _pubTimer = Timer(const Duration(milliseconds: 250), _publishNow);
  }

  Rect _previewRect() {
    final s = widget.imageSize;
    final l = _lips;
    Rect r;
    if (l != null) {
      var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
      for (final p in l) {
        minX = math.min(minX, p.dx);
        maxX = math.max(maxX, p.dx);
        minY = math.min(minY, p.dy);
        maxY = math.max(maxY, p.dy);
      }
      r = Rect.fromLTRB(
        minX * s.width,
        minY * s.height,
        maxX * s.width,
        maxY * s.height,
      );
    } else {
      final mid = (_p + _q) / 2, d = (_q - _p).distance;
      r = Rect.fromCenter(center: mid, width: d * 1.6, height: d * 0.8);
    }
    final w = math.max(r.width * 1.8, r.height * 2.6);
    final big = Rect.fromCenter(center: r.center, width: w, height: w * 0.6);
    return big.intersect(Offset.zero & s);
  }

  Future<void> _publishNow() async {
    final im = _img;
    if (!mounted || im == null) return;
    final s = widget.imageSize;
    if (!_thumbsSent) {
      _thumbsSent = true;
      final th = <String, String>{};
      for (final l in _libs) {
        try {
          th[l.id] = await jpegBase64(
            await l.bytes(),
            maxSide: 200,
            quality: 70,
          );
        } catch (_) {}
      }
      CastService.instance.put('libThumbs', th);
    }
    // 입 주변만 잘라 미리보기 (긴 변 960)
    final cr = _previewRect();
    final k = 960 / math.max(cr.width, cr.height);
    final w = math.max(1, (cr.width * k).round()),
        h = math.max(1, (cr.height * k).round());
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(k);
    c.translate(-cr.left, -cr.top);
    c.drawImage(im, Offset.zero, Paint());
    _paintLib(c, opacity: _opacity);
    final out = await rec.endRecording().toImage(w, h);
    final bd = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    if (!mounted) return;
    final jpg = await jpegBase64(
      bd!.buffer.asUint8List(),
      maxSide: 960,
      quality: 82,
    );
    if (!mounted) return;
    List<double> n(Offset o) => [o.dx / s.width, o.dy / s.height];
    CastService.instance.put('libView', {
      'open': true,
      'libs': [
        for (final l in _libs) {'id': l.id, 'n': l.name},
      ],
      'cur': _lib.id,
      'shades': [for (final x in kLibShades) x.$1],
      'shade': _shade,
      'shadeK': _shadeK,
      'width': _width,
      'length': _length,
      'opacity': _opacity,
      'ai': _ai,
      'gums': _gums,
      'real': _real,
      'fit': _fitNote,
      'clip': _clip,
      'lips': _lips != null,
      'crop': [
        cr.left / s.width,
        cr.top / s.height,
        cr.right / s.width,
        cr.bottom / s.height,
      ],
      'p': n(_p),
      'q': n(_q),
      'img': jpg,
      'busy': _busy,
    });
  }

  /// PC 명령 → 이 화면 (처리했으면 true)
  bool _remote(String t, Object? v) {
    final s = widget.imageSize;
    double? d(Object? x) => x is num ? x.toDouble() : null;
    switch (t) {
      case 'libPick':
        final l = _libs.where((x) => x.id == v).firstOrNull;
        if (l == null) return true;
        _pickLib(l);
      case 'libShade':
        setState(
          () => _shade = v is String && libShadeRgb(v) != null ? v : null,
        );
        _recolor();
      case 'libShadeK':
        if (d(v) != null) setState(() => _shadeK = d(v)!.clamp(0.0, 1.0));
        _recolor();
      case 'libWidth':
        if (d(v) != null) setState(() => _width = d(v)!.clamp(0.8, 1.25));
      case 'libLength':
        if (d(v) != null) setState(() => _length = d(v)!.clamp(0.7, 1.4));
      case 'libOpacity':
        if (d(v) != null) setState(() => _opacity = d(v)!.clamp(0.2, 1.0));
      case 'libReal':
        setState(() => _real = v == true);
        _recolor();
      case 'libGums':
        setState(() => _gums = v == true);
        _recolor();
      case 'libAi':
        setState(() => _ai = v == true);
      case 'libClip':
        if (_lips != null) setState(() => _clip = v == true);
      case 'libPoint': // {i: 1 초록 / 2 파랑, x, y} (사진 전체 기준 0~1)
        _userMoved = true;
        if (v is Map && d(v['x']) != null && d(v['y']) != null) {
          final o = Offset(d(v['x'])! * s.width, d(v['y'])! * s.height);
          setState(() => v['i'] == 2 ? _q = o : _p = o);
        }
      case 'libMove': // {dx, dy} (사진 전체 기준 0~1)
        _userMoved = true;
        if (v is Map && d(v['dx']) != null && d(v['dy']) != null) {
          final o = Offset(d(v['dx'])! * s.width, d(v['dy'])! * s.height);
          setState(() {
            _p += o;
            _q += o;
          });
        }
      case 'libDone':
        _done();
        return true;
      case 'libCancel':
        Navigator.of(context).maybePop();
        return true;
      default:
        return false;
    }
    _publish();
    return true;
  }

  // ---- 내 스마일 사진 추가 ----
  Future<void> _addCustom() async {
    Uint8List? b = debugSmileImport;
    if (b == null) {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 92,
      );
      if (x == null) return;
      b = await x.readAsBytes();
    }
    if (!mounted) return;
    final r = await Navigator.of(context)
        .push<({Offset a, Offset b, String name})>(
          MaterialPageRoute(builder: (_) => _AnchorPicker(image: b!)),
        );
    if (r == null || !mounted) return;
    final jpg = await compute((x) {
      final im = img.decodeImage(x);
      return im == null
          ? x
          : img.encodeJpg(img.bakeOrientation(im), quality: 92);
    }, b);
    final lib = await SmileLibStore.add(r.name, jpg, r.a, r.b);
    if (!mounted) return;
    setState(() {
      _libs = [..._libs, lib];
      _lib = lib;
    });
    await _loadLib(lib);
  }

  Future<void> _delete(SmileLib l) async {
    if (!l.custom) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('\'${l.name}\' 지울까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('지우기'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await SmileLibStore.delete(l);
    if (!mounted) return;
    setState(() {
      _libs = _libs.where((x) => x.id != l.id).toList();
      if (_lib.id == l.id) _lib = kSmileLibs.first;
    });
  }

  // ---- 끌기 ----
  int _drag = 0; // 0 전체, 1 초록, 2 파랑, 3 확대
  Offset? _last;
  double _startZ = 1;
  Offset _startImg = Offset.zero;

  void _start(ScaleStartDetails d) {
    _last = d.localFocalPoint;
    if (d.pointerCount > 1) {
      _drag = 3;
      _startZ = _z;
      _startImg = _toImage(d.localFocalPoint);
      return;
    }
    final dp = (_toScreen(_p) - d.localFocalPoint).distance;
    final dq = (_toScreen(_q) - d.localFocalPoint).distance;
    _drag = math.min(dp, dq) < 36 ? (dp <= dq ? 1 : 2) : 0;
  }

  void _update(ScaleUpdateDetails d) {
    if (d.pointerCount > 1 || _drag == 3) {
      if (_drag != 3) {
        _drag = 3;
        _startZ = _z;
        _startImg = _toImage(d.localFocalPoint);
      }
      setState(() {
        _z = (_startZ * d.scale).clamp(1.0, 10.0);
        _pan = d.localFocalPoint - (_o0 + _startImg * _k) * _z;
      });
      return;
    }
    _userMoved = true;
    final dl = (d.localFocalPoint - (_last ?? d.localFocalPoint)) / (_k * _z);
    _last = d.localFocalPoint;
    setState(() {
      if (_drag != 2) _p += dl;
      if (_drag != 1) _q += dl;
    });
  }

  @override
  Widget build(BuildContext context) {
    _publish(); // 화면이 바뀔 때마다 PC 미리보기도 (0.25초에 한 번)
    final s = widget.imageSize;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final viewer = LayoutBuilder(
      builder: (ctx, box) {
        final vs = Size(box.maxWidth, box.maxHeight);
        if (vs != _vw) {
          _vw = vs;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final l = _lips;
            if (!mounted || l == null) return;
            var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
            for (final p in l) {
              minX = math.min(minX, p.dx);
              maxX = math.max(maxX, p.dx);
              minY = math.min(minY, p.dy);
              maxY = math.max(maxY, p.dy);
            }
            _zoomToMouth(Rect.fromLTRB(minX, minY, maxX, maxY));
          });
        }
        final k = _k, o0 = _o0;
        return ClipRect(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: _start,
            onScaleUpdate: _update,
            onScaleEnd: (_) => _drag = 0,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  child: Transform(
                    transform: Matrix4.identity()
                      ..translateByDouble(_pan.dx, _pan.dy, 0, 1)
                      ..scaleByDouble(_z, _z, 1, 1)
                      ..translateByDouble(o0.dx, o0.dy, 0, 1),
                    child: SizedBox(
                      width: s.width * k,
                      height: s.height * k,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(
                            widget.image,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                          ),
                          CustomPaint(
                            painter: _Overlay(
                              (c) => _paintLib(c, opacity: _opacity),
                              k,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                for (final (pt, col) in [
                  (_p, const Color(0xFF16C784)),
                  (_q, const Color(0xFF1E6BFF)),
                ])
                  Positioned(
                    left: _toScreen(pt).dx - 11,
                    top: _toScreen(pt).dy - 11,
                    child: IgnorePointer(
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: col,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: const [
                            BoxShadow(blurRadius: 3, color: Colors.black54),
                          ],
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  right: 8,
                  top: 8,
                  child: Column(
                    children: [
                      _zbtn(
                        Icons.add,
                        '확대',
                        () => setState(
                          () => _zoomAt(
                            Offset(_vw.width / 2, _vw.height / 2),
                            _z * 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _zbtn(
                        Icons.remove,
                        '축소',
                        () => setState(
                          () => _zoomAt(
                            Offset(_vw.width / 2, _vw.height / 2),
                            _z / 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _zbtn(
                        Icons.fit_screen_rounded,
                        '사진 전체',
                        () => setState(() {
                          _z = 1;
                          _pan = Offset.zero;
                        }),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 8,
                  bottom: 8,
                  right: 60,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '🟢🔵 점을 양쪽 견치 끝에 끌어 놓기 · 점 밖을 끌면 전체 이동 · 두 손가락: 확대 ${(_z * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('😁 스마일 라이브러리'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: _img == null || _busy ? null : _done,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_rounded),
              label: const Text('완성'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: wide
            ? Row(
                children: [
                  Expanded(
                    child: ColoredBox(color: Colors.black, child: viewer),
                  ),
                  SizedBox(width: 360, child: _panel()),
                ],
              )
            : Column(
                children: [
                  Expanded(
                    child: ColoredBox(color: Colors.black, child: viewer),
                  ),
                  SizedBox(height: 330, child: _panel()),
                ],
              ),
      ),
    );
  }

  Widget _zbtn(IconData i, String tip, VoidCallback on) => Material(
    color: Colors.white,
    shape: const CircleBorder(),
    elevation: 2,
    child: IconButton(tooltip: tip, onPressed: on, icon: Icon(i)),
  );

  Widget _panel() => ListView(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
    children: [
      const Text('스마일 고르기', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final l in _libs)
            InkWell(
              key: ValueKey('smile_${l.id}'),
              onTap: () {
                _pickLib(l);
              },
              onLongPress: l.custom ? () => _delete(l) : null,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 100,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _lib.id == l.id ? AppColors.blue : AppColors.gray200,
                    width: _lib.id == l.id ? 2 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: 54,
                      width: 94,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: l.asset != null
                            ? Image.asset(l.asset!, fit: BoxFit.cover)
                            : FutureBuilder<Uint8List>(
                                future: l.bytes(),
                                builder: (_, s) => s.hasData
                                    ? Image.memory(s.data!, fit: BoxFit.cover)
                                    : const SizedBox(),
                              ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${l.custom ? '📁 ' : ''}${l.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: _lib.id == l.id
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          InkWell(
            onTap: _addCustom,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 100,
              height: 80,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.gray200),
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add_photo_alternate_rounded,
                    color: AppColors.blue,
                  ),
                  Text('＋ 케이스 사진', style: TextStyle(fontSize: 11.5)),
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      const Text(
        '기본 10장은 AI 로 만든 사진이에요 · 실제 완성 케이스 사진은 [＋ 케이스 사진] (길게 누르면 지우기)',
        style: TextStyle(fontSize: 11.5, color: AppColors.gray500),
      ),
      const SizedBox(height: 8),
      const Text('쉐이드 (치아 색만)', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          ChoiceChip(
            label: const Text('원래 색'),
            selected: _shade == null,
            onSelected: (_) {
              setState(() => _shade = null);
              _recolor();
            },
          ),
          for (final x in kLibShades)
            ChoiceChip(
              label: Text(x.$1),
              avatar: CircleAvatar(
                backgroundColor: Color.fromARGB(255, x.$2, x.$3, x.$4),
                radius: 7,
              ),
              selected: _shade == x.$1,
              onSelected: (_) {
                setState(() => _shade = x.$1);
                _recolor();
              },
            ),
        ],
      ),
      if (_shade != null)
        _slider('쉐이드 강도', _shadeK, 0.1, 1, (v) {
          setState(() => _shadeK = v);
          _recolor();
        }, '${(_shadeK * 100).round()}%'),
      if (_fitNote.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _fitNote,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.blueDeep,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      _slider(
        '폭',
        _width,
        0.8,
        1.25,
        (v) => setState(() => _width = v),
        '${(_width * 100).round()}%',
      ),
      _slider(
        '길이',
        _length,
        0.7,
        1.4,
        (v) => setState(() => _length = v),
        '${(_length * 100).round()}%',
      ),
      _slider(
        '투명도',
        _opacity,
        0.2,
        1,
        (v) => setState(() => _opacity = v),
        '${(_opacity * 100).round()}%',
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _real,
        onChanged: (v) {
          setState(() => _real = v);
          _recolor();
        },
        title: const Text('사진 조명에 맞추기 (자연스럽게)'),
        subtitle: const Text('환자 사진의 밝기·대비·색감·선명도에 맞추고 입꼬리·윗입술 그늘을 넣어요'),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _gums,
        onChanged: (v) {
          setState(() => _gums = v);
          _recolor();
        },
        title: const Text('잇몸도 넣기'),
        subtitle: const Text('미소 사진처럼 잇몸이 안 보이면 끄세요 (치아만 바뀌고 잇몸은 원래 사진 그대로)'),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _clip && _lips != null,
        onChanged: _lips == null ? null : (v) => setState(() => _clip = v),
        title: const Text('입술 안쪽에만 보이게'),
        subtitle: Text(
          _lips == null ? '입술을 자동으로 찾지 못했어요' : '입술 밖으로 나간 부분은 가려요',
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _ai,
        onChanged: (v) => setState(() => _ai = v),
        title: const Text('완성 후 AI 로 자연스럽게 (추천)'),
        subtitle: const Text(
          '진짜 치아 같은 질감·투명감·그늘을 입혀요 (치아 모양·길이는 배열한 그대로) · 인터넷 필요',
        ),
      ),
    ],
  );

  Widget _slider(
    String label,
    double v,
    double min,
    double max,
    ValueChanged<double> on,
    String shown,
  ) => Row(
    children: [
      SizedBox(
        width: 64,
        child: Text(label, style: const TextStyle(fontSize: 13)),
      ),
      Expanded(
        child: Slider(
          value: v.clamp(min, max),
          min: min,
          max: max,
          onChanged: on,
        ),
      ),
      SizedBox(
        width: 46,
        child: Text(shown, style: const TextStyle(fontSize: 12)),
      ),
    ],
  );
}

class _Overlay extends CustomPainter {
  const _Overlay(this.draw, this.k);
  final void Function(Canvas) draw;
  final double k;
  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.scale(k);
    draw(c);
    c.restore();
  }

  @override
  bool shouldRepaint(_Overlay o) => true;
}

/// 케이스 사진에 기준점 2개(양쪽 견치 끝) 찍기 + 이름
class _AnchorPicker extends StatefulWidget {
  const _AnchorPicker({required this.image});
  final Uint8List image;
  @override
  State<_AnchorPicker> createState() => _AnchorPickerState();
}

class _AnchorPickerState extends State<_AnchorPicker> {
  final List<Offset> _pts = []; // 0~1
  final _name = TextEditingController(text: '케이스 스마일');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('기준점 찍기'),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: _pts.length < 2
                ? null
                : () {
                    final a = _pts[0].dx <= _pts[1].dx ? _pts[0] : _pts[1];
                    final b = identical(a, _pts[0]) ? _pts[1] : _pts[0];
                    Navigator.pop(context, (
                      a: a,
                      b: b,
                      name: _name.text.trim().isEmpty
                          ? '케이스 스마일'
                          : _name.text.trim(),
                    ));
                  },
            child: const Text('저장'),
          ),
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text(
                _pts.length < 2
                    ? '사진에서 양쪽 견치 끝(뾰족한 끝)을 차례로 눌러 주세요 (${_pts.length}/2)'
                    : '좋아요! 이름을 정하고 [저장]',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '이름 (예: 라미네이트 A형)',
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (ctx, box) => Center(
              child: FutureBuilder<ui.Image>(
                future: decodeUi(widget.image),
                builder: (_, s) {
                  if (!s.hasData) return const CircularProgressIndicator();
                  final im = s.data!;
                  final k = math.min(
                    box.maxWidth / im.width,
                    box.maxHeight / im.height,
                  );
                  final w = im.width * k, h = im.height * k;
                  return GestureDetector(
                    onTapUp: (d) => setState(() {
                      if (_pts.length >= 2) _pts.clear();
                      _pts.add(
                        Offset(d.localPosition.dx / w, d.localPosition.dy / h),
                      );
                    }),
                    child: SizedBox(
                      width: w,
                      height: h,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Image.memory(widget.image, fit: BoxFit.fill),
                          ),
                          for (var i = 0; i < _pts.length; i++)
                            Positioned(
                              left: _pts[i].dx * w - 10,
                              top: _pts[i].dy * h - 10,
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == 0
                                      ? const Color(0xFF16C784)
                                      : const Color(0xFF1E6BFF),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// 🖥 PC 에서 스마일 라이브러리 화면 조작 (열려 있을 때만)
class SmileRemote {
  static _SmileLibraryScreenState? _live;
  static void Function()? onClose;
  static bool get open => _live != null;

  /// PC 명령을 열린 화면에 넘김 (처리했으면 true)
  static bool handle(String t, Object? v) => _live?._remote(t, v) ?? false;
}
