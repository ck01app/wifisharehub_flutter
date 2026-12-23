package com.ck01app.wifisharehub.proxy

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.util.Log
import io.netty.bootstrap.Bootstrap
import io.netty.bootstrap.ServerBootstrap
import io.netty.buffer.ByteBuf
import io.netty.buffer.ByteBufUtil
import io.netty.channel.Channel
import io.netty.channel.ChannelFuture
import io.netty.channel.ChannelFutureListener
import io.netty.channel.ChannelHandlerContext
import io.netty.channel.ChannelInboundHandlerAdapter
import io.netty.channel.ChannelInitializer
import io.netty.channel.ChannelOption
import io.netty.channel.EventLoopGroup
import io.netty.channel.SimpleChannelInboundHandler
import io.netty.channel.socket.DatagramPacket
import io.netty.channel.socket.SocketChannel
import io.netty.channel.socket.nio.NioDatagramChannel
import io.netty.channel.socket.nio.NioServerSocketChannel
import io.netty.channel.socket.nio.NioSocketChannel
import io.netty.handler.codec.socksx.v5.DefaultSocks5CommandResponse
import io.netty.handler.codec.socksx.v5.DefaultSocks5InitialResponse
import io.netty.handler.codec.socksx.v5.Socks5AddressType
import io.netty.handler.codec.socksx.v5.Socks5AuthMethod
import io.netty.handler.codec.socksx.v5.Socks5CommandRequest
import io.netty.handler.codec.socksx.v5.Socks5CommandRequestDecoder
import io.netty.handler.codec.socksx.v5.Socks5CommandStatus
import io.netty.handler.codec.socksx.v5.Socks5CommandType
import io.netty.handler.codec.socksx.v5.Socks5InitialRequest
import io.netty.handler.codec.socksx.v5.Socks5InitialRequestDecoder
import io.netty.handler.codec.socksx.v5.Socks5ServerEncoder
import io.netty.util.ReferenceCountUtil
import java.net.ConnectException
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NoRouteToHostException
import java.nio.charset.StandardCharsets

/**
 * 本地 SOCKS5 Proxy 伺服器（Netty）。
 *
 * - 僅監聽 hotspotIp:1080（不綁 0.0.0.0）。
 * - 與 NettyProxyServer 共用同一個 EventLoopGroup 與 ClientTracker。
 * - 支援 CONNECT（TCP 中繼）與 UDP ASSOCIATE（完整 RFC 1928 UDP 中繼，FRAG != 0 拒絕）。
 * - 僅 no-auth。
 * - 目標位址支援 IPv4 / IPv6 / 域名。
 * - BIND 命令回傳 COMMAND_UNSUPPORTED。
 */
