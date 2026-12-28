// 使用 Android Keystore 封装本机设备记录。别名和密文布局影响旧设备能否再次开库。
package org.neuroscale.neuroscale

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

object DeviceKey {
    private const val alias = "neuroscale.db.wrap.v1"

    @Synchronized
    fun transform(operation: String, data: ByteArray): ByteArray {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val key = store.getKey(alias, null) as? SecretKey ?: run {
            // 解封失败时拒绝生成替代密钥，保留原记录供排查。
            require(operation == "seal" && !store.containsAlias(alias))
            val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            gen.init(KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build())
            gen.generateKey()
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (operation == "seal") {
            cipher.init(Cipher.ENCRYPT_MODE, key)
            require(cipher.iv.size == 12)
            return cipher.iv + cipher.doFinal(data)
        }
        require(operation == "open" && data.size >= 28)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, data, 0, 12))
        return cipher.doFinal(data, 12, data.size - 12)
    }
}
