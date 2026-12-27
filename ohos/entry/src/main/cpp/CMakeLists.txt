cmake_minimum_required(VERSION 3.16)
project(lkzbox_napi)

set(CMAKE_CXX_STANDARD 17)

# 编译 HarmonyOS 7 NAPI 桥接库 liblkzbox_napi.so，
# 运行时经 dlopen 加载由 core-go/capi 编译的 liblkzbox.so。
add_library(lkzbox_napi SHARED
    lkzbox_napi.cpp
)

target_link_libraries(lkzbox_napi PUBLIC
    libace_napi.z.so
    dl
)
