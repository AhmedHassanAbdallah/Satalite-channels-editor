import 'dart:math' as math;

/// Where to point a dish at a geostationary satellite. Longitudes are east
/// positive. Earth radius 6378.137 km, geostationary radius 42164.17 km.
///   azimuth   = atan2(sin dl, -cos dl · sin φ)   (true north = 0, clockwise)
///   elevation = asin((Rs cos dl cos φ − Re) / range)
///   skew      = atan2(sin dl, tan φ)              (LNB polarisation tilt)
class DishLook {
  final double azimuth;
  final double elevation;
  final double skew;
  final double rangeKm;

  const DishLook(this.azimuth, this.elevation, this.skew, this.rangeKm);

  bool get visible => elevation > 0;

  static const double _re = 6378.137, _rs = 42164.17;

  factory DishLook.of(double lat, double lon, double satLon) {
    final phi = _rad(lat);
    final dl = _rad(norm180(satLon - lon));
    const rs = _rs / _re;
    final east = rs * math.sin(dl);
    final north = -rs * math.cos(dl) * math.sin(phi);
    final up = rs * math.cos(dl) * math.cos(phi) - 1.0;
    final range = math.sqrt(east * east + north * north + up * up);
    return DishLook(
      norm360(_deg(math.atan2(east, north))),
      _deg(math.asin(up / range)),
      _deg(math.atan2(math.sin(dl), math.tan(phi))),
      range * _re,
    );
  }

  static double _rad(double d) => d * math.pi / 180;
  static double _deg(double r) => r * 180 / math.pi;

  static double norm360(double a) {
    a %= 360.0;
    return a < 0 ? a + 360.0 : a;
  }

  static double norm180(double a) {
    a = norm360(a);
    return a > 180 ? a - 360 : a;
  }

  /// Where the back of the phone points, from the accelerometer (gravity)
  /// and magnetometer in phone axes (x right, y up the screen, z out of the
  /// screen): azimuth from magnetic north, elevation above the horizon, and
  /// the tilt of the phone's short side around that direction (for the LNB;
  /// null when pointing almost straight up or down). Null while the readings
  /// are unusable.
  static PhonePointing? phoneBack(List<double> g, List<double> m) {
    // World frame as in Android's getRotationMatrix: H = east, N = north, A = up.
    final ax = g[0], ay = g[1], az = g[2];
    final hx0 = m[1] * az - m[2] * ay, hy0 = m[2] * ax - m[0] * az, hz0 = m[0] * ay - m[1] * ax;
    final normH = math.sqrt(hx0 * hx0 + hy0 * hy0 + hz0 * hz0);
    final normA = math.sqrt(ax * ax + ay * ay + az * az);
    if (normH < 0.1 || normA < 0.1) return null;
    final h = [hx0 / normH, hy0 / normH, hz0 / normH];
    final a = [ax / normA, ay / normA, az / normA];
    final n = [a[1] * h[2] - a[2] * h[1], a[2] * h[0] - a[0] * h[2], a[0] * h[1] - a[1] * h[0]];
    // The back of the phone is −z: minus the z column of the rotation matrix.
    final px = -h[2], py = -n[2], pz = -a[2];
    final azimuth = norm360(_deg(math.atan2(px, py)));
    final elevation = _deg(math.asin(pz.clamp(-1.0, 1.0)));
    // LNB: angle of the phone's x axis from the horizontal sideways direction.
    double? tilt;
    var sx = -py, sy = px;
    final sn = math.sqrt(sx * sx + sy * sy);
    if (sn > 0.2) {
      sx /= sn;
      sy /= sn;
      final vx = -pz * sy, vy = pz * sx, vz = px * sy - py * sx; // p × s
      final xx = h[0], xy = n[0], xz = a[0]; // phone x axis in the world
      var t = _deg(math.atan2(xx * vx + xy * vy + xz * vz, xx * sx + xy * sy));
      if (t > 90) t -= 180;
      if (t < -90) t += 180;
      tilt = t;
    }
    return PhonePointing(azimuth, elevation, tilt);
  }
}

class PhonePointing {
  final double azimuth;
  final double elevation;
  final double? tilt;
  const PhonePointing(this.azimuth, this.elevation, this.tilt);
}

class DishSatellite {
  final String name;
  final double longitude;
  const DishSatellite(this.name, this.longitude);
}

