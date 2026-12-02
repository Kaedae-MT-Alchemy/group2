import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../theme/colors.dart';
import '../../theme/motion.dart';
import '../../theme/typography.dart';
import '../common/gradient_backdrop.dart';

/// Home hero art: an interactive 3D brain that thinks.
///
/// The brain is drawn as a wireframe of its folds (gyri and sulci), two
/// hemispheres with the fissure between them, the striped cerebellum and the
/// stem. A neural network sits on its surface: light pulses travel along the
/// connections and hop from node to node like a thought spreading, and the
/// consultancy's core ideas (Empathy, Trust ...) drift out of it and fade.
///
/// It turns to face the pointer, spins with a horizontal drag (with momentum)
/// and then eases back to a side view that sways gently. One ticker drives a
/// single CustomPainter, so a frame costs one repaint and no widget rebuilds.
/// With reduced motion a still side view is painted.
class KnowledgeNetwork extends StatefulWidget {
  const KnowledgeNetwork({super.key});

  @override
  State<KnowledgeNetwork> createState() => _KnowledgeNetworkState();
}

class _KnowledgeNetworkState extends State<KnowledgeNetwork>
    with SingleTickerProviderStateMixin {
  final _sim = _Simulation();
  final _frame = ValueNotifier<int>(0);
  late final _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _reduced = false;
  bool _dragging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = Motion.reduced(context);
    if (_reduced && _ticker.isActive) _ticker.stop();
    if (!_reduced && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _sim.step(dt);
    _frame.value++;
  }

  void _hover(Offset p) {
    _sim.pointer = p;
    if (_reduced) _frame.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = AppText.label.copyWith(color: AppColors.red, fontSize: 16);
    return GradientBackdrop(
      blobs: [
        Blob(
          alignment: const Alignment(0.6, -0.3),
          size: 760,
          color: AppColors.purple,
          opacity: AppColors.isDark ? 0.18 : 0.12,
        ),
        Blob(
          alignment: const Alignment(-0.9, 0.6),
          size: 620,
          opacity: AppColors.isDark ? 0.16 : 0.08,
        ),
        Blob(
          alignment: const Alignment(1.0, 0.9),
          size: 420,
          color: AppColors.yellow,
          opacity: AppColors.isDark ? 0.08 : 0.12,
        ),
      ],
      child: MouseRegion(
        opaque: false,
        cursor: _reduced
            ? MouseCursor.defer
            : _dragging
            ? SystemMouseCursors.grabbing
            : SystemMouseCursors.grab,
        onHover: (e) => _hover(e.localPosition),
        onExit: (_) => _sim.pointer = null,
        // Horizontal drags only, so vertical scrolling still scrolls the page.
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _reduced
              ? null
              : (_) => setState(() => _dragging = true),
          onHorizontalDragUpdate: _reduced
              ? null
              : (d) => _sim.drag(d.delta.dx),
          onHorizontalDragEnd: _reduced
              ? null
              : (d) {
                  _sim.release(d.velocity.pixelsPerSecond.dx);
                  setState(() => _dragging = false);
                },
          child: CustomPaint(
            size: Size.infinite,
            painter: _NetworkPainter(
              sim: _sim,
              repaint: _frame,
              link: AppColors.red,
              node: AppColors.purple,
              spark: AppColors.yellow,
              wordStyle: word,
            ),
          ),
        ),
      ),
    );
  }
}

/// The ideas that drift out of the brain.
const _concepts = [
  'Empathy',
  'Self-awareness',
  'Trust',
  'Feedback',
  'Leadership',
  'Resilience',
  'Curiosity',
  'Well-being',
  'Listening',
  'Courage',
];

