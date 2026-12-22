package com.playvibemusic.vibe

import android.net.Uri
import android.os.Bundle
import androidx.mediarouter.app.MediaRouteButton
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.framework.CastButtonFactory
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.common.images.WebImage
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {

    private val castChannel = "com.playvibemusic.vibe/cast"

    private var castContext: CastContext? = null
    private var castRouteButton: MediaRouteButton? = null

    private var pendingUrl: String? = null
    private var pendingTitle: String? = null
    private var pendingArtist: String? = null
    private var pendingAlbum: String? = null
    private var pendingArtUrl: String? = null

    private val sessionListener = object : SessionManagerListener<CastSession> {
        override fun onSessionStarted(session: CastSession, sessionId: String) {
            pendingUrl?.let { url ->
                loadMediaOnCast(session, url, pendingTitle ?: "", pendingArtist, pendingAlbum, pendingArtUrl)
            }
        }
        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) {}
        override fun onSessionEnded(session: CastSession, error: Int) {}
        override fun onSessionStarting(session: CastSession) {}
        override fun onSessionStartFailed(session: CastSession, error: Int) {}
        override fun onSessionEnding(session: CastSession) {}
        override fun onSessionResuming(session: CastSession, sessionId: String) {}
        override fun onSessionResumeFailed(session: CastSession, error: Int) {}
        override fun onSessionSuspended(session: CastSession, reason: Int) {}
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            castContext = CastContext.getSharedInstance(this)
            // A hidden MediaRouteButton wired to the Cast SDK — performClick() opens the picker.
            castRouteButton = MediaRouteButton(this).also {
                CastButtonFactory.setUpMediaRouteButton(applicationContext, it)
            }
        } catch (_: Exception) {
            // Device lacks Google Play Services — Cast unavailable
        }
    }

    override fun onResume() {
        super.onResume()
        castContext?.sessionManager?.addSessionManagerListener(sessionListener, CastSession::class.java)
    }

    override fun onPause() {
        super.onPause()
        castContext?.sessionManager?.removeSessionManagerListener(sessionListener, CastSession::class.java)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, castChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> result.success(castContext != null)

                    "castCurrentTrack" -> {
                        pendingUrl    = call.argument("url")
                        pendingTitle  = call.argument("title")
                        pendingArtist = call.argument("artist")
                        pendingAlbum  = call.argument("album")
                        pendingArtUrl = call.argument("artUrl")

                        val ctx = castContext
                        if (ctx == null) {
                            result.error("UNAVAILABLE", "Cast not available", null)
                            return@setMethodCallHandler
                        }

                        val existing = ctx.sessionManager.currentCastSession
                        if (existing != null) {
                            pendingUrl?.let { url ->
                                loadMediaOnCast(existing, url, pendingTitle ?: "", pendingArtist, pendingAlbum, pendingArtUrl)
                            }
                        } else {
                            runOnUiThread { castRouteButton?.performClick() }
                        }
                        result.success(null)
                    }

                    "stopCasting" -> {
                        castContext?.sessionManager?.endCurrentSession(true)
                        result.success(null)
                    }

                    "isConnected" -> result.success(castContext?.sessionManager?.currentCastSession != null)

                    "getDeviceName" -> result.success(
                        castContext?.sessionManager?.currentCastSession?.castDevice?.friendlyName
                    )

                    else -> result.notImplemented()
                }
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
        val client = session.remoteMediaClient ?: return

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
    }
}
