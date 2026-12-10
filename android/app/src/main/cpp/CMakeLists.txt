cmake_minimum_required(VERSION 3.10)
project(fasttext_bridge)

add_library(fasttext_bridge SHARED fasttext_bridge.cpp)

find_library(log-lib log)

target_link_libraries(fasttext_bridge ${log-lib})

# 16 KB memory pages (Android 15+): align LOAD segments explicitly as well.
target_link_options(fasttext_bridge PRIVATE
  -Wl,-z,max-page-size=16384
  -Wl,-z,common-page-size=16384)
