package io.github.kevin_the_llm.kevin

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews

/* Kevin on the phone's home screen. Two widgets, the person picks one (or
 * both) in the launcher's widget list:
 *
 *   A, the bar (kevin_widget_bar.xml): face, "Ask Kevin…", microphone.
 *   B, the square (kevin_widget_square.xml): face, talk button, type button.
 *
 * They show no data from the server, so they work away from home too: each
 * tap only opens a window of the app.
 *   face -> the app, as from its icon.
 *   type -> the app, at a new chat with the keyboard up (MainActivity sees
 *           the TYPE action; lib/widget_taps.dart opens the chat).
 *   talk -> the assistant panel over the home screen (AssistActivity), the
 *           same panel as the power button. It starts listening. Hidden
 *           while the microphone is off in the app's Settings. */
abstract class KevinWidget(private val layout: Int) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        manager.updateAppWidget(ids, views(context, layout))
    }

    companion object {
        /* The action of a widget's "type" tap. */
        const val TYPE = "io.github.kevin_the_llm.kevin.TYPE"

        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        /* The app's Settings tell the widgets whether the microphone is on.
         * Off hides the talk button (lib/settings.dart), and stops the
         * wake word (WakeWord.kt). */
        private const val PREFS = "kevin_widget"
        private const val MIC = "mic"

        fun setMic(context: Context, on: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(MIC, on).apply()
            refresh(context)
            WakeWord.service?.startOrStopListening()
        }

        fun micOn(context: Context): Boolean =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(MIC, true)

        /* Gives every Kevin widget its taps again. The app calls it when it
         * starts: a "force stop" of the app (or clearing its data) takes
         * the taps away, and the widgets never update by themselves. */
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            for ((provider, layout) in listOf(
                    KevinBarWidget::class.java to R.layout.kevin_widget_bar,
                    KevinSquareWidget::class.java to R.layout.kevin_widget_square)) {
                val ids = manager.getAppWidgetIds(ComponentName(context, provider))
                if (ids.isNotEmpty()) manager.updateAppWidget(ids, views(context, layout))
            }
        }

        private fun views(context: Context, layout: Int): RemoteViews {
            val views = RemoteViews(context.packageName, layout)
            views.setOnClickPendingIntent(R.id.kevin_widget_face, open(context))
            views.setOnClickPendingIntent(R.id.kevin_widget_talk, talk(context))
            views.setViewVisibility(R.id.kevin_widget_talk,
                if (micOn(context)) View.VISIBLE else View.GONE)
            if (layout == R.layout.kevin_widget_square) {
                // A tap beside the buttons opens the app, like the face.
                views.setOnClickPendingIntent(R.id.kevin_widget_root, open(context))
                views.setOnClickPendingIntent(R.id.kevin_widget_type, type(context))
            } else {
                // The bar types from its words and from any spot between the parts.
                views.setOnClickPendingIntent(R.id.kevin_widget_root, type(context))
                views.setOnClickPendingIntent(R.id.kevin_widget_ask, type(context))
            }
            return views
        }

        private fun open(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 1,
            Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED),
            FLAGS)

        private fun type(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 2,
            Intent(context, MainActivity::class.java)
                .setAction(TYPE)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            FLAGS)

        private fun talk(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 3,
            Intent(context, AssistActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            FLAGS)
    }
}

class KevinBarWidget : KevinWidget(R.layout.kevin_widget_bar)

class KevinSquareWidget : KevinWidget(R.layout.kevin_widget_square)
