package dev.pocketd.app.service

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.service.quicksettings.TileService
import dev.pocketd.app.MainActivity

/** Ask Pocketd from Quick Settings, over whatever else is on screen. */
class AskTile : TileService() {
    override fun onClick() {
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("pocketd://ask"), this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) startActivityAndCollapse(PendingIntent.getActivity(this, 4, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        else @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated") startActivityAndCollapse(open)
    }
}
