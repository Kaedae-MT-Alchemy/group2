import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/colors.dart';
import '../../theme/motion.dart';
import '../../theme/typography.dart';
import '../common/gradient_backdrop.dart';

/// Home hero art: a 3D brain built as a neural network.
///
/// The brain turns to face the pointer, can be spun with a horizontal drag
/// (with momentum), and slowly spins by itself when left alone. Light pulses
/// travel along its connections and hop from node to node like a thought
/// spreading, and the consultancy's core ideas (Empathy, Trust ...) rise out
/// of it and fade. One ticker drives a single CustomPainter, so a frame costs
/// one repaint and no widget rebuilds. With reduced motion a still
/// three-quarter view is painted.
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

/// The ideas that rise out of the brain.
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
  _V3 operator *(double k) => _V3(x * k, y * k, z * k);
  double dist2(_V3 o) {
    final dx = x - o.x, dy = y - o.y, dz = z - o.z;
    return dx * dx + dy * dy + dz * dz;
  }

  static _V3 lerp(_V3 a, _V3 b, double t) =>
      _V3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);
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
  final phase = <double>[];
  final edges = <(int, int)>[];
  late final List<List<int>> adjacency;
  late final List<double> glow;
  final pulses = <_Pulse>[];
  final words = <_Word>[];
  double time = 0;
  double _nextWord = 1.2;
  int _wordIndex = 0;

  // Orientation. Spin is the free rotation (idle drift plus drags); look
  // is the extra turn towards the pointer, eased so it glides.
  static const idleSpeed = 0.22; // radians per second
  static const restYaw = -0.55, restPitch = 0.18; // three-quarter view
  double spin = restYaw;
  double spinVelocity = idleSpeed;
  double lookYaw = 0, lookPitch = 0;
  Offset? pointer;
  bool _held = false;

  /// Where the brain sat on screen in the last frame, for pointer maths.
  Offset centre = Offset.zero;
  double scale = 1;
  Size size = Size.zero;

  double get yaw => spin + lookYaw;
  double get pitch => restPitch + lookPitch;

  static bool _inHemisphere(_V3 p, double side) {
    final q = _V3(p.x, p.y + 0.05, p.z - side * 0.4);
    final r = 1 + 0.05 * math.sin(7 * math.atan2(p.y, p.x));
    final e =
        (q.x * q.x) / (r * r) +
        (q.y * q.y) / (0.7 * 0.7 * r * r) +
        (q.z * q.z) / (0.42 * 0.42);
    return e < 1 &&
        p.z * side > 0.06 && // the fissure between the hemispheres
        !(p.y > 0.42 && p.x > 0.15) && // room for the cerebellum
        p.y < 0.52; // flat underside
  }

  static bool _inCerebellum(_V3 p) {
    final q = _V3((p.x - 0.55) / 0.34, (p.y - 0.5) / 0.2, p.z / 0.55);
    return q.x * q.x + q.y * q.y + q.z * q.z < 1;
  }

  void _scatter(
    int count,
    bool Function(_V3) inside,
    double minGap,
    _V3 lo,
    _V3 hi,
  ) {
    var tries = 0, added = 0;
    final gap2 = minGap * minGap;
    while (added < count && tries < 6000) {
      tries++;
      final p = _V3(
        lo.x + _rng.nextDouble() * (hi.x - lo.x),
        lo.y + _rng.nextDouble() * (hi.y - lo.y),
        lo.z + _rng.nextDouble() * (hi.z - lo.z),
      );
      if (!inside(p)) continue;
      if (nodes.any((n) => n.dist2(p) < gap2)) continue;
      nodes.add(p);
      added++;
    }
  }

  void _build() {
    for (final side in [-1.0, 1.0]) {
      // Surface shell first (gyri sit on the outside), then the inside.
      _scatter(
        34,
        (p) => _inHemisphere(p, side) && !_inHemisphere(p * 1.18, side),
        0.2,
        _V3(-1.05, -0.8, side < 0 ? -0.85 : 0.0),
        _V3(1.05, 0.55, side < 0 ? 0.0 : 0.85),
      );
      _scatter(
        16,
        (p) => _inHemisphere(p * 1.18, side),
        0.24,
        _V3(-0.9, -0.65, side < 0 ? -0.75 : 0.0),
        _V3(0.9, 0.45, side < 0 ? 0.0 : 0.75),
      );
    }
    _scatter(
      12,
      _inCerebellum,
      0.15,
      const _V3(0.2, 0.3, -0.55),
      const _V3(0.9, 0.7, 0.55),
    );
    for (var i = 0; i < 3; i++) {
      nodes.add(_V3(0.22 + i * 0.03, 0.62 + i * 0.13, 0));
    }

    for (final _ in nodes) {
      phase.add(_rng.nextDouble() * 2 * math.pi);
    }
    glow = List.filled(nodes.length, 0);

    // Three nearest neighbours each. Crossing the fissure counts as further
    // away, so each hemisphere stays mostly its own network with a few
    // bridges between them.
    final seen = <(int, int)>{};
    double cost(int a, int b) {
      final d = nodes[a].dist2(nodes[b]);
      return nodes[a].z * nodes[b].z < 0 ? d * 2.2 : d;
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

  /// Node [i] in brain space right now: it breathes around its home.
  _V3 position(int i) {
    final p = phase[i];
    return nodes[i] +
        _V3(
              math.sin(time * 0.55 + p),
              math.cos(time * 0.43 + p * 1.3),
              math.sin(time * 0.37 + p * 0.7),
            ) *
            0.014;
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
    // Leave from a node across the middle of the brain.
    final candidates = [
      for (var i = 0; i < nodes.length; i++)
        if (nodes[i].y > -0.35 && nodes[i].y < 0.25) i,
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

    // Turn towards the pointer; when it leaves, ease back and keep spinning.
    var targetYaw = 0.0, targetPitch = 0.0;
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
      // While the pointer is over the hero the idle spin settles to a halt,
      // so the brain can "look at" the visitor; otherwise it drifts on.
      final settle = p != null ? 0.0 : idleSpeed;
      spinVelocity += (settle - spinVelocity) * (1 - math.exp(-dt * 1.6));
      spin += spinVelocity * dt;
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
      _nextWord = 1.6;
    }
  }
}

/// A node after rotation and perspective: screen position, depth 0 (near)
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
        : Offset(size.width * 0.76, size.height * 0.32);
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
    _Projected project(_V3 v) {
      // Yaw around the vertical axis, then pitch around the horizontal one.
      final x1 = v.x * cy - v.z * sy;
      final z1 = v.x * sy + v.z * cy;
      final y2 = v.y * cp - z1 * sp;
      final z2 = v.y * sp + z1 * cp;
      final k = _camera / (_camera + z2);
      return _Projected(
        centre + Offset(x1, y2) * (scale * k),
        ((z2 + 1) / 2).clamp(0.0, 1.0),
        k,
      );
    }

    final pts = [
      for (var i = 0; i < sim.nodes.length; i++) project(sim.position(i)),
    ];
    final cursor = sim.pointer;

    // Connections, far ones first and fainter, in a few depth bands.
    const bands = 5;
    final paths = List.generate(bands, (_) => Path());
    for (final (a, b) in sim.edges) {
      final d = (pts[a].depth + pts[b].depth) / 2;
      final band = (d * bands).floor().clamp(0, bands - 1);
      paths[band]
        ..moveTo(pts[a].at.dx, pts[a].at.dy)
        ..lineTo(pts[b].at.dx, pts[b].at.dy);
    }
    final base = AppColors.isDark ? 0.42 : 0.3;
    for (var band = bands - 1; band >= 0; band--) {
      final nearness = 1 - (band + 0.5) / bands;
      canvas.drawPath(
        paths[band],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6 + 0.7 * nearness
          ..color = link.withValues(alpha: base * (0.25 + 0.75 * nearness)),
      );
    }

    // Attention: nodes near the pointer link to it and brighten.
    final near = <int, double>{};
    if (cursor != null) {
      const reach = 150.0;
      final attention = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      for (var i = 0; i < pts.length; i++) {
        final d = (pts[i].at - cursor).distance;
        if (d < reach) {
          final k = (1 - d / reach) * (1 - pts[i].depth * 0.6);
          near[i] = k;
          attention.color = node.withValues(alpha: 0.45 * k);
          canvas.drawLine(cursor, pts[i].at, attention);
        }
      }
    }

    // Nodes, back to front.
    final order = List.generate(pts.length, (i) => i)
      ..sort((a, b) => pts[b].depth.compareTo(pts[a].depth));
    final halo = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    final dot = Paint();
    for (final i in order) {
      final p = pts[i];
      final nearness = 1 - p.depth;
      final g = math.max(sim.glow[i], near[i] ?? 0);
      if (g > 0.02) {
        halo.color = spark.withValues(alpha: 0.75 * g * (0.4 + 0.6 * nearness));
        canvas.drawCircle(p.at, (7 + 7 * g) * p.k, halo);
      }
      dot.color = Color.lerp(
        node,
        spark,
        g * 0.8,
      )!.withValues(alpha: (0.3 + 0.7 * nearness) * (0.8 + 0.2 * g));
      canvas.drawCircle(p.at, (1.6 + 1.8 * nearness + 1.6 * g) * p.k, dot);
    }

    // Pulses: a bright spark with a short fading trail, moving in 3D.
    final trail = Paint();
    final core = Paint()..color = spark;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = link.withValues(alpha: 0.5);
    for (final pulse in sim.pulses) {
      final a = sim.position(pulse.from), b = sim.position(pulse.to);
      for (var k = 3; k >= 1; k--) {
        final t = (pulse.t - k * 0.07).clamp(0.0, 1.0);
        final q = project(_V3.lerp(a, b, t));
        trail.color = spark.withValues(alpha: 0.5 / (k + 1));
        canvas.drawCircle(q.at, (2.4 - k * 0.4) * q.k, trail);
      }
      final at = project(_V3.lerp(a, b, pulse.t));
      final fade = 0.45 + 0.55 * (1 - at.depth);
      halo.color = spark.withValues(alpha: 0.55 * fade);
      canvas.drawCircle(at.at, 8 * at.k, halo);
      canvas.drawCircle(at.at, 3.2 * at.k, core);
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
      final raw = from + dir * (scale * (0.15 + life * 0.85));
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
