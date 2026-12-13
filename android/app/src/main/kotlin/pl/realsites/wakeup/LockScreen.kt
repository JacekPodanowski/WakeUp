package pl.realsites.wakeup

import android.app.AppOpsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log

/**
 * Can a ringing alarm open `RingActivity` over the lock screen? Stock Android: yes (`showWhenLocked` + the full-screen
 * intent). MIUI adds two permissions of its own, off by default for apps not from its store: "Show on lock screen"
 * (op 10020) and "Display pop-up windows while running in the background" (op 10021). Without them the ring screen
 * only appears after the phone is unlocked.
 */
object LockScreen {
    private const val OP_SHOW_WHEN_LOCKED = 10020
    private const val OP_BACKGROUND_START = 10021

    private val isMiui get() = Build.MANUFACTURER.equals("Xiaomi", ignoreCase = true) ||
        Build.BRAND.equals("Redmi", ignoreCase = true) || Build.BRAND.equals("POCO", ignoreCase = true)

    fun allowed(ctx: Context): Boolean {
        if (!isMiui) return true
        return opAllowed(ctx, OP_SHOW_WHEN_LOCKED) && opAllowed(ctx, OP_BACKGROUND_START)
    }

    private fun opAllowed(ctx: Context, op: Int): Boolean = try {
        val ops = ctx.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val check = AppOpsManager::class.java.getMethod(
            "checkOpNoThrow", Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, String::class.java,
        )
        check.invoke(ops, op, ctx.applicationInfo.uid, ctx.packageName) as Int == AppOpsManager.MODE_ALLOWED
    } catch (e: Exception) {
        Log.w("WakeUp", "MIUI op $op unreadable, assuming allowed", e)
        true // never nag when the phone cannot tell us
    }

    /** MIUI's own permission page for this app; the app's system settings when it is missing. */
    fun openSettings(ctx: Context) {
        val miui = Intent("miui.intent.action.APP_PERM_EDITOR")
            .setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity")
            .putExtra("extra_pkgname", ctx.packageName)
        val app = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${ctx.packageName}"))
        try { ctx.startActivity(miui) } catch (e: Exception) { ctx.startActivity(app) }
    }
}
