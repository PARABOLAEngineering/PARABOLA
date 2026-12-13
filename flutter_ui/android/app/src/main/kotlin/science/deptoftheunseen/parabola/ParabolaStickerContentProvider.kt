package science.deptoftheunseen.parabola

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException

/**
 * Exposes staged die-cut PARABOLA astrological sticker PNGs & pack metadata to
 * messaging keyboards / Gboard / Google Messages via read-only `content://` URIs.
 */
class ParabolaStickerContentProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    private fun stickersRootDir(): File {
        val ctx = context ?: return File(".")
        return File(ctx.filesDir, "stickers").apply { mkdirs() }
    }

    private fun manifestJson(): JSONObject? {
        val file = File(stickersRootDir(), "manifest.json")
        if (!file.isFile) return null
        return try {
            JSONObject(file.readText(Charsets.UTF_8))
        } catch (_: Throwable) {
            null
        }
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?
    ): Cursor {
        val ctx = context
        val authority = "${ctx?.packageName ?: "science.deptoftheunseen.parabola"}.stickers"
        val segs = uri.pathSegments

        if (segs.firstOrNull() == "packs") {
            val cols = arrayOf("pack_id", "title", "tray_icon_uri", "sticker_count")
            val cursor = MatrixCursor(cols)
            val json = manifestJson()
            if (json != null) {
                val items = json.optJSONArray("items")
                cursor.addRow(
                    arrayOf<Any>(
                        json.optString("packId", authority),
                        json.optString("title", "PARABOLA Celestial Pack"),
                        "content://$authority/file/tray_icon.png",
                        items?.length() ?: 0
                    )
                )
            }
            ctx?.let { cursor.setNotificationUri(it.contentResolver, uri) }
            return cursor
        }

        val cols = arrayOf("template", "title", "file_name", "alt_text", "deep_link_uri", "content_uri")
        val cursor = MatrixCursor(cols)
        val json = manifestJson()
        if (json != null) {
            val items = json.optJSONArray("items")
            if (items != null) {
                for (i in 0 until items.length()) {
                    val item = items.optJSONObject(i) ?: continue
                    val fileName = item.optString("fileName", "").ifBlank { continue }
                    cursor.addRow(
                        arrayOf<Any>(
                            item.optString("template", ""),
                            item.optString("title", ""),
                            fileName,
                            item.optString("altText", ""),
                            item.optString("deepLinkUri", ""),
                            "content://$authority/file/$fileName"
                        )
                    )
                }
            }
        }
        ctx?.let { cursor.setNotificationUri(it.contentResolver, uri) }
        return cursor
    }

    override fun getType(uri: Uri): String {
        val path = uri.path?.lowercase() ?: ""
        return when {
            path.endsWith(".png") -> "image/png"
            path.endsWith(".json") -> "application/json"
            uri.pathSegments.firstOrNull() == "packs" ->
                "vnd.android.cursor.dir/vnd.science.deptoftheunseen.parabola.stickerpack"
            else -> "vnd.android.cursor.dir/vnd.science.deptoftheunseen.parabola.sticker"
        }
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode.contains("w")) {
            throw SecurityException("ParabolaStickerContentProvider is read-only")
        }
        val root = stickersRootDir().canonicalFile
        val relName = uri.lastPathSegment
            ?.replace(Regex("[/\\\\]"), "")
            ?.takeIf { it.isNotBlank() && it != "." && it != ".." }
            ?: throw FileNotFoundException("Missing sticker file segment in $uri")

        val candidate = File(root, relName).canonicalFile
        val rootPrefix = if (root.path.endsWith(File.separator)) root.path else "${root.path}${File.separator}"
        if (!candidate.path.startsWith(rootPrefix) || !candidate.isFile) {
            throw FileNotFoundException("Sticker file not found: $relName")
        }
        return ParcelFileDescriptor.open(candidate, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?
    ): Int = 0
}
