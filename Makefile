CFLAGS ?= -O2 -Wall -Wextra -Wpedantic
build/probe: src/probe.c
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c11 $< $(LDFLAGS) -o $@
