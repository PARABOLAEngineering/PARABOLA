package science.deptoftheunseen.parabola.wear

import android.content.Context

/**
 * FOSS build: no phone link (the Wearable Data Layer is part of Google Play
 * Services). The store edition overlay (scripts/apply_store_edition.sh) replaces
 * this file with a Data Layer transport. See docs/WATCH_INTEGRATIONS.md.
 */
@Suppress("UNUSED_PARAMETER")
fun defaultPhoneTransport(context: Context): PhoneTransport = NoPhoneTransport
