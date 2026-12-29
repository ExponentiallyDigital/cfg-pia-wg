// entitlement.dart - one place that answers "has this user paid?".
//
// This program is free software: you can redistribute it and/or modify it under the terms
// of the GNU General Public License as published by the Free Software Foundation, either
// version 3 of the License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
// without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
// See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with this program.
// If not, see https://www.gnu.org/licenses/.
//
// Copyright (C) 2026 Andrew Newbury.
//
// The ONLY place the rest of the app asks about payment, and the only place that touches the
// RevenueCat SDK. Every gated screen reads [isUnlocked]; none of them import `purchases_flutter`.
//
// THE KEY IS NOT COMPILED IN. It arrives as `--dart-define=REVENUECAT_ANDROID_KEY=...`, or on iOS
// `--dart-define=REVENUECAT_IOS_KEY=...` (ID-401), which the release workflow supplies from a repository secret. That is not for secrecy - RevenueCat's public
// key is designed to be embedded and can be read out of any APK - it is so that a build WITHOUT the
// key behaves correctly. Google Play refuses purchases from an artifact it did not distribute, so a
// self-built copy could never complete a paywall. Rather than show one it cannot honour, a keyless
// build has no purchasing at all and everything is unlocked, which is exactly what the paywall
// itself promises: the source is on GitHub, and what you are paying for is not having to build it.
//
// The corollary is that a release build MUST carry the key or it ships the paid features to
// everyone. `.github/workflows/release.yml` fails the build when the secret is empty.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'plain_error.dart';
import 'l10n.dart';

/// Whether the paid features are available to this user.
/// Thrown before a purchase or restore when Google Play cannot be reached at all (ID-288).
class StoreUnreachableException implements Exception {
  const StoreUnreachableException();
  @override
  String toString() => currentL10n.storeUnreachable(Entitlement.storeNameStart);
}

abstract class Entitlement {
  /// Supplied at build time; empty in a local or self-built copy. See the file header.
  static const androidKey = String.fromEnvironment('REVENUECAT_ANDROID_KEY');

  /// The iOS build's key, from the App Store app in RevenueCat (ID-401, ID-464).
  static const iosKey = String.fromEnvironment('REVENUECAT_IOS_KEY');

  /// True when this build sells through the App Store: iOS, read through [defaultTargetPlatform] so a
  /// test can run as iOS.
  static bool get _appStore => defaultTargetPlatform == TargetPlatform.iOS;

  /// The key for this platform's store.
  static String get apiKey => _debugKey ?? keyFor(appStore: _appStore, ios: iosKey, android: androidKey);

  static String? _debugKey;

  /// Test seam only - gives a test build a key, so the purchase paths can run against a stand-in for the store's
  /// channel, and puts every other piece of state back as a launch finds it. `null` for no key.
  static void debugReset({String? apiKey}) {
    _debugKey = apiKey;
    _held = false;
    _override = null;
    _onChanged = null;
    _onLog = null;
    storeReachable = _lookupStore;
    hostLookup = InternetAddress.lookup;
  }

  /// [ios] on the App Store, [android] everywhere else. Apart so a test can tell the two keys apart:
  /// every test build has both empty.
  static String keyFor({required bool appStore, required String ios, required String android}) =>
      appStore ? ios : android;

  /// The store as a sentence names it. App Review refuses an app that names another platform
  /// (guideline 2.3.10), so an iPhone never reads "Google Play".
  static String get storeName => _appStore ? currentL10n.storeNameApple : 'Google Play';

  /// [storeName] at the start of a sentence.
  static String get storeNameStart => _appStore ? currentL10n.storeNameAppleStart : 'Google Play';

  /// The devices one purchase covers, as the purchase screen names them: the store account is what they share, and Google Play and
  /// the App Store don't share purchases. An iPhone never reads "Android" (guideline 2.3.10).
  static String get deviceBrand => _appStore ? 'Apple' : 'Android';

  /// The account a purchase belongs to.
  static String get accountName => _appStore ? currentL10n.storeAccountApple : currentL10n.storeAccountGoogle;

  /// RESTORE PURCHASE's note, which names this phone's account. Two whole sentences, as a language can change the word's form (ID-1327).
  static String get restoreNote => _appStore ? currentL10n.setRestoreNoteApple : currentL10n.setRestoreNote;

  /// The entitlement identifier configured in the RevenueCat dashboard. This string has to match
  /// exactly, and a mismatch fails in the worst way available: purchases succeed and unlock nothing.
  static const entitlementId = 'router_features';

