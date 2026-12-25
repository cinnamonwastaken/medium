package app.medium.companion

import java.io.DataInputStream
import java.io.IOException
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** How the phone and Medium talk: android/PROTOCOL.md. */
object Wire {
    const val PORT = 47630
    private val chance = SecureRandom()

    fun random(n: Int) = ByteArray(n).also(chance::nextBytes)
    fun b64(d: ByteArray): String = Base64.getEncoder().encodeToString(d)
    fun unb64(s: String): ByteArray? = runCatching { Base64.getDecoder().decode(s) }.getOrNull()

    fun mac(key: ByteArray, d: ByteArray): ByteArray = Mac.getInstance("HmacSHA256").run { init(SecretKeySpec(key, "HmacSHA256")); doFinal(d) }
    /** HKDF-SHA256, one block. */
    fun key(secret: ByteArray, salt: ByteArray, info: String) = mac(mac(salt, secret), info.toByteArray() + 1)
    fun sign(secret: ByteArray, word: String, d: ByteArray) = mac(secret, word.toByteArray() + d).copyOf(16)
    fun same(a: ByteArray, b: ByteArray) = MessageDigest.isEqual(a, b)

    private fun cipher(mode: Int, key: ByteArray, n: Long) = Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(mode, SecretKeySpec(key, "AES"), GCMParameterSpec(128, ByteBuffer.allocate(12).putInt(0).putLong(n).array()))
    }
    fun seal(d: ByteArray, key: ByteArray, n: Long): ByteArray = cipher(Cipher.ENCRYPT_MODE, key, n).doFinal(d)
    fun open(d: ByteArray, key: ByteArray, n: Long): ByteArray = cipher(Cipher.DECRYPT_MODE, key, n).doFinal(d)

    fun write(o: OutputStream, d: ByteArray) { o.write(ByteBuffer.allocate(4 + d.size).putInt(d.size).put(d).array()); o.flush() }
    fun read(i: DataInputStream, most: Int = 8 shl 20): ByteArray {
        val n = i.readInt()
        if (n !in 1..most) throw IOException("frame of $n bytes")
        return ByteArray(n).also(i::readFully)
    }
}

/** The buttons as Windows' XInput numbers them. */
object Btn {
    const val UP = 0x1; const val DOWN = 0x2; const val LEFT = 0x4; const val RIGHT = 0x8; const val START = 0x10; const val BACK = 0x20
    const val LS = 0x40; const val RS = 0x80; const val LB = 0x100; const val RB = 0x200; const val GUIDE = 0x400
    const val A = 0x1000; const val B = 0x2000; const val X = 0x4000; const val Y = 0x8000
}

data class PadState(val buttons: Int = 0, val lt: Int = 0, val rt: Int = 0, val lx: Float = 0f, val ly: Float = 0f, val rx: Float = 0f, val ry: Float = 0f) {
    fun bytes(battery: Int): ByteArray {
        fun stick(v: Float) = (v.coerceIn(-1f, 1f) * 32767).toInt().toShort()
        return ByteBuffer.allocate(14).order(ByteOrder.LITTLE_ENDIAN).putShort(buttons.toShort()).put(lt.toByte()).put(rt.toByte())
            .putShort(stick(lx)).putShort(stick(ly)).putShort(stick(rx)).putShort(stick(ry)).put(battery.toByte()).put(0).array()
    }
}
