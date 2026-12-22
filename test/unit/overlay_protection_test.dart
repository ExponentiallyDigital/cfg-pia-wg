// ID-1020: another app drawing over this one must not be able to steer a tap. Kotlin is not run by `flutter test`, so
// these read the sources; the behaviour is checked on a device.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final activity = File('android/app/src/main/kotlin/com/exponentiallydigital/pia_wireguard_cfga/MainActivity.kt')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('overlays are hidden from Android 12, and obscured touches filtered before it', () {
    expect(activity, contains('guardAgainstOverlays()\n    }'), reason: 'onCreate calls it');
    expect(
        activity,
        matches(RegExp(r'SDK_INT >= Build\.VERSION_CODES\.S\) \{\s*window\.setHideOverlayWindows\(true\)\s*'
            r'\} else \{\s*window\.decorView\.setFilterTouchesWhenObscured\(true\)')));
  });

  test('the manifest holds the permission hiding overlays needs, without which the app crashes at start', () {
    expect(manifest, contains('<uses-permission android:name="android.permission.HIDE_OVERLAY_WINDOWS" />'));
  });
}
