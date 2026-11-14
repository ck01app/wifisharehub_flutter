package com.ck01app.wifisharehub.proxy

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.util.Log
import io.netty.bootstrap.Bootstrap
import io.netty.bootstrap.ServerBootstrap
import io.netty.buffer.Unpooled
import io.netty.channel.Channel
import io.netty.channel.ChannelFutureListener
import io.netty.channel.ChannelHandlerContext
import io.netty.channel.ChannelInboundHandlerAdapter
import io.netty.channel.ChannelInitializer
import io.netty.channel.ChannelOption
import io.netty.channel.EventLoopGroup
import io.netty.channel.SimpleChannelInboundHandler
import io.netty.channel.nio.NioEventLoopGroup
import io.netty.channel.socket.SocketChannel
import io.netty.channel.socket.nio.NioServerSocketChannel
import io.netty.channel.socket.nio.NioSocketChannel
import io.netty.handler.codec.http.DefaultFullHttpRequest
import io.netty.handler.codec.http.DefaultFullHttpResponse
import io.netty.handler.codec.http.FullHttpRequest
import io.netty.handler.codec.http.FullHttpResponse
import io.netty.handler.codec.http.HttpClientCodec
import io.netty.handler.codec.http.HttpHeaderNames
import io.netty.handler.codec.http.HttpMethod
import io.netty.handler.codec.http.HttpObjectAggregator
import io.netty.handler.codec.http.HttpResponseStatus
import io.netty.handler.codec.http.HttpServerCodec
import io.netty.handler.codec.http.HttpUtil
import io.netty.handler.codec.http.HttpVersion
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

