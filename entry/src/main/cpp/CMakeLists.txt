cmake_minimum_required(VERSION 3.5.0)
project(entry)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(entry SHARED
    napi_init.cpp
    native_player.cpp
    dsp.cpp
)

target_link_libraries(entry PUBLIC
    libace_napi.z.so
    libnative_media_avsource.so
    libnative_media_avdemuxer.so
    libnative_media_acodec.so
    libnative_media_codecbase.so
    libnative_media_core.so
    libohaudio.so
    libhilog_ndk.z.so
)
