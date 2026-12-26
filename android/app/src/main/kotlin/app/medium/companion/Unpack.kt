package app.medium.companion

import java.io.IOException
import java.util.zip.ZipInputStream

/** Steam packs the pieces of a game in one of three ways; Android itself only knows the oldest (zip). */
object Unpack {
    fun chunk(d: ByteArray, size: Int): ByteArray = when {
        d.size > 4 && d[0] == 'V'.code.toByte() && d[1] == 'S'.code.toByte() && d[2] == 'Z'.code.toByte() && d[3] == 'a'.code.toByte() -> Zstd(d, 8, d.size - 15).all(size)
        d.size > 3 && d[0] == 'V'.code.toByte() && d[1] == 'Z'.code.toByte() && d[2] == 'a'.code.toByte() -> Lzma(d, 7, d.size - 10).all(size)
        else -> zip(d)
    }
    fun zip(d: ByteArray): ByteArray = ZipInputStream(d.inputStream()).use { z -> z.nextEntry ?: throw IOException("no zip"); z.readBytes() }
}

/** LZMA as in Igor Pavlov's public specification: five bytes of settings, then the packed bytes. */
class Lzma(private val d: ByteArray, from: Int, private val end: Int) {
    private val lc: Int; private val lp: Int; private val pb: Int; private var at = from + 5
    private var range = -1; private var code = 0
    init {
        var p = d[from].toInt() and 0xFF; if (p >= 225) throw IOException("lzma"); lc = p % 9; p /= 9; lp = p % 5; pb = p / 5
        if (d[at] != 0.toByte()) throw IOException("lzma"); at++; repeat(4) { code = (code shl 8) or next() }
    }
    private fun next(): Int { if (at >= end) throw IOException("lzma ends early"); return d[at++].toInt() and 0xFF }
    private fun probs(n: Int) = ShortArray(n) { 1024 }
    private fun bit(p: ShortArray, i: Int): Int {
        val v = p[i].toInt(); val bound = (range ushr 11) * v; val r: Int
        if (code + Int.MIN_VALUE < bound + Int.MIN_VALUE) { range = bound; p[i] = (v + ((2048 - v) shr 5)).toShort(); r = 0 } else { range -= bound; code -= bound; p[i] = (v - (v shr 5)).toShort(); r = 1 }
        if (range ushr 24 == 0) { range = range shl 8; code = (code shl 8) or next() }
        return r
    }
    private fun direct(n: Int): Int { var r = 0; repeat(n) { range = range ushr 1; code -= range; val t = 0 - (code ushr 31); code += range and t; if (range ushr 24 == 0) { range = range shl 8; code = (code shl 8) or next() }; r = (r shl 1) + t + 1 }; return r }
    private fun tree(p: ShortArray, o: Int, bits: Int): Int { var m = 1; repeat(bits) { m = (m shl 1) + bit(p, o + m) }; return m - (1 shl bits) }
    private fun back(p: ShortArray, o: Int, bits: Int): Int { var m = 1; var s = 0; for (i in 0 until bits) { val b = bit(p, o + m); m = (m shl 1) + b; s = s or (b shl i) }; return s }
    private inner class Len { val c = probs(2); val low = probs(16 shl 3); val mid = probs(16 shl 3); val high = probs(256)
        fun read(ps: Int) = if (bit(c, 0) == 0) tree(low, ps shl 3, 3) else if (bit(c, 1) == 0) 8 + tree(mid, ps shl 3, 3) else 16 + tree(high, 0, 8) }

