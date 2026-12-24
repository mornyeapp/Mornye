package com.zarz.mornye

import android.os.Build
import androidx.annotation.RequiresApi
import androidx.appfunctions.AppFunctionAppUnknownException
import androidx.appfunctions.AppFunctionDeclaration
import androidx.appfunctions.AppFunctionElementNotFoundException
import androidx.appfunctions.AppFunctionSerializable
import androidx.appfunctions.AppFunctionService
import androidx.appfunctions.AppFunctionServiceEntryPoint
import androidx.appfunctions.AppFunctionStringValueConstraint
import kotlinx.coroutines.TimeoutCancellationException

/**
 * What an assistant such as Gemini can ask of Mornye without opening it. It
 * chooses by the KDoc of the functions, which is packed into the app.
 */
@RequiresApi(Build.VERSION_CODES.BAKLAVA)
@AppFunctionServiceEntryPoint(
    serviceName = "AssistantFunctionService",
    appFunctionXmlFileName = "assistant_functions",
)
abstract class AssistantFunctions : AppFunctionService() {
    /**
     * Plays a song, album, artist or playlist from the user's music library in Mornye.
     * If `searchQuery` is null, continues the last queue, or shuffles the library if there is none.
     *
     * @param searchQuery Words from the title and the artist, without filler words, for example
     *   "Blue Joni Mitchell", or the name of an album, artist or playlist.
     * @param musicKind What `searchQuery` names. If null, songs are looked for first.
     * @return The song that is playing now.
     */
    @AppFunctionDeclaration(isDescribedByKDoc = true)
    suspend fun playMusic(
        searchQuery: String? = null,
        @AppFunctionStringValueConstraint(enumValues = ["song", "album", "artist", "playlist"])
        musicKind: String? = null,
    ): PlayingSong {
        val query = searchQuery?.trim().orEmpty()
        val song = try {
            AppActionBridge.ask(this, query, musicKind)
        } catch (_: TimeoutCancellationException) {
            throw AppFunctionAppUnknownException("Mornye did not start in time.")
        } ?: throw AppFunctionElementNotFoundException(
            if (query.isEmpty()) "The music library is empty." else "The music library has nothing named \"$query\".",
        )
        return PlayingSong(song["title"]?.toString().orEmpty(), song["artist"]?.toString().orEmpty())
    }
}

/** A song that is playing. */
@AppFunctionSerializable(isDescribedByKDoc = true)
data class PlayingSong(
    /** The title of the song. */
    val title: String,
    /** The artist of the song, empty if unknown. */
    val artist: String,
)
