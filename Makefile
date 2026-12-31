.DEFAULT_GOAL := build
.DELETE_ON_ERROR:

PLATFORM := $(shell uname -m)-$(shell uname -s | tr A-Z a-z)
ARCHIVE := natalie-nightly-$(PLATFORM).tar.gz
NATALIE := build/natalie/bin/natalie
SOURCES := $(wildcard lib/*.rb)
export GEM_HOME := $(CURDIR)/.gem
export GEM_PATH := $(GEM_HOME):$(CURDIR)/build/natalie/libexec/natalie/build/bundled-gems

.PHONY: build natalie test linux-release clean

build: build/stget

natalie: $(NATALIE)

$(NATALIE):
	@case "$(PLATFORM)" in arm64-darwin|x86_64-linux|aarch64-linux) ;; \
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

build/stget: Makefile bin/stget $(SOURCES) completions/stget.bash completions/stget.zsh .gem/.bundle
	$(NATALIE) --static-nolibc -c $@ "$(CURDIR)/bin/stget"

test: build/stget
	$(NATALIE) "$(CURDIR)/test/stget_test.rb"

# Keep host-built native gems out of the release build.
linux-release: natalie
	docker build -t stget-bookworm - < linux-release.Dockerfile
	docker run --rm --user "$$(id -u):$$(id -g)" -e HOME=/tmp -w /tmp \
	  -v "$(CURDIR):/source:ro" -v "$(CURDIR)/build:/output" stget-bookworm sh -ec '\
	    cp -r /source/Makefile /source/Gemfile* /source/bin /source/completions /source/lib /source/test .; \
	    mkdir build; ln -s /source/build/natalie build/natalie; \
	    make test; \
	    cp build/stget /output/stget'

clean:
	rm -rf build .gem/.bundle
