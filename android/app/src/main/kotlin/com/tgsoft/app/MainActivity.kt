
package com.tgsoft.app

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import androidx.core.content.FileProvider
import java.io.File

class MainActivity : FlutterActivity() {
    private val whatsAppPackages = listOf("com.whatsapp", "com.whatsapp.w4b")
    private val savePdfRequestCode = 9410
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingPdfBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.tgsoft.app/whatsapp",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledWhatsAppApps" -> {
                    result.success(whatsAppPackages.filter(::isPackageInstalled))
                }

                "openWhatsAppApp" -> {
                    val packageName = call.argument<String>("packageName")
                    val uriValue = call.argument<String>("uri")
                    if (packageName == null ||
                        packageName !in whatsAppPackages ||
                        uriValue == null
                    ) {
                        result.error(
                            "invalid_whatsapp_target",
                            "A supported WhatsApp app and chat link are required.",
                            null,
                        )
                        return@setMethodCallHandler
                    }
                    if (!isPackageInstalled(packageName)) {
                        result.error(
                            "whatsapp_not_installed",
                            "The selected WhatsApp app is not installed.",
                            null,
                        )
                        return@setMethodCallHandler
                    }

                    val uri = Uri.parse(uriValue)
                    if (uri.scheme != "whatsapp" || uri.host != "send") {
                        result.error(
                            "invalid_whatsapp_uri",
                            "The WhatsApp customer chat link is invalid.",
                            null,
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        startActivity(
                            Intent(Intent.ACTION_VIEW, uri).setPackage(packageName),
                        )
                        result.success(null)
                    } catch (error: ActivityNotFoundException) {
                        result.error(
                            "whatsapp_launch_failed",
                            error.message,
                            null,
                        )
                    }
                }

                "shareInvoicePdf" -> shareInvoicePdf(call, result)

                "saveInvoicePdf" -> saveInvoicePdf(call, result)

                else -> result.notImplemented()
            }
        }
    }

    private fun shareInvoicePdf(
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        val packageName = call.argument<String>("packageName")
        val filePath = call.argument<String>("filePath")
        if (packageName == null ||
            packageName !in whatsAppPackages ||
            filePath == null
        ) {
            result.error(
                "invalid_invoice_share",
                "A supported WhatsApp app and invoice PDF are required.",
                null,
            )
            return
        }
        if (!isPackageInstalled(packageName)) {
            result.error(
                "whatsapp_not_installed",
                "The selected WhatsApp app is not installed.",
                null,
            )
            return
        }

        val file = File(filePath)
        if (!file.isFile) {
            result.error(
                "invoice_pdf_missing",
                "The selected invoice PDF could not be found.",
                null,
            )
            return
        }

        try {
            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file,
            )
            val customerName = call.argument<String>("customerName").orEmpty()
            val customerPhone = call.argument<String>("customerPhone").orEmpty()
            val invoiceNumber = call.argument<String>("invoiceNumber").orEmpty()
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "application/pdf"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, "TGSoft Invoice $invoiceNumber")
                putExtra(
                    Intent.EXTRA_TEXT,
                    buildString {
                        append("Invoice PDF for ")
                        append(customerName.ifBlank { "customer" })
                        append('\n')
                        append("Saved customer phone: ")
                        append(customerPhone.ifBlank { "not recorded" })
                        append('\n')
                        append("Invoice: ")
                        append(invoiceNumber)
                    },
                )
                clipData = ClipData.newUri(
                    contentResolver,
                    "TGSoft invoice PDF",
                    uri,
                )
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                setPackage(packageName)
            }
            startActivity(intent)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("invoice_share_failed", error.message, null)
        } catch (error: IllegalArgumentException) {
            result.error("invoice_share_failed", error.message, null)
        }
    }

    private fun saveInvoicePdf(
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        val bytes = call.argument<ByteArray>("bytes")
        val fileName = call.argument<String>("fileName")
        if (bytes == null || fileName.isNullOrBlank()) {
            result.error(
                "invalid_invoice_pdf",
                "Invoice PDF data and a file name are required.",
                null,
            )
            return
        }
        if (pendingSaveResult != null) {
            result.error(
                "invoice_download_in_progress",
                "Another invoice download is already in progress.",
                null,
            )
            return
        }

        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/pdf"
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        pendingSaveResult = result
        pendingPdfBytes = bytes
        try {
            startActivityForResult(intent, savePdfRequestCode)
        } catch (error: ActivityNotFoundException) {
            pendingSaveResult = null
            pendingPdfBytes = null
            result.error("invoice_download_failed", error.message, null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == savePdfRequestCode) {
            val result = pendingSaveResult
            val bytes = pendingPdfBytes
            pendingSaveResult = null
            pendingPdfBytes = null
            if (result == null) {
                super.onActivityResult(requestCode, resultCode, data)
                return
            }
            if (resultCode != RESULT_OK || data?.data == null) {
                result.success(false)
                return
            }
            try {
                val output = contentResolver.openOutputStream(data.data!!)
                    ?: throw IllegalStateException("Unable to open the selected location.")
                output.use { stream ->
                    stream.write(bytes ?: throw IllegalStateException("PDF data expired."))
                }
                result.success(true)
            } catch (error: Exception) {
                result.error("invoice_download_failed", error.message, null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        return try {
            packageManager.getApplicationInfo(packageName, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }
}
