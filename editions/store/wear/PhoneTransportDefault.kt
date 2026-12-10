package science.deptoftheunseen.parabola.wear

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.wear.remote.interactions.RemoteActivityHelper
import com.google.android.gms.wearable.Wearable
import java.util.concurrent.Executor

/**
 * Store edition only (copied over the FOSS no-op by scripts/apply_store_edition.sh):
 * commands go to the phone as Data Layer messages on `/parabola/cmd`, and "open on
 * phone" starts the phone app's `parabola://` link with RemoteActivityHelper.
 */
fun defaultPhoneTransport(context: Context): PhoneTransport = DataLayerTransport(context.applicationContext)

private class DataLayerTransport(private val c: Context) : PhoneTransport {
    private val direct = Executor { it.run() }

    override fun send(commandJson: String, done: (SendResult) -> Unit) {
        Wearable.getNodeClient(c).connectedNodes
            .addOnSuccessListener { nodes ->
                val phone = nodes.firstOrNull { it.isNearby } ?: nodes.firstOrNull()
                    ?: return@addOnSuccessListener done(SendResult.UNREACHABLE)
                Wearable.getMessageClient(c).sendMessage(phone.id, "/parabola/cmd", commandJson.toByteArray(Charsets.UTF_8))
                    .addOnSuccessListener { done(SendResult.SENT) }
                    .addOnFailureListener { done(SendResult.UNREACHABLE) }
            }
            .addOnFailureListener { done(SendResult.UNREACHABLE) }
    }

    override fun open(uri: String, done: (SendResult) -> Unit) {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uri)).addCategory(Intent.CATEGORY_BROWSABLE)
        val future = RemoteActivityHelper(c, direct).startRemoteActivity(intent)
        future.addListener({ done(if (runCatching { future.get() }.isSuccess) SendResult.SENT else SendResult.UNREACHABLE) }, direct)
    }
}
