package science.deptoftheunseen.parabola.wear

import android.content.Context

/** How a send to the phone went; the app speaks each as a status line. */
enum class SendResult { SENT, NO_LINK, UNREACHABLE }

/** A way to reach the phone app. The FOSS build has none; the store edition uses the Wearable Data Layer. */
interface PhoneTransport {
    /** Sends a `parabola-watch-v1` command (see [WatchProtocol]). */
    fun send(commandJson: String, done: (SendResult) -> Unit)

    /** Opens a `parabola://` link in the phone app. */
    fun open(uri: String, done: (SendResult) -> Unit)
}

object NoPhoneTransport : PhoneTransport {
    override fun send(commandJson: String, done: (SendResult) -> Unit) = done(SendResult.NO_LINK)
    override fun open(uri: String, done: (SendResult) -> Unit) = done(SendResult.NO_LINK)
}

object PhoneLink {
    /** Swappable for tests; [defaultPhoneTransport] is the edition's transport. */
    @Volatile
    var factory: (Context) -> PhoneTransport = ::defaultPhoneTransport

    fun send(c: Context, commandJson: String, done: (SendResult) -> Unit) = send(factory(c), commandJson, done)

    fun open(c: Context, uri: String, done: (SendResult) -> Unit) = open(factory(c), uri, done)

    fun send(t: PhoneTransport, commandJson: String, done: (SendResult) -> Unit) = t.send(commandJson, done)

    fun open(t: PhoneTransport, uri: String, done: (SendResult) -> Unit) {
        // Only the app's own links; a snapshot can never make the phone open something else.
        if (!uri.startsWith("parabola://")) return done(SendResult.NO_LINK)
        t.open(uri, done)
    }
}
