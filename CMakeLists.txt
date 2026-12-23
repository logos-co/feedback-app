cmake_minimum_required(VERSION 3.14)
project(FeedbackUiPlugin LANGUAGES CXX)

if(DEFINED ENV{LOGOS_MODULE_BUILDER_ROOT})
    include($ENV{LOGOS_MODULE_BUILDER_ROOT}/cmake/LogosModule.cmake)
else()
    message(FATAL_ERROR "LogosModule.cmake not found. Set LOGOS_MODULE_BUILDER_ROOT (nix provides it).")
endif()

file(READ "${CMAKE_CURRENT_SOURCE_DIR}/metadata.json" METADATA_JSON)
string(JSON MODULE_NAME GET ${METADATA_JSON} name)

# The backend runs as the core module feedback_ui_backend ("backend": "module"). repc generates the
# replica glue from the .rep; modules().feedback_core comes from contracts/feedback_core.lidl.
logos_module(
    NAME ${MODULE_NAME}
    REP_FILE src/feedback_ui.rep
    SOURCES
        src/FeedbackUiBackend.h
        src/FeedbackUiBackend.cpp
        src/ResponseState.h
        src/ResponseState.cpp
    INCLUDE_DIRS
        src
)
