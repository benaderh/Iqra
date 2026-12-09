package com.recitequran.app.pad

import android.app.Activity
import android.content.Context
import android.util.Log
import com.google.android.play.core.assetpacks.AssetPackManager
import com.google.android.play.core.assetpacks.AssetPackManagerFactory
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.AssetPackStatus
import com.google.android.play.core.tasks.OnFailureListener
import com.google.android.play.core.tasks.OnSuccessListener
import com.google.android.play.core.tasks.Task
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ReceiveChannel
import kotlinx.coroutines.launch
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * Play Asset Delivery Manager for Quran asset packs.
 * Handles on-demand download and access to dynamic feature modules.
 */
class PadManager private constructor(private val context: Context) {

    private val assetPackManager: AssetPackManager = AssetPackManagerFactory.create(context)
    private val packPaths = ConcurrentHashMap<String, String>()
    private val downloadChannels = ConcurrentHashMap<String, Channel<PadProgress>>()
    private val TAG = "PadManager"

    companion object {
        @Volatile private var INSTANCE: PadManager? = null
        fun getInstance(context: Context): PadManager {
            return INSTANCE ?: synchronized(this) {
                INSTANCE ?: PadManager(context.applicationContext).also { INSTANCE = it }
            }
        }
    }

    /** Asset pack names matching dynamic feature module names */
    enum class Pack(override val name: String, val essential: Boolean) {
        FONTS("pack_fonts", true),
        HI("pack_hi", true),
        WI("pack_wi", true),
        HA_AUDIO("pack_ha_audio", false),
        WA_AUDIO("pack_wa_audio", false),
        XLS("pack_xls", true);

        val stringsResId: Int
            get() = when (this) {
                FONTS -> com.recitequran.app.R.string.pad_downloading_fonts
                HI -> com.recitequran.app.R.string.pad_downloading_hi
                WI -> com.recitequran.app.R.string.pad_downloading_wi
                HA_AUDIO -> com.recitequran.app.R.string.pad_downloading_ha_audio
                WA_AUDIO -> com.recitequran.app.R.string.pad_downloading_wa_audio
                XLS -> com.recitequran.app.R.string.pad_downloading_xls
            }
    }

    /** Progress callback for download */
    data class PadProgress(
        val pack: Pack,
        val status: PadStatus,
        val progress: Float = 0f,
        val bytesDownloaded: Long = 0,
        val totalBytes: Long = 0,
        val errorMessage: String? = null
    )

    enum class PadStatus {
        PENDING, DOWNLOADING, COMPLETED, FAILED, CANCELLED, ALREADY_INSTALLED
    }

    /** Check if a pack is already installed/available */
    fun isPackInstalled(pack: Pack): Boolean {
        return try {
            val state = assetPackManager.getPackLocation(pack.name)
            state != null && File(state).exists()
        } catch (e: Exception) {
            false
        }
    }

    /** Get the local path for an installed pack */
    fun getPackPath(pack: Pack): String? {
        return packPaths[pack.name] ?: run {
            try {
                val path = assetPackManager.getPackLocation(pack.name)
                path?.let { packPaths[pack.name] = it }
                path
            } catch (e: Exception) {
                null
            }
        }
    }

    /** Request download of a pack with progress updates */
    fun requestPack(pack: Pack): ReceiveChannel<PadProgress> {
        val channel = Channel<PadProgress>(Channel.UNLIMITED)
        downloadChannels[pack.name] = channel

        CoroutineScope(Dispatchers.IO).launch {
            if (isPackInstalled(pack)) {
                channel.send(PadProgress(pack, PadStatus.ALREADY_INSTALLED, 1f))
                channel.close()
                return@launch
            }

            channel.send(PadProgress(pack, PadStatus.PENDING))

            val task: Task<Void> = assetPackManager.fetch(pack.name)
            val stateUpdatedListener = assetPackManager.packStates
                .filter { it.name() == pack.name }
                .subscribe { state ->
                    when (state.status()) {
                        AssetPackStatus.DOWNLOADING -> {
                            val progress = if (state.totalBytesToDownload() > 0) {
                                state.bytesDownloaded().toFloat() / state.totalBytesToDownload()
                            } else 0f
                            channel.send(PadProgress(
                                pack,
                                PadStatus.DOWNLOADING,
                                progress,
                                state.bytesDownloaded(),
                                state.totalBytesToDownload()
                            ))
                        }
                        AssetPackStatus.COMPLETED -> {
                            val path = assetPackManager.getPackLocation(pack.name)
                            path?.let { packPaths[pack.name] = it }
                            channel.send(PadProgress(pack, PadStatus.COMPLETED, 1f))
                            channel.close()
                        }
                        AssetPackStatus.FAILED -> {
                            val error = state.errorCode().toString()
                            channel.send(PadProgress(pack, PadStatus.FAILED, errorMessage = error))
                            channel.close()
                        }
                        AssetPackStatus.CANCELED -> {
                            channel.send(PadProgress(pack, PadStatus.CANCELLED))
                            channel.close()
                        }
                    }
                }

            task.addOnSuccessListener {
                // Success handled by state listener
            }.addOnFailureListener { e ->
                if (channel.isOpenForSend) {
                    channel.send(PadProgress(pack, PadStatus.FAILED, errorMessage = e.message))
                    channel.close()
                }
            }
        }

        return channel
    }

    /** Request multiple packs sequentially */
    fun requestPacks(packs: List<Pack>): ReceiveChannel<PadProgress> {
        val channel = Channel<PadProgress>(Channel.UNLIMITED)

        CoroutineScope(Dispatchers.IO).launch {
            for (pack in packs) {
                val packChannel = requestPack(pack)
                for (progress in packChannel) {
                    channel.send(progress)
                    if (progress.status == PadStatus.FAILED) {
                        channel.close()
                        return@launch
                    }
                }
            }
            channel.close()
        }

        return channel
    }

    /** Get all essential packs */
    val essentialPacks: List<Pack>
        get() = Pack.values().filter { it.essential }

    /** Get all optional packs */
    val optionalPacks: List<Pack>
        get() = Pack.values().filter { !it.essential }

    /** Cancel all ongoing downloads */
    fun cancelAll() {
        assetPackManager.cancel()
        downloadChannels.values.forEach { it.close() }
        downloadChannels.clear()
    }

    /** Get list of all installed packs */
    fun getInstalledPacks(): List<Pack> {
        return Pack.values().filter { isPackInstalled(it) }
    }

    /** Get list of missing essential packs */
    fun getMissingEssentialPacks(): List<Pack> {
        return essentialPacks.filter { !isPackInstalled(it) }
    }

    /** Clear cached paths (call after app update) */
    fun clearCache() {
        packPaths.clear()
    }
}

/** Extension for easy access in Activity/Fragment */
fun Activity.getPadManager(): PadManager = PadManager.getInstance(this)

fun Context.getPadManager(): PadManager = PadManager.getInstance(this)