/// A point in brain space: x runs front (-) to back (+), y top (-) to
/// bottom (+), z left (-) to right (+) hemisphere.
class _V3 {
  const _V3(this.x, this.y, this.z);
  final double x, y, z;
  _V3 operator +(_V3 o) => _V3(x + o.x, y + o.y, z + o.z);
  _V3 operator -(_V3 o) => _V3(x - o.x, y - o.y, z - o.z);
  _V3 operator *(double k) => _V3(x * k, y * k, z * k);
  double dot(_V3 o) => x * o.x + y * o.y + z * o.z;
  _V3 cross(_V3 o) =>
      _V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(dot(this));
  _V3 get unit {
    final l = length;
    return l == 0 ? this : this * (1 / l);
  }

  double dist2(_V3 o) => (this - o).dot(this - o);

  static _V3 lerp(_V3 a, _V3 b, double t) =>
      _V3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);
}

/// The brain's shape: built once and shared, since it never changes.
///
/// Each hemisphere is a dome described by two angles: [th] around the side
/// profile and [ph] from the outer side (0) to the middle (pi/2). A profile
/// function gives it a fuller frontal lobe, flatter crown, a temporal lobe
/// hanging at the front, a tapering back, a flat underside and room for the
/// cerebellum. The folds are the zero lines of a meandering pattern over the
/// surface, traced once with marching squares.
class _Brain {
  _Brain._() {
    _hemisphere(-1);
    _hemisphere(1);
    _cerebellum();
    _stem();
    segments = Float32List.fromList(_segs);
    _segs.clear();
  }

  static final instance = _Brain._();

  static const _lx = 1.0, _ly = 0.62, _lz = 0.8, _gap = 0.035;

  /// Fold lines as packed segments: ax, ay, az, bx, by, bz, nx, ny, nz, weight.
  late final Float32List segments;
  final _segs = <double>[];

  static _V3 base(double th, double ph, double side) {
    final s = math.sin(ph), c = math.cos(ph), st = math.sin(th);
    var x = _lx * math.cos(th) * s;
    var y = _ly * st * s;
    var z = _lz * c;
    // Frontal lobe fuller and taller, back tapering.
    y *= x < 0 ? 1 + 0.12 * -x : 1 - 0.18 * x * x;
    // Flatter crown and flat underside.
    if (y < -0.45) y = -0.45 + (y + 0.45) * 0.6;
    if (y > 0.2) y = 0.2 + (y - 0.2) * 0.45;
    if (st > 0) {
      // Temporal lobe hanging down at the front-middle.
      y += 0.24 * math.exp(-(x + 0.25) * (x + 0.25) / 0.16) * st * s;
      // Back-bottom lifted to make room for the cerebellum.
      y -= 0.16 * ((x - 0.15) / 0.5).clamp(0.0, 1.0) * st * s;
    }
    // Narrower at the front.
    z *= 1 - 0.18 * math.max(0, -x);
    return _V3(x, y, side * (z + _gap));
  }

  /// Meandering pattern whose zero lines are the sulci (folds).
  static double fold(_V3 p) {
    final x = p.x, y = p.y, z = p.z.abs();
    final wx = x + 0.22 * math.sin(5.1 * y + 3.3 * z + 0.4);
    final wy = y + 0.22 * math.sin(4.7 * z - 3.9 * x + 1.3);
    final wz = z + 0.22 * math.sin(4.3 * x + 4.1 * y - 0.7);
    return math.sin(15 * wx + 2.2 * math.sin(11 * wy)) +
        math.sin(14 * wy + 2.0 * math.sin(12 * wz)) +
        math.sin(13 * wz + 2.1 * math.sin(10 * wx));
  }

  static _V3 normal(double th, double ph, double side) {
    const e = 1e-3;
    final a = base(th, ph, side);
    final u = base(th + e, ph, side) - a;
    final v = base(th, ph + e, side) - a;
    var n = u.cross(v).unit;
    final out = _V3(a.x, a.y, a.z - side * _gap);
    if (n.dot(out) < 0) n = n * -1;
    return n;
  }

  /// Point on the surface: gyri bulge out a little, sulci sink in.
  static _V3 surface(double th, double ph, double side) {
    final p = base(th, ph, side);
    final d = 0.022 * _tanh(fold(p) * 1.2);
    return p + normal(th, ph, side) * d;
  }

