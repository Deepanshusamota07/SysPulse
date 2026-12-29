.PHONY: build test
build:
	bash syspulse.sh --build

test: build
	bash -n syspulse.sh
	bash -n tests/run.sh
	bash tests/run.sh
