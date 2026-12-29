.PHONY: check build test
check:
	bash -n syspulse.sh

build: check

test: check
	bash -n tests/run.sh
	bash tests/run.sh
