add_keystone_package(${BENCH_TARGET}-package
  ${BENCH_PKG}
  ${BENCH_SCRIPT}
  ${BENCH_DEPS})

add_dependencies(${BENCH_TARGET}-package beebs-eyrie ${BENCH_TARGET} ${HOST_BIN})
add_dependencies(examples ${BENCH_TARGET}-package)
