package dev.localfinance.accounting

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities

internal fun cloudNetwork(context: Context): String {
    return try {
        val manager = context.getSystemService(ConnectivityManager::class.java) ?: return "unknown"
        val network = manager.activeNetwork ?: return "offline"
        val capabilities = manager.getNetworkCapabilities(network) ?: return "unknown"
        if (manager.activeNetwork != network) return "unknown"
        val wifi = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
        val mobile = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
        val vpn = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        when {
            wifi && !mobile && (!vpn ||
                capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)) -> "wifi"
            mobile && !vpn && !wifi -> "mobile"
            vpn -> "vpn"
            else -> "other"
        }
    } catch (_: RuntimeException) {
        "unknown"
    }
}
