#include <fcntl.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#include <cstdint>
#include <cstdio>
#include <string>
#include "edge/edge_call.h"
#include "host/keystone.h"

using namespace Keystone;

/**
 * Read the RISC-V hardware cycle counter via rdcycle.
 *
 * Preconditions: Counter access (CY bit) must be enabled in mcounteren and
 * scounteren for U-mode execution.
 * Returns the 64-bit cycle count.
 */
static inline uint64_t
read_cycles() {
  uint64_t cycles;
  asm volatile("rdcycle %0" : "=r"(cycles));
  return cycles;
}

/**
 * Redirect standard output to /dev/null in a child process during warm-up runs.
 *
 * Returns true on success, false if /dev/null cannot be opened or duplicated.
 */
static bool
silence_stdout() {
  int fd = open("/dev/null", O_WRONLY);
  if (fd < 0) {
    return false;
  }
  bool ok = (dup2(fd, STDOUT_FILENO) >= 0);
  close(fd);
  return ok;
}

/**
 * Execute the benchmark ELF directly as a plain Linux user-space process.
 *
 * Parameters:
 *   eapp: Path or basename of the statically linked benchmark binary.
 *   quiet: If true, suppress child stdout (used for cache warm-up).
 * Returns true if the child exits with status 0, false otherwise.
 */
static bool
run_plain_process(const char* eapp, bool quiet) {
  std::fflush(stdout);
  pid_t pid = fork();
  if (pid < 0) {
    return false;
  }
  if (pid == 0) {
    if (quiet && !silence_stdout()) {
      _exit(126);
    }
    std::string path = (eapp[0] == '/' || eapp[0] == '.') ? eapp : (std::string("./") + eapp);
    char* const args[] = {const_cast<char*>(path.c_str()), nullptr};
    execv(path.c_str(), args);
    _exit(127);
  }
  int status = 0;
  if (waitpid(pid, &status, 0) < 0) {
    return false;
  }
  return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

/**
 * Run a single Keystone enclave lifecycle (init, edge setup, run, destroy).
 *
 * Parameters:
 *   eapp: Path to the enclave application ELF.
 *   runtime: Path to the Eyrie runtime ELF.
 *   loader: Path to the enclave loader binary.
 *   measure: If true, emit creation and teardown cycle counts.
 * Returns true if enclave creation, execution (retval == 0), and teardown
 * succeed; false otherwise.
 */
static bool
run_enclave_lifecycle(
    const char* eapp, const char* runtime, const char* loader, bool measure) {
  Params params;
  params.setFreeMemSize(3 * 1024 * 1024);
  params.setUntrustedSize(256 * 1024);

  uint64_t create_start = 0;
  uint64_t create_end = 0;
  uint64_t run_start = 0;
  uint64_t teardown_start = 0;
  uint64_t teardown_end = 0;

  {
    Enclave enclave;

    if (measure) {
      create_start = read_cycles();
    }

    if (enclave.init(eapp, runtime, loader, params) != Error::Success) {
      std::printf("[FAIL] %s: enclave.init failed\n", eapp);
      return false;
    }

    enclave.registerOcallDispatch(incoming_call_dispatch);
    edge_call_init_internals(
        (uintptr_t)enclave.getSharedBuffer(), enclave.getSharedBufferSize());

    if (measure) {
      create_end = read_cycles();
    }

    uintptr_t encl_ret = 1;
    if (measure) {
      run_start = read_cycles();
    }
    if (enclave.run(&encl_ret) != Error::Success) {
      std::printf("[FAIL] %s: enclave.run failed\n", eapp);
      return false;
    }

    if (encl_ret != 0) {
      std::printf("[FAIL] %s: enclave returned %lu\n",
                  eapp, static_cast<unsigned long>(encl_ret));
      return false;
    }

    // Enclave::~Enclave() invokes destroy() on scope exit; measuring across the
    // scope boundary captures KEYSTONE_IOC_DESTROY_ENCLAVE without triggering
    // a duplicate destroy ioctl.
    if (measure) {
      teardown_start = read_cycles();
    }
  }

  if (measure) {
    teardown_end = read_cycles();
    std::printf(
        "[KEYSTONE] %s create_cycles=%lu run_start_cycles=%lu teardown_cycles=%lu\n",
        eapp,
        static_cast<unsigned long>(create_end - create_start),
        static_cast<unsigned long>(run_start),
        static_cast<unsigned long>(teardown_end - teardown_start));
    std::fflush(stdout);
  }

  return true;
}

/**
 * Execute an untimed enclave warm-up run in a child process so any per-page
 * mmap mappings and descriptors leaked by libkeystone-host are reclaimed by
 * the kernel before the measured run.
 */
static bool
run_enclave_warmup(const char* eapp, const char* runtime, const char* loader) {
  std::fflush(stdout);
  pid_t pid = fork();
  if (pid < 0) {
    return false;
  }
  if (pid == 0) {
    if (!silence_stdout()) {
      _exit(126);
    }
    bool ok = run_enclave_lifecycle(eapp, runtime, loader, false);
    _exit(ok ? 0 : 1);
  }
  int status = 0;
  if (waitpid(pid, &status, 0) < 0) {
    return false;
  }
  return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

int
main(int argc, char** argv) {
  if (argc < 4) {
    std::printf("Usage: %s <eapp> <runtime> <loader>\n", argv[0]);
    return 1;
  }

  const char* eapp = argv[1];
  const char* runtime = argv[2];
  const char* loader = argv[3];

  if (!run_plain_process(eapp, true)) {
    std::printf("[FAIL] %s: plain warm-up failed\n", eapp);
    return 1;
  }

  std::printf("[MODE] PLAIN %s\n", eapp);
  if (!run_plain_process(eapp, false)) {
    std::printf("[FAIL] %s: plain timed run failed\n", eapp);
    return 1;
  }

  if (!run_enclave_warmup(eapp, runtime, loader)) {
    std::printf("[FAIL] %s: enclave warm-up failed\n", eapp);
    return 1;
  }

  std::printf("[MODE] EAPP %s\n", eapp);
  std::fflush(stdout);
  if (!run_enclave_lifecycle(eapp, runtime, loader, true)) {
    return 1;
  }

  std::printf("[PASS] %s\n", eapp);
  std::fflush(stdout);
  return 0;
}
