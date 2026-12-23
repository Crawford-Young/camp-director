# PowerShell on Windows, so no Git Bash is needed.
set windows-shell := ["powershell.exe", "-NoLogo", "-Command"]

# Everything CI runs, in order.
check: fmt-check lint test build

fmt:
    stylua src tests tools

fmt-check:
    stylua --check src tests tools

lint:
    selene src

test:
    lune run tests/run

build:
    rojo build -o place.rbxl

# Live-sync into Studio (Windows, with the Rojo plugin installed).
serve:
    rojo serve
