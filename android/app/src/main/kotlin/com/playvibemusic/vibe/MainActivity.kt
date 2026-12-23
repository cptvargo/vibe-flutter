package com.playvibemusic.vibe

import android.media.AudioManager
import android.net.Uri
import android.os.Bundle
import android.util.Log
import android.view.ContextThemeWrapper
import android.view.KeyEvent
import androidx.mediarouter.app.MediaRouteChooserDialog
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.MediaStatus
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.media.RemoteMediaClient
import com.google.android.gms.common.images.WebImage
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val TAG = "VibeCast"

class MainActivity : AudioServiceActivity() {

    private val castChannel = "com.playvibemusic.vibe/cast"

    private var castContext: CastContext? = null
    private var flutterChannel: MethodChannel? = null

    private var pendingUrl: String? = null
    private var pendingTitle: String? = null
    private var pendingArtist: String? = null
    private var pendingAlbum: String? = null
    private var pendingArtUrl: String? = null

    private var trackedClient: RemoteMediaClient? = null
    // Guard: only emit onCastTrackFinished after a track has actually been playing.
    // Prevents stale IDLE/FINISHED on the receiver from firing the callback at load time.
    private var castHasBeenPlaying = false

    private val progressListener = RemoteMediaClient.ProgressListener { progressMs, durationMs ->
        if (progressMs > 500) castHasBeenPlaying = true
        runOnUiThread {
            flutterChannel?.invokeMethod("onCastPositionUpdated", mapOf(
                "position" to progressMs,
                "duration" to durationMs,
            ))
        }
    }

    private val mediaClientListener = object : RemoteMediaClient.Listener {
        override fun onStatusUpdated() {
            val status = trackedClient?.mediaStatus ?: return
            when (status.playerState) {
                MediaStatus.PLAYER_STATE_PLAYING -> castHasBeenPlaying = true
                MediaStatus.PLAYER_STATE_IDLE -> {
                    if (castHasBeenPlaying && status.idleReason == MediaStatus.IDLE_REASON_FINISHED) {
                        Log.d(TAG, "Cast track finished naturally — notifying Flutter")
                        castHasBeenPlaying = false
                        runOnUiThread { flutterChannel?.invokeMethod("onCastTrackFinished", null) }
                    }
                }
            }
        }
        override fun onMetadataUpdated() {}
        override fun onQueueStatusUpdated() {}
        override fun onPreloadStatusUpdated() {}
        override fun onSendingRemoteMediaRequest() {}
        override fun onAdBreakStatusUpdated() {}
    }

    private fun attachMediaClientListener(session: CastSession) {
        val client = session.remoteMediaClient ?: return
        trackedClient?.removeListener(mediaClientListener)
        trackedClient?.removeProgressListener(progressListener)
        trackedClient = client
        castHasBeenPlaying = false
        client.addListener(mediaClientListener)
        client.addProgressListener(progressListener, 500)
        Log.d(TAG, "RemoteMediaClient listeners attached")
    }

    private fun detachMediaClientListener() {
        trackedClient?.removeListener(mediaClientListener)
        trackedClient?.removeProgressListener(progressListener)
        trackedClient = null
    }

