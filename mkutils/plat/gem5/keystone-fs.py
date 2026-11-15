"""Configure Keystone boot artifacts on the shared gem5 baseline board."""

import argparse
from pathlib import Path
from runpy import run_path

from gem5.resources.resource import (
    BootloaderResource,
    DiskImageResource,
    KernelResource,
)
from gem5.simulate.simulator import Simulator
from m5.objects import AddrRange, SimpleMemory

# Specify directory where images are stored
parser = argparse.ArgumentParser(
    description="Run Keystone on shared gem5 baseline"
)
parser.add_argument(
    "--buildroot-dir",
    type=Path,
    required=True,
    help="Directory containing Keystone boot artifacts",
)
args = parser.parse_args()

images_dir = args.buildroot_dir.resolve() / "images"
build_dir = args.buildroot_dir.resolve() / "build"
firmware_path = images_dir / "fw_jump.elf"
kernel_path = build_dir / "linux-6.1.32" / "vmlinux"
rootfs_path = images_dir / "rootfs.ext2"
bootrom_path = images_dir / "bootrom.bin"
for path in (firmware_path, kernel_path, rootfs_path, bootrom_path):
    if not path.is_file():
        parser.error(f"Missing boot artifact: {path}")

# Load the existing hyphenated filename relative to this script, not the cwd.
baseline_board_path = "gem5-baseline/baseline-board.py"
BaselineBoard = run_path(
    str(Path(__file__).resolve().parents[4] / baseline_board_path)
)["BaselineBoard"]

# ROM and DTB setup
class KeystoneBoard(BaselineBoard):
    """Add Keystone's boot ROM and reset handoff to the baseline."""
    def __init__(self, bootrom_bin: Path) -> None:
        """Map the ROM image and determine its appended DTB address."""
        super().__init__()
        rom_base = 0x1000
        rom_size = 0x40000
        binary_size = bootrom_bin.stat().st_size
        # Match the ROM linker script's four-byte DTB alignment.
        self._keystone_dtb_addr = rom_base + ((binary_size + 3) & ~3)
        self.bootrom = SimpleMemory(
            range=AddrRange(rom_base, size=rom_size),
            image_file=str(bootrom_bin),
            writeable=False,
            conf_table_reported=False,
        )
        self.bootrom.port = (
            self.get_cache_hierarchy().get_mem_side_port()
        )

    def _pre_instantiate(self, full_system=None):
        """Apply Keystone's entry point and DTB address after board setup."""
        root = super()._pre_instantiate(full_system)
        self.workload.entry_point = 0x1000
        self.workload.dtb_addr = self._keystone_dtb_addr
        return root

board = KeystoneBoard(bootrom_bin=bootrom_path)
board.set_kernel_disk_workload(
    kernel=KernelResource(local_path=str(kernel_path)),
    disk_image=DiskImageResource(
        local_path=str(rootfs_path),
        root_partition=None,
    ),
    bootloader=BootloaderResource(local_path=str(firmware_path)),
    kernel_args=["console=ttyS0", "root=/dev/vda", "ro"],
)

Simulator(board=board).run()
