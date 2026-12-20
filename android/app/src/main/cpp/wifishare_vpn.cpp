#include <jni.h>
#include <android/log.h>

#define LOG_TAG "WifiShareVpn"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)

// 注意：不再自己定義 JNI_OnLoad——hev-socks5-tunnel 的 hev-jni.c
// 已經提供了一個 JNI_OnLoad。一個 .so 只能有一個 JNI_OnLoad。
// 我們的 native 方法透過 JNI 命名約定（Java_<package>_<class>_<method>）
// 自動註冊，不需要 JNI_OnLoad。
//
// Sub-step 6 接入真正的 WifiShareVpnService 時，再決定：
//   (a) 保留 hev-jni.c 的 JNI_OnLoad，我們的 native 方法走命名約定；或
//   (b) 合併兩者的註冊邏輯到我們自己的 JNI_OnLoad 裡。

extern "C" JNIEXPORT jstring JNICALL
Java_com_ck01app_wifisharehub_vpn_WifiShareVpnService_nativeVersion(
        JNIEnv *env, jobject thiz) {
    return env->NewStringUTF("wifishare_vpn stub");
}