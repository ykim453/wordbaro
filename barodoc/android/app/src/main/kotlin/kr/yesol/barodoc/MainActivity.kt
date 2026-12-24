package kr.yesol.barodoc

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.min
import kotlin.math.sqrt

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private val worker = Executors.newSingleThreadExecutor()
    private var picker: MethodChannel.Result? = null
    private var ready = false
    private val extensions = mapOf(
        "pdf" to "application/pdf", "hwp" to "application/x-hwp", "hwpx" to "application/hwp+zip",
        "doc" to "application/msword", "xls" to "application/vnd.ms-excel",
        "ppt" to "application/vnd.ms-powerpoint",
        "pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    )
    private val library get() = File(filesDir, "library").apply { mkdirs() }
    private fun localFile(path: String): File {
        val file = File(path).canonicalFile
        require(file.path.startsWith(library.canonicalPath + File.separator) && file.isFile)
        return file
    }
    private fun async(result: MethodChannel.Result?, action: () -> Any?) {
        worker.execute {
            try {
                val value = action()
                runOnUiThread {
                    if (result != null) result.success(value) else channel.invokeMethod("incoming",value)
                }
            } catch (e: Exception) {
                val message = when (e) {
                    is TooLarge -> "100MB 이하의 문서를 선택해 주세요."
                    is Unsupported -> "PDF, 한글, Word, Excel, PowerPoint 문서를 선택해 주세요."
                    is SecurityException -> "파일 읽기 권한이 없어요. 파일을 저장한 후 워드바로에서 열어 주세요."
                    else -> "문서를 열 수 없어요. 잠금 또는 파일 상태를 확인해 주세요."
                }
                runOnUiThread {
                    if (result != null) result.error("read",message,null)
                    else channel.invokeMethod("failed",message)
                }
            }
        }
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger,"kr.yesol.barodoc/files")
        channel.setMethodCallHandler { call, result ->
            when(call.method) {
                "start" -> {
                    val dir = library.absolutePath
                    val incoming = !ready && receive(intent)
                    ready = true
                    result.success(mapOf("directory" to dir, "opening" to incoming))
                }
                "pick" -> {
                    if (picker != null) { result.success(null); return@setMethodCallHandler }
                    picker = result
                    // Providers often report .hwp/.hwpx as generic binary data.
                    val open = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    try { startActivityForResult(open, 82) } catch (_: Exception) {
                        picker = null
                        result.error("pick","파일 앱을 찾을 수 없어요.",null)
                    }
                }
                "pdf" -> async(result) {
                    val file = localFile(call.argument<String>("path")!!)
                    val page = call.argument<Int>("page")
                    val width = call.argument<Int>("width") ?: 1400
                    pdf(file,page,width)
                }
                "share" -> try {
                    val file = localFile(call.argument<String>("path")!!)
                    val uri = FileProvider.getUriForFile(this,"$packageName.files",file)
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = extensions[file.extension.lowercase()] ?: "application/octet-stream"
                        putExtra(Intent.EXTRA_STREAM,uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(send,"문서 공유"))
                    result.success(null)
                } catch (_: Exception) { result.error("share","공유할 수 없어요.",null) }
                else -> result.notImplemented()
            }
        }
    }
    override fun onNewIntent(newIntent: Intent) {
        super.onNewIntent(newIntent)
        setIntent(newIntent)
        if (ready) receive(newIntent)
    }
    @Suppress("DEPRECATION")
    private fun receive(source: Intent?): Boolean {
        if (source == null || source.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        if (source.action != Intent.ACTION_VIEW && source.action != Intent.ACTION_SEND) return false
        val uri = runCatching {
            val stream = if (source.action == Intent.ACTION_SEND)
                source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) else null
            stream ?: source.data ?: source.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
        }.getOrNull()
        val declared = source.type
        setIntent(Intent(Intent.ACTION_MAIN))
        async(null) { copyIn(uri ?: throw Unsupported(), declared) }
        return true
    }
    @Deprecated("Activity result callback used by FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 82) { super.onActivityResult(requestCode,resultCode,data); return }
        val result = picker
        picker = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) result?.success(null)
        else async(result) { copyIn(uri, data?.type) }
    }
    private class TooLarge : Exception()
    private class Unsupported : Exception()
    private fun inferExtension(type: String?): String? {
        val mime = type.orEmpty().substringBefore(';').trim().lowercase()
        return extensions.entries.find { it.value == mime }?.key ?: when {
            mime == "application/x-pdf" -> "pdf"
            mime == "application/mspowerpoint" -> "ppt"
            "hwpx" in mime -> "hwpx"
            "hwp" in mime -> "hwp"
            else -> MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)?.takeIf { it in extensions }
        }
    }
    private fun copyIn(uri: Uri, declared: String?): Map<String,String> {
        require(uri.scheme == "content" && uri.authority != "$packageName.files")
        var name = runCatching {
            contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull() ?: uri.lastPathSegment?.substringAfterLast('/') ?: "문서"
        name = name.trim().ifBlank { "문서" }
        if (name.substringAfterLast('.', "").lowercase() !in extensions) {
            val ext = inferExtension(runCatching { contentResolver.getType(uri) }.getOrNull())
                ?: inferExtension(declared)
                ?: uri.lastPathSegment?.substringAfterLast('.', "")?.lowercase()?.takeIf { it in extensions }
                ?: throw Unsupported()
            name += ".$ext"
        }
        val file = File.createTempFile("import-", ".tmp", cacheDir)
        try {
            val stream = contentResolver.openInputStream(uri) ?: error("No data")
            stream.use { input ->
                file.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    var size = 0L
                    while(true) {
                        val count = input.read(buffer)
                        if (count <= 0) break
                        size += count
                        if (size > 100L * 1024 * 1024) throw TooLarge()
                        output.write(buffer,0,count)
                    }
                    require(size > 0)
                }
            }
            return mapOf("path" to file.absolutePath, "name" to name)
        } catch (e: Exception) { file.delete(); throw e }
    }
    private fun pdf(file: File, index: Int?, requested: Int): Any {
        val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = try { PdfRenderer(fd) } catch (e: Exception) { fd.close(); throw e }
        renderer.use {
            if (index == null) return it.pageCount
            it.openPage(index).use { page ->
                val w = page.width.toDouble()
                val h = page.height.toDouble()
                require(w > 0 && h > 0)
                val scale = min(requested.coerceIn(300,2400)/w, min(4096/h,sqrt(5500000/(w*h))))
                val bitmap = Bitmap.createBitmap((w*scale).toInt().coerceAtLeast(1),
                    (h*scale).toInt().coerceAtLeast(1),Bitmap.Config.ARGB_8888)
                try {
                    bitmap.eraseColor(Color.WHITE)
                    page.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    return ByteArrayOutputStream().use { out ->
                        bitmap.compress(Bitmap.CompressFormat.JPEG,94,out)
                        out.toByteArray()
                    }
                } finally { bitmap.recycle() }
            }
        }
    }
    override fun onDestroy() { worker.shutdown(); super.onDestroy() }
}