  static double _tanh(double v) {
    final e = math.exp(2 * v);
    return (e - 1) / (e + 1);
  }

  void _add(_V3 a, _V3 b, _V3 n, double w) => _segs.addAll([
    a.x, a.y, a.z, b.x, b.y, b.z, n.x, n.y, n.z, w, //
  ]);

  void _hemisphere(double side) {
    const nt = 150, np = 48;
    double th(int i) => i / nt * 2 * math.pi;
    double ph(int j) => 0.04 + j / np * (math.pi / 2 - 0.04);
    final f = List.generate(
      nt + 1,
      (i) => List.generate(np + 1, (j) => fold(base(th(i), ph(j), side))),
    );
    (double, double) cross(int i1, int j1, int i2, int j2) {
      final a = f[i1][j1], b = f[i2][j2], t = a / (a - b);
      return (th(i1) + (th(i2) - th(i1)) * t, ph(j1) + (ph(j2) - ph(j1)) * t);
    }

    // Marching squares over the (th, ph) grid.
    for (var i = 0; i < nt; i++) {
      for (var j = 0; j < np; j++) {
        final c = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)];
        final pts = <(double, double)>[];
        for (var k = 0; k < 4; k++) {
          final (a1, b1) = c[k];
          final (a2, b2) = c[(k + 1) % 4];
          if ((f[a1][b1] > 0) != (f[a2][b2] > 0)) {
            pts.add(cross(a1, b1, a2, b2));
          }
        }
        for (var k = 0; k + 1 < pts.length; k += 2) {
          final (t1, p1) = pts[k];
          final (t2, p2) = pts[k + 1];
          _add(
            surface(t1, p1, side),
            surface(t2, p2, side),
            normal((t1 + t2) / 2, (p1 + p2) / 2, side),
            1,
          );
        }
      }
    }
    // The rim along the fissure, drawn a little stronger.
    for (var i = 0; i < nt; i++) {
      _add(
        surface(th(i), math.pi / 2, side),
        surface(th(i + 1), math.pi / 2, side),
        _V3(0, 0, side),
        1.4,
      );
    }
  }

  /// Cerebellum: an ellipsoid under the back, with fine horizontal folia.
  void _cerebellum() {
    const c = _V3(0.58, 0.36, 0), r = _V3(0.36, 0.21, 0.62);
    for (var k = 1; k < 12; k++) {
      final v = -1 + 2 * k / 12;
      final ring = math.sqrt(1 - v * v);
      _V3? prev;
      for (var a = 0; a <= 40; a++) {
        final al = a / 40 * 2 * math.pi;
        final wob = 1 + 0.02 * math.sin(9 * al + k);
        final n = _V3(ring * math.cos(al), v, ring * math.sin(al));
        final p = _V3(
          c.x + r.x * n.x * wob,
          c.y + r.y * v,
          c.z + r.z * n.z * wob,
        );
        if (prev != null) _add(prev, p, n, 0.8);
        prev = p;
      }
    }
  }

  /// Brain stem: a short tapered tube going down from underneath.
  void _stem() {
    for (var k = 0; k < 6; k++) {
      final a = k / 6 * 2 * math.pi;
      final n = _V3(math.cos(a), 0, math.sin(a));
      _V3? prev;
      for (var s = 0; s <= 6; s++) {
        final t = s / 6, rr = 0.13 - 0.04 * t;
        final p = _V3(0.22 + 0.12 * t + rr * n.x, 0.42 + 0.55 * t, rr * n.z);
        if (prev != null) _add(prev, p, n, 0.9);
        prev = p;
      }
    }
  }
}

class _Pulse {
  _Pulse(this.from, this.to, this.t);
  int from, to;
  double t;
}

class _Word {
  _Word(this.text, this.node, this.age);
  final String text;
  final int node;
  double age;
  static const life = 6.5;
}

