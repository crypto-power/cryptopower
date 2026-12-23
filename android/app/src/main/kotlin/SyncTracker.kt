package com.dreacotdigital.cryptopower_flutter

import org.json.JSONException
import org.json.JSONObject

// Only these non-sensitive fields leave the serial wallet worker.
internal data class SyncProgress(val units: Int, val connecting: Boolean, val seconds: Long) {
    val text: String get() {
        val percent = units / 1000
        if (connecting && units == 0) return "Connecting to peers…"
        val detail = when {
            connecting -> "connecting to peers…"
            seconds <= 0 -> "estimating time…"
            seconds < 60 -> "less than 1 min remaining"
            else -> "${1 + (seconds - 1) / 60} min remaining"
        }
        return "$percent% complete · $detail"
    }
}

/** Owned by the same executor as the Go service. Never opens or unlocks wallets. */
internal class SyncTracker {
    private val active = mutableMapOf<Int, SyncProgress>()
    private val finished = mutableSetOf<Int>()
    private val missed = mutableMapOf<Int, Int>()
    private val methods = setOf("walletActivity", "setWalletAutoSync", "resumeSync",
        "startRescan", "cancelRescan", "deleteWallet")

    val progress: SyncProgress? get() {
        if (active.isEmpty()) return null
        val samples = active.values
        // Count completed wallets until the last one finishes, so that a
        // fast wallet finishing doesn't cause a backwards jump.
        val total = finished.size * 100_000L + samples.sumOf { it.units.toLong() }
        val estimating = samples.any { it.connecting || it.seconds <= 0 }
        return SyncProgress(
            (total / (active.size + finished.size)).toInt(),
            samples.all { it.connecting },
            if (estimating) 0L else samples.maxOf { it.seconds }
        )
    }

    fun clear() {
        active.clear()
        finished.clear()
        missed.clear()
    }

    private fun remove(id: Int, complete: Boolean = false) {
        if (active.remove(id) != null && complete) finished.add(id)
        if (!complete) finished.remove(id)
        missed.remove(id)
        if (active.isEmpty()) finished.clear()
    }

    // Ignore unrelated replies and failed requests. A bad notification
    // snapshot must never change the outcome of a wallet call.
    fun observe(request: String, reply: String) {
        if (methods.none { request.contains(it) }) return
        try {
            val input = JSONObject(request)
            val method = input.getString("method")
            if (method !in methods) return
            val id = input.getJSONObject("params").getInt("walletId")
            val response = JSONObject(reply)
            if (response.optString("error").isNotEmpty()) return
            when (method) {
                "deleteWallet", "cancelRescan" -> remove(id)
                "startRescan" -> record(id, JSONObject().put("rescanning", true))
                else -> record(id, response.getJSONObject("result"), method == "setWalletAutoSync")
            }
        } catch (_: JSONException) {
            // Never log a request, response, or JSON exception containing wallet data.
        }
    }

    private fun record(id: Int, status: JSONObject, starting: Boolean = false) {
        val scan = status.optBoolean("rescanning")
        if (!scan && status.optBoolean("synced")) return remove(id, complete = true)
        if (!scan && (!status.optBoolean("autoSync") || status.optBoolean("discoveryPasswordRequired"))) {
            return remove(id)
        }
        if (!scan && !starting && !status.optBoolean("syncing")) {
            if (id in active) miss(id)
            return
        }
        missed.remove(id)
        finished.remove(id)
        active[id] = SyncProgress(
            status.optInt("syncProgressUnits").coerceIn(0, 99_999),
            !scan && status.optInt("peers") == 0,
            status.optLong("syncRemainingSeconds")
        )
    }

    private fun miss(id: Int) {
        val attempts = (missed[id] ?: 0) + 1
        if (attempts >= 8) return remove(id)
        missed[id] = attempts
        active[id]?.let { active[id] = it.copy(connecting = true, seconds = 0) }
    }

    fun poll(call: (String) -> String) {
        for (id in active.keys.toList()) {
            fun read(method: String): JSONObject? = try {
                val request = """{"version":1,"id":"android-sync","method":"$method","params":{"walletId":$id}}"""
                JSONObject(call(request)).optJSONObject("result")
            } catch (_: Exception) {
                null
            }
            val status = read("walletActivity")
            if (status == null) {
                miss(id)
                continue
            }
            record(id, status)
            if (missed[id] == 2 || missed[id] == 5) {
                // Go rechecks the persisted switch and discovery lock. A
                // background retry cannot undo a user-initiated stop.
                read("resumeSync")?.takeIf { it.optBoolean("syncing") || it.optBoolean("synced") }
                    ?.let { record(id, it) }
            }
        }
    }
}