  /// False when this build cannot take money, which is the honest state of a keyless build.
  static bool get purchasingAvailable => apiKey.isNotEmpty;

  /// True when the paid features are available.
  ///
  /// A build that cannot sell anything withholds nothing. Otherwise it is what RevenueCat last
  /// told us, which defaults to LOCKED: a first run that cannot reach the store has no evidence of
  /// a purchase, and inventing one would give the app away to anyone who turns off their wifi.
  /// A returning customer is covered by the SDK's own cache, so offline does not lock them out.
  static bool get isUnlocked => _override ?? (!purchasingAvailable || _held);

  /// True when this copy was bought from a store: the build can sell and the unlock is held. The same test as ABOUT's "licensed"
  /// (`licenceStatus`), so a copy built without a store key, "homegrown", is not (ID-888).
  static bool get boughtFromStore => purchasingAvailable && isUnlocked;

  static bool _held = false;
  static bool? _override;

  /// Test seam only - pins the answer for one test. `null` restores the real behaviour.
  static void debugSetUnlocked(bool? value) {
    if (!kReleaseMode) _override = value;
  }

  /// Starts the SDK and begins reporting entitlement changes to [onChanged].
  ///
  /// Called once, at launch. **Never throws**: a store that cannot be reached must not stop the app
  /// starting, because everything except the paid screens works without it.
  static Future<void> configure({
    required void Function(bool unlocked) onChanged,
    void Function(String message) onLog = _ignore,
  }) async {
    if (!purchasingAvailable) return;
    _onLog = onLog;
    try {
      await Purchases.setLogLevel(LogLevel.error);
      await Purchases.configure(PurchasesConfiguration(apiKey));
      // Registered BEFORE the first fetch, so a purchase completing during startup cannot slip
      // between the two and leave a paying customer looking at a locked screen.
      _onChanged = onChanged;
      Purchases.addCustomerInfoUpdateListener(_apply);
      _apply(await Purchases.getCustomerInfo());
      // A reinstall, or a new phone, arrives as a brand-new anonymous id that RevenueCat has never
      // seen and which holds nothing. `syncPurchasesForResult` hands it whatever the store already
      // knows this account owns, and its answer is applied here as well as through the listener above.
      //
      // NOT `restorePurchases`, which RevenueCat says must never be called programmatically: it can
      // raise an operating-system sign-in prompt, and one of those on a cold start, unasked, is
      // both alarming and inexplicable. Restore stays on a button the user presses.
      if (!_held) _apply((await Purchases.syncPurchasesForResult()).customerInfo);
    } catch (e) {
      onLog(currentL10n.storeUnavailable(_plain(e)));
    }
  }

  /// The store's OWN localised price for the unlock, or null when there is nothing to sell.
  ///
  /// Never format a price locally. The wrong currency destroys trust instantly and silently.
  static Future<String?> price() async {
    final package = await _package();
    return package?.storeProduct.priceString;
  }

  /// Buys the unlock. True when the entitlement is held afterwards.
  ///
  /// A cancellation is a normal outcome, not an error, so it returns false rather than throwing.
  static Future<bool> purchase() async {
    final nothing = currentL10n.storeNothing;
    // A build with no store has nothing to sell, and no reason to look for Google Play.
    if (!purchasingAvailable) throw Exception(nothing);
    await _ensureStoreReachable();
    final package = await _package();
    if (package == null) throw Exception(nothing);
    try {
      final result = await Purchases.purchase(PurchaseParams.package(package));
      return _apply(result.customerInfo);
    } on PlatformException catch (e) {
      if (PurchasesErrorHelper.getErrorCode(e) == PurchasesErrorCode.purchaseCancelledError) return false;
      rethrow;
    }
  }

  /// Recovers a purchase made on another device or before a reinstall.
  ///
  /// **Only ever from a control the user pressed.** RevenueCat's own guidance: called
  /// programmatically it can raise an operating-system sign-in prompt, which is alarming when
  /// nobody asked for it. The launch path uses `syncPurchasesForResult` instead - see [configure].
  ///
  /// The app never calls `logIn`, so every customer is anonymous and their purchase is tied to
  /// their Google account rather than to anything this app stores. That is why restore works with
  /// no local state at all, and why `android:allowBackup="false"` costs nothing here.
  ///
  /// Offline, the store's answer is the copy it kept, which holds no purchase, so it read as "No
  /// purchase found" for an account that had one (ID-288). It is asked only once the store answers.
  static Future<bool> restore() async {
    await _ensureStoreReachable();
    return _apply(await Purchases.restorePurchases());
  }

