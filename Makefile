.PHONY: check build app run clean

check:
	./scripts/check.sh

build:
	swift build

app:
	./scripts/build-app.sh

run:
	./scripts/run-debug.sh

clean:
	swift package clean
	rm -rf dist
