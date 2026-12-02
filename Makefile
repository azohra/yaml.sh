AWK_MODULES := $(sort $(wildcard src/awk/*.awk))
CORE_SHELL_SCRIPTS := ysh _static/_www/install $(sort $(wildcard build/*.sh))
TEST_SHELL_SCRIPTS := $(sort $(wildcard test/*.sh) $(wildcard bench/*.sh)) test/toml-test-decoder test/toml-test-encoder test/fault-bin/mv test/fault-bin/awk
INSTALL_DIR=/usr/local/bin
RELEASE_VERSION ?= dev

.DELETE_ON_ERROR:

.PHONY: lint test docs-check public-contract operator-manifest conformance toml-conformance schema-conformance json-patch-conformance differential fuzz presentation parser-boundaries adversarial benchmark scale all install uninstall clean

all: ysh lint test docs-check

.PHONY: build .release/ysh
build: .release/ysh
	@./build/site.sh

ysh .release/ysh: src/ysh.sh $(AWK_MODULES) src/diff.awk Makefile build/shbuilder.awk
	@echo "👷 Building"
	@mkdir -p $(@D)
	@tmp=$@.tmp.$$$$; trap 'rm -f "$$tmp"' 0; awk -v release_version="$(RELEASE_VERSION)" -v awk_modules="$(AWK_MODULES)" -v diff_module=src/diff.awk -f build/shbuilder.awk src/ysh.sh > "$$tmp" && chmod 755 "$$tmp" && mv -f "$$tmp" $@

lint: ysh
	@echo "👖 Linting"
	@for script in $(CORE_SHELL_SCRIPTS); do sh -n "$$script" || exit 1; done
	@shellcheck $(CORE_SHELL_SCRIPTS)
	@shellcheck -e SC2016 $(TEST_SHELL_SCRIPTS)

test: ysh
	@echo "🔬 Testing"
	@./test/test.sh
	@./test/workflows.sh
	@./test/parser-boundaries.sh
	@./test/public-contract.sh

docs-check: ysh
	@echo "📚 Checking static documentation"
	@./test/docs.sh
	@./test/guidance.sh
	@./test/operator-manifest.sh
	@node --check _static/_www/js/site.js
	@node --check _static/_www/docs/docs.js

operator-manifest: ysh
	@echo "🧾 Auditing the operator surface"
	@./test/operator-manifest.sh

public-contract: ysh
	@echo "📜 Auditing the public contract"
	@./test/public-contract.sh

conformance: ysh
	@echo "🧭 Measuring YAML conformance"
	@./test/conformance.sh

toml-conformance: ysh
	@echo "🍅 Measuring TOML 1.0 conformance"
	@./test/toml-conformance.sh

schema-conformance: ysh
	@echo "📐 Measuring JSON Schema 2020-12 focused conformance"
	@./test/schema-conformance.sh

json-patch-conformance: ysh
	@echo "🩹 Measuring RFC 6902 conformance"
	@./test/json-patch-conformance.sh

differential: ysh
	@echo "⚖️  Comparing with yq"
	@./test/differential.sh

fuzz: ysh
	@echo "🧬 Running deterministic properties"
	@./test/fuzz.sh

presentation: ysh
	@echo "🎨 Exercising presentation mutations"
	@./test/presentation-matrix.sh

parser-boundaries: ysh
	@echo "🚧 Auditing parser boundaries"
	@./test/parser-boundaries.sh

adversarial: ysh
	@echo "🛡️  Exercising resource limits"
	@./test/adversarial.sh

benchmark: ysh
	@echo "⏱️  Measuring parser and query throughput"
	@./bench/benchmark.sh

scale: ysh
	@echo "📏 Verifying the scale contract"
	@./bench/scale.sh

install: ysh
	@echo "📦 Installing ysh"
	@mkdir -p $(INSTALL_DIR)
	@cp ysh $(INSTALL_DIR)/ysh
	@chmod 755 $(INSTALL_DIR)/ysh

uninstall:
	@echo "🗑️  Uninstalling ysh"
	@rm -f $(INSTALL_DIR)/ysh

clean:
	@rm -rf ysh .release
