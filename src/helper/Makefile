PROGRAM  = chdb_helper
OBJS     = $(PROGRAM).o
# override, so a CFLAGS on the command line adds to the project flags.
override CFLAGS  += -Wall -Werror -O2

ifneq ($(LIBCHDB_DIR),)
    override LDFLAGS += -L$(LIBCHDB_DIR)/lib
    override CFLAGS  += -I$(LIBCHDB_DIR)/include
else
    # Default location for chDB library releases.
    override LIBCHDB_DIR := /usr/local
endif

ifneq ($(LIBCHDB_BUILD),static)
    # Link the dynamic library.
    override LDLIBS  += -lchdb
else
    # Static compilation requires extra flags. See the Go builds for details:
    # https://github.com/chdb-io/chdb-core/tree/main/chdb/build/go-example
    OS = $(shell uname -s)
	STATIC_LIB = $(LIBCHDB_DIR)/lib/libchdb.a
    ifeq ($(OS),Linux)
        override LDFLAGS += -Wl,--whole-archive $(STATIC_LIB) -Wl,--no-whole-archive -lm -lrt -lpthread -ldl
    else ifeq ($(OS),Darwin)
        override LDFLAGS += -mmacosx-version-min=10.15 -Wl,-force_load,$(STATIC_LIB) -liconv -framework CoreFoundation -framework Security
    else
        $(error Unsupported OS "$(OS)": libchdb supports only Linux and macOS)
    endif
endif

# Define CHDB_NO_FILE_ACCESS to disable all file access via the
# --restrict_local_filesystem_access connection option.
ifneq ($(NO_FILE_ACCESS),)
CPPFLAGS += -DCHDB_NO_FILE_ACCESS=1
endif

all: $(PROGRAM)

$(OBJS): CPPFLAGS += -DHELPER_CHDB_VERSION=$(shell $(MAKE) --no-print-directory --silent chdb-version-num LIBCHDB_DIR=$(LIBCHDB_DIR) LIBCHDB_BUILD=$(LIBCHDB_BUILD))
$(OBJS): chdb_helper.c ../setup.h

# Print the CHDB_VERSION_NUMBER-compatible libchdb version number. Used to
# define HELPER_CHDB_VERSION, for older versions of chDB that don't define
# CHDB_VERSION_NUMBER.
chdb-version-num: print_version.c
	$(eval TMP := $(shell mktemp -d))
	$(CC) $(CFLAGS) $(LDFLAGS) $< -o $(TMP)/$@
	$(TMP)/$@
	$(RM) -r $(TMP)

.PHONY: clean
clean:
	rm -f $(PROGRAM) $(OBJS)
