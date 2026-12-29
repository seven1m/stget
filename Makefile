.DEFAULT_GOAL := build
.DELETE_ON_ERROR:

PLATFORM := $(shell uname -m)-$(shell uname -s | tr A-Z a-z)
ARCHIVE := natalie-nightly-$(PLATFORM).tar.gz
NATALIE := build/natalie/bin/natalie
SOURCES := $(filter-out lib/test.rb,$(wildcard lib/*.rb))
export GEM_HOME := $(CURDIR)/.gem
export GEM_PATH := $(GEM_HOME):$(CURDIR)/build/natalie/libexec/natalie/build/bundled-gems

.PHONY: build natalie test clean

build: build/stget

natalie: $(NATALIE)

$(NATALIE):
	@case "$(PLATFORM)" in arm64-darwin|x86_64-linux) ;; \
	  *) echo "No Natalie nightly for $(PLATFORM)" >&2; exit 1 ;; esac
	mkdir -p build
	curl -fsSL --retry 3 https://api.github.com/repos/natalie-lang/natalie/releases/tags/nightly -o build/nightly.json
	curl -fL --retry 3 https://github.com/natalie-lang/natalie/releases/download/nightly/$(ARCHIVE) -o build/$(ARCHIVE)
	cd build && jq -er --arg name "$(ARCHIVE)" \
	  '.assets[] | select(.name == $$name) | (.digest | ltrimstr("sha256:")) + "  " + .name' nightly.json | sha256sum -c -
	tar -xzf build/$(ARCHIVE) -C build
	$(NATALIE) --version
	rm -f build/$(ARCHIVE) build/nightly.json

.gem/.bundle: Gemfile Gemfile.lock $(NATALIE)
	BUNDLE_FROZEN=true build/natalie/bin/natalie-bundle install
	touch $@

build/stget: bin/stget $(SOURCES) completions/stget.bash completions/stget.zsh .gem/.bundle
	$(NATALIE) -c $@ "$(CURDIR)/bin/stget"

test: build/stget
	$(NATALIE) "$(CURDIR)/lib/test.rb"

clean:
	rm -rf build .gem/.bundle
