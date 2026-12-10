import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const kOrange = Color(0xFFD9520E);
const kInk = Color(0xFF14161B);

void main() => runApp(const DolApp());

class DolApp extends StatelessWidget {
  const DolApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'مختبر DOL',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(seedColor: kOrange, brightness: Brightness.dark),
          scaffoldBackgroundColor: kInk,
        ),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const Shell(),
      );
}

// ───────────────────────── النموذج ─────────────────────────

enum Kind { dc12, dc24, ac220, mcb, sw, contactor, resistor, lamp, led, motor }

const kNames = {
  Kind.dc12: 'مصدر 12V DC',
  Kind.dc24: 'مصدر 24V DC',
  Kind.ac220: 'مصدر 220V AC',
  Kind.mcb: 'قاطع MCB',
  Kind.sw: 'مفتاح تشغيل',
  Kind.contactor: 'كونتاكتور',
  Kind.resistor: 'مقاومة',
  Kind.lamp: 'مصباح إشارة',
  Kind.led: 'LED',
  Kind.motor: 'محرك كهربائي',
};

bool isSrc(Kind k) => k == Kind.dc12 || k == Kind.dc24 || k == Kind.ac220;
double srcV(Kind k) => k == Kind.dc12 ? 12 : (k == Kind.dc24 ? 24 : 220);
String fmtR(double v) =>
    v >= 1000 ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}kΩ' : '${v.toStringAsFixed(0)}Ω';

class Comp {
  final int id;
  final Kind kind;
  Offset pos;
  int rot = 0;
  bool on = true;
  bool tripped = false;
  bool energ = false;
  double value;
  Comp(this.id, this.kind, this.pos, {this.value = 0});

  List<Offset> get local => kind == Kind.contactor
      ? const [Offset(-42, -20), Offset(-42, 20), Offset(42, -20), Offset(42, 20)]
      : const [Offset(-42, 0), Offset(42, 0)];

  Offset term(int i) {
    final p = local[i];
    final a = rot * math.pi / 2;
    final c = math.cos(a), s = math.sin(a);
    return pos + Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c);
  }
}

class Edge {
  final Comp c;
  final String a, b;
  final double r;
  final bool led, coil;
  Edge(this.c, this.a, this.b, this.r, {this.led = false, this.coil = false});
}

class Step {
  final Edge e;
  final bool fwd;
  final String to;
  Step(this.e, this.fwd, this.to);
}

class P {
  final double v;
  final bool ac;
  P(this.v, this.ac);
}

class Fault {
  final String title, cause, fix;
  final bool crit;
  Fault(this.title, this.cause, this.fix, this.crit);
}

class Sim {
  final Map<String, String> root;
  final Map<String, P> pot;
  final Map<int, double> cur;
  final List<Fault> faults;
  Sim(this.root, this.pot, this.cur, this.faults);
  P? at(String key) {
    final r = root[key];
    return r == null ? null : pot[r];
  }
}

List<Step>? _find(List<Edge> es, String n, String t, Set<String> seen, List<Step> path) {
  if (n == t) return List.of(path);
  seen.add(n);
  for (final e in es) {
    String? nx;
    var fwd = true;
    if (e.a == n) {
      nx = e.b;
    } else if (e.b == n) {
      nx = e.a;
      fwd = false;
    }
    if (nx == null || seen.contains(nx)) continue;
    path.add(Step(e, fwd, nx));
    final r = _find(es, nx, t, seen, path);
    path.removeLast();
    if (r != null) return r;
  }
  return null;
}

Sim simulate(Lab L) {
  final out = <String, Fault>{};
  Sim? last;
  for (var pass = 0; pass < 4; pass++) {
    final ch = [false];
    last = _once(L, ch, out);
    if (!ch[0]) break;
  }
  for (final c in L.comps) {
    if (c.kind == Kind.mcb && c.tripped) {
      out['trip${c.id}'] = Fault('القاطع فصل (Tripped)', 'فصل القاطع بسبب قصر دائرة أو حمل زائد.',
          'أزل سبب العطل ثم اضغط على القاطع لإعادة تسليحه.', false);
    }
  }
  if (L.mode == 'A' && L.red != null && L.black != null) {
    final a = last!.at(L.red!), b = last.at(L.black!);
    if (a != null && b != null && (a.v - b.v).abs() > 1) {
      out['dmm'] = Fault('الملتيميتر على وضع A بالتوازي', 'مسبارا وضع التيار موصولان عبر فرق جهد، وهذا يعادل قصراً ويحرق فيوز الجهاز.',
          'استخدم V~ أو V- للقياس بالتوازي، ووضع A على التوالي مع الحمل فقط.', true);
    }
  }
  return Sim(last!.root, last.pot, last.cur, out.values.toList());
}

