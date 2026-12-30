BLOOD ?= $(or $(shell command -v blood 2>/dev/null),$(HOME)/.blood/bin/blood)
FUZZ ?= 200

.NOTPARALLEL:
.PHONY: all check lint test test-release fuzz bench clean

all: check lint test test-release

check:
	$(BLOOD) check

lint:
	$(BLOOD) lint

test:
	$(BLOOD) test

test-release:
	$(BLOOD) test --release

fuzz:
	$(BLOOD) test --fuzz $(FUZZ)

bench:
	$(BLOOD) bench

clean:
	rm -rf build