class NettyProxyServer(
    private val context: Context,
) {
    companion object {
        private const val TAG = "NettyProxyServer"
        private const val TTL_MS = 120_000L
        private const val CLEANUP_INTERVAL_MS = 30_000L
    }

    private var bossGroup: EventLoopGroup? = null
    private var workerGroup: EventLoopGroup? = null
    private var clientGroup: EventLoopGroup? = null
    private var serverChannel: Channel? = null
    private var cleanupExecutor: ScheduledExecutorService? = null

    // key: IPv4 來源位址; value: 最後活動時間 epoch millis
    private val clientRegistry = ConcurrentHashMap<String, Long>()

    fun start(port: Int): Boolean {
        if (serverChannel != null) {
            Log.w(TAG, "Proxy already running, ignoring start request")
            return false
        }
        return try {
            bossGroup = NioEventLoopGroup(1)
            workerGroup = NioEventLoopGroup()
            clientGroup = NioEventLoopGroup()

            startCleanupScheduler()

            val bootstrap = ServerBootstrap()
                .group(bossGroup, workerGroup)
                .channel(NioServerSocketChannel::class.java)
                .option(ChannelOption.SO_BACKLOG, 128)
                .childOption(ChannelOption.SO_KEEPALIVE, true)
                .childHandler(object : ChannelInitializer<SocketChannel>() {
                    override fun initChannel(ch: SocketChannel) {
                        ch.pipeline().addLast(HttpServerCodec())
                        ch.pipeline().addLast(HttpObjectAggregator(10 * 1024 * 1024))
                        ch.pipeline().addLast(
                            ProxyFrontendHandler(clientGroup!!, context, ::recordClientActivity)
                        )
                    }
                })

            serverChannel = bootstrap.bind(port).sync().channel()
            Log.d(TAG, "Proxy server started on port $port")
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start proxy server", e)
            stop()
            false
        }
    }

    fun stop() {
        cleanupExecutor?.shutdownNow()
        cleanupExecutor = null

        serverChannel?.close()?.sync()
        serverChannel = null
        bossGroup?.shutdownGracefully()
        workerGroup?.shutdownGracefully()
        clientGroup?.shutdownGracefully()
        bossGroup = null
        workerGroup = null
        clientGroup = null

        clientRegistry.clear()
        Log.d(TAG, "Proxy server stopped")
    }

    /**
     * 回傳目前仍活躍的 Client 列表（已過濾 TTL、依 lastSeen 降序）。
     * 每筆包含 "ip" (String) 與 "lastSeenEpochMs" (Long)。
     */
    fun getClients(): List<Map<String, Any>> {
        val now = System.currentTimeMillis()
        return clientRegistry.entries
            .filter { now - it.value <= TTL_MS }
            .sortedByDescending { it.value }
            .map { mapOf("ip" to it.key, "lastSeenEpochMs" to it.value) }
    }

    private fun recordClientActivity(ip: String) {
        clientRegistry[ip] = System.currentTimeMillis()
    }

    private fun startCleanupScheduler() {
        val exec = Executors.newSingleThreadScheduledExecutor { r ->
            Thread(r, "proxy-client-cleanup").apply { isDaemon = true }
        }
        exec.scheduleAtFixedRate({
            try {
                val cutoff = System.currentTimeMillis() - TTL_MS
                clientRegistry.entries.removeIf { it.value < cutoff }
            } catch (e: Exception) {
                Log.e(TAG, "Client cleanup failed", e)
            }
        }, CLEANUP_INTERVAL_MS, CLEANUP_INTERVAL_MS, TimeUnit.MILLISECONDS)
        cleanupExecutor = exec
    }

    private class ProxyFrontendHandler(
        private val clientGroup: EventLoopGroup,
        private val context: Context,
        private val onActivity: (String) -> Unit,
    ) : SimpleChannelInboundHandler<FullHttpRequest>() {

        override fun channelActive(ctx: ChannelHandlerContext) {
            extractIpv4(ctx)?.let(onActivity)
            super.channelActive(ctx)
        }

        override fun channelRead0(ctx: ChannelHandlerContext, request: FullHttpRequest) {
            extractIpv4(ctx)?.let(onActivity)
            Log.d("NettyProxy", "Received request: ${request.method()} ${request.uri()}")
            if (request.method() == HttpMethod.CONNECT) {
                handleConnect(ctx, request)
            } else {
                handleHttp(ctx, request)
            }
        }

        private fun handleConnect(ctx: ChannelHandlerContext, request: FullHttpRequest) {
            val parts = request.uri().split(":")
            if (parts.size != 2) {
                sendError(ctx, HttpResponseStatus.BAD_REQUEST)
                return
            }
            val host = parts[0]
            val port = parts[1].toIntOrNull() ?: 443
            Log.d("NettyProxy", "CONNECT to $host:$port")

            val bootstrap = Bootstrap()
                .group(clientGroup)
                .channel(NioSocketChannel::class.java)
                .option(ChannelOption.CONNECT_TIMEOUT_MILLIS, 10000)
                .handler(object : ChannelInitializer<SocketChannel>() {
                    override fun initChannel(ch: SocketChannel) {
                        // ⚠️ CONNECT 是纯 TCP 隧道，不需要 HTTP codec
                        tryBindSocketToInternet(ch, context)
                    }
                })

            val clientIp = extractIpv4(ctx)

            val future = bootstrap.connect(host, port)
            future.addListener(ChannelFutureListener { f ->
                if (f.isSuccess) {
                    Log.d("NettyProxy", "CONNECT success to $host:$port")
                    val clientChannel = ctx.channel()
                    clientChannel.writeAndFlush(
                        DefaultFullHttpResponse(HttpVersion.HTTP_1_1, HttpResponseStatus.OK)
                    ).addListener {
                        clientChannel.pipeline().remove(HttpServerCodec::class.java)
                        clientChannel.pipeline().remove(HttpObjectAggregator::class.java)
                        clientChannel.pipeline().remove(this)

                        val outboundChannel = f.channel()
                        clientChannel.pipeline().addLast(
                            RelayHandler(outboundChannel, clientIp, onActivity)
                        )
                        outboundChannel.pipeline().addLast(
                            RelayHandler(clientChannel, clientIp, onActivity)
                        )
                    }
                } else {
                    Log.e("NettyProxy", "Failed to connect to $host:$port", f.cause())
                    sendError(ctx, HttpResponseStatus.BAD_GATEWAY)
                }
            })
        }

        private fun handleHttp(ctx: ChannelHandlerContext, request: FullHttpRequest) {
            val uri = request.uri()
            val target = if (uri.startsWith("http://")) uri.removePrefix("http://") else uri
            val slash = target.indexOf('/')
            val hostPort = if (slash >= 0) target.substring(0, slash) else target
            val path = if (slash >= 0) target.substring(slash) else "/"

            val hp = hostPort.split(":")
            val host = hp[0]
            val port = hp.getOrNull(1)?.toIntOrNull() ?: 80
            Log.d("NettyProxy", "HTTP request to $host:$port$path")

            val newRequest = DefaultFullHttpRequest(
                request.protocolVersion(),
                request.method(),
                path,
                Unpooled.copiedBuffer(request.content())
            )
            newRequest.headers().set(request.headers())
            newRequest.headers().set(HttpHeaderNames.HOST, hostPort)
            newRequest.headers().remove("Proxy-Connection")
            newRequest.headers().remove("Proxy-Authorization")
            HttpUtil.setContentLength(newRequest, newRequest.content().readableBytes().toLong())

            val bootstrap = Bootstrap()
                .group(clientGroup)
                .channel(NioSocketChannel::class.java)
                .option(ChannelOption.CONNECT_TIMEOUT_MILLIS, 10000)
                .handler(object : ChannelInitializer<SocketChannel>() {
                    override fun initChannel(ch: SocketChannel) {
                        tryBindSocketToInternet(ch, context)
                        ch.pipeline().addLast(HttpClientCodec())
                        ch.pipeline().addLast(HttpObjectAggregator(10 * 1024 * 1024))
                        ch.pipeline().addLast(object :
                            SimpleChannelInboundHandler<FullHttpResponse>() {
                            override fun channelRead0(outCtx: ChannelHandlerContext, response: FullHttpResponse) {
                                Log.d("NettyProxy", "Response from $host: ${response.status()}")
                                ctx.writeAndFlush(response.retain())
                            }
                            override fun exceptionCaught(outCtx: ChannelHandlerContext, cause: Throwable) {
                                Log.e("NettyProxy", "Outbound exception from $host", cause)
                                ctx.close()
                            }
                        })
                    }
                })

            val future = bootstrap.connect(host, port)
            future.addListener(ChannelFutureListener { f ->
                if (!f.isSuccess) {
                    Log.e("NettyProxy", "Failed to connect to $host:$port", f.cause())
                    newRequest.release()
                    sendError(ctx, HttpResponseStatus.BAD_GATEWAY)
                    return@ChannelFutureListener
                }
                Log.d("NettyProxy", "HTTP connected to $host:$port, sending request...")
                f.channel().writeAndFlush(newRequest)
            })
        }

        /**
         * 從 channel 的 remoteAddress 取得 IPv4 位址字串。
         * 非 IPv4（IPv6 等）一律回傳 null，不記錄、不顯示。
         */
        private fun extractIpv4(ctx: ChannelHandlerContext): String? {
            val addr = ctx.channel().remoteAddress() as? InetSocketAddress ?: return null
            val inetAddr = addr.address ?: return null
            return if (inetAddr is Inet4Address) inetAddr.hostAddress else null
        }

        private fun tryBindSocketToInternet(
            ch: io.netty.channel.socket.SocketChannel,
            context: Context,
        ) {
            try {
                val socketChannel = getJavaChannel(ch)
                val socket = socketChannel?.socket()
                if (socket == null) {
                    Log.w("NettyProxy", "Could not obtain java socket for binding")
                    return
                }

                val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                val networks = cm.allNetworks
                var bound: Network? = null
                for (n in networks) {
                    val caps = cm.getNetworkCapabilities(n) ?: continue
                    if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                    ) {
                        bound = n
                        break
                    }
                }

                if (bound != null) {
                    bound.bindSocket(socket)
                    Log.d("NettyProxy", "Outbound socket bound to network: $bound")
                } else {
                    Log.w("NettyProxy", "No internet network found to bind; using default route")
                }
            } catch (e: Exception) {
                Log.e("NettyProxy", "Failed to bind outbound socket", e)
            }
        }

        private fun getJavaChannel(ch: Channel): java.nio.channels.SocketChannel? {
            var clazz: Class<*>? = ch.javaClass
            while (clazz != null) {
                try {
                    val m = clazz.getDeclaredMethod("javaChannel")
                    m.isAccessible = true
                    return m.invoke(ch) as? java.nio.channels.SocketChannel
                } catch (_: NoSuchMethodException) {
                    clazz = clazz.superclass
                }
            }
            return null
        }

        private fun sendError(ctx: ChannelHandlerContext, status: HttpResponseStatus) {
            val response = DefaultFullHttpResponse(HttpVersion.HTTP_1_1, status, Unpooled.EMPTY_BUFFER)
            ctx.writeAndFlush(response).addListener(ChannelFutureListener.CLOSE)
        }

        override fun exceptionCaught(ctx: ChannelHandlerContext, cause: Throwable) {
            Log.e("NettyProxy", "Frontend exception", cause)
            ctx.close()
        }
    }

    private class RelayHandler(
        private val peer: Channel,
        private val clientIp: String?,
        private val onActivity: (String) -> Unit,
    ) : ChannelInboundHandlerAdapter() {
        override fun channelRead(ctx: ChannelHandlerContext, msg: Any) {
            clientIp?.let(onActivity)
            if (peer.isActive) peer.writeAndFlush(msg) else ctx.close()
        }
        override fun channelInactive(ctx: ChannelHandlerContext) { peer.close() }
        override fun exceptionCaught(ctx: ChannelHandlerContext, cause: Throwable) { peer.close() }
    }
}