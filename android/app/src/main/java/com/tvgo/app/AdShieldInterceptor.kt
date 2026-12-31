package com.tvgo.app

import android.net.Uri
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * OkHttp interceptor for Media3 ExoPlayer that blocks ad/tracker requests
 * and structurally strips SSAI/SCTE-35 ad breaks from HLS playlists.
 */
class AdShieldInterceptor : Interceptor {
    val enabled = AtomicBoolean(true)
    val ssaiStripped = AtomicInteger(0)
    val podsBlocked = AtomicInteger(0)
    val trackersBlocked = AtomicInteger(0)

    fun totalBlocked(): Int = ssaiStripped.get() + podsBlocked.get() + trackersBlocked.get()

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        val urlStr = request.url.toString()

        if (enabled.get() && isAdUrl(urlStr)) {
            trackersBlocked.incrementAndGet()
            return Response.Builder()
                .request(request)
                .protocol(Protocol.HTTP_1_1)
                .code(204)
                .message("Blocked by TvGo Ad Shield")
                .body("".toResponseBody("text/plain".toMediaType()))
                .build()
        }

        val response = chain.proceed(request)
        if (!enabled.get() || !response.isSuccessful) {
            return response
        }

        val ctype = response.header("Content-Type")?.lowercase() ?: ""
        val pathLower = request.url.encodedPath.lowercase()
        val looksLikeM3u8 = ctype.contains("mpegurl") || pathLower.endsWith(".m3u8") || urlStr.contains(".m3u8")
        if (!looksLikeM3u8) {
            return response
        }

        val rawBody = response.body?.string() ?: return response
        if (!rawBody.contains("#EXTM3U")) {
            return response.newBuilder()
                .body(rawBody.toResponseBody(response.body?.contentType()))
                .build()
        }

        val finalUrl = response.request.url.toString()
        val cleaned = cleanPlaylist(rawBody, finalUrl)
        return response.newBuilder()
            .body(cleaned.toResponseBody("application/vnd.apple.mpegurl".toMediaType()))
            .build()
    }

    private fun cleanPlaylist(text: String, baseUrl: String): String {
        val rawLines = text.lines()
            .map { it.trim() }
            .filter { it.isNotEmpty() }

        if (rawLines.none { it.startsWith("#EXTM3U") }) return text
        // Master playlists don't carry media ad segments directly
        if (rawLines.any { it.startsWith("#EXT-X-STREAM-INF") }) return text

        data class MediaEntry(val tags: List<String>, val uri: String, val isAd: Boolean)

        val header = mutableListOf<String>()
        val entries = mutableListOf<MediaEntry>()
        val footer = mutableListOf<String>()
        val pendingTags = mutableListOf<String>()
        var seenFirstSegment = false
        var inCueBreak = false
        var ssaiCount = 0
        var podCount = 0

        for (line in rawLines) {
            if (line == "#EXT-X-ENDLIST") {
                footer.add(line)
                continue
            }

            if (line.startsWith("#")) {
                if (line.startsWith("#EXT-X-CUE-OUT")) {
                    inCueBreak = true
                    ssaiCount++
                    continue
                }
                if (line.startsWith("#EXT-X-CUE-IN")) {
                    inCueBreak = false
                    continue
                }
                if (line.startsWith("#EXT-X-DATERANGE")) {
                    val upper = line.uppercase()
                    if (upper.contains("SCTE35") || upper.contains("X-AD") ||
                        upper.contains("INTERSTITIAL") || upper.contains("AD-")
                    ) {
                        ssaiCount++
                        continue
                    }
                }
                if (line.startsWith("#EXT-X-SCTE35") || line.startsWith("#EXT-X-ASSET")) {
                    ssaiCount++
                    continue
                }

                if (!seenFirstSegment &&
                    !line.startsWith("#EXTINF") &&
                    !line.startsWith("#EXT-X-DISCONTINUITY") &&
                    !line.startsWith("#EXT-X-BYTERANGE") &&
                    !line.startsWith("#EXT-X-PROGRAM-DATE-TIME")
                ) {
                    header.add(line)
                } else {
                    if (line.startsWith("#EXTINF")) seenFirstSegment = true
                    pendingTags.add(line)
                }
            } else {
                seenFirstSegment = true
                if (pendingTags.none { it.startsWith("#EXTINF") }) {
                    pendingTags.clear()
                    continue
                }
                val resolved = resolveUrl(baseUrl, line)
                val adMatch = inCueBreak || isAdUrl(line) || isAdUrl(resolved)
                if (adMatch) {
                    if (inCueBreak) ssaiCount++ else podCount++
                }
                entries.add(MediaEntry(pendingTags.toList(), line, adMatch))
                pendingTags.clear()
            }
        }

        val hasNonAd = entries.any { !it.isAd }
        if (ssaiCount > 0) ssaiStripped.addAndGet(ssaiCount)
        if (podCount > 0) podsBlocked.addAndGet(podCount)

        val out = ArrayList<String>(header.size + entries.size * 2 + footer.size)
        out.addAll(header)
        var prevSkipped = false
        for (entry in entries) {
            if (entry.isAd && hasNonAd) {
                prevSkipped = true
                continue
            }
            if (prevSkipped) {
                if ("#EXT-X-DISCONTINUITY" !in entry.tags) {
                    out.add("#EXT-X-DISCONTINUITY")
                }
                prevSkipped = false
            }
            out.addAll(entry.tags)
            out.add(entry.uri)
        }
        out.addAll(footer)
        return out.joinToString("\n") + "\n"
    }

    private fun resolveUrl(base: String, rel: String): String {
        return try {
            java.net.URI(base).resolve(rel).toString()
        } catch (_: Exception) {
            Uri.parse(rel).toString()
        }
    }

    companion object {
        private val AD_DOMAINS = listOf(
            "doubleclick.net", "googlesyndication.com", "googleadservices.com",
            "imasdk.googleapis.com", "springserve.com", "spotxchange.com",
            "spotx.tv", "fwmrm.net", "freewheel.tv", "innovid.com",
            "moatads.com", "scorecardresearch.com", "chartbeat.com",
            "adnxs.com", "pubmatic.com", "rubiconproject.com", "openx.net",
            "criteo.com", "taboola.com", "outbrain.com", "adsrvr.org",
            "demdex.net", "omtrdc.net", "conviva.com", "amazon-adsystem.com"
        )

        private val AD_PATHS = listOf(
            "/ads/", "/ad/", "/adserver", "/ad-break", "/adbreak",
            "/preroll", "/midroll", "/postroll", "/bumper",
            "/ssai", "/dai", "/vast", "/vmap", "doubleclick",
            "googlesyndication", "springserve", "freewheel", "spotx",
            "innovid", "creative_ad", "creative-ad"
        )

        fun isAdUrl(url: String): Boolean {
            val lower = url.lowercase()
            return AD_DOMAINS.any { lower.contains(it) } || AD_PATHS.any { lower.contains(it) }
        }
    }
}
