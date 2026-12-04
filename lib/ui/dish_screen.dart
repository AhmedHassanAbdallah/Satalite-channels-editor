import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/dish/dish_math.dart';
import 'theme.dart';
import 'widgets.dart';

/// Dish alignment helper: direction, elevation and LNB tilt for a satellite
/// from the user's place, plus live guidance with the phone's sensors.
class DishScreen extends StatefulWidget {
  const DishScreen({super.key});

  @override
  State<DishScreen> createState() => _DishScreenState();
}

class _DishScreenState extends State<DishScreen> {
  static const _kLat = 'dish_lat', _kLon = 'dish_lon', _kPlace = 'dish_place', _kSat = 'dish_sat';

  DishSatellite _sat = dishSatellites.first;
  double? _lat, _lon;
  String _place = '';
  bool _locating = false;

  bool _live = false;
  bool _lnbMode = false;
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<MagnetometerEvent>? _magSub;
  List<double>? _g, _m;
  PhonePointing? _phone;
  bool _noSensor = false;

  DishLook? get _look => _lat == null ? null : DishLook.of(_lat!, _lon!, _sat.longitude);

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _stopSensors();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      final sat = p.getDouble(_kSat);
      setState(() {
        _lat = p.getDouble(_kLat);
        _lon = p.getDouble(_kLon);
        _place = p.getString(_kPlace) ?? '';
        if (sat != null) _sat = dishSatellites.firstWhere((s) => s.longitude == sat, orElse: () => _sat);
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(_kSat, _sat.longitude);
      if (_lat != null) {
        await p.setDouble(_kLat, _lat!);
        await p.setDouble(_kLon, _lon!);
        await p.setString(_kPlace, _place);
      }
    } catch (_) {}
  }

  void _setPlace(double lat, double lon, String place) {
    setState(() {
      _lat = lat;
      _lon = lon;
      _place = place;
    });
    _save();
  }

  // ------------------------------------------------------------ location

