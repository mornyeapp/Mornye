package com.zarz.mornye

import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.moduleinstall.InstallStatusListener
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate.InstallState
import com.google.mlkit.common.MlKit
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScanner
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Reads a QR code with the scanner of Google Play services. It runs outside
 * this app, which therefore needs no camera permission.
 */
class CodeScannerPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: Activity? = null
    private var scanning = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.zarz.mornye/scanner")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> result.success(isAvailable())
            "scan" -> scan(result)
            else -> result.notImplemented()
        }
    }

    private fun isAvailable(): Boolean =
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) &&
            GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) == ConnectionResult.SUCCESS

    private fun scan(result: MethodChannel.Result) {
        val activity = activity
        if (activity == null || activity.isFinishing || scanning) {
            result.error("failed", "The scanner cannot open now", null)
            return
        }
        if (!initialized) {
            MlKit.initialize(context)
            initialized = true
        }
        val options = GmsBarcodeScannerOptions.Builder()
            .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
            .enableAutoZoom()
            .build()
        val scanner = GmsBarcodeScanning.getClient(activity, options)
        scanning = true
        afterInstall(scanner) {
            scanner.startScan().addOnCompleteListener { task ->
                scanning = false
                val code = (task.exception as? MlKitException)?.errorCode
                when {
                    task.isSuccessful -> result.success(task.result.rawValue)
                    task.isCanceled || code == MlKitException.CODE_SCANNER_CANCELLED -> result.success(null)
                    code == MlKitException.CODE_SCANNER_CAMERA_PERMISSION_NOT_GRANTED ->
                        result.error("permission", null, null)
                    else -> result.error("failed", task.exception?.message, null)
                }
            }
        }
    }

    /**
     * Before the first scan on a phone, Play services may still have to fetch
     * the scanner. Runs [scan] when that ends, also without success: the
     * scanner then says itself that it cannot open.
     */
    private fun afterInstall(scanner: GmsBarcodeScanner, scan: () -> Unit) {
        val modules = ModuleInstall.getClient(context)
        var listener: InstallStatusListener? = null
        var waiting = true
        fun finish() {
            if (!waiting) return
            waiting = false
            listener?.let(modules::unregisterListener)
            scan()
        }
        listener = InstallStatusListener { update ->
            when (update.installState) {
                InstallState.STATE_COMPLETED, InstallState.STATE_CANCELED, InstallState.STATE_FAILED -> finish()
            }
        }
        val request = ModuleInstallRequest.newBuilder().addApi(scanner).setListener(listener).build()
        modules.installModules(request)
            .addOnSuccessListener { if (it.areModulesAlreadyInstalled()) finish() }
            .addOnFailureListener { finish() }
        Handler(Looper.getMainLooper()).postDelayed(::finish, INSTALL_TIMEOUT_MS)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    private companion object {
        const val INSTALL_TIMEOUT_MS = 20_000L

        /** Once per process: the library refuses a second time. */
        var initialized = false
    }
}
