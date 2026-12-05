export SHELL    := /bin/bash
export TERM     := xterm-256color

# Keystone configuration
export KEYSTONE                 ?= $(dir $(abspath $(firstword $(MAKEFILE_LIST))))
export KEYSTONE_BUILDROOT       ?= $(KEYSTONE)/../buildroot
export KEYSTONE_BR2_EXT         ?= $(KEYSTONE)/overlays

export KEYSTONE_DRIVER          ?= $(KEYSTONE)/linux-keystone-driver
export KEYSTONE_EXAMPLES        ?= $(KEYSTONE)/examples
export KEYSTONE_RUNTIME         ?= $(KEYSTONE)/runtime
export KEYSTONE_SDK             ?= $(KEYSTONE)/sdk
export KEYSTONE_BOOTROM         ?= $(KEYSTONE)/bootrom
export KEYSTONE_SM              ?= $(KEYSTONE)/sm

export BUILDDIR                 ?= $(KEYSTONE)/build-$(KEYSTONE_PLATFORM)$(KEYSTONE_BITS)
export BUILDROOT_BUILDDIR       ?= $(BUILDDIR)/buildroot.build

export KEYSTONE_PLATFORM        ?= generic
export KEYSTONE_BITS            ?= 64

include mkutils/args.mk
include mkutils/log.mk

BUILDROOT_CONFIGFILE    ?= riscv$(KEYSTONE_BITS)_$(KEYSTONE_PLATFORM)_defconfig
EXTERNALS               := keystone

BUILDROOT_MAKEFLAGS     := -C $(KEYSTONE_BUILDROOT) O=$(BUILDROOT_BUILDDIR)
BUILDROOT_MAKEFLAGS     += BR2_EXTERNAL=$(call SEPERATE_LIST,:,$(addprefix $(KEYSTONE_BR2_EXT)/,$(EXTERNALS)))

.PHONY: all build
all: buildroot
build: buildroot

$(BUILDDIR):
	mkdir -p $@

$(BUILDROOT_BUILDDIR): $(BUILDDIR)
	mkdir -p $@

BUILDROOT_CCACHE ?= $(HOME)/.buildroot-ccache
$(BUILDROOT_BUILDDIR)/.config: $(KEYSTONE_BR2_EXT)/keystone/configs/$(BUILDROOT_CONFIGFILE) $(KEYSTONE_BR2_EXT)/keystone/configs/linux64-defconfig | $(BUILDROOT_BUILDDIR)
	$(call log,info,Configuring Buildroot with $(BUILDROOT_CONFIGFILE))
	$(MAKE) $(BUILDROOT_MAKEFLAGS) $(BUILDROOT_CONFIGFILE)
	echo "BR2_CCACHE_DIR=\"$(BUILDROOT_CCACHE)\"" >> $(BUILDROOT_BUILDDIR)/.config

BUILDROOT_TARGET        ?= all

.PHONY: buildroot clean
buildroot: $(BUILDROOT_BUILDDIR)/.config
	$(call log,info,Building Buildroot)
	set -o pipefail ; $(MAKE) $(BUILDROOT_MAKEFLAGS) $(BUILDROOT_TARGET) 2>&1 | \
            tee $(BUILDDIR)/build.log | LC_ALL=C grep -of scripts/grep.patterns

clean:
	$(MAKE) $(BUILDROOT_MAKEFLAGS) clean

.PHONY: buildroot-configure
buildroot-configure: $(BUILDROOT_BUILDDIR)/.config
	$(call log,info,Configuring Buildroot)
	$(MAKE) $(BUILDROOT_MAKEFLAGS) menuconfig
	$(call log,debug,Saving new defconfig)
	$(MAKE) $(BUILDROOT_MAKEFLAGS) savedefconfig

.PHONY: linux-configure
linux-configure: $(BUILDROOT_BUILDDIR)/.config
	$(call log,info,Configuring Linux)
	$(MAKE) $(BUILDROOT_MAKEFLAGS) linux-menuconfig
	$(call log,debug,Saving new defconfig)
	$(MAKE) $(BUILDROOT_MAKEFLAGS) linux-savedefconfig
	LINUX_BUILDDIR=$$($(MAKE) -s KEYSTONE_LOG_LEVEL=$(LOG_FATAL) $(BUILDROOT_MAKEFLAGS) linux-show-info | jq -r '.linux|.build_dir') ; \
            LINUX_CONFIGFILE=$$(cat $(KEYSTONE_BR2_EXT)/keystone/configs/$(BUILDROOT_CONFIGFILE) | grep BR2_LINUX_KERNEL_CUSTOM_CONFIG_FILE | \
                                    awk -F'=' '{ print $$2 }' | sed 's;$$(BR2_EXTERNAL_KEYSTONE_PATH);$(KEYSTONE_BR2_EXT)/keystone;g' | tr -d '"'); \
            mv "$(BUILDROOT_BUILDDIR)/$$LINUX_BUILDDIR/defconfig" "$$LINUX_CONFIGFILE"

-include mkutils/plat/$(KEYSTONE_PLATFORM)/run.mk