/// Motion and the neural network that lives on the brain's surface.
class _Simulation {
  _Simulation() {
    _build();
    for (var i = 0; i < 16; i++) {
      final a = _rng.nextInt(nodes.length);
      final b = adjacency[a][_rng.nextInt(adjacency[a].length)];
      pulses.add(_Pulse(a, b, _rng.nextDouble()));
    }
    // A few ideas already in the air, so the still frame is not empty.
    for (var i = 0; i < 3; i++) {
      _spawnWord(age: _Word.life * (0.25 + 0.2 * i));
    }
  }

  final _rng = math.Random(7);
  final nodes = <_V3>[];
  final normals = <_V3>[];
  final edges = <(int, int)>[];
  late final List<List<int>> adjacency;
  late final List<double> glow;
  final pulses = <_Pulse>[];
  final words = <_Word>[];
  double time = 0;
  double _nextWord = 1.2;
  int _wordIndex = 0;

  // Orientation. Spin is the free rotation from drags (it eases back to
  // the side view); look is the extra turn towards the pointer, or a gentle
  // sway when nobody is pointing.
  static const restYaw = -0.35, restPitch = 0.28;
  double spin = restYaw;
  double spinVelocity = 0;
  double lookYaw = 0, lookPitch = 0;
  Offset? pointer;
  bool _held = false;

  /// Where the brain sat on screen in the last frame, for pointer maths.
  Offset centre = Offset.zero;
  double scale = 1;
  Size size = Size.zero;

  double get yaw => spin + lookYaw;
  double get pitch => restPitch + lookPitch;

  void _build() {
    // Network nodes spread over the outer surfaces, just above the folds.
    for (final side in [-1.0, 1.0]) {
      var added = 0, tries = 0;
      while (added < 36 && tries < 4000) {
        tries++;
        final th = _rng.nextDouble() * 2 * math.pi;
        final ph = 0.08 + _rng.nextDouble() * 1.3;
        final n = _Brain.normal(th, ph, side);
        final p = _Brain.surface(th, ph, side) + n * 0.02;
        if (nodes.any((q) => q.dist2(p) < 0.2 * 0.2)) continue;
        nodes.add(p);
        normals.add(n);
        added++;
      }
    }
    glow = List.filled(nodes.length, 0);

    // Three nearest neighbours each, mostly within a hemisphere.
    final seen = <(int, int)>{};
    double cost(int a, int b) {
      final d = nodes[a].dist2(nodes[b]);
      return nodes[a].z * nodes[b].z < 0 ? d * 2.5 : d;
    }

    for (var i = 0; i < nodes.length; i++) {
      final order = List.generate(nodes.length, (j) => j)
        ..sort((a, b) => cost(i, a).compareTo(cost(i, b)));
      for (final j in order.skip(1).take(3)) {
        final e = i < j ? (i, j) : (j, i);
        if (seen.add(e)) edges.add(e);
      }
    }
    adjacency = List.generate(nodes.length, (_) => <int>[]);
    for (final (a, b) in edges) {
      adjacency[a].add(b);
      adjacency[b].add(a);
    }
  }

  void drag(double dx) {
    _held = true;
    spin += dx / math.max(scale, 1) * 1.1;
  }

  void release(double vx) {
    _held = false;
    spinVelocity = (vx / math.max(scale, 1) * 1.1).clamp(-6.0, 6.0);
  }

  void _spawnWord({double age = 0}) {
    // Alternate between the front and the back of the brain, so words
    // leave on opposite sides and do not pile on top of each other.
    final front = _wordIndex.isEven;
    final candidates = [
      for (var i = 0; i < nodes.length; i++)
        if ((nodes[i].x < -0.15) == front && nodes[i].x.abs() > 0.15) i,
    ];
    words.add(
      _Word(
        _concepts[_wordIndex++ % _concepts.length],
        candidates[_rng.nextInt(candidates.length)],
        age,
      ),
    );
  }

