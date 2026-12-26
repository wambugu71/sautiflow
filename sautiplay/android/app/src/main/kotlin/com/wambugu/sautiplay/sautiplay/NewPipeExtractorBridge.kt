package com.wambugu.sautiplay.sautiplay

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request as OkRequest
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.internal.http.HttpMethod
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ExtractionException
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.stream.AudioStream
import java.io.IOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Direct Android bridge to TeamNewPipe/NewPipeExtractor (v0.27.1+).
 *
 * Exposes `com.wambugu.sautiflow/newpipe_extractor` over a [MethodChannel],
 * running blocking HTTP/JS extraction on a bounded daemon thread pool and
 * marshaling results back to the Flutter platform thread.
 */
object NewPipeExtractorBridge : MethodChannel.MethodCallHandler {
    private const val TAG = "SautiNewPipe"
    private const val CHANNEL = "com.wambugu.sautiflow/newpipe_extractor"
    private const val WORKER_POOL_SIZE = 4

    private val mainHandler = Handler(Looper.getMainLooper())
    private val initialized = AtomicBoolean(false)
    private val initLock = Any()

    private val workerExecutor: ExecutorService = Executors.newFixedThreadPool(
        WORKER_POOL_SIZE
    ) { runnable ->
        Thread(runnable, "sauti-newpipe-worker").apply { isDaemon = true }
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        workerExecutor.execute {
            try {
                val output = handleCall(call)
                mainHandler.post { result.success(output) }
            } catch (e: ReCaptchaException) {
                mainHandler.post { result.error("re_captcha", e.message ?: "Captcha challenge", null) }
            } catch (e: ContentNotAvailableException) {
                mainHandler.post {
                    result.error("content_not_available", e.message ?: "Content unavailable", null)
                }
            } catch (e: IOException) {
                mainHandler.post { result.error("network", e.message ?: "Network error", null) }
            } catch (e: IllegalArgumentException) {
                mainHandler.post {
                    result.error("invalid_argument", e.message ?: "Invalid argument", null)
                }
            } catch (e: ExtractionException) {
                mainHandler.post {
                    result.error("extraction", e.message ?: "Extraction failed", null)
                }
            } catch (e: Throwable) {
                Log.w(TAG, "NewPipe method '${call.method}' failed", e)
                mainHandler.post {
                    result.error("extraction", e.message ?: "Extraction failed", null)
                }
            }
        }
    }

    private fun handleCall(call: MethodCall): Any {
        return when (call.method) {
            "init" -> {
                val lang = call.argument<String>("language")
                val country = call.argument<String>("country")
                ensureInitialized(lang, country)
                true
            }
            "getSupportedServices" -> {
                ensureInitialized(null, null)
                ServiceList.all().map { service ->
                    mapOf(
                        "id" to service.serviceId,
                        "name" to service.serviceInfo.name,
                    )
                }
            }
            "getStreamInfo" -> {
                val url = call.argument<String>("url")?.trim()
                if (url.isNullOrEmpty()) {
                    throw IllegalArgumentException("Missing argument 'url'")
                }
                ensureInitialized(null, null)
                extractStreamInfo(url)
            }
            else -> throw IllegalArgumentException("Unknown method: ${call.method}")
        }
    }

    private fun ensureInitialized(language: String?, country: String?) {
        if (initialized.get() && language.isNullOrBlank() && country.isNullOrBlank()) {
            return
        }
        synchronized(initLock) {
            if (!initialized.get() || !language.isNullOrBlank() || !country.isNullOrBlank()) {
                val localization = if (!language.isNullOrBlank()) {
                    Localization(language, country)
                } else {
                    Localization.DEFAULT
                }
                val contentCountry = if (!country.isNullOrBlank()) {
                    ContentCountry(country)
                } else {
                    ContentCountry.DEFAULT
                }
                NewPipe.init(OkHttpDownloader, localization, contentCountry)
                initialized.set(true)
            }
        }
    }

