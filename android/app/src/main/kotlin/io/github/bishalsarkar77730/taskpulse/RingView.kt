package io.github.bishalsarkar77730.taskpulse

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.util.AttributeSet
import android.view.View

class RingView(context: Context, attributes: AttributeSet?) : View(context, attributes) {
    var share = 0f
        set(value) {
            field = value.coerceIn(0f, 1f)
            invalidate()
        }

    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeWidth = 10 * resources.displayMetrics.density
    }

    override fun onDraw(canvas: Canvas) {
        val inset = line.strokeWidth / 2
        val right = width - inset
        val bottom = height - inset
        line.color = context.getColor(R.color.widget_line)
        canvas.drawArc(inset, inset, right, bottom, 0f, 360f, false, line)
        if (share == 0f) return
        line.color = context.getColor(R.color.widget_accent)
        canvas.drawArc(inset, inset, right, bottom, -90f, 360 * share, false, line)
    }
}
