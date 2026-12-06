#include <stdint.h>
#include <stdio.h>
#include "support.h"

/* Guard padding isolates timing state from upstream qsort.c's 1-indexed arr[20] write. */
static volatile uint64_t timing_guard_lo[8];
static uint64_t start_cycles;
static uint64_t split_cycles;
static uint64_t end_cycles;
static volatile uint64_t timing_guard_hi[8];

/**
 * Read the RISC-V hardware cycle counter via rdcycle.
 *
 * Preconditions: Counter access (CY bit) must be enabled in mcounteren and
 * scounteren for U-mode execution.
 * Returns the 64-bit cycle count.
 */
static inline uint64_t read_cycles(void) {
  uint64_t cycles;
  asm volatile("rdcycle %0" : "=r"(cycles));
  return cycles;
}

void initialise_board(void) {}

void start_trigger(void) {
  start_cycles = read_cycles();
}

void split_trigger(void) {
  split_cycles = read_cycles();
}

void stop_trigger(void) {
  end_cycles = read_cycles();
  int iters = benchmark_iters();
  uint64_t first_touch = split_cycles - start_cycles;
  uint64_t steady = (iters > 1) ? (end_cycles - split_cycles) : 0;
  printf("[BEEBS] iters=%d start_cycles=%lu split_cycles=%lu end_cycles=%lu "
         "first_touch_cycles=%lu steady_cycles=%lu bench_cycles=%lu\n",
         iters,
         (unsigned long)start_cycles,
         (unsigned long)split_cycles,
         (unsigned long)end_cycles,
         (unsigned long)first_touch,
         (unsigned long)steady,
         (unsigned long)(end_cycles - start_cycles));
  fflush(stdout);
}
