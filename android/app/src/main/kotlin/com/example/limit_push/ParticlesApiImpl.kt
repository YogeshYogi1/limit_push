package com.example.limit_push

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.sqrt

/** Kotlin version of src/particles.c. Must stay in step with it. */
class ParticlesApiImpl : ParticlesHostApi {
    override fun step(
        transforms: ByteArray,
        velocities: ByteArray,
        count: Long,
        dt: Double,
        width: Double,
        height: Double,
        ax: Double,
        ay: Double,
        attraction: Double,
    ): ByteArray {
        val result = transforms + velocities
        val t = floats(result, 0, transforms.size)
        val v = floats(result, transforms.size, velocities.size)
        val n = min(count.toInt(), min(t.capacity() / 4, v.capacity() / 2))
        val step = dt.toFloat()
        val w = width.toFloat()
        val h = height.toFloat()
        val targetX = ax.toFloat()
        val targetY = ay.toFloat()
        val impulse = attraction.toFloat() * step

        for (i in 0 until n) {
            var x = t.get(i * 4 + 2)
            var y = t.get(i * 4 + 3)
            var vx = v.get(i * 2)
            var vy = v.get(i * 2 + 1)

            val dx = targetX - x
            val dy = targetY - y
            val pull = impulse / (sqrt(dx * dx + dy * dy) + 1f)
            vx += dx * pull
            vy += dy * pull

            x += vx * step
            y += vy * step
            if (x < 0f) { vx = abs(vx); x = 0f } else if (x > w) { vx = -abs(vx); x = w }
            if (y < 0f) { vy = abs(vy); y = 0f } else if (y > h) { vy = -abs(vy); y = h }

            t.put(i * 4 + 2, x)
            t.put(i * 4 + 3, y)
            v.put(i * 2, vx)
            v.put(i * 2 + 1, vy)
        }
        return result
    }

    private fun floats(bytes: ByteArray, offset: Int, length: Int) =
        ByteBuffer.wrap(bytes, offset, length).slice().order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
}
