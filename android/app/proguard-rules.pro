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