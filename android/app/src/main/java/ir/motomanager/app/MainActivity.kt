package ir.motomanager.app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.WebViewAssetLoader

/**
 * Shows the bundled web app (copied from `web/` into assets at build time).
 *
 * Assets are served through [WebViewAssetLoader] on a fixed https origin so
 * that `localStorage` keeps working across launches, exactly like the PWA.
 */
class MainActivity : Activity() {

    private lateinit var webView: WebView
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private var pendingBackup: String? = null

    /** Returns the result only after the SAF output stream has been closed. */
    inner class BackupBridge {
        @JavascriptInterface
        fun supportsResult(): Boolean = true

        @JavascriptInterface
        fun save(name: String, content: String) {
            runOnUiThread {
                if (pendingBackup != null) return@runOnUiThread
                pendingBackup = content
                try {
                    startActivityForResult(
                        Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/json"
                            putExtra(Intent.EXTRA_TITLE, name)
                        },
                        REQ_SAVE
                    )
                } catch (_: Exception) {
                    pendingBackup = null
                    reportBackupResult("error")
                }
            }
        }
    }

    private fun reportBackupResult(status: String) {
        if (this::webView.isInitialized) {
            webView.evaluateJavascript("window.backupResult && window.backupResult('$status')", null)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val assetLoader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .build()

        webView = WebView(this).apply {
            setBackgroundColor(Color.parseColor("#f2f4f6"))

            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.databaseEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.mediaPlaybackRequiresUserGesture = true

            addJavascriptInterface(BackupBridge(), "AndroidBackup")

            webChromeClient = object : WebChromeClient() {
                override fun onShowFileChooser(
                    view: WebView,
                    callback: ValueCallback<Array<Uri>>,
                    params: WebChromeClient.FileChooserParams
                ): Boolean {
                    fileCallback?.onReceiveValue(null)
                    fileCallback = callback
                    return try {
                        startActivityForResult(params.createIntent(), REQ_FILE)
                        true
                    } catch (e: Exception) {
                        fileCallback = null
                        false
                    }
                }
            }

            webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(
                    view: WebView,
                    request: WebResourceRequest
                ): WebResourceResponse? {
                    val url = request.url
                    return if (url.scheme == "https" && url.host == WebViewAssetLoader.DEFAULT_DOMAIN &&
                        url.path?.startsWith("/assets/") == true) {
                        assetLoader.shouldInterceptRequest(url)
                    } else {
                        WebResourceResponse("text/plain", "UTF-8", java.io.ByteArrayInputStream(byteArrayOf()))
                    }
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView,
                    request: WebResourceRequest
                ): Boolean {
                    val url = request.url
                    if (url.scheme == "https" && url.host == WebViewAssetLoader.DEFAULT_DOMAIN && url.path?.startsWith("/assets/") == true) return false
                    if (!request.isForMainFrame || url.scheme !in listOf("https", "http", "mailto", "tel")) return true
                    // Everything else (tel:, mailto:, external sites) opens outside the app.
                    return try {
                        startActivity(Intent(Intent.ACTION_VIEW, url))
                        true
                    } catch (e: Exception) {
                        true
                    }
                }
            }

            loadUrl("https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/index.html")
        }

        setContentView(webView)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQ_FILE -> {
                fileCallback?.onReceiveValue(
                    WebChromeClient.FileChooserParams.parseResult(resultCode, data)
                )
                fileCallback = null
            }

            REQ_SAVE -> {
                val content = pendingBackup
                pendingBackup = null
                val uri = data?.data
                if (resultCode != RESULT_OK) {
                    reportBackupResult("cancel")
                } else if (uri == null || content == null) {
                    reportBackupResult("error")
                } else {
                    val status = try {
                        val stream = contentResolver.openOutputStream(uri, "wt")
                            ?: throw java.io.IOException("No output stream")
                        stream.use { it.write(content.toByteArray(Charsets.UTF_8)) }
                        "ok"
                    } catch (_: Exception) {
                        "error"
                    }
                    reportBackupResult(status)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (this::webView.isInitialized && webView.canGoBack()) {
            webView.goBack()
        } else {
            super.onBackPressed()
        }
    }

    override fun onDestroy() {
        if (this::webView.isInitialized) {
            webView.destroy()
        }
        super.onDestroy()
    }

    private companion object {
        const val REQ_FILE = 1001
        const val REQ_SAVE = 1002
    }
}
