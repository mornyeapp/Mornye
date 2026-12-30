@file:OptIn(UnstableApi::class)

package com.zarz.mornye

import android.content.Context
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.ParserException
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSourceException
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.FileDescriptorDataSource
import androidx.media3.datasource.TransferListener
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ExtractorsFactory
import java.io.File
import java.io.FileDescriptor
import java.io.IOException

/**
 * A duplicate of an app-owned `/proc/self/fd/<n>` lease. AppFuse proxies
 * allow only the original open, so every read goes through media3's
 * [FileDescriptorDataSource], which seeks the descriptor itself on each open
 * (seeks and load retries) and never reopens a path. The duplicate closes
 * once its item has left the playlist and the last reader has closed, so a
 * loader still unwinding after a removal never reads a closed descriptor.
 */
internal class DescriptorSource private constructor(
    private val descriptor: ParcelFileDescriptor,
    private val document: String?,
) : DataSource.Factory {
    private val bytes = SongBytes(descriptor.fileDescriptor)
    private val lock = Any()
    private var readers = 0
    private var retired = false
    private var closed = false

    override fun createDataSource(): DataSource =
        Reader(FileDescriptorDataSource(descriptor.fileDescriptor, 0, C.LENGTH_UNSET.toLong()))

    /** Reads beside the player, whose own reader moves the offset of the descriptor. */
    val beside = DataSource.Factory { Reader(PositionedDataSource(descriptor.fileDescriptor)) }

    /** The item left the playlist; close as soon as no reader is open. */
    fun retire() {
        synchronized(lock) {
            retired = true
            if (readers == 0) closeDescriptor()
        }
    }

    private fun closeDescriptor() {
        if (closed) return
        closed = true
        synchronized(playing) { playing.remove(this) }
        bytes.close()
        runCatching { descriptor.close() }
    }

    private fun keepBytes(folder: File) {
        synchronized(lock) {
            if (closed) return
            readers++
        }
        try {
            bytes.keep(folder)
        } finally {
            readerClosed()
        }
    }

    private fun readerClosed() {
        synchronized(lock) {
            readers--
            if (retired && readers == 0) closeDescriptor()
        }
    }

    private inner class Reader(private var delegate: DataSource) : DataSource {
        private val listeners = mutableListOf<TransferListener>()
        private var counted = false
        private var onCopy = false
        private var spec: DataSpec? = null
        private var position = 0L
        private var remaining = C.LENGTH_UNSET.toLong()

        override fun addTransferListener(transferListener: TransferListener) {
            listeners += transferListener
            delegate.addTransferListener(transferListener)
        }

        override fun open(dataSpec: DataSpec): Long {
            synchronized(lock) {
                if (retired) throw IOException("Descriptor source was released")
                readers++
                counted = true
            }
            return bytes.reading { copy ->
                if (copy != null && !onCopy) delegate = copyReader(copy)
                remaining = delegate.open(dataSpec)
                position = dataSpec.position
                spec = dataSpec
                remaining
            }
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int = bytes.reading { copy ->
            if (copy != null && !onCopy && remaining != 0L) moveTo(copy)
            val count = delegate.read(buffer, offset, length)
            if (count > 0) {
                position += count
                if (remaining != C.LENGTH_UNSET.toLong()) remaining -= count
            }
            count
        }

        /** Goes on at the same place: the copy holds the same bytes. */
        private fun moveTo(copy: FileDescriptor) {
            val rest = requireNotNull(spec).buildUpon().setPosition(position).setLength(remaining).build()
            val document = delegate
            delegate = copyReader(copy)
            document.close()
            delegate.open(rest)
        }

        private fun copyReader(copy: FileDescriptor): DataSource {
            onCopy = true
            return PositionedDataSource(copy).also { listeners.forEach(it::addTransferListener) }
        }

        override fun getUri(): Uri? = delegate.uri

        override fun getResponseHeaders(): Map<String, List<String>> = delegate.responseHeaders

        override fun close() {
            try {
                delegate.close()
            } finally {
                if (counted) {
                    counted = false
                    readerClosed()
                }
            }
        }
    }

    companion object {
        private val playing = mutableSetOf<DescriptorSource>()

        /** Throws when [fd] is not an open descriptor of this process. */
        fun duplicate(fd: Int): DescriptorSource {
            val source = DescriptorSource(ParcelFileDescriptor.fromFd(fd), SafPlaybackLeases.documentOf(fd))
            if (source.document != null) synchronized(playing) { playing += source }
            return source
        }

        /** The sources that read the document with this [key] go on with a copy in [folder]. */
        fun beforeWrite(key: String, folder: File) {
            val sources = synchronized(playing) { playing.filter { it.document == key } }
            sources.forEach { it.keepBytes(folder) }
        }
    }
}

/** Reads a file at places of its own, without moving the offset of [descriptor]. */
private class PositionedDataSource(private val descriptor: FileDescriptor) : BaseDataSource(false) {
    private var uri: Uri? = null
    private var position = 0L
    private var remaining = 0L
    private var opened = false

    override fun open(dataSpec: DataSpec): Long {
        transferInitializing(dataSpec)
        uri = dataSpec.uri
        position = dataSpec.position
        val size = system { Os.fstat(descriptor).st_size }
        if (position > size) throw DataSourceException(PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE)
        remaining = size - position
        if (dataSpec.length != C.LENGTH_UNSET.toLong()) remaining = minOf(remaining, dataSpec.length)
        opened = true
        transferStarted(dataSpec)
        return remaining
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (remaining <= 0) return C.RESULT_END_OF_INPUT
        val wanted = minOf(length.toLong(), remaining).toInt()
        val count = system { Os.pread(descriptor, buffer, offset, wanted, position) }
        if (count <= 0) return C.RESULT_END_OF_INPUT
        position += count
        remaining -= count
        bytesTransferred(count)
        return count
    }

    override fun getUri(): Uri? = uri

    override fun close() {
        uri = null
        if (!opened) return
        opened = false
        transferEnded()
    }

    private inline fun <T> system(call: () -> T): T = try {
        call()
    } catch (error: ErrnoException) {
        val missing = error.errno == OsConstants.ENOENT
        throw DataSourceException(
            error,
            if (missing) PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND
            else PlaybackException.ERROR_CODE_IO_UNSPECIFIED,
        )
    }
}

/**
 * media3's default retry policy that also reports when a load has failed
 * for good: the error is not retried, or it has been retried as often as the
 * period tolerates before throwing. media3 throws a queued item's load
 * failure only once playback reaches it, and a current item shorter than the
 * output buffer never starts (the track waits for data that cannot come),
 * so the player acts on this report instead. Called on the media3 playback
 * thread.
 */
private class FatalLoadPolicy(private val onFatal: (IOException) -> Unit) : DefaultLoadErrorHandlingPolicy() {
    override fun getRetryDelayMsFor(loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
        val delay = super.getRetryDelayMsFor(loadErrorInfo)
        val retries = getMinimumLoadableRetryCount(loadErrorInfo.mediaLoadData.dataType)
        if (delay == C.TIME_UNSET || loadErrorInfo.errorCount > retries) onFatal(loadErrorInfo.exception)
        return delay
    }
}

/** The [PlaybackException] code media3 reports for a failed load. */
internal fun loadErrorCode(error: IOException): Int = when (error) {
    is DataSourceException -> error.reason
    is ParserException ->
        if (error.contentIsMalformed) PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED
        else PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED
    else -> PlaybackException.ERROR_CODE_IO_UNSPECIFIED
}

/** Builds progressive media sources for each `uri` form of the contract. */
internal class Media3SourceFactory(context: Context) {
    private val networkExtractors = DefaultExtractorsFactory().setConstantBitrateSeekingEnabled(true)
    private val localExtractors = LocalAudioExtractors()
    private val defaultData = DefaultDataSource.Factory(
        context.applicationContext,
        DefaultHttpDataSource.Factory().setAllowCrossProtocolRedirects(true),
    )

    class Built(val source: MediaSource, val descriptor: DescriptorSource?)

    /**
     * Throws when a descriptor cannot be duplicated. [onFatal] runs on the
     * media3 playback thread when a load fails for good.
     */
    fun build(kind: Media3SourceKind, mediaId: String, onFatal: (IOException) -> Unit): Built {
        val item = MediaItem.Builder().setMediaId(mediaId)
        val policy = FatalLoadPolicy(onFatal)
        return when (kind) {
            is Media3SourceKind.Descriptor -> {
                val descriptor = DescriptorSource.duplicate(kind.fd)
                // The URI only names the item; reads never resolve it.
                val source = ProgressiveMediaSource.Factory(descriptor, localExtractors)
                    .setLoadErrorHandlingPolicy(policy)
                    .createMediaSource(item.setUri(Uri.parse("fd://${kind.fd}")).build())
                Built(source, descriptor)
            }
            is Media3SourceKind.File ->
                Built(progressive(item.setUri(Uri.fromFile(java.io.File(kind.path))), policy), null)
            is Media3SourceKind.Local -> Built(progressive(item.setUri(Uri.parse(kind.uri)), policy), null)
            is Media3SourceKind.Network ->
                Built(progressive(item.setUri(Uri.parse(kind.url)), policy, networkExtractors), null)
        }
    }

    /** The same media once more, for a reader beside the player. */
    fun buildBeside(kind: Media3SourceKind, descriptor: DescriptorSource?): MediaSource {
        val item = MediaItem.Builder()
        val policy = DefaultLoadErrorHandlingPolicy()
        return when (kind) {
            is Media3SourceKind.Descriptor ->
                progressive(item.setUri("fd://${kind.fd}"), policy, data = requireNotNull(descriptor).beside)
            is Media3SourceKind.File -> progressive(item.setUri(Uri.fromFile(java.io.File(kind.path))), policy)
            is Media3SourceKind.Local -> progressive(item.setUri(kind.uri), policy)
            is Media3SourceKind.Network -> progressive(item.setUri(kind.url), policy, networkExtractors)
        }
    }

    private fun progressive(
        item: MediaItem.Builder,
        policy: LoadErrorHandlingPolicy,
        factory: ExtractorsFactory = localExtractors,
        data: DataSource.Factory = defaultData,
    ): MediaSource =
        ProgressiveMediaSource.Factory(data, factory)
            .setLoadErrorHandlingPolicy(policy)
            .createMediaSource(item.build())
}
