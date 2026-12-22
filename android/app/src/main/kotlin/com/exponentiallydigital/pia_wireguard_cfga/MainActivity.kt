package com.exponentiallydigital.pia_wireguard_cfga

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.os.PersistableBundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /**
     * FLAG_SECURE blocks screenshots and screen recording, and blanks the app in the Recent Apps
     * switcher. It is skipped for a DEBUG build so the app can be captured on a device while
     * testing; a release build always sets it, which is the only thing that ships.
     *
     * To capture a RELEASE build temporarily, set this to true - and put it back.
     */
    private val allowScreenCaptureInRelease = false

    override fun onCreate(savedInstanceState: Bundle?) {
        if (!BuildConfig.DEBUG && !allowScreenCaptureInRelease) {
            window.setFlags(
                WindowManager.LayoutParams.FLAG_SECURE,
                WindowManager.LayoutParams.FLAG_SECURE
            )
        }
        super.onCreate(savedInstanceState)
        guardAgainstOverlays()
    }

    /**
     * ID-1020: another app drawing over this one can steer a tap onto DELETE or ENABLE. Android 12 and later can hide
     * other apps' overlays while this window shows. It only blocks taps through overlays that are 80% opaque or more by
     * itself, and filtering every obscured tap there would stop taps for someone with a screen dimmer running, so the
     * filter is for Android 11 and earlier, which have no way to hide an overlay.
     */
    private fun guardAgainstOverlays() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            window.setHideOverlayWindows(true)
        } else {
            window.decorView.setFilterTouchesWhenObscured(true)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // MUST come first: this is where the generated plugin registrant runs. Skipping it
        // silently breaks path_provider, share_plus, url_launcher and package_info_plus.
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    METHOD_GET_BUILD_INFO -> result.success(collectBuildInfo())
                    METHOD_GET_DEVICE_NAME -> result.success(deviceName())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CLIPBOARD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    METHOD_CLEAR_CLIPBOARD -> clearClipboard(result)
                    METHOD_COPY_SENSITIVE -> copySensitive(call.argument<String>("text") ?: "", result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BATTERY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    METHOD_IS_BATTERY_OPTIMISED -> result.success(isBatteryOptimised())
                    METHOD_OPEN_APP_SETTINGS -> openAppSettings(result)
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * ID-521: true unless the app is Unrestricted. On a Galaxy Tab S10 FE with optimisation on, the
     * home screen widget refreshed only while the app was open.
     */
    private fun isBatteryOptimised(): Boolean {
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        return !power.isIgnoringBatteryOptimizations(packageName)
    }

    /**
     * The app's own page in Android's settings, where Battery -> Unrestricted is one tap away. It
     * needs no permission; asking Android to exempt the app directly needs one Play restricts.
     */
    private fun openAppSettings(result: MethodChannel.Result) {
        try {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
            )
            result.success(null)
        } catch (e: Exception) {
            result.error(ERROR_UNAVAILABLE, e.message, null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Detach the handlers so the engine does not retain this Activity.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CLIPBOARD_CHANNEL)
            .setMethodCallHandler(null)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BATTERY_CHANNEL)
            .setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * Empties the system clipboard silently.
     *
     * Dart used to do this by copying an empty string, but Android shows its clipboard preview
     * for any copy, so exiting the app - or the 60-second countdown expiring - flashed a
     * "copied" popup at a user who had not copied anything.
     *
     * clearPrimaryClip() arrived at API 28 (P) and minSdk here is 24. Below that there is no
     * silent option, so this reports an error and Dart falls back to writing an empty string,
     * popup and all. Any failure is reported the same way rather than swallowed, so the
     * clipboard is emptied one way or the other.
     */
    private fun clearClipboard(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.error(ERROR_UNSUPPORTED, "clearPrimaryClip() requires API 28", null)
            return
        }
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        if (clipboard == null) {
            result.error(ERROR_UNAVAILABLE, "No ClipboardManager", null)
            return
        }
        clipboard.clearPrimaryClip()
        // Read back (ID-313). Android 10+ hides the clipboard from an app without focus - hasPrimaryClip()
        // then says false whatever is on it - so the check only counts while this app has focus.
        result.success(hasWindowFocus() && !clipboard.hasPrimaryClip())
    }

    /**
     * Copies [text] marked sensitive, so Android 13+ hides it in the clipboard preview and keyboard
     * suggestions instead of showing a private key on screen (ID-313). Labelled, so a copy the app
     * could not clear - because it was killed inside the 60 seconds - can be recognised and cleared
     * at the next start without touching anything the user copied from elsewhere.
     */
    private fun copySensitive(text: String, result: MethodChannel.Result) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        if (clipboard == null) {
            result.error(ERROR_UNAVAILABLE, "No ClipboardManager", null)
            return
        }
        val clip = ClipData.newPlainText(CLIP_LABEL, text)
        val sensitiveKey = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ClipDescription.EXTRA_IS_SENSITIVE
        } else {
            "android.content.extra.IS_SENSITIVE"
        }
        clip.description.extras = PersistableBundle().apply { putBoolean(sensitiveKey, true) }
        clipboard.setPrimaryClip(clip)
        result.success(null)
    }

    /**
     * A config copied just before the app was killed outlives the 60-second countdown, which died
     * with the process. At the first moment this window has focus - the earliest Android 10+ lets
     * an app see the clipboard - clear it if what is there is this app's own labelled copy, and
     * leave anything copied from elsewhere alone (ID-313).
     */
    private var ownClipChecked = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || ownClipChecked) return
        ownClipChecked = true
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        if (clipboard.primaryClipDescription?.label == CLIP_LABEL && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            clipboard.clearPrimaryClip()
        }
    }

    /**
     * Build- and run-time provenance for the About screen (lib/screens/about_screen.dart).
     *
     * Every value is a String so the platform channel hands Dart a plain Map<String, String>
     * -- no mixed-type StandardMessageCodec surprises and no per-key casting in Dart.
     *
     * Compile-time values come from BuildConfig (see android/app/build.gradle.kts);
     * BUILD_TYPE / VERSION_NAME / VERSION_CODE / APPLICATION_ID / DEBUG are generated by AGP
     * itself once buildFeatures.buildConfig is enabled.
     */
    private fun collectBuildInfo(): Map<String, String> {
        var versionName = UNKNOWN
        var buildNumber = UNKNOWN
        try {
            val info = ownPackageInfo()
            versionName = info.versionName ?: UNKNOWN
            buildNumber = longVersionCodeOf(info).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            // Cannot normally happen when querying our own package, but a partially removed
            // or heavily customised ROM install can still throw. Fall through with UNKNOWN
            // rather than crashing the About screen.
        }

        return mapOf(
            "versionName" to versionName,
            "buildNumber" to buildNumber,
            "installer" to installerLabel(),
            "buildTimestamp" to BuildConfig.BUILD_TIMESTAMP,
            "buildType" to BuildConfig.BUILD_TYPE, // AGP-generated: debug / profile / release
            "commitHash" to BuildConfig.GIT_COMMIT_HASH,
            "commitDate" to BuildConfig.GIT_COMMIT_DATE,
            "gitBranch" to BuildConfig.GIT_BRANCH,
            "runnerId" to BuildConfig.CI_RUNNER_ID,
            "cpuAbi" to (Build.SUPPORTED_ABIS?.firstOrNull() ?: UNKNOWN),
            "osVersion" to osVersionLabel(),
            "compileSdk" to BuildConfig.COMPILE_SDK,
            "kotlinVersion" to BuildConfig.KOTLIN_VERSION
        )
    }

    /**
     * getPackageInfo(String, Int) was deprecated at API 33 (TIRAMISU) in favour of the
     * PackageInfoFlags overload. The SDK_INT check is inline so lint's NewApi is satisfied
     * without pulling in androidx.annotation's @RequiresApi.
     */
    @Suppress("DEPRECATION")
    private fun ownPackageInfo(): PackageInfo =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0L))
        } else {
            packageManager.getPackageInfo(packageName, 0)
        }

    /**
     * PackageInfo.longVersionCode arrived at API 28 (P); minSdk here is 24, so the legacy int
     * field is still reachable.
     *
     * androidx.core's PackageInfoCompat would do exactly this, and androidx.core:core IS on
     * the compile classpath -- but only transitively, via the Flutter embedding. This module
     * deliberately has no dependencies {} block, and declaring androidx.core would force the
     * STRICT lockfiles to be regenerated for a two-line branch. Not worth it.
     */
    @Suppress("DEPRECATION")
    private fun longVersionCodeOf(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }

    /** Human-readable install source, e.g. "Google Play" or "adb / shell". */
    private fun installerLabel(): String {
        val installerPackage: String? =
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    // getInstallerPackageName() was deprecated at API 30 (R) in favour of
                    // getInstallSourceInfo(). installingPackageName is the package that
                    // requested the install; it is null once that installer is itself gone.
                    packageManager.getInstallSourceInfo(packageName).installingPackageName
                } else {
                    legacyInstallerPackageName()
                }
            } catch (_: PackageManager.NameNotFoundException) {
                null
            }

        if (installerPackage.isNullOrBlank()) {
            // `adb install`, `flutter run`, and sideloads whose installer has since been
            // removed all land here. This is the normal case for a local debug build.
            return "Sideloaded (no install source)"
        }
        // An unrecognised installer falls back to its raw package name -- more useful on an
        // About screen than collapsing everything unknown into a single label.
        return INSTALLER_LABELS[installerPackage] ?: installerPackage
    }

    /**
     * Deprecated at API 30 and only ever reached on API 24..29, so the suppression is scoped
     * to this one-line helper instead of blanketing the caller.
     */
    @Suppress("DEPRECATION")
    private fun legacyInstallerPackageName(): String? =
        packageManager.getInstallerPackageName(packageName)

    /** The device's name, as Settings shows it, which labels its widget key (ID-991). Needs no permission. */
    private fun deviceName(): String =
        Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME) ?: Build.MODEL

    private fun osVersionLabel(): String {
        // RELEASE_OR_CODENAME (API 30+) reports e.g. "VanillaIceCream" on preview builds,
        // where plain RELEASE is the useless placeholder "REL".
        val release =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Build.VERSION.RELEASE_OR_CODENAME
            } else {
                Build.VERSION.RELEASE
            } ?: UNKNOWN
        return "Android $release (API ${Build.VERSION.SDK_INT})"
    }

    private companion object {
        const val CHANNEL = "com.exponentiallydigital.pia_wireguard_cfga/build_info"
        const val METHOD_GET_BUILD_INFO = "getBuildInfo"
        const val METHOD_GET_DEVICE_NAME = "getDeviceName"
        // Mirrored in lib/clipboard_service.dart; a test fails if the two drift apart.
        const val CLIPBOARD_CHANNEL = "com.exponentiallydigital.pia_wireguard_cfga/clipboard"
        const val METHOD_CLEAR_CLIPBOARD = "clearClipboard"
        const val METHOD_COPY_SENSITIVE = "copySensitive"
        const val CLIP_LABEL = "cfg-pia-wg"
        // Mirrored in lib/battery_optimisation.dart; a test fails if the two drift apart (ID-521).
        const val BATTERY_CHANNEL = "com.exponentiallydigital.pia_wireguard_cfga/battery"
        const val METHOD_IS_BATTERY_OPTIMISED = "isBatteryOptimised"
        const val METHOD_OPEN_APP_SETTINGS = "openAppSettings"
        const val ERROR_UNSUPPORTED = "unsupported"
        const val ERROR_UNAVAILABLE = "unavailable"
        const val UNKNOWN = "unknown"

        val INSTALLER_LABELS: Map<String, String> = mapOf(
            "com.android.vending" to "Google Play",
            "com.google.android.feedback" to "Google Play (legacy)",
            "com.android.packageinstaller" to "System package installer",
            "com.google.android.packageinstaller" to "System package installer",
            "com.google.android.permissioncontroller" to "System package installer",
            "com.miui.packageinstaller" to "MIUI package installer",
            "com.samsung.android.packageinstaller" to "Samsung package installer",
            "com.android.shell" to "adb / shell",
            "org.fdroid.fdroid" to "F-Droid",
            "org.fdroid.fdroid.privileged" to "F-Droid (privileged)",
            "com.machiav3lli.fdroid" to "Neo Store",
            "com.looker.droidify" to "Droid-ify",
            "dev.imranr.obtainium" to "Obtainium",
            "com.aurora.store" to "Aurora Store",
            "com.amazon.venezia" to "Amazon Appstore",
            "com.sec.android.app.samsungapps" to "Galaxy Store",
            "com.huawei.appmarket" to "Huawei AppGallery"
        )
    }
}