const List<DishSatellite> dishSatellites = [
  DishSatellite('نايل سات / يوتلسات 7° غرب', -7),
  DishSatellite('يوتلسات 5° غرب', -5),
  DishSatellite('هيسباسات 30° غرب', -30),
  DishSatellite('يوتلسات 9° شرق', 9),
  DishSatellite('هوت بيرد 13° شرق', 13),
  DishSatellite('يوتلسات 16° شرق', 16),
  DishSatellite('أسترا 19.2° شرق', 19.2),
  DishSatellite('عرب سات / بدر 26° شرق', 26),
  DishSatellite('أسترا 28.2° شرق', 28.2),
  DishSatellite('عرب سات 30.5° شرق', 30.5),
  DishSatellite('تركسات 42° شرق', 42),
  DishSatellite('ياه سات 52.5° شرق', 52.5),
];

class DishCity {
  final String name;
  final double lat;
  final double lon;
  const DishCity(this.name, this.lat, this.lon);
}

/// Main cities, for people who would rather pick than use GPS.
const List<DishCity> dishCities = [
  DishCity('القاهرة', 30.04, 31.24),
  DishCity('الإسكندرية', 31.20, 29.92),
  DishCity('الجيزة', 30.01, 31.21),
  DishCity('المنصورة', 31.04, 31.38),
  DishCity('طنطا', 30.79, 31.00),
  DishCity('الزقازيق', 30.59, 31.50),
  DishCity('بورسعيد', 31.26, 32.30),
  DishCity('السويس', 29.97, 32.53),
  DishCity('الإسماعيلية', 30.60, 32.27),
  DishCity('دمياط', 31.42, 31.81),
  DishCity('الفيوم', 29.31, 30.84),
  DishCity('بني سويف', 29.07, 31.10),
  DishCity('المنيا', 28.10, 30.75),
  DishCity('أسيوط', 27.18, 31.18),
  DishCity('سوهاج', 26.56, 31.69),
  DishCity('قنا', 26.16, 32.72),
  DishCity('الأقصر', 25.69, 32.64),
  DishCity('أسوان', 24.09, 32.90),
  DishCity('الغردقة', 27.26, 33.81),
  DishCity('مرسى مطروح', 31.35, 27.24),
  DishCity('شرم الشيخ', 27.92, 34.33),
  DishCity('العريش', 31.13, 33.80),
  DishCity('الرياض', 24.71, 46.68),
  DishCity('جدة', 21.49, 39.19),
  DishCity('مكة', 21.39, 39.86),
  DishCity('المدينة', 24.47, 39.61),
  DishCity('الدمام', 26.42, 50.09),
  DishCity('أبها', 18.22, 42.51),
  DishCity('تبوك', 28.38, 36.57),
  DishCity('الكويت', 29.38, 47.99),
  DishCity('الدوحة', 25.29, 51.53),
  DishCity('المنامة', 26.23, 50.59),
  DishCity('أبوظبي', 24.45, 54.38),
  DishCity('دبي', 25.20, 55.27),
  DishCity('مسقط', 23.59, 58.41),
  DishCity('صنعاء', 15.37, 44.19),
  DishCity('عدن', 12.79, 45.02),
  DishCity('عمّان', 31.95, 35.93),
  DishCity('القدس', 31.77, 35.21),
  DishCity('غزة', 31.50, 34.47),
  DishCity('بيروت', 33.89, 35.50),
  DishCity('دمشق', 33.51, 36.28),
  DishCity('حلب', 36.20, 37.13),
  DishCity('بغداد', 33.32, 44.36),
  DishCity('البصرة', 30.51, 47.78),
  DishCity('أربيل', 36.19, 44.01),
  DishCity('الخرطوم', 15.50, 32.56),
  DishCity('بورتسودان', 19.62, 37.22),
  DishCity('طرابلس', 32.89, 13.19),
  DishCity('بنغازي', 32.12, 20.09),
  DishCity('تونس', 36.81, 10.18),
  DishCity('صفاقس', 34.74, 10.76),
  DishCity('الجزائر', 36.75, 3.06),
  DishCity('وهران', 35.70, -0.63),
  DishCity('قسنطينة', 36.37, 6.61),
  DishCity('الرباط', 34.02, -6.84),
  DishCity('الدار البيضاء', 33.57, -7.59),
  DishCity('مراكش', 31.63, -8.01),
  DishCity('نواكشوط', 18.08, -15.98),
  DishCity('مقديشو', 2.05, 45.32),
  DishCity('جيبوتي', 11.59, 43.15),
];
