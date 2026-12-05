######################
## QEMU run targets ##
######################

KEYSTONE_PORT   ?= 9821
QEMU_DBG_PORT   ?= $(shell echo $$(( $(KEYSTONE_PORT) + 1)) )
QEMU_DEBUG      := -gdb tcp::$(QEMU_DBG_PORT) -S

QEMU_MEM        ?= 2G
QEMU_SMP        ?= 1

QEMU_FLAGS := -m $(QEMU_MEM) -smp $(QEMU_SMP) -nographic \
                -machine virt,rom=$(BUILDROOT_BUILDDIR)/images/bootrom.bin \
                -bios $(BUILDROOT_BUILDDIR)/images/fw_jump.elf \
                -kernel $(BUILDROOT_BUILDDIR)/images/Image \
                -drive file=$(BUILDROOT_BUILDDIR)/images/rootfs.ext2,format=raw,id=hd0 \
                -device virtio-blk-device,drive=hd0 \
                -append "console=ttyS0 ro root=/dev/vda" \
                -device virtio-rng-pci

ifneq ($(KEYSTONE_DEBUG),)
        QEMU_FLAGS += $(QEMU_DEBUG)
endif

.PHONY: run-qemu debug-connect-qemu
run-qemu:
	$(call log,info,Starting QEMU)
	$(BUILDROOT_BUILDDIR)/host/bin/qemu-system-riscv$(KEYSTONE_BITS) $(QEMU_FLAGS)

debug-connect-qemu:
	$(call log,info,Connecting to QEMU)
	$(BUILDROOT_BUILDDIR)/host/bin/riscv$(KEYSTONE_BITS)-buildroot-linux-gnu-gdb \
                -iex "set KEYSTONE=$(KEYSTONE)" \
                -x $(KEYSTONE)/scripts/gdb/generic.cfg

######################
## GEM5 run targets ##
######################

GEM5_BINARY   ?= $(KEYSTONE)/../gem5/build/SPMP/gem5.opt
GEM5_CONFIG   := $(KEYSTONE)/mkutils/plat/gem5/keystone-fs.py
M5TERM        := $(KEYSTONE)/../gem5/util/term/m5term
GEM5_CKPT_DIR ?= $(BUILDDIR)/gem5-ckpt
GEM5_OUTDIR   ?= $(CURDIR)/m5out
GEM5_SCRIPT   ?=

$(GEM5_CKPT_DIR)/m5.cpt: $(BUILDROOT_BUILDDIR)/images/rootfs.ext2 $(BUILDROOT_BUILDDIR)/build/linux-6.1.32/vmlinux $(BUILDROOT_BUILDDIR)/images/fw_jump.elf $(BUILDROOT_BUILDDIR)/images/bootrom.bin
	mkdir -p "$(GEM5_CKPT_DIR)" "$(BUILDDIR)/m5out-ckpt"
	"$(GEM5_BINARY)" -d "$(BUILDDIR)/m5out-ckpt" "$(GEM5_CONFIG)" \
		--cpu atomic \
		--buildroot-dir "$(BUILDROOT_BUILDDIR)" \
		--save-checkpoint "$(GEM5_CKPT_DIR)"

.PHONY: checkpoint-gem5 run-gem5
checkpoint-gem5: $(GEM5_CKPT_DIR)/m5.cpt

run-gem5: $(GEM5_CKPT_DIR)/m5.cpt
ifneq ($(strip $(GEM5_SCRIPT)),)
	mkdir -p "$(GEM5_OUTDIR)"
	"$(GEM5_BINARY)" -d "$(GEM5_OUTDIR)" "$(GEM5_CONFIG)" \
		--cpu minor \
		--buildroot-dir "$(BUILDROOT_BUILDDIR)" \
		--checkpoint "$(GEM5_CKPT_DIR)" \
		--readfile "$(abspath $(GEM5_SCRIPT))"
else
	mkdir -p "$(GEM5_OUTDIR)"
	: > "$(GEM5_OUTDIR)/board.platform.terminal"
	$(MAKE) -C "$(KEYSTONE)/../gem5/util/term"
	@"$(GEM5_BINARY)" -d "$(GEM5_OUTDIR)" --listener-mode=on "$(GEM5_CONFIG)" \
		--cpu minor \
		--buildroot-dir "$(BUILDROOT_BUILDDIR)" \
		--checkpoint "$(GEM5_CKPT_DIR)" & \
	sim_pid=$$!; \
	trap 'kill "$$sim_pid" 2>/dev/null || true; wait "$$sim_pid" 2>/dev/null || true' EXIT; \
	until grep -Fq 'login:' "$(GEM5_OUTDIR)/board.platform.terminal" 2>/dev/null; do \
		if ! kill -0 "$$sim_pid" 2>/dev/null; then \
			echo "gem5 exited before login prompt"; \
			wait "$$sim_pid"; \
			exit 1; \
		fi; \
		sleep 0.2; \
	done; \
	"$(M5TERM)" localhost 3456
endif