    private fun extractStreamInfo(url: String): Map<String, Any?> {
        val service = NewPipe.getServiceByUrl(url)
        val extractor = service.getStreamExtractor(url)
        extractor.fetchPage()

        val audioStreams = safeList {
            extractor.audioStreams.map { serializeAudioStream(it) }
        }
        val thumbnails = safeList {
            extractor.thumbnails.mapNotNull { img ->
                val imgUrl = img.url
                if (imgUrl.isNullOrBlank()) null
                else mapOf(
                    "url" to imgUrl,
                    "width" to img.width,
                    "height" to img.height,
                )
            }
        }

        return mapOf(
            "id" to safeString { extractor.id },
            "name" to safeString { extractor.name },
            "originalUrl" to safeString { extractor.originalUrl },
            "url" to safeString { extractor.url },
            "serviceId" to service.serviceId,
            "serviceName" to safeString { service.serviceInfo.name },
            "uploaderName" to safeString { extractor.uploaderName },
            "duration" to safeLong { extractor.length },
            "hlsUrl" to safeNullableString { extractor.hlsUrl },
            "dashMpdUrl" to safeNullableString { extractor.dashMpdUrl },
            "thumbnails" to thumbnails,
            "audioStreams" to audioStreams,
        )
    }

    private fun serializeAudioStream(stream: AudioStream): Map<String, Any?> {
        val format = safe({ stream.format }, null)
        val itagItem = safe({ stream.itagItem }, null)
        return mapOf(
            "id" to safeString { stream.id },
            "url" to safeString { stream.content },
            "isUrl" to safeBoolean { stream.isUrl },
            "deliveryMethod" to safeNullableString { stream.deliveryMethod.name },
            "format" to safeNullableString { format?.name },
            "mimeType" to safeNullableString { format?.mimeType },
            "averageBitrate" to safeInt { stream.averageBitrate },
            "bitrate" to safeInt { stream.bitrate },
            "codec" to safeNullableString { stream.codec },
            "itag" to safeInt { itagItem?.id ?: -1 },
            "quality" to safeNullableString { stream.quality },
            "manifestUrl" to safeNullableString { stream.manifestUrl },
            "audioTrackId" to safeNullableString { stream.audioTrackId },
            "audioLocale" to safeNullableString { stream.audioLocale?.toLanguageTag() },
        )
    }

    private inline fun <T> safe(block: () -> T, fallback: T): T =
        try {
            block()
        } catch (_: Throwable) {
            fallback
        }

    private inline fun safeString(block: () -> String?): String = safe(block, "") ?: ""
    private inline fun safeNullableString(block: () -> String?): String? = safe(block, null)
    private inline fun safeLong(block: () -> Long): Long = safe(block, -1L)
    private inline fun safeInt(block: () -> Int): Int = safe(block, -1)
    private inline fun safeBoolean(block: () -> Boolean): Boolean = safe(block, true)
    private inline fun <T> safeList(block: () -> List<T>): List<T> = safe(block, emptyList())

    private object OkHttpDownloader : Downloader() {
        private const val DEFAULT_USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"

        private val client = OkHttpClient.Builder()
            .connectTimeout(25, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS)
            .followRedirects(true)
            .build()

        override fun execute(request: Request): Response {
            val method = request.httpMethod()
            val headersMap = request.headers()
            val data = request.dataToSend()

            val contentTypeHeader = headersMap.entries
                .firstOrNull { it.key.equals("Content-Type", ignoreCase = true) }
                ?.value
                ?.firstOrNull()
            val mediaType = (contentTypeHeader ?: "application/json; charset=utf-8").toMediaTypeOrNull()

            val requestBody = when {
                data != null -> data.toRequestBody(mediaType)
                HttpMethod.requiresRequestBody(method) -> ByteArray(0).toRequestBody(mediaType)
                else -> null
            }

            val builder = OkRequest.Builder()
                .url(request.url())
                .method(method, requestBody)

            val hasCustomUserAgent = headersMap.keys.any { it.equals("User-Agent", ignoreCase = true) }
            if (!hasCustomUserAgent) {
                builder.header("User-Agent", DEFAULT_USER_AGENT)
            }

            headersMap.forEach { (name, values) ->
                builder.removeHeader(name)
                values.forEach { value -> builder.addHeader(name, value) }
            }

            client.newCall(builder.build()).execute().use { response ->
                if (response.code == 429) {
                    throw ReCaptchaException("reCaptcha Challenge requested", request.url())
                }
                val responseBody = response.body?.string()
                return Response(
                    response.code,
                    response.message,
                    response.headers.toMultimap(),
                    responseBody,
                    response.request.url.toString(),
                )
            }
        }
    }
}
