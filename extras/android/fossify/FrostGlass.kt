package org.fossify.commons.frost

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.view.View
import android.view.ViewOutlineProvider
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import androidx.recyclerview.widget.StaggeredGridLayoutManager
import kotlin.math.max

/**
 * Frost glass for the Fossify apps (added by frost/extras/android/fossify).
 *
 * Every screen shows the wallpaper under a dimmed obsidian layer (DIM, painted
 * once on the window), screens themselves are transparent, and every row or
 * grid cell of a MyRecyclerView sits on its own glass tile: white 8% fill,
 * hairline white border, radius 18 (14 in grids), the same module language as
 * Frost's Quick Controls. Rows are clipped to the tile, so selection washes and
 * thumbnails get the rounded corners too.
 */
object FrostGlass {
    const val DIM = 0xB80B0B0E.toInt()       // obsidian 72% over the wallpaper
    const val BAR = 0xE00B0B0E.toInt()       // top bar once the list is scrolled
    const val TILE = 0x14FFFFFF              // white 8%
    const val BORDER = 0x24FFFFFF            // hairline white 14%

    /** Only screens of an app get tiles; the keyboard's own panels (no Activity) stay as they are. */
    fun inActivity(context: Context): Boolean {
        var c: Context? = context
        while (c is ContextWrapper) {
            if (c is Activity) return true
            c = c.baseContext
        }
        return false
    }

    fun attach(rv: RecyclerView) {
        if (!inActivity(rv.context)) return
        val deco = TileDecoration(rv.context.resources.displayMetrics.density)
        rv.addItemDecoration(deco)
        rv.addOnChildAttachStateChangeListener(object : RecyclerView.OnChildAttachStateChangeListener {
            override fun onChildViewAttachedToWindow(view: View) {
                val r = deco.radius(rv)
                view.outlineProvider = object : ViewOutlineProvider() {
                    override fun getOutline(v: View, outline: Outline) = outline.setRoundRect(0, 0, v.width, v.height, r)
                }
                view.clipToOutline = true
            }

            override fun onChildViewDetachedFromWindow(view: View) {}
        })
    }

    private class TileDecoration(private val d: Float) : RecyclerView.ItemDecoration() {
        private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = TILE }
        private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = max(1f, d * 0.75f); color = BORDER
        }
        private val rect = RectF()

        fun isGrid(rv: RecyclerView) = when (val lm = rv.layoutManager) {
            is GridLayoutManager -> lm.spanCount > 1
            is StaggeredGridLayoutManager -> lm.spanCount > 1
            else -> false
        }

        fun radius(rv: RecyclerView) = (if (isGrid(rv)) 14 else 18) * d

        override fun getItemOffsets(out: Rect, view: View, parent: RecyclerView, state: RecyclerView.State) {
            val v = (3 * d).toInt()
            val h = if (isGrid(parent)) v else (10 * d).toInt()
            out.set(h, v, h, v)
        }

        override fun onDraw(c: Canvas, parent: RecyclerView, state: RecyclerView.State) {
            val r = radius(parent)
            val half = stroke.strokeWidth / 2
            for (i in 0 until parent.childCount) {
                val v = parent.getChildAt(i)
                if (v.visibility != View.VISIBLE || v.width == 0 || v.height == 0) continue
                val x = v.left + v.translationX
                val y = v.top + v.translationY
                rect.set(x, y, x + v.width, y + v.height)
                fill.alpha = (Color.alpha(TILE) * v.alpha).toInt()
                stroke.alpha = (Color.alpha(BORDER) * v.alpha).toInt()
                c.drawRoundRect(rect, r, r, fill)
                rect.inset(half, half)
                c.drawRoundRect(rect, r, r, stroke)
            }
        }
    }
}
