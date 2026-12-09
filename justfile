# Everything CI runs, in order.
check: fmt-check lint test build

fmt:
    stylua src tests

fmt-check:
    stylua --check src tests

lint:
    selene src

test:
    lune run tests/run

build:
    mkdir -p build
    rojo build -o build/place.rbxl

# Live-sync into Studio (Windows, with the Rojo plugin installed).
serve:
    rojo serve
