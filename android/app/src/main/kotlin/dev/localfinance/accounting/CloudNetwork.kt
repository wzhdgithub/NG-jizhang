package dev.localfinance.accounting

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities

internal fun hasWifi(context: Context): Boolean {
    val manager = context.getSystemService(ConnectivityManager::class.java) ?: return false
    val capabilities = manager.getNetworkCapabilities(manager.activeNetwork) ?: return false
    return capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
}
