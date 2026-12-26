package com.klipo.klipo_mobile.picker

import android.Manifest
import com.klipo.klipo_mobile.bridge.MediaAccessMessage
import org.junit.Assert.assertEquals
import org.junit.Test

class MediaAccessRulesTest {
    private val images = Manifest.permission.READ_MEDIA_IMAGES
    private val videos = Manifest.permission.READ_MEDIA_VIDEO
    private val selected = Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
    private val storage = Manifest.permission.READ_EXTERNAL_STORAGE

    @Test
    fun accessDependsOnSdkAndGrants() {
        val cases = listOf(
            Triple(29, setOf(storage), MediaAccessMessage.FULL),
            Triple(29, emptySet<String>(), MediaAccessMessage.DENIED),
            Triple(33, setOf(images, videos), MediaAccessMessage.FULL),
            Triple(34, setOf(selected), MediaAccessMessage.PARTIAL),
            Triple(34, setOf(images, selected), MediaAccessMessage.PARTIAL),
            Triple(34, emptySet<String>(), MediaAccessMessage.DENIED),
            Triple(33, setOf(selected), MediaAccessMessage.DENIED),
        )
        for ((sdk, granted, expected) in cases) {
            assertEquals("sdk $sdk $granted", expected, MediaAccessRules.access(sdk, granted))
        }
        assertEquals(listOf(storage), MediaAccessRules.permissions(32))
        assertEquals(listOf(images, videos), MediaAccessRules.permissions(33))
        assertEquals(listOf(images, videos, selected), MediaAccessRules.permissions(34))
    }
}
