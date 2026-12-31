import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:wakelock_plus/wakelock_plus.dart';

const cyan = Color(0xFF19E3FF), lime = Color(0xFFB6FF2E);
const pink = Color(0xFFFF2E78), orange = Color(0xFFFF8A1F);
const red = Color(0xFFFF2E4D), card = Color(0xFF101C2C);
const off = Color(0xFF1C2A3D), bg = Color(0xFF050A12);

Widget txt(String s, double size, [Color c = Colors.white]) => Text(s,
    style: TextStyle(
        color: c,
        fontSize: size,
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w900));

String clock(int ms) {
  final s = (ms % 60000) / 1000;
  return '${ms ~/ 60000}:${s.toStringAsFixed(2).padLeft(5, '0')}';
}

Color zoneColor(double v) => v < 80 ? cyan : v < 128 ? orange : red;

void drawText(Canvas canvas, String s, Offset at, Color c, double size,
    {bool centered = false}) {
  final tp = TextPainter(
    text: TextSpan(
        text: s,
        style: TextStyle(
            color: c,
            fontSize: size,
            fontWeight: FontWeight.w700,
            fontStyle: FontStyle.italic)),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, centered ? at - Offset(tp.width / 2, tp.height / 2) : at);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  WakelockPlus.enable();
  runApp(MaterialApp(
      title: 'Poy racing panel',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const Dash()));
}

class Dash extends StatefulWidget {
  const Dash({super.key});
  @override
  State<Dash> createState() => _DashState();
}

class _DashState extends State<Dash> {
  final mapCtl = MapController();
  final trail = <LatLng>[];
  final trailV = <double>[];
  final moveWatch = Stopwatch();
  final lapWatch = Stopwatch();
  StreamSubscription<Position>? sub;
  Timer? tick;
  Position? last;
  DateTime? seen;
  LatLng? line;
  double speed = 0, top = 0, meters = 0, prevV = 0, runT = 0, runD = 0;
  double heading = 0;
  double? bestLap, delta;
  int target = 0, laps = 0;
  bool left = false, armed = false, running = false, streets = false;
  bool mapReady = false;
  String result = '';

  bool get stale =>
      seen == null || DateTime.now().difference(seen!).inSeconds > 3;

