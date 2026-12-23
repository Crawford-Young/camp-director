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

# Four headless players (three of them in two buying orders) through six seasons of the real server code. Hours: not in check.
season-bots *args:
    lune run tests/bots/run {{args}}

build:
    rojo build -o place.rbxl

# Draws the camp without Studio (Linux, needs Playwright): build/look/index.html and a picture from each viewpoint.
# Four scenes, or one: just look 3 21.5 full (season, hour, and a full camp).
look *scene:
    node tools/look/look.mjs all {{scene}}

# The page alone, which needs no browser.
look-page:
    node tools/look/look.mjs page

# One picture: just look-at "40,30,-200" "33,67,-268" 3 21.5 full. "x,z" is a player's eye over the ground there. Keep
# the quotes: PowerShell takes bare commas for a list. Also --no-labels, --boxes (labels' edges), --unseen (invisible
# parts), --bright.
look-at from to *rest:
    node tools/look/look.mjs at "{{from}}" "{{to}}" {{rest}}

# Live-sync into Studio (Windows, with the Rojo plugin installed).
serve:
    rojo serve
