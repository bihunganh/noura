package com.example.noura

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.UUID

/** Device-local, generic lock-screen messages. No exercise or account data in intents. */
class TrainingReminder : BroadcastReceiver() {
    companion object {
        private const val CHANNEL="noura_training_v1"
        private const val PLAN=7510
        private const val REST=7511
        private const val SNOOZE=7512
        const val PERMISSION=7513
        private fun prefs(c:Context)=c.getSharedPreferences("training_reminders",Context.MODE_PRIVATE)
        private fun manager(c:Context)=c.getSystemService(NotificationManager::class.java)
        private fun alarms(c:Context)=c.getSystemService(AlarmManager::class.java)
        fun allowed(c:Context):Boolean {
            if (Build.VERSION.SDK_INT>=33 && c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) return false
            if (Build.VERSION.SDK_INT>=24 && !manager(c).areNotificationsEnabled()) return false
            return Build.VERSION.SDK_INT<26 || manager(c).getNotificationChannel(CHANNEL)?.importance!=NotificationManager.IMPORTANCE_NONE
        }
        private fun token(c:Context,id:Int,code:String=id.toString()):PendingIntent {
            val intent=Intent(c,TrainingReminder::class.java).setAction(code)
                .putExtra("epoch",prefs(c).getString("epoch",""))
            return PendingIntent.getBroadcast(c,id,intent,PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        fun clear(c:Context) {
            for(id in listOf(PLAN,REST,SNOOZE)){
                alarms(c).cancel(token(c,id))
                manager(c).cancel(id)
            }
            prefs(c).edit().clear().apply()
        }
        private fun arm(c:Context,id:Int,time:Long){
            val target=token(c,id)
            alarms(c).cancel(target)
            if(time>System.currentTimeMillis() && allowed(c)){
                if(Build.VERSION.SDK_INT<31 || alarms(c).canScheduleExactAlarms()){
                    try {
                        alarms(c).setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,time,target)
                        return
                    } catch(_:SecurityException){}
                }
                alarms(c).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,time,target)
            }
        }
        private fun quiet(c:Context, time:Long):Boolean {
            val hour = Calendar.getInstance().apply { timeInMillis = time }.get(Calendar.HOUR_OF_DAY)
            val p = prefs(c)
            val start = p.getInt("quietStart",22)
            val end = p.getInt("quietEnd",7)
            return if(start < end) hour in start until end
                else start > end && (hour >= start || hour < end)
        }
        private fun dismiss(c:Context,id:Int) {
            manager(c).cancel(id)
            prefs(c).edit().remove("shown$id").remove("action$id").apply()
        }
        private fun cancelSnooze(c:Context) {
            alarms(c).cancel(token(c,SNOOZE))
            prefs(c).edit().remove("pending").remove("due").apply()
        }
        fun schedule(c:Context,scope:String,events:List<Map<String,Any>>,
                     recentKeys:Set<String>,quietStart:Int,quietEnd:Int) {
            if(scope!=prefs(c).getString("scope","")) clear(c)
            val array=JSONArray()
            for(e in events.take(256)){
                val time=(e["time"] as? Number)?.toLong()?:continue
                val type=e["type"] as? String?:continue
                val key=e["key"] as? String?:continue
                array.put(JSONObject().put("time",time).put("type",type).put("key",key))
            }
            prefs(c).edit().putString("scope",scope)
                .putString("epoch",prefs(c).getString("epoch",null)?:UUID.randomUUID().toString())
                .putInt("quietStart",quietStart).putInt("quietEnd",quietEnd)
                .putString("events",array.toString()).apply()
            val p = prefs(c)
            for (id in listOf(PLAN,SNOOZE)) {
                if (p.getString("shown$id",null) !in recentKeys || !allowed(c)) dismiss(c,id)
            }
            // Leave an existing alarm alone. Re-arming on refresh would reset
            // its deadline or discard an alarm delayed by Doze.
            if (p.getString("pending",null) !in recentKeys || !allowed(c) ||
                quiet(c,p.getLong("due",0L))) cancelSnooze(c)
            // A refresh replaces the future queue. Consume a delayed alarm
            // only if the same occurrence still exists in the current plan.
            val pendingKey = p.getString("planKey",null)
            val delay = System.currentTimeMillis() - p.getLong("planDue",0L)
            if (pendingKey != null && pendingKey in recentKeys && delay in 0L until 3600000L) {
                val type = p.getString("planType",null)
                p.edit().remove("planKey").remove("planDue").apply()
                if (type != null) show(c,PLAN,type,pendingKey)
            }
            next(c,false)
        }
        fun rest(c:Context,scope:String,time:Long){
            if(scope!=prefs(c).getString("scope","")) return
            if(time==0L) manager(c).cancel(REST)
            prefs(c).edit().putLong("rest",time).apply()
            arm(c,REST,time)
        }
        private fun next(c:Context,deliver:Boolean) {
            val events=JSONArray(prefs(c).getString("events","[]"))
            val now=System.currentTimeMillis()
            var latest:JSONObject?=null
            var upcoming:JSONObject?=null
            for(i in 0 until events.length()){
                val e=events.getJSONObject(i)
                if(e.getLong("time")>now){upcoming=e;break}
                latest=e
            }
            val p = prefs(c)
            val wasDue = p.getLong("planDue",Long.MAX_VALUE) in 1L..now
            val future = upcoming?.getLong("time") ?: 0L
            p.edit().putLong("planDue",future)
                .putString("planKey",upcoming?.optString("key",""))
                .putString("planType",upcoming?.getString("type")).apply()
            if(deliver && wasDue && latest!=null && now-latest.getLong("time")<3600000){
                show(c,PLAN,latest.getString("type"),latest.optString("key",""))
            }
            arm(c,PLAN,future)
        }
        private fun show(c:Context,id:Int,type:String,key:String = "") {
            if(id!=REST && quiet(c,System.currentTimeMillis())) return
            if(!allowed(c))return
            val text=when(type){
                "rest" -> "Hết giờ nghỉ · Quay lại buổi tập"
                "before" -> "Sắp đến giờ tập. Mở lịch để chuẩn bị."
                "weekly" -> "Xem tiến độ tập luyện tuần này"
                "after" -> "Bạn đã hoàn thành buổi tập hôm nay chưa?"
                else -> "Đến giờ tập rồi. Mở NOURA để bắt đầu."
            }
            val manager=manager(c)
            if(Build.VERSION.SDK_INT>=26) manager.createNotificationChannel(
                NotificationChannel(CHANNEL,"Lịch tập và giờ nghỉ",NotificationManager.IMPORTANCE_HIGH))
            fun launch(destination:String)=PendingIntent.getActivity(c,id,
                Intent(c,MainActivity::class.java).setAction("noura.training."+destination)
                   .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val open=launch("open")
            @Suppress("DEPRECATION")
            val n=if(Build.VERSION.SDK_INT>=26) Notification.Builder(c,CHANNEL) else Notification.Builder(c)
            n.setSmallIcon(android.R.drawable.ic_popup_reminder).setAutoCancel(true)
                .setContentTitle("NOURA · Tập luyện").setContentText(text).setContentIntent(open)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_REMINDER)
            if(id!=REST){
                n.addAction(Notification.Action.Builder(null,"Mở lịch",launch("calendar")).build())
                // Old queues from previous releases have no verifiable key.
                if(key.isNotEmpty()) {
                    val action = "snooze." + UUID.randomUUID()
                    prefs(c).edit().putString("shown$id",key).putString("action$id",action).apply()
                    n.addAction(Notification.Action.Builder(null,"Nhắc sau 10 phút",token(c,7514,action)).build())
                }
            }
            try{manager.notify(id,n.build())}catch(_:SecurityException){}
        }
    }

