prefix = /usr
CC = vinix-cc
# Git 2.47 uses thread_local as a struct tag, which is a keyword in C23.
CFLAGS = -O2 -std=gnu17
# libcurl's OpenSSL dependency must resolve in the same target SDK as libcurl.
LDFLAGS += -Wl,--sysroot=$(VPAC_MAKEPKG_ROOT) -L$(VPAC_MAKEPKG_ROOT)/usr/lib -Wl,-rpath-link,$(VPAC_MAKEPKG_ROOT)/usr/lib
INSTALL_SYMLINKS = YesPlease
USE_LIBPCRE2 = YesPlease
NO_GETTEXT = YesPlease
NO_PYTHON = YesPlease
NO_PERL = YesPlease
NO_TCLTK = YesPlease
NO_SVN_TESTS = YesPlease
ICONV_OMITS_BOM = YesPlease
NO_REGEX = YesPlease
NO_SYS_POLL_H = YesPlease
