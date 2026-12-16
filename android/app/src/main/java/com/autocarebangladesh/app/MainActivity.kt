package com.autocarebangladesh.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.util.DisplayMetrics
import android.view.View
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.Toast
import com.google.android.libraries.ads.mobile.sdk.MobileAds
import com.google.android.libraries.ads.mobile.sdk.banner.AdSize
import com.google.android.libraries.ads.mobile.sdk.banner.AdView
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAd
import com.google.android.libraries.ads.mobile.sdk.banner.BannerAdRequest
import com.google.android.libraries.ads.mobile.sdk.common.AdLoadCallback
import com.google.android.libraries.ads.mobile.sdk.common.LoadAdError
import com.google.android.libraries.ads.mobile.sdk.initialization.InitializationConfig

class MainActivity : Activity() {
    private lateinit var webView: WebView
    private var adView: AdView? = null
    private var uploadCallback: ValueCallback<Array<Uri>>? = null

    // Production AutoCare Bangladesh website.
    private val homeUrl = "https://autocare-bangladesh.vercel.app/"

    // Owner's AdMob production IDs.
    private val admobAppId = "ca-app-pub-9125528994169790~7960209357"
    private val bannerAdUnitIds = listOf(
        "ca-app-pub-9125528994169790/3565814561",
        "ca-app-pub-9125528994169790/3669756345"
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.MATCH_PARENT
            )
        }

        webView = WebView(this)
        root.addView(
            webView,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        )

        setContentView(root)
        setupWebView()
        if (savedInstanceState == null) webView.loadUrl(homeUrl)
        else webView.restoreState(savedInstanceState)

        // Initialize GMA Next-Gen on a background thread; show a test banner after init.
        Thread {
            try {
                MobileAds.initialize(
                    this,
                    InitializationConfig.Builder(admobAppId).build()
                ) {
                    runOnUiThread { addBannerAd(root) }
                }
            } catch (_: Exception) {
                // Ads are optional; the website remains usable if ad initialization fails.
            }
        }.start()
    }

    private fun setupWebView() {
        webView.settings.javaScriptEnabled = true
        webView.settings.domStorageEnabled = true
        webView.settings.loadsImagesAutomatically = true
        webView.settings.javaScriptCanOpenWindowsAutomatically = false
        webView.settings.allowFileAccess = false
        webView.settings.allowContentAccess = true

        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val url = request.url
                return if (url.scheme == "https" && url.host == "autocare-bangladesh.vercel.app") {
                    false
                } else {
                    startActivity(Intent(Intent.ACTION_VIEW, url))
                    true
                }
            }
        }
        webView.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                webView: WebView,
                filePathCallback: ValueCallback<Array<Uri>>,
                fileChooserParams: FileChooserParams
            ): Boolean {
                uploadCallback?.onReceiveValue(null)
                uploadCallback = filePathCallback
                return try {
                    startActivityForResult(fileChooserParams.createIntent(), FILE_CHOOSER_REQUEST)
                    true
                } catch (_: Exception) {
                    uploadCallback = null
                    Toast.makeText(this@MainActivity, "ফাইল নির্বাচন করা যাচ্ছে না", Toast.LENGTH_SHORT).show()
                    false
                }
            }
        }
    }

    private fun addBannerAd(root: LinearLayout) {
        if (isFinishing || isDestroyed || adView != null) return

        val metrics: DisplayMetrics = resources.displayMetrics
        val widthDp = (metrics.widthPixels / metrics.density).toInt().coerceAtLeast(320)
        val banner = AdView(this)
        adView = banner
        root.addView(
            banner,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        fun loadBannerFrom(index: Int) {
            if (index >= bannerAdUnitIds.size) {
                // Hide the reserved space if neither ad unit has an available ad.
                banner.visibility = View.GONE
                return
            }

            val request = BannerAdRequest.Builder(
                bannerAdUnitIds[index],
                AdSize.getLargeAnchoredAdaptiveBannerAdSize(this, widthDp)
            ).build()

            banner.loadAd(request, object : AdLoadCallback<BannerAd> {
                override fun onAdLoaded(ad: BannerAd) {
                    // The SDK owns and displays the loaded banner in this AdView.
                }

                override fun onAdFailedToLoad(adError: LoadAdError) {
                    // Try the second configured unit only if the first one fails.
                    loadBannerFrom(index + 1)
                }
            })
        }

        loadBannerFrom(0)
    }

    @Deprecated("Deprecated by Android; retained for broad device compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == FILE_CHOOSER_REQUEST) {
            val result = WebChromeClient.FileChooserParams.parseResult(resultCode, data)
            uploadCallback?.onReceiveValue(result)
            uploadCallback = null
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        webView.saveState(outState)
        super.onSaveInstanceState(outState)
    }

    @Deprecated("Deprecated by Android; use OnBackInvokedDispatcher on newer APIs")
    override fun onBackPressed() {
        if (webView.canGoBack()) webView.goBack() else super.onBackPressed()
    }

    override fun onDestroy() {
        uploadCallback?.onReceiveValue(null)
        adView?.destroy()
        adView = null
        webView.destroy()
        super.onDestroy()
    }

    companion object { private const val FILE_CHOOSER_REQUEST = 4102 }
}
