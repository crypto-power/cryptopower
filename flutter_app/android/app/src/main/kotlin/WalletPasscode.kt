package com.dreacotdigital.cryptopower_flutter

import android.app.KeyguardManager
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.Executor
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.spec.SecretKeySpec
import javax.crypto.spec.GCMParameterSpec

// The Go wallet gets a random credential. A PIN change replaces only its
// encrypted envelope. The biometric envelope requires a fresh system prompt.
internal class WalletPasscode(
    private val activity: FragmentActivity,
    private val worker: Executor,
    namespace: String = "wallet"
) {
    private val prefs = activity.getSharedPreferences("$namespace-access-v1", 0)
    private val store by lazy { KeyStore.getInstance("AndroidKeyStore").apply { load(null) } }
    private val main = ContextCompat.getMainExecutor(activity)
    private val random = SecureRandom()
    private val pinAlias = "$namespace.pin.v1"
    private val bioAlias = "$namespace.biometric.v1"
    private var pending: MethodChannel.Result? = null
    private var prompt: BiometricPrompt? = null

    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)
    private fun decode(value: String) = Base64.decode(value, Base64.NO_WRAP)
    private fun key(alias: String) = store.getKey(alias, null) as SecretKey
    private fun available() = BiometricManager.from(activity).canAuthenticate(BIOMETRIC_STRONG) ==
        BiometricManager.BIOMETRIC_SUCCESS
    @Suppress("DEPRECATION")
    private fun biometricName(): String {
        val fingerprints = activity.getSystemService(android.hardware.fingerprint.FingerprintManager::class.java)
        return if (fingerprints?.hasEnrolledFingerprints() == true) "Fingerprint" else "Biometrics"
    }

    private fun pinKey(pin: String, salt: ByteArray): SecretKey {
        require(pin.matches(Regex("[0-9]{6}")))
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(key(pinAlias))
        mac.update(salt)
        return SecretKeySpec(mac.doFinal(pin.toByteArray()), "AES")
    }

    private fun savePin(pin: String, credential: ByteArray): String {
        val salt = ByteArray(32).also(random::nextBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, pinKey(pin, salt))
        val envelope = salt + cipher.iv + cipher.doFinal(credential)
        check(prefs.edit().putString("pin", encode(envelope))
            .putString("check", encode(MessageDigest.getInstance("SHA-256").digest(credential)))
            .remove("failures").remove("retry").commit())
        return encode(credential)
    }

    private fun verified(value: ByteArray): ByteArray {
        val expected = decode(checkNotNull(prefs.getString("check", null)))
        require(MessageDigest.isEqual(expected, MessageDigest.getInstance("SHA-256").digest(value)))
        return value
    }

    private class Denied(message: String) : Exception(message)

    private fun unlock(pin: String): String {
        val now = System.currentTimeMillis()
        val wait = prefs.getLong("retry", 0) - now
        if (wait > 0) throw Denied("Try again in ${(wait + 999) / 1000} seconds.")
        val data = decode(checkNotNull(prefs.getString("pin", null)))
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, pinKey(pin, data.copyOf(32)), GCMParameterSpec(128, data, 32, 12))
        val credential = try {
            verified(cipher.doFinal(data, 44, data.size - 44))
        } catch (_: javax.crypto.BadPaddingException) {
            val failures = (prefs.getInt("failures", 0) + 1).coerceAtMost(13)
            val delay = if (failures < 5) 0L else (15000L shl (failures - 5)).coerceAtMost(3600000L)
            check(prefs.edit().putInt("failures", failures).putLong("retry", now + delay).commit())
            throw Denied("Incorrect passcode. Try again.")
        }
        check(prefs.edit().remove("failures").remove("retry").commit())
        return encode(credential)
    }

    private fun create(pin: String): String {
        check(!prefs.contains("pin"))
        if (!activity.getSystemService(KeyguardManager::class.java).isDeviceSecure) {
            throw Denied("Set a device screen lock before creating a wallet passcode.")
        }
        KeyGenerator.getInstance("HmacSHA256", "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(pinAlias, KeyProperties.PURPOSE_SIGN)
                .setDigests(KeyProperties.DIGEST_SHA256).build())
            generateKey()
        }
        return savePin(pin, ByteArray(32).also(random::nextBytes))
    }

    private fun newBiometricKey(): SecretKey {
        val builder = KeyGenParameterSpec.Builder(bioAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setUserAuthenticationRequired(true)
        if (Build.VERSION.SDK_INT >= 24) builder.setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= 30) {
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        }
        return KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
            init(builder.build())
            generateKey()
        }
    }

    private fun biometric(result: MethodChannel.Result, credential: ByteArray?) {
        check(available())
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val stored = prefs.getString("bio", null)?.let(::decode)
        if (credential != null) {
            check(stored == null)
            cipher.init(Cipher.ENCRYPT_MODE, newBiometricKey())
        } else {
            cipher.init(Cipher.DECRYPT_MODE, key(bioAlias), GCMParameterSpec(128, checkNotNull(stored), 0, 12))
        }
        main.execute {
            if (pending !== result) return@execute
            val callback = object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationError(code: Int, message: CharSequence) {
                    finish(result, error = "Biometric unlock cancelled or unavailable. Use your passcode.")
                }

                override fun onAuthenticationSucceeded(auth: BiometricPrompt.AuthenticationResult) {
                    if (pending !== result) return
                    runWorker(result) {
                        val authorized = checkNotNull(auth.cryptoObject?.cipher)
                        if (credential != null) {
                            val data = authorized.iv + authorized.doFinal(credential)
                            check(prefs.edit().putString("bio", encode(data)).commit())
                            true
                        } else {
                            val data = checkNotNull(stored)
                            encode(verified(authorized.doFinal(data, 12, data.size - 12)))
                        }
                    }
                }
            }
            try {
                val info = BiometricPrompt.PromptInfo.Builder()
                    .setTitle(if (credential == null) "Unlock wallet" else "Enable biometric unlock")
                    .setAllowedAuthenticators(BIOMETRIC_STRONG)
                    .setNegativeButtonText("Cancel").build()
                prompt = BiometricPrompt(activity, main, callback)
                prompt!!.authenticate(info, BiometricPrompt.CryptoObject(cipher))
            } catch (_: Exception) {
                finish(result, error = "Biometrics unavailable. Use your wallet passcode.")
            }
        }
    }

    private fun finish(result: MethodChannel.Result, value: Any? = null, error: String? = null) {
        if (pending !== result) return
        pending = null
        prompt = null
        if (error == null) result.success(value) else result.error("passcode", error, null)
    }

    fun cancel() {
        prompt?.cancelAuthentication()
        pending?.let { finish(it, error = "Wallet access cancelled.") }
    }

    private fun runWorker(result: MethodChannel.Result, action: () -> Any?) {
        worker.execute {
            try {
                val value = action()
                if (value != null) main.execute { finish(result, value) }
            } catch (e: Exception) {
                val message = (e as? Denied)?.message ?: "Wallet access unavailable. Check your device security settings."
                main.execute { finish(result, error = message) }
            }
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) return result.error("passcode", "Wallet access in progress.", null)
        pending = result
        runWorker(result) {
            when (call.method) {
                "passcode.status" -> {
                    val supported = available()
                    val enabled = prefs.contains("bio")
                    mapOf("configured" to prefs.contains("pin"), "faceAvailable" to supported,
                        "biometricName" to if (supported) biometricName() else "",
                        "biometricEnabled" to enabled, "face" to (enabled && supported))
                }
                "passcode.create" -> create(call.arguments as String)
                "passcode.unlock" -> unlock(call.arguments as String)
                "passcode.change" -> savePin(checkNotNull(call.argument<String>("pin")),
                    verified(decode(checkNotNull(call.argument<String>("credential")))))
                "passcode.enableFace" -> {
                    biometric(result, verified(decode(call.arguments as String)))
                    null
                }
                "passcode.face" -> {
                    biometric(result, null)
                    null
                }
                "passcode.disableFace" -> {
                    verified(decode(call.arguments as String))
                    store.deleteEntry(bioAlias)
                    check(prefs.edit().remove("bio").commit())
                }
                else -> throw Denied("Unknown passcode operation.")
            }
        }
    }
}