  void step(double dt) {
    time += dt;

    // Look towards the pointer, or sway gently when nobody is pointing.
    var targetYaw = 0.38 * math.sin(time * 0.3);
    var targetPitch = 0.06 * math.sin(time * 0.23);
    final p = pointer;
    if (p != null && size.width > 0) {
      final tx = ((p.dx - centre.dx) / (size.width * 0.45)).clamp(-1.0, 1.0);
      final ty = ((p.dy - centre.dy) / (size.height * 0.45)).clamp(-1.0, 1.0);
      targetYaw = tx * 0.62; // about 35 degrees
      targetPitch = ty * 0.35; // about 20 degrees
    }
    final ease = 1 - math.exp(-dt * 4);
    lookYaw += (targetYaw - lookYaw) * ease;
    lookPitch += (targetPitch - lookPitch) * ease;

    if (!_held) {
      // A flick keeps spinning and slows down; once slow, the brain eases
      // back to its side view (the nearest full turn).
      spin += spinVelocity * dt;
      spinVelocity *= math.exp(-dt * 1.4);
      if (spinVelocity.abs() < 0.35) {
        final turns = ((spin - restYaw) / (2 * math.pi)).roundToDouble();
        final home = restYaw + turns * 2 * math.pi;
        spin += (home - spin) * (1 - math.exp(-dt * 1.2));
      }
    }

    for (var i = 0; i < glow.length; i++) {
      glow[i] = math.max(0, glow[i] - dt * 1.4);
    }
    for (final pulse in pulses) {
      final len = math.sqrt(nodes[pulse.to].dist2(nodes[pulse.from]));
      pulse.t += dt * 0.55 / math.max(len, 0.08);
      if (pulse.t >= 1) {
        // Arrive, light the node, and carry the thought onwards.
        glow[pulse.to] = 1;
        final next = adjacency[pulse.to].where((n) => n != pulse.from).toList();
        final to = next.isEmpty ? pulse.from : next[_rng.nextInt(next.length)];
        pulse.from = pulse.to;
        pulse.to = to;
        pulse.t = 0;
      }
    }
    for (final w in words) {
      w.age += dt;
    }
    words.removeWhere((w) => w.age > _Word.life);
    _nextWord -= dt;
    if (_nextWord <= 0) {
      _spawnWord();
      _nextWord = 2.3;
    }
  }
}

/// A point after rotation and perspective: screen position, depth 0 (near)
/// to 1 (far), and perspective size factor.
class _Projected {
  const _Projected(this.at, this.depth, this.k);
  final Offset at;
  final double depth, k;
}

