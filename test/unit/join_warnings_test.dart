// test/unit/join_warnings_test.dart - two warnings on a DEVICES row don't run together, in any language (ID-1332).
import 'package:cfg_pia_wg/device_assignment.dart';
import 'package:cfg_pia_wg/l10n.dart';
import 'package:cfg_pia_wg/widgets/slot_text.dart';
import 'package:flutter_test/flutter_test.dart';

const _tunnel = 'wgc1:pia-uk';

/// Every warning that can come first in the row, then the two that can follow it.
List<String> _first(AppLocalizations l) =>
    [l.devPinnedGone, l.devPinnedGoneOpen, l.devGuardMissing(_tunnel), l.devTunnelDownBlocked(_tunnel), l.devExitTraffic(_tunnel, 'wgc5:pia-nz')];

List<String> _after(AppLocalizations l) => [l.pinReservationDiffers('192.168.1.20', '192.168.1.30'), l.devForeignRule('wanpin')];

void main() {
  test('one full stop, the language\'s own, stands between two warnings in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l = lookupAppLocalizations(locale);
      final stop = l.localeName == 'ja' || l.localeName.startsWith('zh') ? '。' : '.';
      for (final a in _first(l)) {
        for (final b in _after(l)) {
          final bare = a.endsWith(stop) ? a.substring(0, a.length - 1) : a;
          expect(joinWarnings([a, b], l.localeName), '$bare$stop $b', reason: l.localeName);
        }
      }
    }
  });

  test('a warning on its own is left as it was written, and three each keep their place', () {
    expect(joinWarnings(['it leaks'], 'en'), 'it leaks');
    expect(joinWarnings(['one', 'two.', 'three'], 'en'), 'one. two. three');
  });

  test("a tunnel's name at the end keeps its colour, without the full stop in it", () {
    final said = joinWarnings([englishL10n.devExitTraffic(_tunnel, 'wgc5:pia-nz'), 'Next.'], 'en');
    expect([for (final m in kSlotLabelPattern.allMatches(said)) m[0]], [_tunnel, 'wgc5:pia-nz']);
    expect(said, contains('wgc5:pia-nz. Next.'));
  });
}
