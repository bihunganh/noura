package com.example.noura

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!flutterEngine.plugins.has(ProgressPhotoPickerPlugin::class.java)) {
            flutterEngine.plugins.add(ProgressPhotoPickerPlugin())
        }
        if (!flutterEngine.plugins.has(ProgressPhotoJpegEncoder::class.java)) {
            flutterEngine.plugins.add(ProgressPhotoJpegEncoder())
        }
    }
}
