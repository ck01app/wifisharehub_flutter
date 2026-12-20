# 忽略 Netty 對可選日誌庫 Log4j 的引用
-dontwarn org.apache.log4j.**
-dontwarn org.apache.logging.log4j.**
-dontwarn org.slf4j.ILoggerFactory
-dontwarn org.slf4j.Logger
-dontwarn org.slf4j.LoggerFactory
-dontwarn org.slf4j.Marker
-dontwarn org.slf4j.helpers.FormattingTuple
-dontwarn org.slf4j.helpers.MessageFormatter
-dontwarn org.slf4j.helpers.NOPLoggerFactory
-dontwarn org.slf4j.spi.LocationAwareLogger
-keep class com.ck01app.wifisharehub.ProxyService { *; }
-keepclassmembers class * extends android.app.Service {
    public int onStartCommand(android.content.Intent, int, int);
}
# 步驟十一 Sub-step 6：hev-jni.c 的 JNI_OnLoad 以字串 FindClass 尋找此類別。
# 被 R8 改名會導致 loadLibrary 直接 JNI_ERR。
-keep class com.ck01app.wifisharehub.vpn.WifiShareVpnService { *; }