    override fun onReceive(c:Context,intent:Intent){
        if (!BuildConfig.M5_RECORDS_DEV || prefs(c).getString("scope",null)==null) return
        try{
            if(intent.action==Intent.ACTION_BOOT_COMPLETED || intent.action==Intent.ACTION_MY_PACKAGE_REPLACED){
                next(c,false)
                arm(c,REST,prefs(c).getLong("rest",0))
                val due = prefs(c).getLong("due",0L)
                if(due > System.currentTimeMillis() && !quiet(c,due)) arm(c,SNOOZE,due)
                else cancelSnooze(c)
                return
            }
            if(intent.getStringExtra("epoch")!=prefs(c).getString("epoch",null))return
            when(intent.action){
                PLAN.toString()->next(c,true)
                REST.toString()->if(System.currentTimeMillis()-prefs(c).getLong("rest",0) in 0L..120000L)show(c,REST,"rest")
                SNOOZE.toString()->{
                    val p = prefs(c)
                    val key = p.getString("pending",null) ?: return
                    val delay = System.currentTimeMillis() - p.getLong("due",0L)
                    if(delay < 0) return
                    cancelSnooze(c)
                    if(delay < 3600000) show(c,SNOOZE,"start",key)
                }
                else -> {
                    val action = intent.action ?: return
                    val p = prefs(c)
                    val id = listOf(PLAN,SNOOZE).firstOrNull {
                        action == p.getString("action$it",null)
                    } ?: return
                    val key = p.getString("shown$id",null) ?: return
                    dismiss(c,id)
                    val due = System.currentTimeMillis()+600000
                    if(quiet(c,due) || !allowed(c)) return
                    p.edit().putString("pending",key).putLong("due",due).apply()
                    arm(c,SNOOZE,due)
                }
            }
        }catch(_:Exception){ /* Never publish an unverified reminder. */ }
    }
}