  Future<void> _useGps() async {
    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _snack('شغّل الموقع (GPS) من إعدادات الموبايل');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _snack('من غير إذن الموقع اختار مدينتك أو اكتب الإحداثيات');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 30)),
      );
      _setPlace(pos.latitude, pos.longitude, 'مكاني (GPS)');
    } catch (_) {
      _snack('مقدرناش نجيب مكانك، اختار مدينتك أو اكتب الإحداثيات');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickCity() async {
    final city = await showModalBottomSheet<DishCity>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          children: [
            for (final c in dishCities)
              ListTile(
                leading: const Icon(Icons.location_city_rounded),
                title: Text(c.name),
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    );
    if (city != null) _setPlace(city.lat, city.lon, city.name);
  }

  Future<void> _typeCoordinates() async {
    final lat = TextEditingController(text: _lat?.toStringAsFixed(4) ?? '');
    final lon = TextEditingController(text: _lon?.toStringAsFixed(4) ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اكتب الإحداثيات'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: lat,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'خط العرض (مثال 30.04)'),
            ),
            TextField(
              controller: lon,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'خط الطول (مثال 31.23، الغرب بالسالب)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تمام')),
        ],
      ),
    );
    if (ok != true) return;
    final la = double.tryParse(lat.text.trim().replaceAll(',', '.'));
    final lo = double.tryParse(lon.text.trim().replaceAll(',', '.'));
    if (la == null || lo == null || la.abs() > 80 || lo.abs() > 180) {
      _snack('الإحداثيات مش صح');
      return;
    }
    _setPlace(la, lo, 'إحداثيات');
  }

  // ------------------------------------------------------------- sensors

  void _toggleLive() {
    if (_live) {
      _stopSensors();
      setState(() => _live = false);
      return;
    }
    setState(() {
      _live = true;
      _noSensor = false;
      _phone = null;
    });
    // Light smoothing: the raw readings jump a lot.
    List<double> smooth(List<double>? old, List<double> v) =>
        old == null ? v : [for (var i = 0; i < 3; i++) old[i] * 0.85 + v[i] * 0.15];
    void update() {
      if (_g == null || _m == null || !mounted) return;
      setState(() => _phone = DishLook.phoneBack(_g!, _m!));
    }

    void failed(Object _) {
      if (mounted) setState(() => _noSensor = true);
    }

    _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
      _g = smooth(_g, [e.x, e.y, e.z]);
      update();
    }, onError: failed);
    _magSub = magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
      _m = smooth(_m, [e.x, e.y, e.z]);
      update();
    }, onError: failed);
  }

  void _stopSensors() {
    _accSub?.cancel();
    _magSub?.cancel();
    _accSub = null;
    _magSub = null;
    _g = null;
    _m = null;
  }

  void _snack(String msg) {
    if (mounted) showAppSnack(context, msg);
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final look = _look;
    return Scaffold(
      appBar: AppBar(title: const Text('ضبط الطبق')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Card(
            color: AppTheme.amber.withValues(alpha: 0.12),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'مساعد تقريبي: مش بيقيس قوة الإشارة، والبوصلة بتتلخبط جنب الحديد والطبق نفسه. '
                'اضبط الطبق في الآخر على قوة وجودة الإشارة في الرسيفر.',
                style: TextStyle(height: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text('القمر', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 6),
          DropdownButtonFormField<DishSatellite>(
            initialValue: _sat,
            isExpanded: true,
            items: [for (final s in dishSatellites) DropdownMenuItem(value: s, child: Text(s.name))],
            onChanged: (s) {
              if (s == null) return;
              setState(() => _sat = s);
              _save();
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(child: Text('مكانك', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
              if (_lat != null)
                Text(
                  '$_place  ${_lat!.toStringAsFixed(2)}, ${_lon!.toStringAsFixed(2)}',
                  style: TextStyle(color: Theme.of(context).hintColor),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: _locating ? null : _useGps,
                icon: _locating
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.my_location_rounded),
                label: const Text('مكاني (GPS)'),
              ),
              FilledButton.tonalIcon(
                onPressed: _pickCity,
                icon: const Icon(Icons.location_city_rounded),
                label: const Text('اختار مدينة'),
              ),
              FilledButton.tonalIcon(
                onPressed: _typeCoordinates,
                icon: const Icon(Icons.edit_location_alt_rounded),
                label: const Text('إحداثيات'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (look == null)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('حدّد مكانك عشان نحسب اتجاه الطبق.', textAlign: TextAlign.center),
              ),
            )
          else if (!look.visible)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('القمر ده تحت الأفق من مكانك، مش هينفع تستقبله.', textAlign: TextAlign.center),
              ),
            )
          else ...[
            _results(look),
            const SizedBox(height: 16),
            _liveCard(look),
          ],
        ],
      ),
    );
  }

  Widget _results(DishLook look) {
    Widget item(IconData icon, String label, String value, String hint) => Expanded(
          child: Column(
            children: [
              Icon(icon, color: Colors.white),
              const SizedBox(height: 4),
              Text(value,
                  style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                  textDirection: TextDirection.ltr),
              Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              Text(hint, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ],
          ),
        );
    return GradientCard(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          item(Icons.explore_rounded, 'الاتجاه', '${look.azimuth.toStringAsFixed(1)}°',
              'من الشمال الحقيقي\nمع عقارب الساعة'),
          item(Icons.height_rounded, 'زاوية الميل', '${look.elevation.toStringAsFixed(1)}°', 'فوق الأفق'),
          item(Icons.rotate_right_rounded, 'ميل الـ LNB', '${look.skew.toStringAsFixed(1)}°', 'تقريبي'),
        ],
      ),
    );
  }

  Widget _liveCard(DishLook look) {
    final phone = _phone;
    String guide;
    double? da, de;
    if (!_live) {
      guide = 'شغّل التوجيه بالموبايل: امسك الموبايل وضهره ناحية القمر (زي ما بتوجّه الطبق) ومتحركوش بسرعة.';
    } else if (_noSensor) {
      guide = 'الموبايل ده مفيهوش حساس اتجاه (بوصلة).';
    } else if (phone == null) {
      guide = 'حرّك الموبايل ببطء…';
    } else if (_lnbMode) {
      final t = phone.tilt;
      if (t == null) {
        guide = 'وجّه ضهر الموبايل ناحية القمر';
      } else {
        final ds = DishLook.norm180(look.skew - t);
        guide =
            ds.abs() <= 2 ? 'الـ LNB تمام ✓' : '${ds > 0 ? 'لف الـ LNB يمين' : 'لف الـ LNB شمال'} ${ds.abs().round()}°';
      }
    } else {
      da = DishLook.norm180(look.azimuth - phone.azimuth);
      de = look.elevation - phone.elevation;
      if (da.abs() <= 2 && de.abs() <= 2) {
        guide = 'تمام، ده الاتجاه ✓';
      } else if (da.abs() > 2 && da.abs() >= de.abs()) {
        guide = '${da > 0 ? 'لف يمين' : 'لف شمال'} ${da.abs().round()}°';
      } else {
        guide = '${de > 0 ? 'ارفع لفوق' : 'نزّل لتحت'} ${de.abs().round()}°';
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.screen_rotation_alt_rounded, color: AppTheme.violet),
                const SizedBox(width: 8),
                const Expanded(
                    child: Text('التوجيه بالموبايل', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                Switch(value: _live, onChanged: (_) => _toggleLive()),
              ],
            ),
            if (_live) ...[
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('1. الاتجاه والميل')),
                  ButtonSegment(value: true, label: Text('2. الـ LNB')),
                ],
                selected: {_lnbMode},
                onSelectionChanged: (s) => setState(() => _lnbMode = s.first),
              ),
              const SizedBox(height: 12),
              if (!_lnbMode)
                SizedBox(
                  height: 220,
                  child: CustomPaint(
                    painter: _CompassPainter(
                      target: look.azimuth,
                      heading: phone?.azimuth,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    size: Size.infinite,
                  ),
                ),
              if (phone != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _lnbMode
                        ? 'الموبايل ${phone.tilt?.toStringAsFixed(0) ?? '-'}° / المطلوب ${look.skew.toStringAsFixed(0)}°'
                        : 'الموبايل: اتجاه ${phone.azimuth.toStringAsFixed(0)}° • ميل ${phone.elevation.toStringAsFixed(0)}°',
                    style: TextStyle(color: Theme.of(context).hintColor),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Text(
              guide,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: _live ? 22 : 14, fontWeight: _live ? FontWeight.w800 : FontWeight.w400),
            ),
            if (_live) ...[
              const SizedBox(height: 8),
              Text(
                _lnbMode
                    ? 'ثبّت الموبايل على دراع الـ LNB وضهره ناحية القمر وحافته الطويلة ماشية مع الدراع، '
                        'ولف الـ LNB لحد ما الرقمين يتساووا. اضبط الاتجاه والميل الأول.'
                    : 'البوصلة بتقيس الشمال المغناطيسي، وده بيفرق عن الحقيقي من 0 لـ 5 درجات في بلادنا، '
                        'فالاتجاه تقريبي. زاوية الميل أدق.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12, height: 1.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compass dial: north at the top, the satellite direction in green and the
/// phone's direction as a needle.
class _CompassPainter extends CustomPainter {
  final double target;
  final double? heading;
  final Color color;

  _CompassPainter({required this.target, required this.heading, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2 - 18;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color.withValues(alpha: 0.35);
    canvas.drawCircle(c, r, ring);
    Offset at(double deg, double len) {
      final a = (deg - 90) * math.pi / 180;
      return c + Offset(math.cos(a), math.sin(a)) * len;
    }

    for (var d = 0; d < 360; d += 30) {
      canvas.drawLine(at(d.toDouble(), r - 8), at(d.toDouble(), r), ring);
    }
    for (final (deg, label) in const [(0.0, 'N'), (90.0, 'E'), (180.0, 'S'), (270.0, 'W')]) {
      final tp = TextPainter(
        text: TextSpan(text: label, style: TextStyle(color: color, fontWeight: FontWeight.w800)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, at(deg, r + 10) - Offset(tp.width / 2, tp.height / 2));
    }
    canvas.drawLine(
      c,
      at(target, r),
      Paint()
        ..color = AppTheme.green
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(at(target, r), 9, Paint()..color = AppTheme.green);
    if (heading != null) {
      canvas.drawLine(
        c,
        at(heading!, r - 14),
        Paint()
          ..color = AppTheme.rose
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(c, 6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CompassPainter old) => old.heading != heading || old.target != target || old.color != color;
}
