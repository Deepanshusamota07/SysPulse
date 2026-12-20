CFLAGS ?= -O2 -Wall -Wextra -Wpedantic
build/probe: src/probe.c
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c11 $< $(LDFLAGS) -o $@

.PHONY: test
test: build/probe
	@for f in bin/syspulse lib/*.sh tests/*.sh; do bash -n "$$f" || exit 1; done
	@bash tests/run.sh