class Socks5ProxyServer(
    private val eventLoopGroup: EventLoopGroup,
    private val clientTracker: ClientTracker,
    private val bindIp: String,
    private val advertiseIp: String = bindIp,
    private val bindPort: Int = 1080,
    private val context: Context,
) {

    companion object {
        private const val TAG = "Socks5ProxyServer"
    }

    private var serverChannel: Channel? = null

    /** 啟動 SOCKS5 伺服器。回傳 true 表示已成功綁定。 */
    fun start(): Boolean {
        if (serverChannel != null) {
            Log.w(TAG, "SOCKS5 already running, ignoring start request")
            return false
        }
        return try {
            val bootstrap = ServerBootstrap()
                .group(eventLoopGroup)
                .channel(NioServerSocketChannel::class.java)
                .option(ChannelOption.SO_BACKLOG, 128)
                .childOption(ChannelOption.SO_KEEPALIVE, true)
                .childHandler(object : ChannelInitializer<SocketChannel>() {
                    override fun initChannel(ch: SocketChannel) {
                        ch.pipeline().addLast("socks5ServerEncoder", Socks5ServerEncoder.DEFAULT)
                        ch.pipeline().addLast("socks5InitialDecoder", Socks5InitialRequestDecoder())
                        ch.pipeline().addLast("socks5InitialHandler", Socks5InitialRequestHandler())
                    }
                })

            serverChannel = bootstrap.bind(InetSocketAddress(bindIp, bindPort))
                .sync().channel()
            Log.d(TAG, "SOCKS5 server started on $bindIp:$bindPort")
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start SOCKS5 server", e)
            stop()
            false
        }
    }

    /** 停止 SOCKS5 伺服器。 */
    fun stop() {
        serverChannel?.close()?.sync()
        serverChannel = null
        Log.d(TAG, "SOCKS5 server stopped")
    }

    // ---------------------------------------------------------------
    // 初始握手（no-auth）
    // ---------------------------------------------------------------

    private inner class Socks5InitialRequestHandler :
        SimpleChannelInboundHandler<Socks5InitialRequest>() {

        override fun channelRead0(
            ctx: ChannelHandlerContext,
            request: Socks5InitialRequest,
        ) {
            Log.d(TAG, "Initial request received, methods=${request.authMethods()}")
            val noAuthOffered = request.authMethods().contains(Socks5AuthMethod.NO_AUTH)
            if (!noAuthOffered) {
                ctx.writeAndFlush(
                    DefaultSocks5InitialResponse(Socks5AuthMethod.UNACCEPTED)
                ).addListener(ChannelFutureListener.CLOSE)
                return
            }

            ctx.writeAndFlush(DefaultSocks5InitialResponse(Socks5AuthMethod.NO_AUTH))

            // 同時替換 decoder 與 handler：進入命令階段。
            val pipeline = ctx.pipeline()
            pipeline.replace(
                Socks5InitialRequestDecoder::class.java,
                "socks5CommandDecoder",
                Socks5CommandRequestDecoder(),
            )
            pipeline.replace(
                this,
                "socks5CommandHandler",
                Socks5CommandRequestHandler(),
            )
        }

        override fun exceptionCaught(ctx: ChannelHandlerContext, cause: Throwable) {
            Log.e(TAG, "Initial handshake exception", cause)
            ctx.close()
        }
    }

    // ---------------------------------------------------------------
    // 命令處理（CONNECT / UDP ASSOCIATE）
    // ---------------------------------------------------------------

    private inner class Socks5CommandRequestHandler :
        SimpleChannelInboundHandler<Socks5CommandRequest>() {

        override fun channelRead0(
            ctx: ChannelHandlerContext,
            request: Socks5CommandRequest,
        ) {
            extractIpv4(ctx)?.let(clientTracker::record)

            when (request.type()) {
                Socks5CommandType.CONNECT -> handleConnect(ctx, request)
                Socks5CommandType.UDP_ASSOCIATE -> handleUdpAssociate(ctx, request)
                else -> {
                    ctx.writeAndFlush(
                        DefaultSocks5CommandResponse(
                            Socks5CommandStatus.COMMAND_UNSUPPORTED,
                            request.dstAddrType(),
                        )
                    ).addListener(ChannelFutureListener.CLOSE)
                }
            }
        }

        override fun exceptionCaught(ctx: ChannelHandlerContext, cause: Throwable) {
            Log.e(TAG, "Command exception", cause)
            ctx.close()
        }

        // -----------------------------------------------------------
        // CONNECT：TCP 中繼
        // -----------------------------------------------------------

        private fun handleConnect(
            ctx: ChannelHandlerContext,
            request: Socks5CommandRequest,
        ) {
            val dstAddr = request.dstAddr()
            val dstPort = request.dstPort()
            Log.d(TAG, "CONNECT to $dstAddr:$dstPort")

            val bootstrap = Bootstrap()
                .group(eventLoopGroup)
                .channel(NioSocketChannel::class.java)
                .option(ChannelOption.CONNECT_TIMEOUT_MILLIS, 10_000)
                .handler(object : ChannelInitializer<SocketChannel>() {
                    override fun initChannel(ch: SocketChannel) {
                        tryBindSocketToInternet(ch, context)
                    }
                })

            val clientChannel = ctx.channel()
            val clientIp = extractIpv4(ctx)

            bootstrap.connect(dstAddr, dstPort).addListener(ChannelFutureListener { future ->
                if (future.isSuccess) {
                    Log.d(TAG, "CONNECT success to $dstAddr:$dstPort")
                    clientChannel.writeAndFlush(
                        DefaultSocks5CommandResponse(
                            Socks5CommandStatus.SUCCESS,
                            request.dstAddrType(),
                        )
                    ).addListener(ChannelFutureListener {
                        clientChannel.pipeline().remove(Socks5CommandRequestDecoder::class.java)
                        clientChannel.pipeline().remove(this@Socks5CommandRequestHandler)

                        val outboundChannel = future.channel()
                        clientChannel.pipeline().addLast(
                            RelayHandler(outboundChannel, clientIp, clientTracker::record)
                        )
                        outboundChannel.pipeline().addLast(
                            RelayHandler(clientChannel, clientIp, clientTracker::record)
                        )
                    })
                } else {
                    Log.e(TAG, "Failed to connect to $dstAddr:$dstPort", future.cause())
                    val status = when (future.cause()) {
                        is ConnectException -> Socks5CommandStatus.CONNECTION_REFUSED
                        is NoRouteToHostException -> Socks5CommandStatus.NETWORK_UNREACHABLE
                        else -> Socks5CommandStatus.FAILURE
                    }
                    clientChannel.writeAndFlush(
                        DefaultSocks5CommandResponse(status, request.dstAddrType())
                    ).addListener(ChannelFutureListener.CLOSE)
                }
            })
        }

        // -----------------------------------------------------------
        // UDP ASSOCIATE：完整 RFC 1928 UDP 中繼
        // -----------------------------------------------------------

        private fun handleUdpAssociate(
            ctx: ChannelHandlerContext,
            request: Socks5CommandRequest,
        ) {
            val clientChannel = ctx.channel()
            val clientIp = extractIpv4(ctx)
            if (clientIp == null) {
                clientChannel.writeAndFlush(
                    DefaultSocks5CommandResponse(
                        Socks5CommandStatus.ADDRESS_UNSUPPORTED,
                        request.dstAddrType(),
                    )
                ).addListener(ChannelFutureListener.CLOSE)
                return
            }

            Log.d(TAG, "UDP ASSOCIATE for client $clientIp")

            val udpBootstrap = Bootstrap()
                .group(eventLoopGroup)
                .channel(NioDatagramChannel::class.java)
                .option(ChannelOption.SO_REUSEADDR, true)
                .handler(UdpRelayHandler(clientIp, clientTracker::record))

            val udpChannelFuture = udpBootstrap.bind(InetSocketAddress(bindIp, 0)).sync()
            val udpChannel = udpChannelFuture.channel()
            val boundPort = (udpChannel.localAddress() as InetSocketAddress).port
            Log.d(TAG, "UDP relay bound to $bindIp:$boundPort for client $clientIp")

            clientChannel.writeAndFlush(
                DefaultSocks5CommandResponse(
                    Socks5CommandStatus.SUCCESS,
                    Socks5AddressType.IPv4,
                    advertiseIp,
                    boundPort,
                )
            )

            clientChannel.closeFuture().addListener {
                udpChannel.close()
                Log.d(TAG, "UDP relay closed (TCP control connection closed) for $clientIp")
            }
        }
    }

    // ---------------------------------------------------------------
    // UDP 中繼處理器
    // ---------------------------------------------------------------

    private inner class UdpRelayHandler(
        private val clientIp: String,
        private val onActivity: (String) -> Unit,
    ) : SimpleChannelInboundHandler<DatagramPacket>() {

        @Volatile
        private var lastClientUdpAddr: InetSocketAddress? = null

        override fun channelRead0(ctx: ChannelHandlerContext, packet: DatagramPacket) {
            onActivity(clientIp)
            val sender = packet.sender()
            val content = packet.content()

            if (sender.address.hostAddress == clientIp) {
                handleClientDatagram(ctx, packet, content)
            } else {
                handleTargetDatagram(ctx, sender, content)
            }
        }

        private fun handleClientDatagram(
            ctx: ChannelHandlerContext,
            packet: DatagramPacket,
            content: ByteBuf,
        ) {
            if (content.readableBytes() < 4) {
                Log.w(TAG, "UDP datagram too short, dropping")
                return
            }

            lastClientUdpAddr = packet.sender()

            content.skipBytes(2)
            val frag = content.readUnsignedByte().toInt()
            if (frag != 0) {
                Log.w(TAG, "UDP FRAG != 0 not supported, dropping")
                return
            }

            val atyp = content.readUnsignedByte().toInt()
            val dstAddr: InetAddress
            try {
                dstAddr = when (atyp) {
                    0x01 -> {
                        val bytes = ByteArray(4)
                        content.readBytes(bytes)
                        InetAddress.getByAddress(bytes)
                    }
                    0x03 -> {
                        val len = content.readUnsignedByte().toInt()
                        val bytes = ByteArray(len)
                        content.readBytes(bytes)
                        InetAddress.getByName(String(bytes, StandardCharsets.US_ASCII))
                    }
                    0x04 -> {
                        val bytes = ByteArray(16)
                        content.readBytes(bytes)
                        InetAddress.getByAddress(bytes)
                    }
                    else -> {
                        Log.w(TAG, "Unsupported ATYP $atyp in UDP datagram, dropping")
                        return
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Failed to parse UDP destination address", e)
                return
            }

            if (content.readableBytes() < 2) {
                Log.w(TAG, "UDP datagram missing destination port, dropping")
                return
            }
            val dstPort = content.readUnsignedShort()

            val payload = ByteBufUtil.readBytes(ctx.alloc(), content, content.readableBytes())
            val dstSocketAddr = InetSocketAddress(dstAddr, dstPort)
            Log.d(TAG, "UDP client->target: $dstSocketAddr (${content.readableBytes()}b)")

            ctx.writeAndFlush(DatagramPacket(payload, dstSocketAddr)).addListener { f ->
                if (!f.isSuccess) {
                    Log.e(TAG, "Failed to forward UDP to $dstSocketAddr", f.cause())
                }
            }
        }

        private fun handleTargetDatagram(
            ctx: ChannelHandlerContext,
            sender: InetSocketAddress,
            content: ByteBuf,
        ) {
            Log.d(TAG, "UDP target->client: $sender (${content.readableBytes()}b)")
            val clientUdpAddr = lastClientUdpAddr
            if (clientUdpAddr == null) {
                Log.w(TAG, "No client UDP address recorded yet, dropping response")
                return
            }

            val out = ctx.alloc().buffer(4 + 16 + 2 + content.readableBytes())
            out.writeShort(0)
            out.writeByte(0)

            val addr = sender.address
            if (addr is Inet4Address) {
                out.writeByte(0x01)
                out.writeBytes(addr.address)
            } else {
                out.writeByte(0x04)
                out.writeBytes(addr.address)
            }
            out.writeShort(sender.port)
            out.writeBytes(content)

            ctx.writeAndFlush(DatagramPacket(out, clientUdpAddr))
        }

        override fun exceptionCaught(ctx: ChannelHandlerContext, cause: Throwable) {
            Log.e(TAG, "UDP relay exception", cause)
            ctx.close()
        }
    }

    // ---------------------------------------------------------------
    // 共用工具
    // ---------------------------------------------------------------

    private fun extractIpv4(ctx: ChannelHandlerContext): String? {
        val addr = ctx.channel().remoteAddress() as? InetSocketAddress ?: return null
        val inetAddr = addr.address ?: return null
        return if (inetAddr is Inet4Address) inetAddr.hostAddress else null
    }

    /**
     * 將出站 socket 綁定到當前預設的網際網路網络。
     * 使用 activeNetwork（非 deprecated），省去 allNetworks 的枚舉。
     * VPN 啟用時 activeNetwork 即為 VPN，符合設計語義。
     */
    private fun tryBindSocketToInternet(ch: SocketChannel, context: Context) {
        try {
            val javaChannel = getJavaChannel(ch) ?: return
            val socket = javaChannel.socket()
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

            val active = cm.activeNetwork
            if (active != null) {
                val caps = cm.getNetworkCapabilities(active)
                if (caps != null && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                    active.bindSocket(socket)
                    Log.d(TAG, "Outbound socket bound to active network: $active")
                    return
                }
            }

            Log.w(TAG, "No active internet network found; using default route")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to bind outbound socket", e)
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

    // ---------------------------------------------------------------
    // TCP 中繼處理器
    // ---------------------------------------------------------------

    private class RelayHandler(
        private val peer: Channel,
        private val clientIp: String?,
        private val onActivity: (String) -> Unit,
    ) : ChannelInboundHandlerAdapter() {

        override fun channelRead(ctx: ChannelHandlerContext, msg: Any) {
            clientIp?.let(onActivity)
            if (peer.isActive) {
                peer.writeAndFlush(msg)
            } else {
                ReferenceCountUtil.release(msg)
                ctx.close()
            }
        }

        override fun channelInactive(ctx: ChannelHandlerContext) {
            peer.close()
        }

        override fun exceptionCaught(ctx: ChannelHandlerContext, cause: Throwable) {
            peer.close()
        }
    }
}