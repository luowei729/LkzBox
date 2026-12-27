package com.lkzbox.lkzbox

import android.content.Intent
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Android 下拉通知栏快捷磁贴：
 * 延续原 AeroBox 的一键切换体验，支持在锁屏/桌面快速启停 LkzBox VPN。
 */
class LkzBoxTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        refreshTileState()
    }

    override fun onClick() {
        super.onClick()
        val tile = qsTile ?: return
        val nextActive = tile.state != Tile.STATE_ACTIVE
        val intent = Intent(this, LkzBoxVpnService::class.java).apply {
            action = if (nextActive) {
                LkzBoxVpnService.ACTION_START
            } else {
                LkzBoxVpnService.ACTION_STOP
            }
        }
        startService(intent)
        tile.state = if (nextActive) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "LkzBox"
        tile.updateTile()
    }

    private fun refreshTileState() {
        val tile = qsTile ?: return
        tile.label = "LkzBox"
        if (tile.state == Tile.STATE_UNAVAILABLE) {
            tile.state = Tile.STATE_INACTIVE
        }
        tile.updateTile()
    }
}
