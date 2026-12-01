package net.sitekings.blockthejunk.data

import java.io.File
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Small keyed byte storage. The app uses encrypted files; tests use memory. */
interface KeyValueStore {
    fun get(key: String): ByteArray?
    fun put(key: String, value: ByteArray?)
}

class MemoryStore : KeyValueStore {
    private val values = HashMap<String, ByteArray>()

    @Synchronized
    override fun get(key: String) = values[key]

    @Synchronized
    override fun put(key: String, value: ByteArray?) {
        if (value == null) values.remove(key) else values[key] = value
    }
}

/** Seals bytes so a copy of the file is unreadable without the key. */
interface Box {
    fun seal(plain: ByteArray): ByteArray

    /** Null when the data is damaged or the key is gone. */
    fun open(sealed: ByteArray): ByteArray?
}

/** AES-256-GCM. Layout: version byte, 12-byte IV, ciphertext and tag. The key comes from the Android Keystore in the app. */
class AesGcmBox(private val key: () -> SecretKey) : Box {
    override fun seal(plain: ByteArray): ByteArray {
        // The Keystore insists on choosing the IV itself, so read it back from the cipher.
        val cipher = Cipher.getInstance(TRANSFORM)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val iv = cipher.iv
        check(iv.size == IV_BYTES)
        return byteArrayOf(VERSION) + iv + cipher.doFinal(plain)
    }

    override fun open(sealed: ByteArray): ByteArray? {
        if (sealed.size < 1 + IV_BYTES + TAG_BITS / 8 || sealed[0] != VERSION) return null
        return try {
            val cipher = Cipher.getInstance(TRANSFORM)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, sealed.copyOfRange(1, 1 + IV_BYTES)))
            cipher.doFinal(sealed, 1 + IV_BYTES, sealed.size - 1 - IV_BYTES)
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        const val TRANSFORM = "AES/GCM/NoPadding"
        const val VERSION: Byte = 1
        const val IV_BYTES = 12
        const val TAG_BITS = 128
    }
}

/** One file per key in [dir], written atomically. With a [box] the files are encrypted. */
class FileStore(private val dir: File, private val box: Box? = null) : KeyValueStore {
    init {
        dir.mkdirs()
    }

    private fun file(key: String) = File(dir, key.replace(Regex("[^A-Za-z0-9._-]"), "_"))

    private fun unreadable(f: File) = File(dir, f.name + ".unreadable")

    @Synchronized
    override fun get(key: String): ByteArray? {
        val f = file(key)
        if (!f.isFile) return null
        val raw = try {
            f.readBytes()
        } catch (_: Exception) {
            return null
        }
        return if (box == null) raw else box.open(raw)
    }

    @Synchronized
    override fun put(key: String, value: ByteArray?) {
        val f = file(key)
        if (value == null) {
            f.delete()
            unreadable(f).delete()
            return
        }
        // A damaged file or a temporary Keystore failure reads as "nothing saved". Keep what is there before replacing it,
        // so the user's blocks and evidence are never destroyed by the next save.
        if (box != null && f.isFile && !unreadable(f).exists() && get(key) == null) {
            check(f.renameTo(unreadable(f))) { "Could not preserve ${f.name}" }
        }
        val tmp = File(dir, f.name + ".tmp")
        java.io.FileOutputStream(tmp).use {
            it.write(if (box == null) value else box.seal(value))
            it.fd.sync()
        }
        if (!tmp.renameTo(f)) {
            f.delete()
            check(tmp.renameTo(f)) { "Could not save ${f.name}" }
        }
    }
}