  @override
  void initState() {
    super.initState();
    start();
    tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() {
        if (stale) speed = 0;
        // elapsed time only counts while the bike is moving
        if (speed > 0) {
          if (!moveWatch.isRunning) moveWatch.start();
        } else {
          moveWatch.stop();
        }
      });
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    tick?.cancel();
    super.dispose();
  }

  Future<void> start() async {
    if (!await Geolocator.isLocationServiceEnabled()) return;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) return;
    await sub?.cancel();
    sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
          intervalDuration: const Duration(milliseconds: 200)),
    ).listen(onFix, onError: (_) {});
  }

  void arm(int m) {
    target = m;
    armed = running = false;
    runT = runD = 0;
    result = '';
  }

  void drag(double v, double dt, bool good) {
    if (target == 0 || result.isNotEmpty) return;
    if (!good || dt > 3) {
      armed = running = false;
      return;
    }
    if (!running) {
      if (v == 0) armed = true;
      if (v == 0 || !armed) return;
      running = true;
      runT = runD = 0;
      dt /= 2;
    } else if (v == 0) {
      running = false;
      return;
    }
    final step = (prevV + v) / 2 / 3.6 * dt;
    if (runD + step >= target) {
      final f = (target - runD) / step;
      result = '${(runT + dt * f).toStringAsFixed(2)} s  '
          '@ ${(prevV + (v - prevV) * f).round()} km/h';
      running = armed = false;
      HapticFeedback.vibrate();
    } else {
      runD += step;
      runT += dt;
    }
  }

  void lap(LatLng here) {
    if (line == null) return;
    final d = Geolocator.distanceBetween(
        line!.latitude, line!.longitude, here.latitude, here.longitude);
    if (d > 60) left = true;
    final t = lapWatch.elapsedMilliseconds / 1000;
    if (d < 20 && left && t > 15) {
      delta = bestLap == null ? null : t - bestLap!;
      bestLap = min(t, bestLap ?? t);
      laps++;
      left = false;
      lapWatch..reset()..start();
    }
  }

  void onFix(Position p) {
    final here = LatLng(p.latitude, p.longitude);
    var v = max(0.0, p.speed) * 3.6;
    if (v < 3) v = 0;
    final dt = seen == null
        ? 9.0
        : p.timestamp.difference(last!.timestamp).inMicroseconds / 1e6;
    final good = p.accuracy <= 25;
    setState(() {
      drag(v, dt, good);
      if (good) {
        lap(here);
        top = max(top, v);
        if (v > 0) {
          heading = p.heading;
          if (last != null) {
            meters += Geolocator.distanceBetween(
                last!.latitude, last!.longitude, p.latitude, p.longitude);
            trail.add(here);
            trailV.add(v);
          }
        }
      }
      prevV = v;
      speed = v;
      seen = DateTime.now();
      last = p;
    });
    if (streets && mapReady) {
      mapCtl.moveAndRotate(
          here, 16, v > 3 ? -heading : mapCtl.camera.rotation);
    }
  }

  void pick(String c) {
    if (c == 'reset') {
      trail.clear();
      trailV.clear();
      meters = top = 0;
      laps = 0;
      line = null;
      bestLap = delta = null;
      lapWatch..stop()..reset();
      moveWatch..stop()..reset();
      arm(0);
    } else if (c == 'line') {
      if (last == null || stale) return;
      line = LatLng(last!.latitude, last!.longitude);
      left = false;
      lapWatch..reset()..start();
    } else if (c == 'map') {
      mapReady = false;
      streets = !streets;
    } else if (c == 'stop') {
      arm(0);
    } else {
      arm(int.parse(c));
    }
  }

  void openMenu() {
    showDialog(
      context: context,
      builder: (d) => Dialog(
        backgroundColor: const Color(0xFF0A1220),
        shape: RoundedRectangleBorder(
            side: const BorderSide(color: cyan, width: 2),
            borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            txt('POY RACING PANEL', 22, cyan),
            const SizedBox(height: 8),
            Row(children: [
              option(d, 'map', 'MAP VIEW',
                  streets ? 'NOW: STREETS' : 'NOW: RADAR', cyan),
              option(d, '201', 'DRAG 201 m', 'TAP TO ARM', lime),
              option(d, '400', 'DRAG 400 m', 'TAP TO ARM', lime),
              option(d, '1000', 'DRAG 1 km', 'TAP TO ARM', lime),
            ]),
            Row(children: [
              option(d, 'line', 'LAP START', 'SET HERE', cyan),
              option(d, 'stop', 'STOP TEST', 'CANCEL', pink),
              option(d, 'reset', 'RESET TRACK', 'HOLD TO CLEAR', pink,
                  hold: true),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget option(BuildContext d, String id, String title, String sub, Color c,
      {bool hold = false}) {
    void go() {
      Navigator.pop(d);
      setState(() => pick(id));
    }

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: c.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(
              side: BorderSide(color: c, width: 2),
              borderRadius: BorderRadius.circular(12)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: hold ? null : go,
            onLongPress: hold ? go : null,
            child: SizedBox(
              height: 84,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [txt(title, 18), txt(sub, 11, c)]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget tile(String name, String value, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(10),
              border: Border(bottom: BorderSide(color: c, width: 4))),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(children: [txt(name, 12, c), txt(value, 28)])),
        ),
      );

  Widget mapBox() {
    if (!streets) {
      return CustomPaint(
          size: Size.infinite, painter: Radar(trail, trailV, line));
    }
    final here = last == null
        ? const LatLng(0, 0)
        : LatLng(last!.latitude, last!.longitude);
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: FlutterMap(
        mapController: mapCtl,
        options: MapOptions(
            initialCenter: here,
            initialZoom: last == null ? 2 : 16,
            onMapReady: () => mapReady = true),
        children: [
          TileLayer(
              urlTemplate:
                  'https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.racedash'),
          PolylineLayer(polylines: [
            if (trail.length > 1)
              Polyline(
                  points: trail,
                  color: cyan,
                  strokeWidth: 5,
                  borderColor: Colors.black,
                  borderStrokeWidth: 2),
          ]),
          MarkerLayer(markers: [
            if (last != null)
              Marker(point: here, width: 40, height: 40, child: const _Dot()),
          ]),
          const SimpleAttributionWidget(
              source: Text('© OpenStreetMap · © CARTO',
                  style: TextStyle(fontSize: 9))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = target == 0
        ? (stale ? 'NO GPS - TAP' : 'GPS READY')
        : result.isNotEmpty
            ? result
            : running
                ? '$target m  ${runT.toStringAsFixed(1)} s'
                : armed
                    ? 'GO!'
                    : 'STOP AND WAIT';
    final moving = moveWatch.isRunning;
    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
          child: Column(children: [
            Row(children: [
              IconButton(
                  onPressed: openMenu,
                  icon: const Icon(Icons.menu, color: cyan, size: 30)),
              txt('POY RACING PANEL', 20, cyan),
              const Spacer(),
              GestureDetector(
                  onTap: () {
                    start();
                    if (target != 0) setState(() => arm(target));
                  },
                  child: txt(status, 18, lime)),
            ]),
            SizedBox(
              height: 104,
              width: double.infinity,
              child: CustomPaint(painter: SpeedArc(speed / 160)),
            ),
            Expanded(
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: FittedBox(
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                        txt('${speed.round()}', 110),
                        txt(' km/h', 26, cyan),
                      ])),
                ),
                Expanded(
                    flex: 2,
                    child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: mapBox())),
              ]),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 66,
              child: Row(children: [
                tile('METERS RUN', '${meters.round()} m', cyan),
                tile('LAP ${laps + 1}', clock(lapWatch.elapsedMilliseconds),
                    lime),
                tile(
                    'VS BEST',
                    delta == null
                        ? '--'
                        : '${delta! > 0 ? '+' : ''}${delta!.toStringAsFixed(2)}',
                    pink),
                tile(
                    moving ? 'ELAPSED' : 'PAUSED',
                    clock(moveWatch.elapsedMilliseconds),
                    moving ? cyan : Colors.white38),
                tile('TOP km/h', '${top.round()}', lime),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: pink,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: [
            BoxShadow(
                color: pink.withValues(alpha: 0.6),
                blurRadius: 16,
                spreadRadius: 4)
          ],
        ),
      );
}

class SpeedArc extends CustomPainter {
  SpeedArc(this.fraction);
  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final flat = h * 0.36;
    final path = Path()
      ..moveTo(0, h - 3)
      ..cubicTo(w * 0.03, h * 0.6, w * 0.07, flat, w * 0.2, flat)
      ..lineTo(w, flat);
    final line = path.computeMetrics().first;
    final total = line.length;
    const n = 48;
    Path seg(int i) =>
        line.extractPath(total * i / n, total * (i + 0.8) / n);

    for (var i = 0; i < n; i++) {
      canvas.drawPath(
          seg(i),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 14
            ..strokeCap = StrokeCap.butt
            ..color = off);
    }

    for (final s in [40, 80, 120, 160]) {
      final f = min(s / 160, 0.94);
      final pos = line.getTangentForOffset(total * f)?.position;
      if (pos != null) {
        drawText(canvas, '$s', pos + const Offset(0, -18), Colors.white70, 13,
            centered: true);
      }
    }

    if (fraction <= 0) return;
    final reach = total * min(fraction, 1);
    canvas.drawPath(
        line.extractPath(0, reach),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22
          ..strokeCap = StrokeCap.round
          ..color = zoneColor(fraction * 160).withValues(alpha: 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 8));

    for (var i = 0; i < n; i++) {
      if (fraction <= i / n) break;
      canvas.drawPath(
          seg(i),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 14
            ..strokeCap = StrokeCap.butt
            ..color = zoneColor(i / n * 160));
    }

    final head = line.getTangentForOffset(reach)?.position;
    if (head != null) {
      canvas.drawCircle(
          head,
          10,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.4)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5));
      canvas.drawCircle(head, 4.5, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(SpeedArc old) => old.fraction != fraction;
}

class Radar extends CustomPainter {
  Radar(this.trail, this.speeds, this.line);
  final List<LatLng> trail;
  final List<double> speeds;
  final LatLng? line;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 8;
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = cyan.withValues(alpha: 0.2);
    for (final k in [0.33, 0.66, 1.0]) {
      canvas.drawCircle(c, r * k, grid);
    }
    canvas.drawLine(c + Offset(-r, 0), c + Offset(r, 0), grid);
    canvas.drawLine(c + Offset(0, -r), c + Offset(0, r), grid);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = cyan.withValues(alpha: 0.7));
    drawText(canvas, 'N', c + Offset(0, -r + 12), cyan, 12, centered: true);

    final here = trail.isNotEmpty ? trail.last : line;
    if (here == null) {
      drawText(canvas, 'DRIVE TO DRAW TRACK', c + Offset(0, r * 0.5),
          cyan.withValues(alpha: 0.7), 12,
          centered: true);
      return;
    }

    final k = cos(here.latitude * pi / 180);
    Offset m(LatLng p) => Offset(
        (p.longitude - here.longitude) * 111320 * k,
        (here.latitude - p.latitude) * 111320);
    var far = 50.0;
    for (final p in trail) {
      far = max(far, m(p).distance);
    }
    if (line != null) far = max(far, m(line!).distance);
    final ppm = r * 0.9 / far;
    Offset at(LatLng p) => c + m(p) * ppm;

    if (trail.length > 1) {
      final path = Path();
      final s = at(trail.first);
      path.moveTo(s.dx, s.dy);
      for (final p in trail) {
        final o = at(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..strokeJoin = StrokeJoin.round
            ..color = cyan.withValues(alpha: 0.25)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..color = cyan);
      final from = max(1, trail.length - 60);
      for (var i = from; i < trail.length; i++) {
        canvas.drawLine(
            at(trail[i - 1]),
            at(trail[i]),
            Paint()
              ..strokeWidth = 6
              ..strokeCap = StrokeCap.round
              ..color = zoneColor(speeds[i]));
      }
    }

    if (line != null) {
      final s = at(line!);
      canvas.drawCircle(s, 6, Paint()..color = lime);
      canvas.drawCircle(
          s,
          11,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = lime);
    }

    canvas.drawCircle(c, 14, Paint()..color = pink.withValues(alpha: 0.3));
    canvas.drawCircle(c, 7, Paint()..color = pink);
    canvas.drawCircle(c, 3, Paint()..color = Colors.white);

    var step = 5000.0;
    for (final s in [10.0, 25.0, 50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0]) {
      if (s * ppm >= 40) {
        step = s;
        break;
      }
    }
    final y = size.height - 12;
    canvas.drawLine(Offset(10, y), Offset(10 + step * ppm, y),
        Paint()
          ..color = cyan
          ..strokeWidth = 3);
    drawText(
        canvas,
        step >= 1000 ? '${(step / 1000).round()} km' : '${step.round()} m',
        Offset(10, y - 18),
        cyan,
        11);
  }

  @override
  bool shouldRepaint(Radar old) => true;
}