class _NetworkPainter extends CustomPainter {
  _NetworkPainter({
    required this.sim,
    required this.link,
    required this.node,
    required this.spark,
    required this.wordStyle,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _Simulation sim;
  final Color link, node, spark;
  final TextStyle wordStyle;
  final _text = <String, TextPainter>{};

  static const _camera = 3.4; // distance from the camera, in brain units
  static const _bands = 6; // fold-line brightness bands, one draw each

  TextPainter _label(String s) => _text.putIfAbsent(
    s,
    () => TextPainter(
      text: TextSpan(text: s, style: wordStyle),
      textDirection: TextDirection.ltr,
    )..layout(),
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final compact = size.width < 700;
    // Desktop: brain on the right, clear of the copy panel at bottom left.
    // Phones: smaller brain at the top, above the panel.
    final centre = compact
        ? Offset(size.width * 0.5, size.height * 0.255)
        : Offset(size.width * 0.775, size.height * 0.3);
    final scale = compact
        ? math.min(size.width * 0.27, size.height * 0.12)
        : math.min(size.width * 0.155, size.height * 0.26);
    sim
      ..centre = centre
      ..scale = scale
      ..size = size;

    _particles(canvas, size);

    final cy = math.cos(sim.yaw), sy = math.sin(sim.yaw);
    final cp = math.cos(sim.pitch), sp = math.sin(sim.pitch);
    // Rotation: yaw around the vertical axis, then pitch around the
    // horizontal one. Returns the rotated z (depth) via [rz].
    double rx = 0, ry = 0, rz = 0;
    void rotate(double x, double y, double z) {
      final x1 = x * cy - z * sy;
      final z1 = x * sy + z * cy;
      rx = x1;
      ry = y * cp - z1 * sp;
      rz = y * sp + z1 * cp;
    }

    _Projected project(_V3 v) {
      rotate(v.x, v.y, v.z);
      final k = _camera / (_camera + rz);
      return _Projected(
        centre + Offset(rx, ry) * (scale * k),
        ((rz + 1) / 2).clamp(0.0, 1.0),
        k,
      );
    }

    /// How much a surface with normal [n] faces the viewer (0 back, 1 front).
    double facing(_V3 n) {
      rotate(n.x, n.y, n.z);
      return (-rz * 1.4 + 0.35).clamp(0.0, 1.0);
    }

    // Brain folds. Lines facing away are faint, so it reads as solid.
    final seg = _Brain.instance.segments;
    final paths = List.generate(_bands, (_) => Path());
    for (var i = 0; i < seg.length; i += 10) {
      rotate(seg[i + 6], seg[i + 7], seg[i + 8]);
      final face = (-rz * 1.4 + 0.35).clamp(0.0, 1.0);
      rotate(seg[i], seg[i + 1], seg[i + 2]);
      final ka = _camera / (_camera + rz);
      final ax = centre.dx + rx * scale * ka, ay = centre.dy + ry * scale * ka;
      final za = rz;
      rotate(seg[i + 3], seg[i + 4], seg[i + 5]);
      final kb = _camera / (_camera + rz);
      final bx = centre.dx + rx * scale * kb, by = centre.dy + ry * scale * kb;
      final depth = (((za + rz) / 2 + 1) / 2).clamp(0.0, 1.0);
      final strength = ((0.1 + 0.9 * face) * (1 - 0.5 * depth) * seg[i + 9])
          .clamp(0.0, 1.0);
      final band = (strength * _bands).floor().clamp(0, _bands - 1);
      paths[band]
        ..moveTo(ax, ay)
        ..lineTo(bx, by);
    }
    final ink = AppColors.isDark ? 0.95 : 0.8;
    for (var band = 0; band < _bands; band++) {
      final s = (band + 0.5) / _bands;
      canvas.drawPath(
        paths[band],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.7 + 1.0 * s
          ..color = link.withValues(alpha: ink * s * s + 0.04),
      );
    }

    // The neural network on the surface.
    final pts = [for (final n in sim.nodes) project(n)];
    final faces = [for (final n in sim.normals) facing(n)];
    final net = Path();
    for (final (a, b) in sim.edges) {
      if (faces[a] + faces[b] < 0.6) continue; // hide links on the far side
      net
        ..moveTo(pts[a].at.dx, pts[a].at.dy)
        ..lineTo(pts[b].at.dx, pts[b].at.dy);
    }
    canvas.drawPath(
      net,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = node.withValues(alpha: AppColors.isDark ? 0.4 : 0.3),
    );

    // Attention: nodes near the pointer link to it and brighten.
    final cursor = sim.pointer;
    final near = <int, double>{};
    if (cursor != null) {
      const reach = 150.0;
      final attention = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      for (var i = 0; i < pts.length; i++) {
        final d = (pts[i].at - cursor).distance;
        if (d < reach && faces[i] > 0.3) {
          final k = (1 - d / reach) * faces[i];
          near[i] = k;
          attention.color = node.withValues(alpha: 0.45 * k);
          canvas.drawLine(cursor, pts[i].at, attention);
        }
      }
    }

    // Nodes, back to front; those on the far side stay faint.
    final order = List.generate(pts.length, (i) => i)
      ..sort((a, b) => pts[b].depth.compareTo(pts[a].depth));
    final halo = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    final dot = Paint();
    for (final i in order) {
      final p = pts[i];
      final vis = 0.2 + 0.8 * faces[i];
      final g = math.max(sim.glow[i], near[i] ?? 0) * vis;
      if (g > 0.02) {
        halo.color = spark.withValues(alpha: 0.75 * g);
        canvas.drawCircle(p.at, (7 + 7 * g) * p.k, halo);
      }
      dot.color = Color.lerp(
        node,
        spark,
        g * 0.8,
      )!.withValues(alpha: vis * (0.75 + 0.25 * g));
      canvas.drawCircle(p.at, (1.8 + 1.4 * vis + 1.6 * g) * p.k, dot);
    }

    // Pulses: a bright spark with a short fading trail, moving in 3D.
    final trail = Paint();
    final core = Paint()..color = spark;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = link.withValues(alpha: 0.5);
    for (final pulse in sim.pulses) {
      final vis = 0.15 + 0.85 * math.min(faces[pulse.from], faces[pulse.to]);
      final a = sim.nodes[pulse.from], b = sim.nodes[pulse.to];
      for (var k = 3; k >= 1; k--) {
        final t = (pulse.t - k * 0.07).clamp(0.0, 1.0);
        final q = project(_V3.lerp(a, b, t));
        trail.color = spark.withValues(alpha: 0.5 / (k + 1) * vis);
        canvas.drawCircle(q.at, (2.4 - k * 0.4) * q.k, trail);
      }
      final at = project(_V3.lerp(a, b, pulse.t));
      halo.color = spark.withValues(alpha: 0.55 * vis);
      canvas.drawCircle(at.at, 8 * at.k, halo);
      core.color = spark.withValues(alpha: vis);
      canvas.drawCircle(at.at, 3.2 * at.k, core);
      ring.color = link.withValues(alpha: 0.5 * vis);
      canvas.drawCircle(at.at, 3.2 * at.k, ring);
    }

    // Ideas drifting out of the brain: away from its centre on screen,
    // mostly sideways, fading out early rather than sliding under the nav.
    final top = compact ? size.height * 0.19 : 100.0;
    for (final w in sim.words) {
      final life = (w.age / _Word.life).clamp(0.0, 1.0);
      final from = pts[w.node].at;
      var dir = from - centre;
      dir = Offset(dir.dx, dir.dy * 0.35);
      dir = dir.distance < 1 ? const Offset(1, 0) : dir / dir.distance;
      final tp = _label(w.text);
      final raw = from + dir * (scale * (0.25 + life * 0.85));
      final belowNav = ((raw.dy - top) / 40).clamp(0.0, 1.0);
      final alpha = math.sin(math.pi * life) * 0.9 * belowNav;
      if (alpha <= 0.01) continue;
      // Keep every word fully on screen horizontally.
      final pos = Offset(
        raw.dx.clamp(tp.width / 2 + 12, size.width - tp.width / 2 - 12),
        raw.dy,
      );
      canvas.saveLayer(
        Rect.fromCenter(
          center: pos,
          width: tp.width + 8,
          height: tp.height + 8,
        ),
        Paint()..color = Color.fromRGBO(0, 0, 0, alpha),
      );
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
      canvas.restore();
    }
  }

  /// Faint specks drifting upwards across the whole hero.
  void _particles(Canvas canvas, Size size) {
    final speck = Paint();
    for (var i = 0; i < 46; i++) {
      final seed = (i * 7919) % 1000 / 1000;
      final seed2 = (i * 104729) % 1000 / 1000;
      final speed = 0.012 + seed2 * 0.02;
      final y = (1.1 - ((seed + sim.time * speed) % 1.2)) * size.height;
      final x = (seed2 + 0.03 * math.sin(sim.time * 0.3 + i)) * size.width;
      speck.color = node.withValues(alpha: 0.12 + seed * 0.18);
      canvas.drawCircle(Offset(x, y), 1 + seed * 1.6, speck);
    }
  }

  @override
  bool shouldRepaint(_NetworkPainter old) =>
      old.link != link || old.node != node || old.spark != spark;
}