    private val sessionListener = object : SessionManagerListener<CastSession> {
        override fun onSessionStarted(session: CastSession, sessionId: String) {
            Log.d(TAG, "Session started: $sessionId")
            attachMediaClientListener(session)
            pendingUrl?.let { url ->
                loadMediaOnCast(session, url, pendingTitle ?: "", pendingArtist, pendingAlbum, pendingArtUrl)
            }
            runOnUiThread { flutterChannel?.invokeMethod("onSessionStarted", null) }
        }
        override fun onSessionEnded(session: CastSession, error: Int) {
            Log.d(TAG, "Session ended error=$error")
            detachMediaClientListener()
            runOnUiThread { flutterChannel?.invokeMethod("onSessionEnded", null) }
        }
        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) {
            Log.d(TAG, "Session resumed")
            attachMediaClientListener(session)
            runOnUiThread { flutterChannel?.invokeMethod("onSessionStarted", null) }
        }
        override fun onSessionStarting(session: CastSession) { Log.d(TAG, "Session starting") }
        override fun onSessionStartFailed(session: CastSession, error: Int) { Log.e(TAG, "Session start FAILED error=$error") }
        override fun onSessionEnding(session: CastSession) {}
        override fun onSessionResuming(session: CastSession, sessionId: String) {}
        override fun onSessionResumeFailed(session: CastSession, error: Int) {}
        override fun onSessionSuspended(session: CastSession, reason: Int) {}
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            castContext = CastContext.getSharedInstance(this)
            Log.d(TAG, "CastContext OK, selector=${castContext?.mergedSelector}")
            // Register session listener once for the lifetime of the Activity — matches
            // Plexamp's pattern (onHostPause does nothing; listeners stay through backgrounding).
            castContext?.sessionManager?.addSessionManagerListener(sessionListener, CastSession::class.java)
            // If a Cast session is already active (e.g. app restarted), attach listeners now.
            castContext?.sessionManager?.currentCastSession?.let { attachMediaClientListener(it) }
        } catch (e: Exception) {
            Log.e(TAG, "CastContext init failed: ${e.message}")
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        castContext?.sessionManager?.removeSessionManagerListener(sessionListener, CastSession::class.java)
        detachMediaClientListener()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        val session = castContext?.sessionManager?.currentCastSession ?: return super.onKeyDown(keyCode, event)
        val am = getSystemService(AUDIO_SERVICE) as AudioManager
        return when (keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> {
                session.volume = (session.volume + 0.05).coerceAtMost(1.0)
                // Show the native volume overlay without changing phone audio stream.
                am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_RAISE, AudioManager.FLAG_SHOW_UI)
                true
            }
            KeyEvent.KEYCODE_VOLUME_DOWN -> {
                session.volume = (session.volume - 0.05).coerceAtLeast(0.0)
                am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_LOWER, AudioManager.FLAG_SHOW_UI)
                true
            }
            else -> super.onKeyDown(keyCode, event)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, castChannel)
        flutterChannel = channel

        channel.setMethodCallHandler { call, result ->
            Log.d(TAG, "MethodCall: ${call.method}")
            when (call.method) {
                "isAvailable" -> {
                    val avail = castContext != null
                    Log.d(TAG, "isAvailable=$avail")
                    result.success(avail)
                }

                "castCurrentTrack" -> {
                    pendingUrl    = call.argument("url")
                    pendingTitle  = call.argument("title")
                    pendingArtist = call.argument("artist")
                    pendingAlbum  = call.argument("album")
                    pendingArtUrl = call.argument("artUrl")
                    Log.d(TAG, "castCurrentTrack url=${pendingUrl?.take(80)}")

                    val ctx = castContext
                    if (ctx == null) {
                        Log.e(TAG, "castCurrentTrack: castContext null")
                        result.error("UNAVAILABLE", "Cast not available", null)
                        return@setMethodCallHandler
                    }

                    val existing = ctx.sessionManager.currentCastSession
                    if (existing != null) {
                        Log.d(TAG, "Already connected — loading media")
                        attachMediaClientListener(existing)
                        pendingUrl?.let { url ->
                            loadMediaOnCast(existing, url, pendingTitle ?: "", pendingArtist, pendingAlbum, pendingArtUrl)
                        }
                    } else {
                        Log.d(TAG, "No session — opening chooser")
                        runOnUiThread { showCastChooser() }
                    }
                    result.success(null)
                }

                "stopCasting" -> {
                    castContext?.sessionManager?.endCurrentSession(true)
                    result.success(null)
                }

                "isConnected" -> {
                    val conn = castContext?.sessionManager?.currentCastSession != null
                    Log.d(TAG, "isConnected=$conn")
                    result.success(conn)
                }

                "getDeviceName" -> result.success(
                    castContext?.sessionManager?.currentCastSession?.castDevice?.friendlyName
                )

                "castPlay" -> {
                    val client = castContext?.sessionManager?.currentCastSession?.remoteMediaClient
                    if (client != null) { client.play(); result.success(null) }
                    else result.error("NO_SESSION", "No active Cast session", null)
                }

                "castPause" -> {
                    val client = castContext?.sessionManager?.currentCastSession?.remoteMediaClient
                    if (client != null) { client.pause(); result.success(null) }
                    else result.error("NO_SESSION", "No active Cast session", null)
                }

                "castSeek" -> {
                    val client = castContext?.sessionManager?.currentCastSession?.remoteMediaClient
                    val posMs  = (call.argument<Number>("positionMs") ?: 0L).toLong()
                    if (client != null) { client.seek(posMs); result.success(null) }
                    else result.error("NO_SESSION", "No active Cast session", null)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun showCastChooser() {
        try {
            val ctx = castContext ?: run { Log.e(TAG, "showCastChooser: no castContext"); return }
            val selector = ctx.mergedSelector ?: run { Log.e(TAG, "showCastChooser: mergedSelector null"); return }
            Log.d(TAG, "showCastChooser: opening MediaRouteChooserDialog")
            // Flutter's activity theme (Theme.Black.NoTitleBar) has no AppCompat color
            // attributes, so MediaRouterThemeHelper crashes reading them. Wrap context with
            // an AppCompat theme just for this dialog.
            val themedCtx = ContextThemeWrapper(this, androidx.appcompat.R.style.Theme_AppCompat_DayNight_Dialog)
            val dialog = MediaRouteChooserDialog(themedCtx)
            dialog.routeSelector = selector
            dialog.show()
            Log.d(TAG, "showCastChooser: dialog shown")
        } catch (e: Exception) {
            Log.e(TAG, "showCastChooser FAILED: ${e.message}", e)
        }
    }

    private fun loadMediaOnCast(
        session: CastSession,
        url: String,
        title: String,
        artist: String?,
        album: String?,
        artUrl: String?,
    ) {
        Log.d(TAG, "loadMediaOnCast title=$title url=${url.take(80)}")
        castHasBeenPlaying = false
        val client = session.remoteMediaClient ?: run {
            Log.e(TAG, "loadMediaOnCast: no remoteMediaClient")
            return
        }

        val metadata = MediaMetadata(MediaMetadata.MEDIA_TYPE_MUSIC_TRACK).apply {
            putString(MediaMetadata.KEY_TITLE, title)
            if (!artist.isNullOrBlank()) putString(MediaMetadata.KEY_ARTIST, artist)
            if (!album.isNullOrBlank())  putString(MediaMetadata.KEY_ALBUM_TITLE, album)
            if (!artUrl.isNullOrBlank()) addImage(WebImage(Uri.parse(artUrl)))
        }

        val mediaInfo = MediaInfo.Builder(url)
            .setStreamType(MediaInfo.STREAM_TYPE_BUFFERED)
            .setContentType("audio/mpeg")
            .setMetadata(metadata)
            .build()

        client.load(MediaLoadRequestData.Builder().setMediaInfo(mediaInfo).setAutoplay(true).build())
            .addStatusListener { Log.d(TAG, "Cast load status: $it") }
    }
}
