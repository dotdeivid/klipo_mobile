package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.net.Uri
import android.util.LruCache

/**
 * Content types by URI. `getType` is a provider round trip and every probe, thumbnail and export asks it
 * for the same few URIs; a URI's type does not change, so it is read once. Unknown types are not stored.
 */
internal object UriTypes {
    private val types = LruCache<String, String>(256)

    fun of(context: Context, uri: String): String? {
        types.get(uri)?.let { return it }
        val type = context.contentResolver.getType(Uri.parse(uri)) ?: return null
        types.put(uri, type)
        return type
    }

    fun clear() = types.evictAll()
}
