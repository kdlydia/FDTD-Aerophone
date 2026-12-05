cmake_minimum_required(VERSION 3.28)

project(FDTDAerophone VERSION 0.0.1)

# Shared dependencies live outside this folder, in ../external.
# add_subdirectory needs an explicit build directory for paths outside the source tree.
set(EXTERNAL_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../external)

add_subdirectory(${EXTERNAL_DIR}/JUCE ${CMAKE_BINARY_DIR}/external/JUCE)

set(BUILD_TESTING OFF CACHE BOOL "" FORCE)
set(EIGEN_BUILD_DOC OFF CACHE BOOL "" FORCE)
set(EIGEN_BUILD_PKGCONFIG OFF CACHE BOOL "" FORCE)
add_subdirectory(${EXTERNAL_DIR}/eigen ${CMAKE_BINARY_DIR}/external/eigen SYSTEM)

add_subdirectory(src)
