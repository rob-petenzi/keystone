######################
## QEMU run targets ##
######################

KEYSTONE_PORT   ?= 9821
QEMU_DBG_PORT   ?= $(shell echo $$(( $(KEYSTONE_PORT) + 1)) )
QEMU_DEBUG      := -gdb tcp::$(QEMU_DBG_PORT) -S

QEMU_MEM        ?= 2G
QEMU_SMP        ?= 4


QEMU_FLAGS := -m $(QEMU_MEM) -smp $(QEMU_SMP) -nographic \
                -machine virt,rom=$(BUILDROOT_BUILDDIR)/images/bootrom.bin \
                -bios $(BUILDROOT_BUILDDIR)/images/fw_jump.elf \
                -kernel $(BUILDROOT_BUILDDIR)/images/Image \
                -drive file=$(BUILDROOT_BUILDDIR)/images/rootfs.ext2,format=raw,id=hd0 \
                -device virtio-blk-device,drive=hd0 \
                -append "console=ttyS0 ro root=/dev/vda" \
                -netdev user,id=net0,net=192.168.100.1/24,dhcpstart=192.168.100.128,hostfwd=tcp::$(KEYSTONE_PORT)-:22 \
                -device virtio-net-device,netdev=net0 \
                -device virtio-rng-pci \

ifneq ($(KEYSTONE_DEBUG),)
        QEMU_FLAGS += $(QEMU_DEBUG)
endif

.PHONY: run-qemu
run-qemu:
	$(call log,info,Starting QEMU)
	$(BUILDROOT_BUILDDIR)/host/bin/qemu-system-riscv$(KEYSTONE_BITS) $(QEMU_FLAGS)

.PHONY: debug-connect-qemu
debug-connect-qemu:
	$(call log,info,Connecting to QEMU)
	$(BUILDROOT_BUILDDIR)/host/bin/riscv$(KEYSTONE_BITS)-buildroot-linux-gnu-gdb \
                -iex "set KEYSTONE=$(KEYSTONE)" \
                -x $(KEYSTONE)/scripts/gdb/generic.cfg

######################
## GEM5 run targets ##
######################

# gem5 needs to be cloned alongside keystone, they need to be in the same parent repo
GEM5_BINARY ?= $(KEYSTONE)/../gem5/build/SPMP/gem5.opt
GEM5_CONFIG := $(KEYSTONE)/mkutils/plat/gem5/keystone-fs.py
M5TERM := $(KEYSTONE)/../gem5/util/term/m5term

.PHONY: run-gem5
run-gem5:
	rm -rf m5out/
	$(MAKE) -C "$(KEYSTONE)/../gem5/util/term"
	# Stop gem5 on disconnect; attach after the Buildroot banner.
	@$(GEM5_BINARY) --listener-mode=on $(GEM5_CONFIG) \
		--buildroot-dir "$(BUILDROOT_BUILDDIR)" & \
	sim_pid=$$!; \
	trap 'kill "$$sim_pid" 2>/dev/null || true; wait "$$sim_pid" 2>/dev/null || true' EXIT; \
	until grep -Fq 'Welcome to Buildroot' m5out/board.platform.terminal 2>/dev/null; do \
		if ! kill -0 "$$sim_pid" 2>/dev/null; then \
			echo "gem5 exited before Buildroot started"; \
			wait "$$sim_pid"; \
			exit 1; \
		fi; \
		sleep 0.2; \
	done; \
	"$(M5TERM)" localhost 3456
