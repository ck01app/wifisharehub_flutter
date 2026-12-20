cmake_minimum_required(VERSION 3.22.1)
# 关键：加入 ASM 语言，否则 .S 文件不会被编译
project(wifishare_vpn C CXX ASM)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(HEV_DIR ${CMAKE_CURRENT_SOURCE_DIR}/hev-socks5-tunnel)

# ---- hev-socks5-tunnel 上游 src ----
file(GLOB HEV_SRC
        ${HEV_DIR}/src/*.c
        ${HEV_DIR}/src/misc/*.c
        ${HEV_DIR}/src/core/src/*.c
)

# ---- hev-task-system：遞迴抓取後排除平台衝突 ----
file(GLOB_RECURSE HEV_TS_SRC
        ${HEV_DIR}/third-part/hev-task-system/src/*.c
)

# ---- 彙編：hev_task_execute 的定義 ----
# hev-task-execute.S 是分發器，依編譯器預定義巨集 #include 對應的 arch 檔案。
# 不要另外加入 src/arch/arm/*.s，否則會重複定義。
set(HEV_ASM_SRC
        ${HEV_DIR}/third-part/hev-task-system/src/kern/task/hev-task-execute.S
)

# 明確指定：以 ASM 語言編譯，且用 assembler-with-cpp（需要 C 預處理器來展開 #if/#include）
set_source_files_properties(${HEV_ASM_SRC} PROPERTIES
        LANGUAGE ASM
        COMPILE_FLAGS "-x assembler-with-cpp"
)

# 排除：非 Android 平台實作
list(FILTER HEV_TS_SRC EXCLUDE REGEX "iocp")
list(FILTER HEV_TS_SRC EXCLUDE REGEX "kqueue")
list(FILTER HEV_TS_SRC EXCLUDE REGEX "/arch/x86/")
list(FILTER HEV_TS_SRC EXCLUDE REGEX "/sys/windows/")

# 排除：與 CONFIG_STACK_BACKEND=STACK_MMAP 衝突的 heap 後端
list(FILTER HEV_TS_SRC EXCLUDE REGEX "hev-task-stack-heap")

# 排除：與 src/core/src/hev-rbtree.c 重複符號
list(FILTER HEV_TS_SRC EXCLUDE REGEX "/lib/rbtree/hev-rbtree.c$")

# 排除：與 src/misc/hev-list.c 重複符號
list(FILTER HEV_TS_SRC EXCLUDE REGEX "/lib/list/hev-list.c$")

list(LENGTH HEV_TS_SRC HEV_TS_SRC_COUNT)
message(STATUS "HEV_TS_SRC file count = ${HEV_TS_SRC_COUNT}")

# ---- lwip ----
file(GLOB_RECURSE HEV_LWIP_SRC
        ${HEV_DIR}/third-part/lwip/src/core/*.c
        ${HEV_DIR}/third-part/lwip/src/netif/*.c
        ${HEV_DIR}/third-part/lwip/src/ports/*.c
)

# ---- yaml ----
file(GLOB HEV_YAML_SRC
        ${HEV_DIR}/third-part/yaml/src/*.c
)

set(HEV_SUBMODULE_SRC ${HEV_TS_SRC} ${HEV_ASM_SRC} ${HEV_LWIP_SRC} ${HEV_YAML_SRC})

add_library(wifishare_vpn SHARED
        wifishare_vpn.cpp
        ${HEV_SRC}
        ${HEV_SUBMODULE_SRC}
)

target_include_directories(wifishare_vpn PRIVATE
        ${HEV_DIR}/src
        ${HEV_DIR}/src/misc
        ${HEV_DIR}/src/core/include
        ${HEV_DIR}/src/core/src
        ${HEV_DIR}/third-part/hev-task-system/src
        ${HEV_DIR}/third-part/hev-task-system/include
        ${HEV_DIR}/third-part/hev-task-system/src/lib/rbtree
        ${HEV_DIR}/third-part/lwip/src/include
        ${HEV_DIR}/third-part/lwip/src/include/ipv4
        ${HEV_DIR}/third-part/lwip/src/include/ipv6
        ${HEV_DIR}/third-part/lwip/src/ports/include
        ${HEV_DIR}/third-part/yaml/include
)

target_compile_definitions(wifishare_vpn PRIVATE
        ANDROID
        COMMIT_ID="unknown"
        CONFIG_SCHED_CLOCK=CLOCK_NONE
        ENABLE_PTHREAD
        ENABLE_STACK_OVERFLOW_DETECTION
        ENABLE_MEMALLOC_SLICE
        ENABLE_IO_SPLICE_SYSCALL
        CONFIG_STACK_BACKEND=STACK_MMAP
        CONFIG_STACK_OVERFLOW_DETECTION=1
        CONFIG_MEMALLOC_SLICE_ALIGN=64
        CONFIG_MEMALLOC_SLICE_MAX_SIZE=4096
        CONFIG_MEMALLOC_SLICE_MAX_COUNT=1000
        YAML_VERSION_STRING="0.2.5"
        YAML_VERSION_MAJOR=0
        YAML_VERSION_MINOR=2
        YAML_VERSION_PATCH=5
        PKGNAME="com/ck01app/wifisharehub/vpn"
        CLSNAME="WifiShareVpnService"
)

target_link_libraries(wifishare_vpn
        android
        log
        dl
)