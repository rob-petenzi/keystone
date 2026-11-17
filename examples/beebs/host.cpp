#include <cstdio>
#include <cstdint>
#include "edge/edge_call.h"
#include "host/keystone.h"

using namespace Keystone;

int
main(int argc, char** argv) {
  if (argc < 4) {
    std::printf("Usage: %s <eapp> <runtime> <loader>\n", argv[0]);
    return 1;
  }

  Enclave enclave;
  Params params;

  params.setFreeMemSize(4 * 1024 * 1024);
  params.setUntrustedSize(256 * 1024);

  if (enclave.init(argv[1], argv[2], argv[3], params) != Error::Success) {
    std::printf("[FAIL] %s: enclave.init failed\n", argv[1]);
    return 1;
  }

  enclave.registerOcallDispatch(incoming_call_dispatch);
  edge_call_init_internals(
      (uintptr_t)enclave.getSharedBuffer(), enclave.getSharedBufferSize());

  uintptr_t encl_ret = 1;
  if (enclave.run(&encl_ret) != Error::Success) {
    std::printf("[FAIL] %s: enclave.run failed\n", argv[1]);
    return 1;
  }

  if (encl_ret != 0) {
    std::printf("[FAIL] %s: enclave returned %lu\n",
                argv[1], static_cast<unsigned long>(encl_ret));
    return 1;
  }

  std::printf("[PASS] %s\n", argv[1]);
  return 0;
}
