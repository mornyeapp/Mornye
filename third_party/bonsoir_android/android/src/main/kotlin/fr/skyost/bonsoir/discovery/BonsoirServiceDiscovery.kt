package fr.skyost.bonsoir.discovery

import android.annotation.TargetApi
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.ext.SdkExtensions
import fr.skyost.bonsoir.BonsoirAction
import fr.skyost.bonsoir.BonsoirService
import fr.skyost.bonsoir.Generated
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.CoroutineContext

/**
 * Allows to find NSD services on local network.
 *
 * @param id The listener identifier.
 * @param printLogs Whether to print debug logs.
 * @param onDispose Triggered when this instance is being disposed.
 * @param nsdManager The NSD manager instance.
 * @param messenger The Flutter binary messenger.
 * @param type The services type to discover.
 */
class BonsoirServiceDiscovery(
    id: Int,
    printLogs: Boolean,
    onDispose: Runnable,
    nsdManager: NsdManager,
    messenger: BinaryMessenger,
    private val type: String,
) : BonsoirAction(
    id,
    "discovery",
    Generated.discoveryMessages,
    printLogs,
    onDispose,
    nsdManager,
    messenger
), NsdManager.DiscoveryListener, CoroutineScope {

    companion object {
        /**
         * Whether the resolver is currently busy.
         */
        private val isResolverBusy: AtomicBoolean = AtomicBoolean(false)

        /**
         * All services pending for resolution.
         */
        private val resolveQueue = ConcurrentLinkedQueue<Pair<BonsoirService, BonsoirDiscoveryResolveListener>>()
    }

    private val scopeJob = SupervisorJob()

    private val isDisposed = AtomicBoolean(false)

    override val coroutineContext: CoroutineContext
        get() = Dispatchers.IO + scopeJob

    /**
     * Contains all discovered services.
     *
     * Backed by a [CopyOnWriteArrayList] because it is written from the NSD discovery
     * callback thread (onServiceFound/onServiceLost/dispose) while being read from the
     * IO coroutine launched in queryTxtRecord (via findService in onServiceTxtRecordFound).
     * A plain ArrayList exposed a transient null slot during that race, crashing with a
     * NullPointerException on service.name in findService.
     */
    private val services: MutableList<BonsoirService> = CopyOnWriteArrayList()

    /**
     * Contains all active callbacks.
     */
    private val activeCallbacks = ConcurrentHashMap<String, NsdManager.ServiceInfoCallback>()

    /**
     * Executor used by service info callbacks.
     */
    private val serviceInfoCallbackExecutor = Executor { command ->
        if (!isDisposed.get()) {
            command.run()
        }
    }

    /**
     * Starts the discovery.
     */
    fun start() {
        if (!isActive) {
            isDisposed.set(false)
            nsdManager.discoverServices(type, NsdManager.PROTOCOL_DNS_SD, this)
        }
    }

    /**
     * Finds a service instance in the discovered services.
     *
     * @param service The NSD service info instance.
     */
    private fun findService(service: NsdServiceInfo): BonsoirService? {
        val type = if (service.serviceType.endsWith(".")) service.serviceType.substring(
            0,
            service.serviceType.length - 1
        ) else service.serviceType
        return findService(service.serviceName, type)
    }

    /**
     * Finds a service instance in the discovered services.
     *
     * @param name The service name.
     * @param type The service type.
     */
    private fun findService(name: String, type: String? = null): BonsoirService? {
        for (service in ArrayList(services)) {
            if (name == service.name && (type == null || type == service.type)) {
                return service
            }
        }
        return null
    }

    override fun onDiscoveryStarted(regType: String) {
        makeActive()
        onSuccess(Generated.discoveryStarted, parameters = listOf(regType))
    }

    override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
        onError(parameters = listOf(serviceType, errorCode), details = errorCode)
        dispose(true)
    }

    @Synchronized
    override fun onServiceFound(service: NsdServiceInfo) {
        if (isDisposed.get()) return
        var bonsoirService = findService(service)
        if (bonsoirService != null) {
            return
        }
        bonsoirService = BonsoirService(service)
        services.add(bonsoirService)
        onSuccess(Generated.discoveryServiceFound, bonsoirService)
        queryTxtRecord(bonsoirService)
    }

    @Synchronized
    override fun onServiceLost(service: NsdServiceInfo) {
        val bonsoirService = findService(service)
        if (bonsoirService != null) {
            services.remove(bonsoirService)
            val callbackKey = callbackKey(bonsoirService)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && SdkExtensions.getExtensionVersion(Build.VERSION_CODES.TIRAMISU) >= 7) {
                stopWatching(callbackKey)
            }
            onSuccess(Generated.discoveryServiceLost, bonsoirService)
        }
    }

    override fun onDiscoveryStopped(serviceType: String) {
        val wasActive = isActive
        makeUnactive()
        onSuccess(Generated.discoveryStopped, parameters = listOf(serviceType))
        dispose(wasActive)
    }

    override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
        onError(
            "Bonsoir has encountered an error while stopping the discovery : %s (error : %s).",
            listOf(type, errorCode),
            errorCode
        )
    }

    /**
     * Queries the TXT record of a service.
     *
     * @param
     */
    private fun queryTxtRecord(service: BonsoirService) {
        launch {
            val data = TxtRecord.resolveTxtRecord(service)
            if (data == null) {
                onServiceTxtRecordNotFound(service)
            } else {
                onServiceTxtRecordFound(service, data)
            }
        }
    }

    /**
     * Triggered when a Bonsoir service TXT record has been found.
     *
     * @param service The Bonsoir service instance.
     * @param txtRecord The TXT record data instance.
     */
    private fun onServiceTxtRecordFound(service: BonsoirService, txtRecord: TxtRecordData) {
        val currentService = findService(service.name, service.type) ?: return
        if (currentService.attributes != txtRecord.dictionary) {
            log(
                logMessages[Generated.discoveryTxtResolved]!!,
                listOf(currentService, txtRecord.dictionary)
            )
            currentService.attributes = txtRecord.dictionary
            onSuccess(Generated.discoveryServiceUpdated, currentService)
        }
    }

    /**
     * Triggered when a Bonsoir service TXT record has not been found.
     *
     * @param service The Bonsoir service instance.
     */
    private fun onServiceTxtRecordNotFound(service: BonsoirService) {
        log(logMessages[Generated.discoveryTxtResolveFailed]!!, listOf(service, "null"))
    }

    /**
     * Resolves the given service.
     *
     * @param name The service name.
     * @param type The service type.
     */
    fun resolveService(name: String, type: String) {
        val bonsoirService = findService(name, type)
        if (bonsoirService == null) {
            onError(
                logMessages[Generated.discoveryUndiscoveredServiceResolveFailed]!!,
                listOf(name, type)
            )
            return
        }
        val listener = BonsoirDiscoveryResolveListener(
            id,
            { _: NsdServiceInfo, errorCode: Int ->
                onSuccess(
                    Generated.discoveryServiceResolveFailed,
                    bonsoirService,
                    parameters = listOf(errorCode)
                )
                resolveNextInQueue()
            },
            { resolvedService: NsdServiceInfo ->
                serviceResolved(bonsoirService, resolvedService)
                resolveNextInQueue()
            },
        )
        if (isResolverBusy.compareAndSet(false, true)) {
            forceServiceResolution(bonsoirService, listener)
        } else {
            resolveQueue.add(Pair(bonsoirService, listener))
        }
    }

    /**
     * Resolves the next NSD service pending resolution.
     */
    private fun resolveNextInQueue() {
        val nextService: Pair<BonsoirService, BonsoirDiscoveryResolveListener>? =
            resolveQueue.poll()
        if (nextService == null) {
            isResolverBusy.set(false)
        } else {
            forceServiceResolution(nextService.first, nextService.second)
        }
    }

    /**
     * Forces a service resolution.
     *
     * @param service The service.
     * @param listener The resolve listener.
     */
    private fun forceServiceResolution(
        service: BonsoirService,
        listener: BonsoirDiscoveryResolveListener
    ) {
        nsdManager.resolveService(NsdServiceInfo().apply {
            serviceName = service.name
            serviceType = service.type
        }, listener)
    }

    private fun callbackKey(service: BonsoirService): String {
        return "${service.name}.${service.type}"
    }

    @Synchronized
    private fun serviceResolved(service: BonsoirService, info: NsdServiceInfo) {
        // A resolve can finish after discovery stopped or after a service
        // disappeared and was found again under the same name.
        if (isDisposed.get() || findService(service.name, service.type) !== service) return
        updateService(service, info, Generated.discoveryServiceResolved)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || SdkExtensions.getExtensionVersion(Build.VERSION_CODES.TIRAMISU) < 7) return

        val key = callbackKey(service)
        stopWatching(key)
        val callback = object : NsdManager.ServiceInfoCallback {
            override fun onServiceInfoCallbackRegistrationFailed(error: Int) {
                if (activeCallbacks.remove(key, this)) {
                    onError("Failed to register service info callback (error $error).", listOf(error))
                }
            }

            override fun onServiceUpdated(info: NsdServiceInfo) {
                synchronized(this@BonsoirServiceDiscovery) {
                    if (!isDisposed.get() && activeCallbacks[key] === this) {
                        updateService(service, info, Generated.discoveryServiceUpdated)
                    }
                }
            }

            override fun onServiceLost() {
                // The discovery listener reports the loss.
            }

            override fun onServiceInfoCallbackUnregistered() {
                // An earlier registration can finish after its replacement.
                activeCallbacks.remove(key, this)
            }
        }
        activeCallbacks[key] = callback
        try {
            nsdManager.registerServiceInfoCallback(
                NsdServiceInfo().apply {
                    serviceName = service.name
                    serviceType = service.type
                },
                serviceInfoCallbackExecutor,
                callback,
            )
        } catch (ex: RuntimeException) {
            if (activeCallbacks.remove(key, callback)) {
                onError("Failed to register service info callback: %s", listOf(ex.toString()))
            }
        }
    }

    private fun updateService(service: BonsoirService, info: NsdServiceInfo, event: String) {
        val updated = BonsoirService(info)
        service.hostAddresses = updated.hostAddresses
        service.hostname = updated.hostname
        service.port = updated.port
        service.attributes = updated.attributes
        onSuccess(event, service)
    }

    @TargetApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun stopWatching(key: String) {
        val callback = activeCallbacks.remove(key) ?: return
        try {
            nsdManager.unregisterServiceInfoCallback(callback)
        } catch (ex: RuntimeException) {
            log("Failed to unregister service info callback: %s", listOf(ex.toString()))
        }
    }

    override fun stop() {
        scopeJob.cancel()
        nsdManager.stopServiceDiscovery(this)
    }

    @Synchronized
    override fun dispose(notify: Boolean) {
        isDisposed.set(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && SdkExtensions.getExtensionVersion(Build.VERSION_CODES.TIRAMISU) >= 7) {
            for (key in activeCallbacks.keys) {
                stopWatching(key)
            }
        }
        val iterator = resolveQueue.iterator()
        while (iterator.hasNext()) {
            if (iterator.next().second.discoveryId == id) {
                iterator.remove()
            }
        }
        if (resolveQueue.isEmpty()) {
            isResolverBusy.set(false)
        }
        services.clear()
        super.dispose(notify)
    }
}

/**
 * Allows to listen to resolve events.
 *
 * @param discoveryId The identifier.
 * @param resolveFailedCallback Called when the resolving has failed.
 * @param serviceResolvedCallback Called when the resolving has succeeded.
 */
private class BonsoirDiscoveryResolveListener(
    val discoveryId: Int,
    val resolveFailedCallback: (NsdServiceInfo, Int) -> Unit,
    val serviceResolvedCallback: (NsdServiceInfo) -> Unit
) : NsdManager.ResolveListener {
    override fun onServiceResolved(service: NsdServiceInfo) {
        serviceResolvedCallback(service)
    }

    override fun onResolveFailed(service: NsdServiceInfo, errorCode: Int) {
        resolveFailedCallback(service, errorCode)
    }
}