  /// Whether the store's servers can be reached. Replaceable in tests.
  static Future<bool> Function() storeReachable = _lookupStore;

  /// The name looked up to tell "offline" from "the store said no".
  static String get storeHost => _appStore ? 'buy.itunes.apple.com' : 'play.googleapis.com';

  /// The name lookup [_lookupStore] makes. Replaceable in tests, which have no store to ask.
  static Future<List<InternetAddress>> Function(String host) hostLookup = InternetAddress.lookup;

  static Future<bool> _lookupStore() async {
    try {
      final found = await hostLookup(storeHost).timeout(const Duration(seconds: 5));
      return found.isNotEmpty;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Checked before handing over to the store. In aeroplane mode a purchase waited about a minute,
  /// then Google Play's own "No internet connection" sheet came up and would not go away, and a
  /// restore reported no purchase (LCK-7). Now it says at once that the store can't be reached.
  static Future<void> _ensureStoreReachable() async {
    if (!await storeReachable()) throw const StoreUnreachableException();
  }

  /// True when [e] is Google Play saying the payment has not cleared yet - a slow card, or a bank that
  /// needs approving. Not a failure: the unlock arrives when it clears.
  static bool isPaymentPending(Object e) {
    if (e is! PlatformException) return false;
    try {
      return PurchasesErrorHelper.getErrorCode(e) == PurchasesErrorCode.paymentPendingError;
    } catch (_) {
      return false;
    }
  }

  /// A sentence a person can act on for anything a purchase or restore throws, with the store's own
  /// error code in brackets so the app log still helps in a bug report.
  ///
  /// The paywall used to show the plugin's raw exception text, and log nothing at all.
  static String describeStoreError(Object e) {
    if (e is! PlatformException) return plainError(e);
    // A code that isn't a number is no store error code. purchases_flutter 11.0.1 threw on one and
    // 11.0.2 calls it unknownError, which would hide the raw code a bug report needs (ID-590).
    if (int.tryParse(e.code) == null) return e.message ?? e.code;
    final PurchasesErrorCode code;
    try {
      code = PurchasesErrorHelper.getErrorCode(e);
    } catch (_) {
      return e.message ?? e.code;
    }
    final detail = switch (code) {
      PurchasesErrorCode.paymentPendingError => currentL10n.storePending(storeName),
      PurchasesErrorCode.networkError => currentL10n.storeNetwork,
      PurchasesErrorCode.productAlreadyPurchasedError => currentL10n.storeAlreadyOwned(accountName),
      PurchasesErrorCode.purchaseNotAllowedError => currentL10n.storeNotAllowed,
      PurchasesErrorCode.productNotAvailableForPurchaseError => currentL10n.storeNotForSale,
      PurchasesErrorCode.storeProblemError => currentL10n.storeProblem(storeNameStart),
      _ => e.message ?? currentL10n.storeGeneric,
    };
    return '$detail (${code.name})';
  }

  /// The first package of the current offering, or null when there is nothing to sell.
  ///
  /// Says WHY in the app log. Three different faults all present as one disabled button reading
  /// "Not available right now", and they are fixed in three different places: the store being
  /// unreachable, no offering marked CURRENT in the RevenueCat dashboard, and an offering whose
  /// product Google Play would not return - which is what a newly activated product looks like
  /// before it has propagated. Guessing between those from the button alone wastes an evening.
  static Future<Package?> _package() async {
    if (!purchasingAvailable) return null;
    try {
      final offerings = await Purchases.getOfferings();
      final current = offerings.current;
      if (current == null) {
        _log(currentL10n.storeNoCurrent(offerings.all.length));
        return null;
      }
      final packages = current.availablePackages;
      if (packages.isEmpty) {
        _log(currentL10n.storeNoPackages(current.identifier));
        return null;
      }
      return packages.first;
    } catch (e) {
      _log(currentL10n.storeOfferingsFailed(_plain(e)));
      return null;
    }
  }

  // One place applies a CustomerInfo, whether it came from the launch fetch, the SDK's own
  // listener, a purchase or a restore. Holding the callback here rather than passing it in means
  // no path can quietly update the entitlement without telling the UI.
  static void Function(bool)? _onChanged;
  static void Function(String)? _onLog;

  static void _log(String message) => _onLog?.call(message);

  static bool _apply(CustomerInfo info) {
    final held = info.entitlements.active.containsKey(entitlementId);
    if (held != _held) {
      _held = held;
      _onChanged?.call(held);
    }
    return held;
  }

  static void _ignore(String _) {}

  static String _plain(Object e) => plainError(e);
}
