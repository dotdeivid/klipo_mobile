package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.picker.MediaPermission

/** Adapts the Pigeon [MediaPermissionApi] to [MediaPermission]. */
class MediaPermissionBridge(private val permission: MediaPermission) : MediaPermissionApi {
    override fun status(): MediaAccessMessage = permission.status()

    override suspend fun request(): MediaAccessMessage = permission.request()
}