Sim _once(Lab L, List<bool> ch, Map<String, Fault> out) {
  final parent = <String, String>{};
  String f(String x) {
    parent.putIfAbsent(x, () => x);
    var r = x;
    while (parent[r] != r) {
      r = parent[r]!;
    }
    return r;
  }

  for (final w in L.wires) {
    final ra = f(w[0]), rb = f(w[1]);
    if (ra != rb) parent[ra] = rb;
  }
  final root = <String, String>{};
  for (final c in L.comps) {
    for (var i = 0; i < c.local.length; i++) {
      root['${c.id}:$i'] = f('${c.id}:$i');
    }
  }
  String k(Comp c, int i) => root['${c.id}:$i']!;

  final edges = <Edge>[];
  for (final c in L.comps) {
    if (c.kind == Kind.mcb || c.kind == Kind.sw) {
      if (c.on && !c.tripped) edges.add(Edge(c, k(c, 0), k(c, 1), 0.01));
    } else if (c.kind == Kind.resistor) {
      edges.add(Edge(c, k(c, 0), k(c, 1), math.max(c.value, 0.1)));
    } else if (c.kind == Kind.lamp) {
      edges.add(Edge(c, k(c, 0), k(c, 1), 100));
    } else if (c.kind == Kind.led) {
      edges.add(Edge(c, k(c, 0), k(c, 1), 100, led: true));
    } else if (c.kind == Kind.motor) {
      edges.add(Edge(c, k(c, 0), k(c, 1), 30));
    } else if (c.kind == Kind.contactor) {
      edges.add(Edge(c, k(c, 0), k(c, 1), 200, coil: true));
      if (c.energ) edges.add(Edge(c, k(c, 2), k(c, 3), 0.01));
    }
  }

  final pot = <String, P>{};
  final cur = <int, double>{};
  final coil = <int, double>{};
  final srcs = L.comps.where((c) => isSrc(c.kind)).toList();
  for (final s in srcs) {
    final ac = s.kind == Kind.ac220;
    pot[k(s, 0)] = P(srcV(s.kind), ac);
    pot[k(s, 1)] = P(0, ac);
  }

  final anyOff = L.comps.any((c) => (c.kind == Kind.sw || c.kind == Kind.mcb) && (!c.on || c.tripped));
  final anyTrip = L.comps.any((c) => c.kind == Kind.mcb && c.tripped);

  for (final s in srcs) {
    final touched = L.wires.any((w) => w.contains('${s.id}:0') || w.contains('${s.id}:1'));
    if (!touched) continue;
    final a = k(s, 0), b = k(s, 1);
    final ac = s.kind == Kind.ac220;
    final v = srcV(s.kind);
    final path = _find(edges, a, b, <String>{}, <Step>[]);
    if (path == null) {
      if (!anyTrip) {
        out['open'] = Fault(
            'دائرة مفتوحة (Open Circuit)',
            anyOff ? 'يوجد مفتاح أو قاطع مفتوح فلا يكتمل المسار.' : 'لا يوجد مسار مغلق بين طرفي المصدر (سلك أو طرف حمل غير موصول).',
            'أغلق المفاتيح والقواطع، وتأكد من توصيل المسار كاملاً من + إلى − (أو L إلى N).',
            false);
      }
      continue;
    }
    var blocked = false;
    for (final st in path) {
      if (st.e.led) {
        if (ac) {
          out['ledac'] = Fault('LED على مصدر AC', 'الـ LED يمرر نصف الموجة فقط وقد يتلف مباشرة على 220V.',
              'استخدم مصدر DC، أو دايود وتحديد تيار بمقاومة.', false);
        } else if (!st.fwd) {
          blocked = true;
          out['ledrev'] = Fault('عكس قطبية LED', 'المصعد (A) موصول بجهة السالب والمهبط (K) بجهة الموجب فلا يمر تيار.',
              'اعكس توصيل طرفي الـ LED، وأضف مقاومة لتحديد التيار.', true);
        }
      }
    }
    if (blocked) continue;

    final rs = path.fold<double>(0, (p, st) => p + st.e.r);
    double i;
    if (rs < 0.5) {
      i = v / 0.05;
      out['short'] = Fault('قصر دائرة (Short Circuit)', 'طرفا المصدر موصولان ببعضهما بدون أي حمل (المقاومة شبه صفر).',
          'أضف حملاً (مصباح/مقاومة/محرك) في المسار وأزل السلك الذي يربط القطبين مباشرة.', true);
      for (final st in path) {
        if (st.e.c.kind == Kind.mcb && !st.e.c.tripped) {
          st.e.c.tripped = true;
          ch[0] = true;
        }
      }
    } else {
      i = v / rs;
      for (final st in path) {
        final c = st.e.c;
        if (c.kind == Kind.mcb && i > c.value && !c.tripped) {
          c.tripped = true;
          ch[0] = true;
          out['over'] = Fault('تجاوز قدرة القاطع', 'التيار ${i.toStringAsFixed(1)}A أكبر من قدرة القاطع ${c.value.toInt()}A.',
              'استخدم قاطعاً بقدرة أكبر أو حملاً بمقاومة أكبر.', true);
        }
      }
    }
    var p = v;
    pot[a] = P(p, ac);
    for (final st in path) {
      p -= i * st.e.r;
      pot[st.to] = P(p, ac);
      final c = st.e.c;
      if (st.e.coil) {
        coil[c.id] = i;
      } else {
        cur[c.id] = math.max(cur[c.id] ?? 0, i);
      }
    }
  }

  var changed = true;
  while (changed) {
    changed = false;
    for (final e in edges) {
      final pa = pot[e.a], pb = pot[e.b];
      if (pa != null && pb == null) {
        pot[e.b] = pa;
        changed = true;
      } else if (pb != null && pa == null) {
        pot[e.a] = pb;
        changed = true;
      }
    }
  }

  for (final c in L.comps.where((c) => c.kind == Kind.contactor)) {
    final e = (coil[c.id] ?? 0) > 0.005;
    if (e != c.energ) {
      c.energ = e;
      ch[0] = true;
    }
  }
  return Sim(root, pot, cur, []);
}

