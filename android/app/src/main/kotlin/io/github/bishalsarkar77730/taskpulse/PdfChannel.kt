package io.github.bishalsarkar77730.taskpulse

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

const val RULE_GAP = 300f
const val RULE_MARGIN = 600f
const val GRID_GAP = 250f
const val DOT_GAP = 250f
const val RULE_COLOR = 0xFFD9D6D0.toInt()
const val RULE_WIDTH = 4f
const val DOT_RADIUS = 7f
const val EXPORT_DPI = 200f
const val MAX_RENDER = 4096

class PdfLocked : Exception()

fun ruleLines(length: Float, gap: Float): List<Float> {
    val lines = mutableListOf<Float>()
    var at = gap
    while (at < length) {
        lines.add(at)
        at += gap
    }
    return lines
}

fun exportWidth(points: Float): Int = min(MAX_RENDER, max(1, (points / 72f * EXPORT_DPI).roundToInt()))

class PdfChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "taskpulse/pdf")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var openPath: String? = null
    private var openFile: ParcelFileDescriptor? = null
    private var renderer: PdfRenderer? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
            if (call.method !in setOf("pages", "render", "export")) return@setMethodCallHandler result.notImplemented()
            worker.execute {
                try {
                    val value = run(call.method, args)
                    main.post { result.success(value) }
                } catch (_: PdfLocked) {
                    main.post { result.error("locked", null, null) }
                } catch (_: SecurityException) {
                    main.post { result.error("locked", null, null) }
                } catch (_: OutOfMemoryError) {
                    main.post { result.error("memory", null, null) }
                } catch (e: Exception) {
                    main.post { result.error("broken", e.javaClass.simpleName, null) }
                }
            }
        }
    }

    private fun run(method: String, args: Map<*, *>): Any? = when (method) {
        "pages" -> pageSizes(args["path"] as String)
        "render" -> render(args["path"] as String, (args["page"] as Number).toInt(), (args["width"] as Number).toInt())
        else -> export(args["out"] as String, args["pages"] as List<*>)
    }

    private fun rendererFor(path: String): PdfRenderer {
        if (path == openPath) renderer?.let { return it }
        closeRenderer()
        val file = ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY)
        val opened = try {
            PdfRenderer(file)
        } catch (_: SecurityException) {
            file.close()
            throw PdfLocked()
        } catch (e: Exception) {
            file.close()
            throw e
        }
        openPath = path
        openFile = file
        renderer = opened
        return opened
    }

    private fun closeRenderer() {
        try {
            renderer?.close()
        } catch (_: Exception) {
        }
        try {
            openFile?.close()
        } catch (_: Exception) {
        }
        renderer = null
        openFile = null
        openPath = null
    }

    private fun pageSizes(path: String): List<List<Int>> {
        val pdf = rendererFor(path)
        return (0 until pdf.pageCount).map { i -> pdf.openPage(i).use { listOf(it.width, it.height) } }
    }

    private fun pageBitmap(path: String, index: Int, width: Int): Bitmap? {
        val pdf = rendererFor(path)
        if (index < 0 || index >= pdf.pageCount) return null
        return pdf.openPage(index).use { page ->
            val w = min(MAX_RENDER, max(1, width))
            val h = min(MAX_RENDER, max(1, (w.toLong() * page.height / max(1, page.width)).toInt()))
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            bitmap
        }
    }

    private fun render(path: String, index: Int, width: Int): ByteArray? {
        val bitmap = pageBitmap(path, index, width) ?: return null
        return try {
            ByteArrayOutputStream().use { out ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                out.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun number(value: Any?, fallback: Float = 0f): Float = (value as? Number)?.toFloat() ?: fallback

    private fun export(out: String, pages: List<*>): Boolean {
        val doc = PdfDocument()
        try {
            pages.forEachIndexed { i, item ->
                val page = item as? Map<*, *> ?: return@forEachIndexed
                val w = number(page["w"], 5953f)
                val h = number(page["h"], 8419f)
                val info = PdfDocument.PageInfo.Builder(max(1, (w / 10f).roundToInt()), max(1, (h / 10f).roundToInt()), i + 1).create()
                val sheet = doc.startPage(info)
                val canvas = sheet.canvas
                canvas.drawColor(Color.WHITE)
                canvas.scale(info.pageWidth / w, info.pageHeight / h)
                drawPdfBackground(canvas, page["pdf"] as? Map<*, *>, w, h)
                drawRules(canvas, page["background"] as? String ?: "blank", w, h)
                drawStrokes(canvas, page["strokes"] as? List<*> ?: emptyList<Any>())
                doc.finishPage(sheet)
            }
            val target = File(out)
            val part = File("$out.part")
            FileOutputStream(part).use { doc.writeTo(it) }
            if (!part.renameTo(target)) throw IllegalStateException("rename")
        } finally {
            doc.close()
        }
        return true
    }

    private fun drawPdfBackground(canvas: Canvas, pdf: Map<*, *>?, w: Float, h: Float) {
        val path = pdf?.get("path") as? String ?: return
        if (!File(path).exists()) return
        val bitmap = pageBitmap(path, (pdf["page"] as? Number)?.toInt() ?: 0, exportWidth(w / 10f)) ?: return
        try {
            canvas.drawBitmap(bitmap, null, RectF(0f, 0f, w, h), Paint(Paint.FILTER_BITMAP_FLAG))
        } finally {
            bitmap.recycle()
        }
    }

    private fun drawRules(canvas: Canvas, background: String, w: Float, h: Float) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = RULE_COLOR
            strokeWidth = RULE_WIDTH
        }
        when (background) {
            "lines" -> {
                for (y in ruleLines(h, RULE_GAP)) canvas.drawLine(0f, y, w, y, paint)
                canvas.drawLine(RULE_MARGIN, 0f, RULE_MARGIN, h, paint)
            }
            "grid" -> {
                for (y in ruleLines(h, GRID_GAP)) canvas.drawLine(0f, y, w, y, paint)
                for (x in ruleLines(w, GRID_GAP)) canvas.drawLine(x, 0f, x, h, paint)
            }
            "dots" -> {
                paint.style = Paint.Style.FILL
                for (y in ruleLines(h, DOT_GAP)) for (x in ruleLines(w, DOT_GAP)) canvas.drawCircle(x, y, DOT_RADIUS, paint)
            }
        }
    }

    private fun drawStrokes(canvas: Canvas, strokes: List<*>) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        for (item in strokes) {
            val stroke = item as? Map<*, *> ?: continue
            val d = stroke["d"] as? FloatArray ?: continue
            if (d.size < 7) continue
            paint.color = (stroke["color"] as? Number)?.toLong()?.toInt() ?: Color.BLACK
            val single = d.size == 7 && d[0] == d[4] && d[1] == d[5]
            if (single) {
                paint.style = Paint.Style.FILL
                canvas.drawCircle(d[0], d[1], d[6] / 2f, paint)
                continue
            }
            paint.style = Paint.Style.STROKE
            if (stroke["joined"] == true) {
                val path = Path()
                path.moveTo(d[0], d[1])
                var at = 0
                while (at + 7 <= d.size) {
                    path.quadTo(d[at + 2], d[at + 3], d[at + 4], d[at + 5])
                    at += 7
                }
                paint.strokeWidth = d[6]
                canvas.drawPath(path, paint)
            } else {
                var at = 0
                while (at + 7 <= d.size) {
                    val path = Path()
                    path.moveTo(d[at], d[at + 1])
                    path.quadTo(d[at + 2], d[at + 3], d[at + 4], d[at + 5])
                    paint.strokeWidth = d[at + 6]
                    canvas.drawPath(path, paint)
                    at += 7
                }
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        worker.execute { closeRenderer() }
        worker.shutdown()
    }
}
