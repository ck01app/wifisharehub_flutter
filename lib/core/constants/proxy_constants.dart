// lib/core/constants/proxy_constants.dart
//
// Proxy 相關的固定常數。
//
// 注意：192.168.49.1 是部分 Android ROM（如 Samsung）熱點的本機 IP。
// AOSP 預設網段為 192.168.43.1，其他 ROM 可能不同。
// 未來接原生層後，應改為「啟動熱點後偵測實際 IP」，
// 本常數僅作為 QR Code 內容與 UI 顯示的暫定值。

const String kDefaultProxyIp = '192.168.49.1';
const int kDefaultProxyPort = 8080;
const int kDefaultSocks5Port = 1080;