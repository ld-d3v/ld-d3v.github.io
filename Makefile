.DEFAULT_GOAL := all
include zpw.mk
include build.mk

.PHONY: all check-deps clean

all: check-deps $(ZPW_LIB) index compile-blogs minify

check-deps:
	@scripts/check-deps.sh

clean:
	rm -rf $(DIST)
