package com.arzoqi.sat

import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The app checks at start that it is signed with its own key (AppIntegrity in Dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "arzoqi/integrity").setMethodCallHandler { call, result ->
            when (call.method) {
                "signature" -> {
                    try {
                        result.success(mapOf("package" to packageName, "certs" to signingCertSha256()))
                    } catch (e: Exception) {
                        result.error("unavailable", e.message, null)
                    }
                }
                // The phone's id for the license device number (License.device in Dart).
                "androidId" -> result.success(Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID))
                else -> result.notImplemented()
            }
        }
    }

    /** SHA-256 (upper-case hex, no separators) of each certificate the installed app is signed with. */
    private fun signingCertSha256(): List<String> {
        val signatures: Array<Signature> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            val signing = info.signingInfo ?: return emptyList()
            if (signing.hasMultipleSigners()) signing.apkContentsSigners else signing.signingCertificateHistory
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures ?: emptyArray()
        }
        val digest = MessageDigest.getInstance("SHA-256")
        return signatures.map { sig -> digest.digest(sig.toByteArray()).joinToString("") { "%02X".format(it) } }
    }
}
