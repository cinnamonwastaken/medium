package app.medium.companion

import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.util.Random

class UnpackTest {
    private fun samples(): List<ByteArray> {
        val r = Random(7); val words = List(400) { String(CharArray(3 + r.nextInt(8)) { 'a' + r.nextInt(26) }) }
        val text = buildString { while (length < 700_000) { append(words[(r.nextGaussian() * 60).toInt().let { Math.floorMod(it, 400) }]); append(' ') } }.toByteArray()
        val noise = ByteArray(200_000).also(r::nextBytes); val mixed = ByteArray(1 shl 20) { i -> if (i % 4096 < 1500) (i * 31 shr 4).toByte() else if (i % 7 == 0) r.nextInt(40).toByte() else 0 }
        return listOf(ByteArray(1) { 5 }, ByteArray(300_000), "abcabcabcabc-abcabcabc".toByteArray(), text, noise, mixed, text.copyOf(900) + noise.copyOf(3000) + ByteArray(5000) + text.copyOf(200_000))
    }
    private fun run(d: ByteArray, vararg c: String): ByteArray { val f = File.createTempFile("unpack", null).apply { writeBytes(d) }; try { return ProcessBuilder(*c, f.path).start().inputStream.readBytes() } finally { f.delete() } }
    private fun tool(name: String) = listOf("/opt/homebrew/bin/$name", "/usr/bin/$name").firstOrNull { File(it).canExecute() }

    @Test fun zstdLikeTheOriginal() {
        val z = tool("zstd"); assumeTrue(z != null)
        for ((n, d) in samples().withIndex()) for (level in listOf("-1", "-3", "-9", "-19", "--fast=5")) {
            val p = run(d, z!!, "-q", "-c", level); val a = "VSZa....".toByteArray() + p + ByteArray(15)
            assertArrayEquals("sample $n $level", d, Unpack.chunk(a, d.size))
        }
    }
    @Test fun lzmaLikeTheOriginal() {
        val x = tool("xz"); assumeTrue(x != null)
        for ((n, d) in samples().withIndex()) for (o in listOf("lzma1=preset=1", "lzma1=preset=6", "lzma1=preset=9e", "lzma1=lc=0,lp=2,pb=0")) {
            val p = run(d, x!!, "-q", "-c", "--format=lzma", "--$o"); val a = "VZa....".toByteArray() + p.copyOf(5) + p.copyOfRange(13, p.size) + ByteArray(10)
            assertArrayEquals("sample $n $o", d, Unpack.chunk(a, d.size))
        }
    }
    @Test fun brokenPiecesAreAnErrorNotAHang() {
        val z = tool("zstd"); assumeTrue(z != null); val d = samples()[3]; val p = run(d, z!!, "-q", "-c", "-3"); val r = Random(3)
        repeat(60) { val b = "VSZa....".toByteArray() + p.clone().also { it[4 + r.nextInt(it.size - 4)] = r.nextInt().toByte() } + ByteArray(15); runCatching { Unpack.chunk(b, d.size) }.onFailure { assertTrue("$it", it is java.io.IOException || it is IndexOutOfBoundsException) } }
    }
}
