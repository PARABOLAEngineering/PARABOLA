package science.deptoftheunseen.parabola

import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.WearableListenerService

/**
 * Store edition only (copied in by scripts/apply_store_edition.sh): commands from the
 * paired Wear OS watch. They wait in [WatchCommandInbox] until the app's Dart side
 * applies them (at once if the app is running, else when it next opens).
 */
class ParabolaPhoneListenerService : WearableListenerService() {
    override fun onMessageReceived(messageEvent: MessageEvent) {
        if (messageEvent.path != "/parabola/cmd") return
        WatchCommandInbox.enqueue(this, String(messageEvent.data, Charsets.UTF_8))
    }
}
