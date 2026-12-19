package com.example.noura

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var training: io.flutter.plugin.common.MethodChannel? = null
    private var permission: io.flutter.plugin.common.MethodChannel.Result? = null
    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if(intent.action?.startsWith("noura.training.")==true) training?.invokeMethod("open",null)
    }
    private var speech: SelectedSpeech? = null
    private var reviewExport: ReviewExport? = null

    private var scan: io.flutter.plugin.common.MethodChannel.Result? = null
    private var barcode: io.flutter.plugin.common.MethodChannel? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (requestCode == 6803 && scan != null) {
            val result = scan
            scan = null
            when (resultCode) {
                RESULT_OK -> result?.success(data?.getStringExtra("gtin"))
                RESULT_CANCELED -> result?.success(null)
                RESULT_FIRST_USER -> result?.error("denied", null, null)
                else -> result?.error("unavailable", null, null)
            }
            return
        }
        if (reviewExport?.receive(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onStop() {
        speech?.stop()
        super.onStop()
    }

    override fun onDestroy() {
        training?.setMethodCallHandler(null)
        permission?.success(false)
        permission=null
        barcode?.setMethodCallHandler(null)
        barcode = null
        scan?.success(null)
        scan = null
        speech?.dispose()
        speech = null
        reviewExport?.dispose()
        reviewExport = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if(requestCode==TrainingReminder.PERMISSION){
            permission?.success(TrainingReminder.allowed(this))
            permission=null
        }
        speech?.permission(requestCode, grantResults)
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if ((BuildConfig.DEBUG || (BuildConfig.M6_PROFILE_DEV &&
            BuildConfig.BUILD_TYPE == "profile" &&
            BuildConfig.APPLICATION_ID == "com.example.noura.assistantm6dev")) && BuildConfig.ASSISTANT_DEV) {
            if (BuildConfig.M5_RECORDS_DEV && packageName == "com.example.noura.assistantm6dev") {
                training=io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"noura/m6/training")
                training?.setMethodCallHandler { call,result ->
                    try{
                        when(call.method){
                            "consume" -> {
                                val action=intent.action
                                if(action?.startsWith("noura.training.")==true){
                                    intent.action=null
                                    result.success(action.substringAfterLast('.'))
                                } else result.success(null)
                            }
                            "request" -> {
                                if(android.os.Build.VERSION.SDK_INT>=33 && !TrainingReminder.allowed(this) && permission==null){
                                    permission=result
                                    requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),TrainingReminder.PERMISSION)
                                }else result.success(TrainingReminder.allowed(this))
                            }
                            "schedule" -> {
                                TrainingReminder.schedule(
                                    this, call.argument<String>("scope")!!,
                                    call.argument<List<Map<String,Any>>>("events")!!,
                                    call.argument<List<String>>("recentKeys")!!.toSet(),
                                    call.argument<Int>("quietStart")!!, call.argument<Int>("quietEnd")!!
                                )
                                result.success(TrainingReminder.allowed(this))
                            }
                            "rest" -> {
                                TrainingReminder.rest(this,call.argument<String>("scope")!!,call.argument<Number>("time")!!.toLong())
                                result.success(null)
                            }
                            "clear"->{TrainingReminder.clear(this);result.success(null)}
                            else->result.notImplemented()
                        }
                    }catch(_:Exception){result.error("unavailable",null,null)}
                }
                barcode?.setMethodCallHandler(null)
                barcode = io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noura/barcode")
                barcode?.setMethodCallHandler { call, result ->
                    when {
                        call.method != "scan" -> result.notImplemented()
                        scan != null || isFinishing -> result.error("unavailable", null, null)
                        else -> {
                            scan = result
                            try {
                                startActivityForResult(android.content.Intent(this, RetailScanActivity::class.java), 6803)
                            } catch (_: Exception) {
                                scan = null
                                result.error("unavailable", null, null)
                            }
                        }
                    }
                }
            }
            reviewExport?.dispose()
            reviewExport = ReviewExport(this, flutterEngine.dartExecutor.binaryMessenger)
            speech?.dispose()
            speech = SelectedSpeech(this, flutterEngine.dartExecutor.binaryMessenger)
        }
        if (!flutterEngine.plugins.has(ProgressPhotoPickerPlugin::class.java)) {
            flutterEngine.plugins.add(ProgressPhotoPickerPlugin())
        }
        if (!flutterEngine.plugins.has(ProgressPhotoJpegEncoder::class.java)) {
            flutterEngine.plugins.add(ProgressPhotoJpegEncoder())
        }
    }
}
