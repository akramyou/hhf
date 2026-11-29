package sa.namaa.namaa

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "sa.namaa/network")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private val main = Handler(Looper.getMainLooper())
                private var sink: EventChannel.EventSink? = null
                private var callback: ConnectivityManager.NetworkCallback? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sink = events
                    emit()
                    callback = object : ConnectivityManager.NetworkCallback() {
                        override fun onAvailable(network: Network) = emit()
                        override fun onLost(network: Network) = emit()
                        override fun onCapabilitiesChanged(
                            network: Network,
                            networkCapabilities: NetworkCapabilities
                        ) = emit()
                    }.also(connectivity::registerDefaultNetworkCallback)
                }

                override fun onCancel(arguments: Any?) {
                    sink = null
                    callback?.let(connectivity::unregisterNetworkCallback)
                    callback = null
                }

                private fun emit() {
                    main.post {
                        val active = connectivity.activeNetwork
                        val capabilities = active?.let(connectivity::getNetworkCapabilities)
                        val transport = when {
                            capabilities == null -> "none"
                            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
                            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
                            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cell"
                            else -> "other"
                        }
                        sink?.success(mapOf(
                            "transport" to transport,
                            "validated" to (capabilities?.hasCapability(
                                NetworkCapabilities.NET_CAPABILITY_VALIDATED
                            ) == true)
                        ))
                    }
                }
            })
    }
}
