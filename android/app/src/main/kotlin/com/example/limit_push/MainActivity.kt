package com.example.limit_push

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ParticlesHostApiRegistrar().register(ParticlesApiImpl(), flutterEngine)
    }
}