List<Offset> route(Offset a, Offset b) {
  final mx = (a.dx + b.dx) / 2;
  return [a, Offset(mx, a.dy), Offset(mx, b.dy), b];
}

double _segDist(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final l2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (l2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / l2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

class Lab extends ChangeNotifier {
  final comps = <Comp>[];
  final wires = <List<String>>[];
  int _id = 0, _spawn = 0, tab = 0;
  String? pending, red, black, arm;
  String mode = 'V~';
  int? selComp, selWire;
  Sim sim = Sim({}, {}, {}, []);
  final _seen = <String>{};

  Lab() {
    final ac = add(Kind.ac220, at: const Offset(110, 230));
    final mcb = add(Kind.mcb, at: const Offset(110, 90));
    final sw = add(Kind.sw, at: const Offset(250, 90));
    final lamp = add(Kind.lamp, at: const Offset(250, 230));
    wires.addAll([
      ['${ac.id}:0', '${mcb.id}:0'],
      ['${mcb.id}:1', '${sw.id}:0'],
      ['${sw.id}:1', '${lamp.id}:1'],
      ['${lamp.id}:0', '${ac.id}:1'],
    ]);
    selComp = null;
    run();
  }

  Comp? byId(int id) {
    for (final c in comps) {
      if (c.id == id) return c;
    }
    return null;
  }

  Offset termPos(String k) {
    final p = k.split(':');
    return byId(int.parse(p[0]))!.term(int.parse(p[1]));
  }

  String termName(String k) {
    final p = k.split(':');
    final c = byId(int.parse(p[0]));
    return c == null ? '—' : '${kNames[c.kind]} (طرف ${int.parse(p[1]) + 1})';
  }

  Comp add(Kind k, {Offset? at}) {
    final n = _spawn++;
    final c = Comp(++_id, k, at ?? Offset(110 + (n % 3) * 105.0, 100 + ((n ~/ 3) % 5) * 90.0),
        value: k == Kind.resistor ? 100.0 : (k == Kind.mcb ? 10.0 : 0.0));
    comps.add(c);
    selComp = c.id;
    run();
    return c;
  }

  void remove(Comp c) {
    wires.removeWhere((w) => w.any((e) => e.startsWith('${c.id}:')));
    comps.remove(c);
    if (red != null && red!.startsWith('${c.id}:')) red = null;
    if (black != null && black!.startsWith('${c.id}:')) black = null;
    selComp = null;
    run();
  }

  void removeWire(int i) {
    wires.removeAt(i);
    selWire = null;
    run();
  }

  void toggle(Comp c) {
    if (c.tripped) {
      c.tripped = false;
      c.on = true;
    } else {
      c.on = !c.on;
    }
    run();
  }

  void bump(Comp c, int dir) {
    if (c.kind == Kind.resistor) {
      c.value = (dir > 0 ? c.value * 2 : c.value / 2).clamp(1.0, 1000000.0);
    } else if (c.kind == Kind.mcb) {
      const r = [6.0, 10.0, 16.0, 20.0, 32.0];
      var i = r.indexOf(c.value);
      if (i < 0) i = 1;
      c.value = r[(i + dir).clamp(0, r.length - 1)];
    }
    run();
  }

  void select(int? comp, int? wire) {
    selComp = comp;
    selWire = wire;
    pending = null;
    arm = null;
    notifyListeners();
  }

  void go(int i) {
    tab = i;
    notifyListeners();
  }

  String? hitTerm(Offset p) {
    for (final c in comps) {
      for (var i = 0; i < c.local.length; i++) {
        if ((c.term(i) - p).distance < 22) return '${c.id}:$i';
      }
    }
    return null;
  }

  Comp? hitComp(Offset p) {
    for (final c in comps.reversed) {
      final d = p - c.pos;
      final a = -c.rot * math.pi / 2;
      final lp = Offset(d.dx * math.cos(a) - d.dy * math.sin(a), d.dx * math.sin(a) + d.dy * math.cos(a));
      if (Rect.fromCenter(center: Offset.zero, width: 70, height: c.kind == Kind.contactor ? 76 : 54).contains(lp)) return c;
    }
    return null;
  }

  int? hitWire(Offset p) {
    for (var i = 0; i < wires.length; i++) {
      final pts = route(termPos(wires[i][0]), termPos(wires[i][1]));
      for (var j = 0; j < 3; j++) {
        if (_segDist(p, pts[j], pts[j + 1]) < 12) return i;
      }
    }
    return null;
  }

  void tapTerm(String key) {
    selComp = null;
    selWire = null;
    if (arm != null) {
      if (arm == 'red') {
        red = key;
      } else {
        black = key;
      }
      arm = null;
    } else if (pending == null) {
      pending = key;
    } else {
      if (pending != key && !wires.any((w) => (w[0] == pending && w[1] == key) || (w[1] == pending && w[0] == key))) {
        wires.add([pending!, key]);
      }
      pending = null;
    }
    run();
  }

  String reading() {
    if (red == null || black == null) return '----';
    final a = sim.at(red!), b = sim.at(black!);
    if (a == null || b == null) return '0.0';
    final d = a.v - b.v;
    if (mode == 'A') {
      if (d.abs() > 1) return 'FUSE';
      return sim.cur.values.fold<double>(0, math.max).toStringAsFixed(2);
    }
    if (mode == 'V~') return (a.ac && b.ac) ? d.abs().toStringAsFixed(1) : '0.0';
    return (!a.ac && !b.ac) ? d.toStringAsFixed(1) : '0.0';
  }

  void run() {
    sim = simulate(this);
    for (final f in sim.faults) {
      if (f.crit && _seen.add(f.title)) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      }
    }
    _seen.removeWhere((t) => !sim.faults.any((f) => f.title == t));
    notifyListeners();
  }
}

// ───────────────────────── الرسم (مجسمات شبه ثلاثية الأبعاد) ─────────────────────────

void _txt(Canvas cv, String s, Offset c, double sz, Color col, {bool bold = false}) {
  final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: col, fontSize: sz, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
      textDirection: TextDirection.ltr)
    ..layout();
  tp.paint(cv, c - Offset(tp.width / 2, tp.height / 2));
}

