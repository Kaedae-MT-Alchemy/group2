import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/colors.dart';
import '../../theme/motion.dart';
import '../../theme/typography.dart';
import '../common/gradient_backdrop.dart';

/// Home hero art: a brain drawn as a neural network.
///
/// Light pulses travel along the connections and hop from node to node like
/// a thought spreading, the consultancy's core ideas (Empathy, Trust ...)
/// rise out of the brain and fade, and nodes near the pointer light up.
/// One ticker drives a single CustomPainter, so a frame costs one repaint
/// and no widget rebuilds. With reduced motion a still frame is painted.
class KnowledgeNetwork extends StatefulWidget {
  const KnowledgeNetwork({super.key});

  @override
  State<KnowledgeNetwork> createState() => _KnowledgeNetworkState();
}

class _KnowledgeNetworkState extends State<KnowledgeNetwork>
    with SingleTickerProviderStateMixin {
  final _sim = _Simulation();
  final _frame = ValueNotifier<int>(0);
  final _pointer = ValueNotifier<Offset?>(null);
  late final _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = Motion.reduced(context);
    if (reduced && _ticker.isActive) _ticker.stop();
    if (!reduced && !_ticker.isActive) {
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

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _pointer.dispose();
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
        onHover: (e) => _pointer.value = e.localPosition,
        onExit: (_) => _pointer.value = null,
        child: CustomPaint(
          size: Size.infinite,
          painter: _NetworkPainter(
            sim: _sim,
            pointer: _pointer,
            repaint: Listenable.merge([_frame, _pointer]),
            link: AppColors.red,
            node: AppColors.purple,
            spark: AppColors.yellow,
            wordStyle: word,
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

class _Pulse {
  _Pulse(this.from, this.to, this.t);
  int from, to;
  double t;
}

class _Word {
  _Word(this.text, this.origin, this.dir, this.age);
  final String text;
  final Offset origin, dir;
  double age;
  static const life = 6.5;
}

/// The network lives in "brain units": the cerebrum fits roughly in
/// x -1..1, y -0.75..0.75, facing left, with the cerebellum lower right.
class _Simulation {
  _Simulation() {
    _build();
    for (var i = 0; i < 14; i++) {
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
  final nodes = <Offset>[];
  final phase = <double>[];
  final edges = <(int, int)>[];
  late final List<List<int>> adjacency;
  late final List<double> glow;
  final pulses = <_Pulse>[];
  final words = <_Word>[];
  double time = 0;
  double _nextWord = 1.2;
  int _wordIndex = 0;

  /// Rough side-view brain: cerebrum ellipse with gyri bumps, cerebellum
  /// lobe and stem.
  static bool insideCerebrum(Offset p) {
    final a = math.atan2(p.dy, p.dx);
    final r = 1 + 0.045 * math.sin(7 * a);
    final q = Offset(p.dx / r, (p.dy + 0.05) / (0.72 * r));
    return q.distanceSquared < 1 && !(p.dy > 0.42 && p.dx > 0.15);
  }

  static bool insideCerebellum(Offset p) {
    final q = Offset((p.dx - 0.55) / 0.34, (p.dy - 0.5) / 0.2);
    return q.distanceSquared < 1;
  }

  void _build() {
    // Outline of the cerebrum, with gentle gyri bumps.
    const outline = 30;
    for (var i = 0; i < outline; i++) {
      final a = i / outline * 2 * math.pi;
      final r = 0.98 + 0.045 * math.sin(7 * a);
      final p = Offset(math.cos(a) * r, math.sin(a) * 0.72 * r - 0.05);
      if (p.dy > 0.42 && p.dx > 0.15) continue; // leave room for the cerebellum
      nodes.add(p);
    }
    final outlineCount = nodes.length;
    void scatter(
      int count,
      bool Function(Offset) inside,
      double minGap,
      Rect box,
    ) {
      var tries = 0;
      var added = 0;
      while (added < count && tries < 4000) {
        tries++;
        final p = Offset(
          box.left + _rng.nextDouble() * box.width,
          box.top + _rng.nextDouble() * box.height,
        );
        if (!inside(p)) continue;
        if (nodes.any((n) => (n - p).distance < minGap)) continue;
        nodes.add(p);
        added++;
      }
    }

    scatter(
      44,
      (p) => insideCerebrum(p * 1.08),
      0.17,
      const Rect.fromLTRB(-1, -0.8, 1, 0.7),
    );
    scatter(9, insideCerebellum, 0.12, const Rect.fromLTRB(0.2, 0.3, 0.9, 0.7));
    // Brain stem.
    for (var i = 0; i < 3; i++) {
      nodes.add(Offset(0.22 + i * 0.03, 0.62 + i * 0.13));
    }

    for (final _ in nodes) {
      phase.add(_rng.nextDouble() * 2 * math.pi);
    }
    glow = List.filled(nodes.length, 0);

    final seen = <(int, int)>{};
    void link(int a, int b) {
      final e = a < b ? (a, b) : (b, a);
      if (a != b && seen.add(e)) edges.add(e);
    }

    // Chain the outline so the silhouette reads clearly.
    for (var i = 0; i < outlineCount - 1; i++) {
      link(i, i + 1);
    }
    // Every node links to its three nearest neighbours.
    for (var i = 0; i < nodes.length; i++) {
      final order = List.generate(nodes.length, (j) => j)
        ..sort(
          (a, b) => (nodes[a] - nodes[i]).distanceSquared.compareTo(
            (nodes[b] - nodes[i]).distanceSquared,
          ),
        );
      for (final j in order.skip(1).take(3)) {
        link(i, j);
      }
    }
    adjacency = List.generate(nodes.length, (_) => <int>[]);
    for (final (a, b) in edges) {
      adjacency[a].add(b);
      adjacency[b].add(a);
    }
  }

  /// Where node [i] is right now: it breathes around its home position.
  Offset position(int i) {
    final p = phase[i];
    return nodes[i] +
        Offset(math.sin(time * 0.55 + p), math.cos(time * 0.43 + p * 1.3)) *
            0.016;
  }

  void _spawnWord({double age = 0}) {
    // Words leave from inside the brain and travel outwards, mostly
    // sideways and down so they never slide under the nav bar.
    final start = Offset(
      -0.7 + _rng.nextDouble() * 1.4,
      -0.2 + _rng.nextDouble() * 0.5,
    );
    final side = start.dx < 0 ? math.pi : 0.0;
    final angle =
        side + (_rng.nextDouble() - 0.3) * 0.9 * (start.dx < 0 ? -1 : 1);
    words.add(
      _Word(
        _concepts[_wordIndex++ % _concepts.length],
        start,
        Offset(math.cos(angle), math.sin(angle)),
        age,
      ),
    );
  }

  void step(double dt) {
    time += dt;
    for (var i = 0; i < glow.length; i++) {
      glow[i] = math.max(0, glow[i] - dt * 1.4);
    }
    for (final p in pulses) {
      final len = (nodes[p.to] - nodes[p.from]).distance;
      p.t += dt * 0.55 / math.max(len, 0.08);
      if (p.t >= 1) {
        // Arrive, light the node, and carry the thought onwards.
        glow[p.to] = 1;
        final next = adjacency[p.to].where((n) => n != p.from).toList();
        final to = next.isEmpty ? p.from : next[_rng.nextInt(next.length)];
        p.from = p.to;
        p.to = to;
        p.t = 0;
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

class _NetworkPainter extends CustomPainter {
  _NetworkPainter({
    required this.sim,
    required this.pointer,
    required this.link,
    required this.node,
    required this.spark,
    required this.wordStyle,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _Simulation sim;
  final ValueNotifier<Offset?> pointer;
  final Color link, node, spark;
  final TextStyle wordStyle;
  final _text = <String, TextPainter>{};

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
        : Offset(size.width * 0.76, size.height * 0.3);
    final scale = compact
        ? math.min(size.width * 0.27, size.height * 0.12)
        : math.min(size.width * 0.155, size.height * 0.26);
    Offset toScreen(Offset p) => centre + p * scale;

    _particles(canvas, size);

    final pts = [
      for (var i = 0; i < sim.nodes.length; i++) toScreen(sim.position(i)),
    ];
    final cursor = pointer.value;

    // Connections.
    final path = Path();
    for (final (a, b) in sim.edges) {
      path
        ..moveTo(pts[a].dx, pts[a].dy)
        ..lineTo(pts[b].dx, pts[b].dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = link.withValues(alpha: AppColors.isDark ? 0.32 : 0.22),
    );

    // Attention: nodes near the pointer link to it and brighten.
    final near = <int, double>{};
    if (cursor != null) {
      final reach = 150.0;
      final attention = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      for (var i = 0; i < pts.length; i++) {
        final d = (pts[i] - cursor).distance;
        if (d < reach) {
          final k = 1 - d / reach;
          near[i] = k;
          attention.color = node.withValues(alpha: 0.45 * k);
          canvas.drawLine(cursor, pts[i], attention);
        }
      }
    }

    // Nodes.
    final halo = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    final dot = Paint();
    for (var i = 0; i < pts.length; i++) {
      final g = math.max(sim.glow[i], near[i] ?? 0);
      if (g > 0.02) {
        halo.color = spark.withValues(alpha: 0.75 * g);
        canvas.drawCircle(pts[i], 7 + 7 * g, halo);
      }
      dot.color = Color.lerp(
        node,
        spark,
        g * 0.8,
      )!.withValues(alpha: 0.75 + 0.25 * g);
      canvas.drawCircle(pts[i], 2.6 + 1.6 * g, dot);
    }

    // Pulses: a bright spark with a short fading trail.
    final trail = Paint()..strokeCap = StrokeCap.round;
    final core = Paint()..color = spark;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = link.withValues(alpha: 0.5);
    for (final p in sim.pulses) {
      final a = pts[p.from], b = pts[p.to];
      for (var k = 3; k >= 1; k--) {
        final t = (p.t - k * 0.07).clamp(0.0, 1.0);
        trail.color = spark.withValues(alpha: 0.5 / (k + 1));
        canvas.drawCircle(Offset.lerp(a, b, t)!, 2.4 - k * 0.4, trail);
      }
      final at = Offset.lerp(a, b, p.t)!;
      halo.color = spark.withValues(alpha: 0.55);
      canvas.drawCircle(at, 8, halo);
      canvas.drawCircle(at, 3.2, core);
      canvas.drawCircle(at, 3.2, ring);
    }

    // Ideas drifting out of the brain.
    for (final w in sim.words) {
      final life = (w.age / _Word.life).clamp(0.0, 1.0);
      final alpha = math.sin(math.pi * life) * 0.9;
      if (alpha <= 0.01) continue;
      final tp = _label(w.text);
      // Keep every word fully on screen.
      final raw = toScreen(w.origin + w.dir * (0.2 + life * 0.95));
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
