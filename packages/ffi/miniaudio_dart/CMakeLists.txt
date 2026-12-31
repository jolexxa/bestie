cmake_minimum_required(VERSION 3.21)
project(bestie_miniaudio LANGUAGES C)

configure_file("${MINIAUDIO_HEADER}" "${CMAKE_CURRENT_BINARY_DIR}/miniaudio.c" COPYONLY)
add_library(bestie_miniaudio SHARED "${CMAKE_CURRENT_BINARY_DIR}/miniaudio.c")
target_compile_definitions(bestie_miniaudio PRIVATE
    MINIAUDIO_IMPLEMENTATION MA_DLL MA_NO_ENGINE MA_NO_RESOURCE_MANAGER
    MA_NO_NODE_GRAPH MA_NO_ENCODING MA_NO_DECODING MA_NO_NULL)
target_link_libraries(bestie_miniaudio PRIVATE "${CALLBACK_ARCHIVE}")
file(STRINGS "exports.txt" EXPORTS)
foreach(symbol IN LISTS EXPORTS)
    if(MSVC)
        target_link_options(bestie_miniaudio PRIVATE "/EXPORT:${symbol}")
    elseif(APPLE)
        target_link_options(bestie_miniaudio PRIVATE "-Wl,-u,_${symbol}")
    else()
        target_link_options(bestie_miniaudio PRIVATE "-Wl,--undefined=${symbol}")
    endif()
endforeach()

if(MSVC)
    target_link_libraries(bestie_miniaudio PRIVATE ws2_32 bcrypt advapi32 userenv ntdll synchronization ole32)
elseif(APPLE)
    set_target_properties(bestie_miniaudio PROPERTIES INSTALL_NAME_DIR "@rpath" BUILD_WITH_INSTALL_NAME_DIR ON)
    target_link_libraries(bestie_miniaudio PRIVATE
        "-framework CoreFoundation" "-framework CoreAudio" "-framework AudioToolbox"
        "-framework Security" "-framework AVFoundation" objc)
else()
    target_link_libraries(bestie_miniaudio PRIVATE m pthread dl)
endif()
install(TARGETS bestie_miniaudio LIBRARY DESTINATION . RUNTIME DESTINATION .)