    fun all(size: Int): ByteArray {
        val out = ByteArray(size); var pos = 0; val lit = probs(0x300 shl (lc + lp)); val slot = probs(4 shl 6); val align = probs(16); val far = probs(1 + 128 - 14 + 64)
        val match = probs(12 shl 4); val rep = probs(12); val g0 = probs(12); val g1 = probs(12); val g2 = probs(12); val long0 = probs(12 shl 4); val len = Len(); val again = Len()
        var r0 = 0; var r1 = 0; var r2 = 0; var r3 = 0; var s = 0
        while (pos < size) {
            val ps = pos and ((1 shl pb) - 1)
            if (bit(match, (s shl 4) + ps) == 0) {
                val before = if (pos > 0) out[pos - 1].toInt() and 0xFF else 0
                val o = 0x300 * (((pos and ((1 shl lp) - 1)) shl lc) + (before ushr (8 - lc))); var m = 1
                if (s >= 7) { if (r0 >= pos) throw IOException("lzma"); var b = out[pos - r0 - 1].toInt() and 0xFF
                    do { val mb = (b ushr 7) and 1; b = b shl 1; val x = bit(lit, o + ((1 + mb) shl 8) + m); m = (m shl 1) or x; if (mb != x) break } while (m < 0x100) }
                while (m < 0x100) m = (m shl 1) or bit(lit, o + m)
                out[pos++] = m.toByte(); s = if (s < 4) 0 else if (s < 10) s - 3 else s - 6; continue
            }
            var n: Int
            if (bit(rep, s) != 0) {
                if (pos == 0) throw IOException("lzma")
                if (bit(g0, s) == 0) { if (bit(long0, (s shl 4) + ps) == 0) { if (r0 >= pos) throw IOException("lzma"); s = if (s < 7) 9 else 11; out[pos] = out[pos - r0 - 1]; pos++; continue } }
                else { val t: Int; if (bit(g1, s) == 0) t = r1 else { if (bit(g2, s) == 0) t = r2 else { t = r3; r3 = r2 }; r2 = r1 }; r1 = r0; r0 = t }
                n = again.read(ps); s = if (s < 7) 8 else 11
            } else {
                r3 = r2; r2 = r1; r1 = r0; n = len.read(ps); s = if (s < 7) 7 else 10
                val q = tree(slot, minOf(n, 3) shl 6, 6)
                r0 = if (q < 4) q else { val b = (q shr 1) - 1; val base = (2 or (q and 1)) shl b; if (q < 14) base + back(far, base - q, b) else base + (direct(b - 4) shl 4) + back(align, 0, 4) }
                if (r0 == -1) break   // the mark at the end
            }
            n += 2; if (r0 < 0 || r0 >= pos) throw IOException("lzma"); n = minOf(n, size - pos); var f = pos - r0 - 1; repeat(n) { out[pos++] = out[f++] }
        }
        if (pos != size) throw IOException("lzma ends early"); return out
    }
}

/** Zstandard (RFC 8878), without dictionaries: Steam uses none. */
class Zstd(private val d: ByteArray, from: Int, private val end: Int) {
    private var at = from
    private fun u8() = if (at < end) d[at++].toInt() and 0xFF else throw IOException("zstd ends early")
    private fun num(n: Int): Long { var r = 0L; for (i in 0 until n) r = r or (u8().toLong() shl (8 * i)); return r }

    /** Bits read from the back to the front, as FSE and Huffman streams are. */
    private inner class Back(private val lo: Int, hi: Int) {
        var left: Int; init { val last = d[hi - 1].toInt() and 0xFF; if (hi <= lo || last == 0) throw IOException("zstd"); left = (hi - lo - 1) * 8 + (31 - Integer.numberOfLeadingZeros(last)) }
        /** Past the start zeros follow. */
        fun peek(n: Int, from: Int = left): Int { if (n == 0) return 0; val a = from - n; var v = 0L; val first = maxOf(a, 0) shr 3; val b = (from + 7) shr 3; for (i in minOf(b, first + 8) - 1 downTo first) v = (v shl 8) or (d[lo + i].toLong() and 0xFF)
            return if (a >= 0) ((v ushr (a and 7)) and ((1L shl n) - 1)).toInt() else if (from <= 0) 0 else ((v and ((1L shl from) - 1)) shl -a).toInt() }
        fun bits(n: Int): Int { val v = peek(n); left -= n; return v }
    }
    private class Fse(val log: Int, val sym: ByteArray, val bits: ByteArray, val base: IntArray)
    private fun table(log: Int, norm: IntArray): Fse {
        val size = 1 shl log; val sym = ByteArray(size); val bits = ByteArray(size); val base = IntArray(size); var high = size - 1; val next = IntArray(norm.size)
        for (s in norm.indices) if (norm[s] == -1) { sym[high--] = s.toByte(); next[s] = 1 } else next[s] = norm[s]
        val step = (size shr 1) + (size shr 3) + 3; var p = 0
        for (s in norm.indices) repeat(maxOf(norm[s], 0)) { sym[p] = s.toByte(); do p = (p + step) and (size - 1) while (p > high) }
        if (p != 0) throw IOException("zstd table")
        for (i in 0 until size) { val n = next[sym[i].toInt()]++; val b = log - (31 - Integer.numberOfLeadingZeros(n)); bits[i] = b.toByte(); base[i] = (n shl b) - size }
        return Fse(log, sym, bits, base)
    }
    private fun readTable(max: Int, symbols: Int): Fse {
        var bit = at * 8L
        fun peek(n: Int): Int { var v = 0L; val b = (bit shr 3).toInt(); for (i in 0..3) if (b + i < end) v = v or ((d[b + i].toLong() and 0xFF) shl (8 * i)); return ((v ushr (bit and 7).toInt()) and ((1L shl n) - 1)).toInt() }
        val log = peek(4) + 5; bit += 4; if (log > max) throw IOException("zstd table")
        val norm = IntArray(symbols); var s = 0; var left = 1 shl log
        while (left > 0) {
            if (s >= symbols) throw IOException("zstd table")
            val n = 32 - Integer.numberOfLeadingZeros(left + 1); var v = peek(n); val low = (1 shl (n - 1)) - 1; val spare = (1 shl n) - 1 - (left + 1)
            if (v and low < spare) { v = v and low; bit += n - 1 } else { if (v > low) v -= spare; bit += n }
            val c = v - 1; norm[s++] = c; left -= if (c < 0) 1 else c
            if (c == 0) while (true) { val r = peek(2); bit += 2; s += r; if (r != 3) break }
        }
        at = ((bit + 7) shr 3).toInt(); if (at > end || left != 0) throw IOException("zstd table"); return table(log, norm)
    }
    private fun one(s: Int) = Fse(0, byteArrayOf(s.toByte()), byteArrayOf(0), intArrayOf(0))