void _box(Canvas cv, RRect r, List<Color> cols) {
  cv.drawRRect(r.shift(const Offset(3, 6)), Paint()..color = Colors.black54..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
  cv.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: cols).createShader(r.outerRect));
  cv.drawRRect(r, Paint()..style = PaintingStyle.stroke..color = Colors.white24..strokeWidth = 1);
  cv.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(r.left + 3, r.top + 2, r.width - 6, 5), const Radius.circular(3)),
      Paint()..color = Colors.white12);
}

class LabPainter extends CustomPainter {
  final Lab L;
  final Animation<double> anim;
  LabPainter(this.L, this.anim) : super(repaint: Listenable.merge([L, anim]));

  @override
  void paint(Canvas cv, Size sz) {
    final g = Paint()
      ..color = Colors.white10
      ..strokeWidth = 1;
    for (double x = 0; x < sz.width; x += 30) {
      cv.drawLine(Offset(x, 0), Offset(x, sz.height), g);
    }
    for (double y = 0; y < sz.height; y += 30) {
      cv.drawLine(Offset(0, y), Offset(sz.width, y), g);
    }

    for (var i = 0; i < L.wires.length; i++) {
      final w = L.wires[i];
      final pts = route(L.termPos(w[0]), L.termPos(w[1]));
      final path = Path()..moveTo(pts[0].dx, pts[0].dy);
      for (var j = 1; j < 4; j++) {
        path.lineTo(pts[j].dx, pts[j].dy);
      }
      final p = L.sim.at(w[0]);
      final live = p != null && p.v > 0.1;
      final col = live ? (p.ac ? const Color(0xFFFFB020) : const Color(0xFF4FC3F7)) : Colors.grey;
      if (live) {
        cv.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 8..color = col.withOpacity(0.25));
      }
      final sel = L.selWire == i;
      cv.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = sel ? 5 : 3
            ..strokeJoin = StrokeJoin.round
            ..color = sel ? Colors.white : col);
    }

    for (final c in L.comps) {
      cv.save();
      cv.translate(c.pos.dx, c.pos.dy);
      cv.rotate(c.rot * math.pi / 2);
      for (final t in c.local) {
        cv.drawLine(t, Offset(t.dx.sign * 28, t.dy), Paint()..color = Colors.grey..strokeWidth = 3);
      }
      _body(cv, c);
      if (L.selComp == c.id) {
        cv.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset.zero, width: 86, height: c.kind == Kind.contactor ? 84 : 62), const Radius.circular(12)),
            Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = kOrange);
      }
      cv.restore();
    }

    for (final c in L.comps) {
      for (var i = 0; i < c.local.length; i++) {
        final key = '${c.id}:$i';
        final p = c.term(i);
        if (L.pending == key) {
          cv.drawCircle(p, 15, Paint()..color = kOrange.withOpacity(0.4));
        }
        cv.drawCircle(p, 9, Paint()..color = Colors.black45);
        cv.drawCircle(
            p,
            7,
            Paint()
              ..shader = const RadialGradient(colors: [Color(0xFFFFB27A), kOrange]).createShader(Rect.fromCircle(center: p, radius: 7)));
        if (L.red == key) cv.drawCircle(p, 13, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = Colors.redAccent);
        if (L.black == key) cv.drawCircle(p, 13, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = Colors.white);
      }
    }
  }

  void _body(Canvas cv, Comp c) {
    final lit = (L.sim.cur[c.id] ?? 0) > 0.005;
    final t = anim.value;
    final rr = (double w, double h) => RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), const Radius.circular(9));
    switch (c.kind) {
      case Kind.dc12:
      case Kind.dc24:
        _box(cv, rr(64, 46), const [Color(0xFF4A5264), Color(0xFF1C2028)]);
        _txt(cv, c.kind == Kind.dc12 ? '12V DC' : '24V DC', const Offset(0, -4), 12, Colors.white, bold: true);
        _txt(cv, '+', const Offset(-22, 13), 14, Colors.redAccent, bold: true);
        _txt(cv, '−', const Offset(22, 13), 14, Colors.white70, bold: true);
      case Kind.ac220:
        _box(cv, rr(64, 46), const [Color(0xFF9AA3B3), Color(0xFF4A515E)]);
        _txt(cv, '220V ~', const Offset(0, -4), 12, Colors.black, bold: true);
        _txt(cv, 'L', const Offset(-22, 13), 12, Colors.black87, bold: true);
        _txt(cv, 'N', const Offset(22, 13), 12, Colors.black87, bold: true);
      case Kind.mcb:
        _box(cv, rr(60, 52), const [Color(0xFFF4F4F4), Color(0xFFB4B9C2)]);
        final up = c.on && !c.tripped;
        cv.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, c.tripped ? -4 : (up ? -10 : 2)), width: 16, height: 18), const Radius.circular(4)),
            Paint()..color = c.tripped ? Colors.redAccent : (up ? kOrange : Colors.grey.shade600));
        _txt(cv, 'MCB ${c.value.toInt()}A', const Offset(0, 17), 9, Colors.black87, bold: true);
      case Kind.sw:
        _box(cv, RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 56, height: 44), const Radius.circular(22)),
            const [Color(0xFF6B7384), Color(0xFF2A2F3A)]);
        cv.drawCircle(const Offset(-16, 0), 3, Paint()..color = Colors.white70);
        cv.drawCircle(const Offset(16, 0), 3, Paint()..color = Colors.white70);
        cv.drawLine(const Offset(-16, 0), c.on ? const Offset(16, 0) : const Offset(11, -15),
  
