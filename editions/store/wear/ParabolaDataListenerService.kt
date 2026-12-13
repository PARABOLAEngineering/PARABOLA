package science.deptoftheunseen.parabola.wear

import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.WearableListenerService

/**
 * Store edition only (copied into the wear module by scripts/apply_store_edition.sh):
 * receives the phone's `parabola-watch-v1` snapshot and redraws the Tile and complications.
 */
class ParabolaDataListenerService : WearableListenerService() {
    override fun onDataChanged(dataEvents: DataEventBuffer) {
        for (event in dataEvents) {
            if (event.type != DataEvent.TYPE_CHANGED || event.dataItem.uri.path != "/parabola/watch") continue
            val json = DataMapItem.fromDataItem(event.dataItem).dataMap.getString("json") ?: continue
            WatchStore.saveSnapshot(this, json)
        }
    }
}