    private class Huff(val log: Int, val sym: ByteArray, val bits: ByteArray)
    private fun huff(): Huff {
        val h = u8(); val w = IntArray(256); var n = 0
        if (h >= 128) { n = h - 127; for (i in 0 until n step 2) { val b = u8(); w[i] = b shr 4; if (i + 1 < n) w[i + 1] = b and 15 } }
        else {
            val stop = at + h; if (stop > end) throw IOException("zstd"); val t = readTable(6, 13); val b = Back(at, stop); var a = b.bits(t.log); var c = b.bits(t.log)
            while (true) {
                if (n > 253) throw IOException("zstd"); w[n++] = t.sym[a].toInt(); if (b.left < t.bits[a]) { w[n++] = t.sym[c].toInt(); break }; a = t.base[a] + b.bits(t.bits[a].toInt())
                w[n++] = t.sym[c].toInt(); if (b.left < t.bits[c]) { w[n++] = t.sym[a].toInt(); break }; c = t.base[c] + b.bits(t.bits[c].toInt())
            }
            at = stop
        }
        var sum = 0; for (i in 0 until n) if (w[i] > 0) sum += 1 shl (w[i] - 1); if (sum == 0) throw IOException("zstd")
        val log = 32 - Integer.numberOfLeadingZeros(sum); val rest = (1 shl log) - sum; if (log > 11 || rest and (rest - 1) != 0) throw IOException("zstd"); w[n++] = 32 - Integer.numberOfLeadingZeros(rest)
        val sym = ByteArray(1 shl log); val bits = ByteArray(1 shl log); var p = 0
        for (r in 1..log) for (s in 0 until n) if (w[s] == r) { val many = 1 shl (r - 1); java.util.Arrays.fill(sym, p, p + many, s.toByte()); java.util.Arrays.fill(bits, p, p + many, (log + 1 - r).toByte()); p += many }
        return Huff(log, sym, bits)
    }
    private fun stream(t: Huff, lo: Int, hi: Int, out: ByteArray, from: Int, n: Int) { val b = Back(lo, hi); for (i in from until from + n) { val x = b.peek(t.log); out[i] = t.sym[x]; b.left -= t.bits[x] }; if (b.left != 0) throw IOException("zstd stream") }

    private var tree: Huff? = null; private var ll: Fse? = null; private var of: Fse? = null; private var ml: Fse? = null; private val rep = intArrayOf(1, 4, 8)

