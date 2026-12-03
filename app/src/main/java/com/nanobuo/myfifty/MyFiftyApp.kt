package com.nanobuo.myfifty

import android.app.Application
import com.nanobuo.myfifty.notify.ActivityWorker
import com.nanobuo.myfifty.notify.Notifications
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

class MyFiftyApp : Application() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onCreate() {
        super.onCreate()
        Notifications.createChannels(this)
        scope.launch { runCatching { ActivityWorker.schedule(this@MyFiftyApp) } }
    }
}
