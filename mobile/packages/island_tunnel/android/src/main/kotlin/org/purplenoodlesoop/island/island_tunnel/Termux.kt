package org.purplenoodlesoop.island.island_tunnel

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

object Termux {
    private const val PACKAGE = "com.termux"
    private const val SERVICE = "com.termux.app.RunCommandService"
    private const val PERMISSION = "com.termux.permission.RUN_COMMAND"
    private const val BASH = "/data/data/com.termux/files/usr/bin/bash"
    private const val HOME = "/data/data/com.termux/files/home"
    private val requests = AtomicInteger()

    fun run(context: Context, arguments: List<String>, result: MethodChannel.Result, main: Handler) {
        val installed = try {
            context.packageManager.getPackageInfo(PACKAGE, 0)
            true
        } catch (absent: PackageManager.NameNotFoundException) {
            false
        }
        if (!installed) {
            result.success(mapOf("missing" to "termux"))
            return
        }
        if (context.checkSelfPermission(PERMISSION) != PackageManager.PERMISSION_GRANTED) {
            result.success(mapOf("missing" to "permission"))
            return
        }
        val request = requests.incrementAndGet()
        val action = "${context.packageName}.TERMUX_RESULT.$request"
        val answered = AtomicBoolean(false)
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(received: Context, intent: Intent) {
                val bundle = intent.getBundleExtra("result")
                finish(
                    context,
                    this,
                    answered,
                    main,
                    result,
                    mapOf(
                        "stdout" to bundle?.getString("stdout"),
                        "stderr" to bundle?.getString("stderr"),
                        "exitCode" to bundle?.getInt("exitCode", -1),
                        "err" to bundle?.getInt("err", -1),
                        "errmsg" to bundle?.getString("errmsg"),
                    ),
                )
            }
        }
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(receiver, IntentFilter(action))
        }
        val flags = PendingIntent.FLAG_ONE_SHOT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
        val pending = PendingIntent.getBroadcast(context, request, Intent(action).setPackage(context.packageName), flags)
        val intent = Intent("com.termux.RUN_COMMAND")
            .setClassName(PACKAGE, SERVICE)
            .putExtra("com.termux.RUN_COMMAND_PATH", BASH)
            .putExtra("com.termux.RUN_COMMAND_ARGUMENTS", arguments.toTypedArray())
            .putExtra("com.termux.RUN_COMMAND_WORKDIR", HOME)
            .putExtra("com.termux.RUN_COMMAND_BACKGROUND", true)
            .putExtra("com.termux.RUN_COMMAND_PENDING_INTENT", pending)
        try {
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        } catch (failure: Exception) {
            finish(context, receiver, answered, main, result, mapOf("missing" to "start", "errmsg" to failure.message))
            return
        }
        // Clock 6 of docs/reactive.md: a call's deadline. Termux answers on its pending intent, and one that never
        // comes is given up after 30 s so the call does not hang.
        main.postDelayed({ finish(context, receiver, answered, main, result, mapOf("missing" to "answer")) }, 30_000)
    }

    private fun finish(
        context: Context,
        receiver: BroadcastReceiver,
        answered: AtomicBoolean,
        main: Handler,
        result: MethodChannel.Result,
        value: Map<String, Any?>,
    ) {
        if (!answered.compareAndSet(false, true)) return
        try {
            context.unregisterReceiver(receiver)
        } catch (gone: IllegalArgumentException) {
        }
        main.post { result.success(value) }
    }
}
