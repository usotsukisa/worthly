package com.worthly.worthly

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Local-only Android NotificationListenerService that captures payment notifications
 * (WeChat Pay, Alipay, UnionPay, bank apps, bank SMS) while strictly filtering out
 * private chat messages, OTP codes, and promotional alerts before persisting locally.
 */
class WorthlyNotificationListenerService : NotificationListenerService() {

    companion object {
        private const val CHANNEL_ID = "worthly_auto_record_channel"
        private const val NOTIF_ID = 4091

        @Volatile
        var onCaptureListener: (() -> Unit)? = null

        private val WATCHED_PACKAGES = setOf(
            "com.tencent.mm",
            "com.eg.android.AlipayGphone",
            "com.unionpay",
            "com.sankuai.meituan",
            "com.jingdong.app.mall",
            "com.xunmeng.pinduoduo",
            "com.cmbchina.pb",
            "com.icbc",
            "com.chinamworld.main",
            "com.android.bankabc",
            "com.chinamworld.bocmbci",
            "com.bankcomm.Bankcomm",
            "com.pingan.paces.ccms",
            "com.ecitic.bank.mobile",
            "com.spdbccc.app",
            "com.cib.cibmb",
            "com.cebbank.mobile.cemb",
            "com.yitong.mbank.psbc",
            "com.cmbc.cc.mbank",
            "com.android.mms",
            "com.google.android.apps.messaging",
            "com.samsung.android.messaging",
            "com.miui.sms",
            "com.huawei.message",
            "com.hihonor.mms",
            "com.coloros.mms",
            "com.oplus.mms",
            "com.vivo.mms",
            "com.oneplus.mms",
        )

        private val WECHAT_OFFICIAL_RE = Regex(
            "微信支付|微信收款助手|微信支付凭证|付款金额|已支付|收款到账|微信零钱|已收款|扣款凭证|服务通知",
        )
        private val BANK_MARKER_RE = Regex(
            "银行|招行|工行|建行|农行|中行|交行|浦发|中信|兴业|平安|光大|广发|民生|邮储|尾号\\d{4}|储蓄卡|信用卡|借记卡|一卡通",
        )
        private val PAYMENT_SIGNAL_RE = Regex(
            "付款|支付|消费|支出|扣款|扣费|收款|转入|到账|入账|花呗|实付|转出|买单",
        )
        private val NOISE_RE = Regex(
            "验证码|动态码|校验码|登录密码|优惠券|满减|最高立减|点击领取|还款提醒|账单已出|待支付|待付款|余额不足|扣款失败|交易失败|支付失败",
        )
        private val DIGIT_RE = Regex("\\d")
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (!AutoRecordStore.isEnabled(this)) return

        val pkg = sbn.packageName ?: return
        if (pkg == applicationContext.packageName) return

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim() ?: ""
        val plainText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim() ?: ""
        val text = if (bigText.length >= plainText.length && bigText.isNotEmpty()) bigText else plainText
        val combined = "$title $text".trim()
        if (combined.isEmpty()) return

        // Strict local privacy & noise pre-filter before storing anything
        if (!DIGIT_RE.containsMatchIn(combined)) return
        if (NOISE_RE.containsMatchIn(combined)) return
        if (!PAYMENT_SIGNAL_RE.containsMatchIn(combined)) return

        if (pkg == "com.tencent.mm") {
            if (!WECHAT_OFFICIAL_RE.containsMatchIn(combined)) return
        } else if (!WATCHED_PACKAGES.contains(pkg)) {
            if (!BANK_MARKER_RE.containsMatchIn(combined)) return
        } else if (pkg.contains("sms") || pkg.contains("mms") || pkg.contains("messag")) {
            if (!BANK_MARKER_RE.containsMatchIn(combined)) return
        }

        val postedAt = if (sbn.postTime > 0L) sbn.postTime else System.currentTimeMillis()
        val enqueued = AutoRecordStore.enqueue(
            context = this,
            packageName = pkg,
            title = title,
            text = text,
            postedAt = postedAt,
        )
        if (!enqueued) return

        val liveListener = onCaptureListener
        if (liveListener != null) {
            Handler(Looper.getMainLooper()).post { liveListener.invoke() }
        } else if (AutoRecordStore.getMode(this) == "confirm") {
            postConfirmReminderNotification()
        }
    }

    private fun postConfirmReminderNotification() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (!granted) return
        }

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "自动记账提醒",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "识别到支付通知时提醒确认入账"
            }
            manager.createNotificationChannel(channel)
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        } ?: return

        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notif = builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Worthly 识别到一笔交易")
            .setContentText("点此 1 秒确认分类与入账")
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()

        manager.notify(NOTIF_ID, notif)
    }
}
