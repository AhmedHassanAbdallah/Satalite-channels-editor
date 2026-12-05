import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/dish/dish_math.dart';

void main() {
  test('Cairo to Nilesat 7°W', () {
    final l = DishLook.of(30.04, 31.24, -7);
    expect(l.visible, isTrue);
    expect(l.azimuth, closeTo(237.6, 0.5));
    expect(l.elevation, closeTo(35.8, 0.3));
  });

  test('a satellite on the same meridian is due south with no skew', () {
    final l = DishLook.of(30, 26, 26);
    expect(l.azimuth, closeTo(180, 0.01));
    expect(l.skew, closeTo(0, 0.01));
    expect(l.elevation, closeTo(55.0, 0.2));
  });

  test('below the horizon', () {
    expect(DishLook.of(30, 31, -150).visible, isFalse);
  });

  test('phone pointing: back to the north, level, upright', () {
    // Phone upright, screen towards the user facing south, back to the north:
    // gravity along +y, magnetic field north along −z and down along −y.
    final p = DishLook.phoneBack([0, 9.8, 0], [0, -30, -20])!;
    expect(p.azimuth, closeTo(0, 0.5));
    expect(p.elevation, closeTo(0, 0.5));
    expect(p.tilt, closeTo(0, 0.5));
  });

  test('phone pointing: back to the east, raised 30°', () {
    // Device x = north, back (−z) = cos30·E + sin30·U, so y = z × x =
    // sin30·E − cos30·U and "up" in device axes is (0, −cos30, −sin30).
    const c = 0.8660254, s = 0.5;
    final up = [0.0, -c, -s];
    // Field: north (device x) plus down (−up).
    final m = [30.0, -20 * up[1], -20 * up[2]];
    final p = DishLook.phoneBack([for (final u in up) u * 9.8], m)!;
    expect(p.azimuth, closeTo(90, 0.5));
    expect(p.elevation, closeTo(30, 0.5));
  });
}
