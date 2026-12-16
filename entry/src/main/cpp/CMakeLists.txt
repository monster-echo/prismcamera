cmake_minimum_required(VERSION 3.5.0)
project(PrismCamNative)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

include_directories(${CMAKE_CURRENT_SOURCE_DIR})
include_directories(${CMAKE_CURRENT_SOURCE_DIR}/third_party/ncnn/include)

add_library(prismcam SHARED
    napi_init.cpp
)

# ncnn's prebuilt archive uses OpenMP. Link the NDK's static OpenMP runtime so the
# HAP does not need a bundled libomp.so or a device-provided OpenMP library.
get_filename_component(PRISM_LLVM_BIN "${CMAKE_CXX_COMPILER}" DIRECTORY)
get_filename_component(PRISM_LLVM_ROOT "${PRISM_LLVM_BIN}" DIRECTORY)
set(PRISM_OMP_STATIC "${PRISM_LLVM_ROOT}/lib/aarch64-linux-ohos/libomp.a")
if(EXISTS "${PRISM_OMP_STATIC}")
    target_link_libraries(prismcam PUBLIC "${PRISM_OMP_STATIC}")
else()
    find_package(OpenMP REQUIRED)
    target_link_libraries(prismcam PUBLIC OpenMP::OpenMP_CXX)
endif()

target_link_libraries(prismcam PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party/ncnn/lib/arm64-v8a/libncnn.a
)

target_link_libraries(prismcam PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
    libEGL.so
    libGLESv3.so
    libnative_image.so
    libnative_window.so
    libohaudio.so
    libnative_media_core.so
    libnative_media_codecbase.so
    libnative_media_venc.so
    libnative_media_acodec.so
)
