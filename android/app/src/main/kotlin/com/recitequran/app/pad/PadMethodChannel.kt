package com.recitequran.app.pad

import android.app.Activity
import android.content.Context
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * Flutter MethodChannel bridge for Play Asset Delivery.
 * Exposes PAD functionality to Dart code.
 */
class PadMethodChannel : FlutterPlugin, MethodCallHandler, EventChannel.StreamHandler {

    private var context: Context? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private val TAG = "PadMethodChannel"

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, "com.recitequran.app/pad")
        methodChannel?.setMethodCallHandler(this)

        eventChannel = EventChannel(binding.binaryMessenger, "com.recitequran.app/pad_progress")
        eventChannel?.setStreamHandler(this)
    }

    /** Convenience method for registration from MainActivity.configureFlutterEngine */
    fun onAttachedToEngine(flutterEngine: io.flutter.embedding.engine.FlutterEngine) {
        context = flutterEngine.applicationContext
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.recitequran.app/pad")
        methodChannel?.setMethodCallHandler(this)

        eventChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.recitequran.app/pad_progress")
        eventChannel?.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        eventSink = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        val padManager = context?.let { PadManager.getInstance(it) } ?: return

        when (call.method) {
            "getInstalledPacks" -> {
                val packs = padManager.getInstalledPacks().map { it.name }
                result.success(packs)
            }
            "getMissingEssentialPacks" -> {
                val packs = padManager.getMissingEssentialPacks().map { it.name }
                result.success(packs)
            }
            "isPackInstalled" -> {
                val packName = call.argument<String>("packName") ?: return
                val pack = PadManager.Pack.valueOf(packName.uppercase())
                result.success(padManager.isPackInstalled(pack))
            }
            "getPackPath" -> {
                val packName = call.argument<String>("packName") ?: return
                val pack = PadManager.Pack.valueOf(packName.uppercase())
                val path = padManager.getPackPath(pack)
                result.success(path)
            }
            "requestPack" -> {
                val packName = call.argument<String>("packName") ?: return
                val pack = PadManager.Pack.valueOf(packName.uppercase())
                requestPackWithProgress(padManager, pack)
                result.success(true)
            }
            "requestEssentialPacks" -> {
                requestPacksWithProgress(padManager, padManager.essentialPacks)
                result.success(true)
            }
            "cancelAll" -> {
                padManager.cancelAll()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun requestPackWithProgress(padManager: PadManager, pack: PadManager.Pack) {
        CoroutineScope(Dispatchers.IO).launch {
            val channel = padManager.requestPack(pack)
            for (progress in channel) {
                sendProgress(progress)
            }
        }
    }

    private fun requestPacksWithProgress(padManager: PadManager, packs: List<PadManager.Pack>) {
        CoroutineScope(Dispatchers.IO).launch {
            val channel = padManager.requestPacks(packs)
            for (progress in channel) {
                sendProgress(progress)
            }
        }
    }

    private fun sendProgress(progress: PadManager.PadProgress) {
        eventSink?.let { sink ->
            val json = JSONObject().apply {
                put("pack", progress.pack.name)
                put("status", progress.status.name)
                put("progress", progress.progress)
                put("bytesDownloaded", progress.bytesDownloaded)
                put("totalBytes", progress.totalBytes)
                progress.errorMessage?.let { put("errorMessage", it) }
            }
            sink.success(json.toString())
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}