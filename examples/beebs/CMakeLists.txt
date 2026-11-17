set(host_bin beebs-runner)
set(host_src host.cpp)
set(eyrie_plugins "io_syscall linux_syscall env_setup")
set(eyrie_files_to_copy .options_log eyrie-rt loader.bin)

if(NOT DEFINED BEEBS_DIR)
  set(BEEBS_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../beebs")
endif()

# Eyrie runtime
add_eyrie_runtime(beebs-eyrie
  ${eyrie_plugins}
  ${eyrie_files_to_copy})

# Shared host runner
add_executable(${host_bin} ${host_src})
target_link_libraries(${host_bin} ${KEYSTONE_LIB_HOST} ${KEYSTONE_LIB_EDGE})

# BEEBS benchmarks: <name>:<relative_source_under_beebs_src>
set(beebs_benchmarks
  "bubblesort:bubblesort/bubblesort.c"
  "compress:compress/compress.c"
  "dijkstra:dijkstra/dijkstra_small.c"
  "insertsort:insertsort/insertsort.c"
  "nsichneu:nsichneu/nsichneu.c"
  "qsort:qsort/qsort.c"
  "statemate:statemate/statemate.c"
  "tarai:tarai/tarai.c"
)

set(BEEBS_BIN_DIR "${CMAKE_CURRENT_BINARY_DIR}")
set(HOST_BIN "${host_bin}")

foreach(entry IN LISTS beebs_benchmarks)
  string(REPLACE ":" ";" parts "${entry}")
  list(GET parts 0 bench_name)
  list(GET parts 1 bench_src)

  set(eapp_bin "beebs-${bench_name}")
  set(package_name "${eapp_bin}.ke")
  set(package_script "./${host_bin} ${eapp_bin} eyrie-rt loader.bin")

  add_executable(${eapp_bin}
    "${BEEBS_DIR}/src/main.c"
    "${BEEBS_DIR}/src/${bench_src}"
    support_stubs.c
  )
  target_include_directories(${eapp_bin} PRIVATE "${BEEBS_DIR}/include")
  target_link_libraries(${eapp_bin} "-static")

  set(BENCH_TARGET "${eapp_bin}")
  set(BENCH_PKG "${package_name}")
  set(BENCH_SCRIPT "${package_script}")
  set(BENCH_DEPS
    "${BEEBS_BIN_DIR}/.options_log"
    "${BEEBS_BIN_DIR}/eyrie-rt"
    "${BEEBS_BIN_DIR}/loader.bin"
    "${BEEBS_BIN_DIR}/${eapp_bin}"
    "${BEEBS_BIN_DIR}/${host_bin}"
  )
  add_subdirectory(pkg "pkg-${bench_name}")
endforeach()
