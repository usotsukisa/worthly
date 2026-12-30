package com.worthly.worthly

import android.content.Context
import android.net.ConnectivityManager
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URL
import java.nio.charset.StandardCharsets

/**
 * Native Android HTTP GET helper using HttpURLConnection so requests respect
 * Android system VPN routing, Wi-Fi/VPN HTTP proxies (ConnectivityManager.defaultProxy),
 * Private DNS, and system CA certificates (unlike Dart's dart:io HttpClient).
 */
object NativeHttpClient {
    private const val CONNECT_TIMEOUT_MS = 8_000
    private const val READ_TIMEOUT_MS = 8_000
    private const val MAX_REDIRECTS = 5

    data class HttpResponseData(
        val statusCode: Int,
        val body: String,
    )

    fun get(
        context: Context,
        urlString: String,
        headers: Map<String, String> = emptyMap(),
    ): HttpResponseData {
        val systemProxy = resolveSystemHttpProxy(context)
        return if (systemProxy != null) {
            try {
                executeWithRedirects(urlString, headers, systemProxy)
            } catch (_: Exception) {
                // Retry once via default Android routing in case stale proxy settings fail
                executeWithRedirects(urlString, headers, null)
            }
        } else {
            executeWithRedirects(urlString, headers, null)
        }
    }

    private fun resolveSystemHttpProxy(context: Context): Proxy? {
        return try {
            val cm = context.applicationContext
                .getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return null
            val info = cm.defaultProxy ?: return null
            val host = info.host?.trim().orEmpty()
            val port = info.port
            if (host.isNotEmpty() && port > 0) {
                Proxy(Proxy.Type.HTTP, InetSocketAddress(host, port))
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun executeWithRedirects(
        initialUrl: String,
        headers: Map<String, String>,
        proxy: Proxy?,
    ): HttpResponseData {
        var currentUrl = initialUrl
        for (hop in 0..MAX_REDIRECTS) {
            val url = URL(currentUrl)
            val conn = (if (proxy != null) {
                url.openConnection(proxy)
            } else {
                url.openConnection()
            }) as HttpURLConnection

            try {
                conn.requestMethod = "GET"
                conn.connectTimeout = CONNECT_TIMEOUT_MS
                conn.readTimeout = READ_TIMEOUT_MS
                conn.instanceFollowRedirects = false
                conn.useCaches = false
                for ((k, v) in headers) {
                    // Only forward GitHub-specific Accept header to api.github.com
                    if (k.equals("Accept", ignoreCase = true) &&
                        v.contains("vnd.github") &&
                        !url.host.equals("api.github.com", ignoreCase = true)
                    ) {
                        conn.setRequestProperty(k, "application/json, */*")
                    } else {
                        conn.setRequestProperty(k, v)
                    }
                }

                val code = conn.responseCode
                if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                    code == HttpURLConnection.HTTP_MOVED_TEMP ||
                    code == HttpURLConnection.HTTP_SEE_OTHER ||
                    code == 307 ||
                    code == 308
                ) {
                    val location = conn.getHeaderField("Location")?.trim()
                    if (!location.isNullOrEmpty() && hop < MAX_REDIRECTS) {
                        currentUrl = URL(url, location).toString()
                        continue
                    }
                }

                val stream = if (code in 200..299) conn.inputStream else conn.errorStream
                val body = if (stream != null) {
                    BufferedReader(InputStreamReader(stream, StandardCharsets.UTF_8)).use {
                        it.readText()
                    }
                } else {
                    ""
                }
                return HttpResponseData(statusCode = code, body = body)
            } finally {
                conn.disconnect()
            }
        }
        throw IllegalStateException("Too many HTTP redirects")
    }
}