    fun all(size: Int): ByteArray {
        val out = ByteArray(size); var pos = 0
        while (at < end) {
            val magic = num(4).toInt()
            if (magic and -16 == 0x184D2A50) { val n = num(4).toInt(); at += n; continue }
            if (magic != 0xFD2FB528.toInt()) throw IOException("no zstd")
            val f = u8(); val single = f and 32 != 0; if (!single) u8(); if (num(intArrayOf(0, 1, 2, 4)[f and 3]) != 0L) throw IOException("zstd dictionary")
            num(when (f shr 6) { 0 -> if (single) 1 else 0; 1 -> 2; 2 -> 4; else -> 8 })
            tree = null; ll = null; of = null; ml = null; rep[0] = 1; rep[1] = 4; rep[2] = 8; val start = pos
            while (true) {
                val h = num(3).toInt(); val n = h shr 3
                when ((h shr 1) and 3) {
                    0 -> { if (at + n > end || pos + n > size) throw IOException("zstd"); d.copyInto(out, pos, at, at + n); at += n; pos += n }
                    1 -> { if (pos + n > size) throw IOException("zstd"); java.util.Arrays.fill(out, pos, pos + n, u8().toByte()); pos += n }
                    2 -> pos = block(out, pos, at + n, start)
                    else -> throw IOException("zstd")
                }
                if (h and 1 != 0) break
            }
            if (f and 4 != 0) at += 4
        }
        if (pos != size) throw IOException("zstd size"); return out
    }
    private fun block(out: ByteArray, begin: Int, stop: Int, start: Int): Int {
        if (stop > end) throw IOException("zstd"); val h = u8(); val kind = h and 3; val fmt = (h shr 2) and 3; val lits: ByteArray
        if (kind < 2) {
            val n = when (fmt) { 1 -> (h shr 4) or (u8() shl 4); 3 -> (h shr 4) or (u8() shl 4) or (u8() shl 12); else -> h shr 3 }; if (n > MAX) throw IOException("zstd")
            lits = if (kind == 0) { if (at + n > stop) throw IOException("zstd"); d.copyOfRange(at, at + n).also { at += n } } else ByteArray(n).also { it.fill(u8().toByte()) }
        } else {
            val bits = intArrayOf(10, 10, 14, 18)[fmt]; val v = (h shr 4).toLong() or (num(if (fmt < 2) 2 else fmt + 1) shl 4); val n = (v and ((1L shl bits) - 1)).toInt(); val packed = ((v shr bits) and ((1L shl bits) - 1)).toInt()
            val till = at + packed; if (till > stop || n > MAX) throw IOException("zstd"); if (kind == 2) tree = huff(); val t = tree ?: throw IOException("zstd"); lits = ByteArray(n)
            if (fmt == 0) stream(t, at, till, lits, 0, n)
            else { val a = num(2).toInt(); val b = num(2).toInt(); val c = num(2).toInt(); val q = (n + 3) / 4; var p = at; for (i in 0..3) { val e = if (i == 3) till else p + intArrayOf(a, b, c)[i]; if (e > till) throw IOException("zstd"); stream(t, p, e, lits, i * q, if (i == 3) n - 3 * q else q); p = e } }
            at = till
        }
        var count = u8(); if (count == 255) count = num(2).toInt() + 0x7F00 else if (count > 127) count = ((count - 128) shl 8) + u8()
        var pos = begin; var l = 0
        fun copy(n: Int) { if (l + n > lits.size || pos + n > out.size) throw IOException("zstd"); lits.copyInto(out, pos, l, l + n); l += n; pos += n }
        if (count > 0) {
            val m = u8()
            fun pick(k: Int, old: Fse?, max: Int, n: Int, std: Fse) = when (k) { 0 -> std; 1 -> one(u8()); 2 -> readTable(max, n); else -> old ?: throw IOException("zstd") }
            val tl = pick(m shr 6, ll, 9, 36, LL); val to = pick((m shr 4) and 3, of, 8, 32, OF); val tm = pick((m shr 2) and 3, ml, 9, 53, ML); ll = tl; of = to; ml = tm
            val b = Back(at, stop); var sl = b.bits(tl.log); var so = b.bits(to.log); var sm = b.bits(tm.log)
            for (i in 0 until count) {
                val o = to.sym[so].toInt(); if (o > 30) throw IOException("zstd"); val v = (1 shl o) + b.bits(o); val mc = tm.sym[sm].toInt(); val n = MB[mc] + b.bits(MX[mc]); val lc = tl.sym[sl].toInt(); val ln = LB[lc] + b.bits(LX[lc])
                val far: Int
                if (v > 3) { far = v - 3; rep[2] = rep[1]; rep[1] = rep[0]; rep[0] = far }
                else { val x = v - (if (ln == 0) 0 else 1); far = if (x == 3) rep[0] - 1 else rep[x]; if (x > 1) rep[2] = rep[1]; if (x > 0) rep[1] = rep[0]; rep[0] = far }
                copy(ln); if (far <= 0 || far > pos - start || pos + n > out.size) throw IOException("zstd"); var f = pos - far; if (far >= n) { out.copyInto(out, pos, f, f + n); pos += n } else repeat(n) { out[pos++] = out[f++] }
                if (i < count - 1) { sl = tl.base[sl] + b.bits(tl.bits[sl].toInt()); sm = tm.base[sm] + b.bits(tm.bits[sm].toInt()); so = to.base[so] + b.bits(to.bits[so].toInt()) }
            }
            if (b.left != 0) throw IOException("zstd sequences")
        }
        copy(lits.size - l); at = stop; return pos
    }
    private val LL get() = table(6, intArrayOf(4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1, -1, -1, -1, -1))
    private val OF get() = table(5, intArrayOf(1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1))
    private val ML get() = table(6, intArrayOf(1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1, -1))
    private companion object {
        const val MAX = 1 shl 17
        val LX = IntArray(36) { if (it < 16) 0 else intArrayOf(1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)[it - 16] }
        val LB = IntArray(36).also { b -> for (i in 1 until 36) b[i] = b[i - 1] + (1 shl LX[i - 1]) }
        val MX = IntArray(53) { if (it < 32) 0 else intArrayOf(1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)[it - 32] }
        val MB = IntArray(53).also { b -> b[0] = 3; for (i in 1 until 53) b[i] = b[i - 1] + (1 shl MX[i - 1]) }
    }
}
