.PHONY: build run check clean

build:
	agda --compile --compile-dir=build src/Main.agda

run: build
	./build/Main

check:
	agda src/Main.agda

clean:
	rm -rf build _build
