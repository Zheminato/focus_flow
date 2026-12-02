package com.cantfocus.mobile

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * 凭据安全存储（WebDAV 密码等）。
 *
 * 方案：随机密钥放进 Android Keystore（不出安全硬件/系统密钥库），
 * 用 AES/GCM 加密后把 `iv:cipher` 的 Base64 存进 SharedPreferences。
 * 这样即便备份或 root 拿到 SharedPreferences，也解不出明文；
 * 卸载应用时 Keystore 里的密钥一并销毁，密文自然作废。
 *
 * 不使用 EncryptedSharedPreferences，是为了不额外引入 androidx.security 依赖——
 * 它做的正是同样这两步（Keystore 生成密钥 + AES-GCM 加解密）。
 */
object SecureStore {

    private const val CHANNEL = "focus_flow/secure"
    private const val PREFS = "focus_flow_secure"
    private const val KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "focus_flow_credentials"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val TAG_BITS = 128

    fun bind(engine: io.flutter.embedding.engine.FlutterEngine, context: Context) {
        val appContext = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "put" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key == null || value == null) {
                            result.success(false)
                        } else {
                            result.success(put(appContext, key, value))
                        }
                    }
                    "get" -> {
                        val key = call.argument<String>("key")
                        result.success(if (key == null) null else get(appContext, key))
                    }
                    "remove" -> {
                        val key = call.argument<String>("key")
                        if (key != null) {
                            prefs(appContext).edit().remove(key).apply()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun put(context: Context, key: String, value: String): Boolean {
        return try {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, secretKey())
            val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
            val payload = Base64.encodeToString(cipher.iv, Base64.NO_WRAP) + ":" +
                Base64.encodeToString(encrypted, Base64.NO_WRAP)
            prefs(context).edit().putString(key, payload).apply()
            true
        } catch (e: Exception) {
            false
        }
    }

    fun get(context: Context, key: String): String? {
        val payload = prefs(context).getString(key, null) ?: return null
        val parts = payload.split(":")
        if (parts.size != 2) {
            return null
        }
        return try {
            val iv = Base64.decode(parts[0], Base64.NO_WRAP)
            val data = Base64.decode(parts[1], Base64.NO_WRAP)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(TAG_BITS, iv))
            String(cipher.doFinal(data), Charsets.UTF_8)
        } catch (e: Exception) {
            // 密钥被系统作废（换机恢复、清除凭据）时解不出来：当作没有保存过
            null
        }
    }

    private fun secretKey(): SecretKey {
        val keyStore = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)?.let {
            return it.secretKey
        }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            KEYSTORE
        )
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                // 不要求用户解锁/生物识别：后台同步也要能取到密码
                .setUserAuthenticationRequired(false)
                .build()
        )
        return generator.generateKey()
    }
}
