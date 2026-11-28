# Build the blog version from the Markdown — never a second source of truth.
#
#   make site      README.md -> site/index.html (needs pandoc)
#   make check     run every module verify
#   make tree      show the repo layout

PANDOC ?= pandoc

.PHONY: site check tree audit scan

site: site/index.html

site/index.html: README.md
	@command -v $(PANDOC) >/dev/null || { echo "pandoc missing: sudo apt install pandoc"; exit 1; }
	mkdir -p site
	$(PANDOC) README.md -o $@ \
	  --standalone --toc --toc-depth=2 \
	  --metadata title="A Surface Book, Linux, and an agent that lives in the machine" \
	  --metadata lang=en
	@echo "wrote $@"

check:
	./verify/verify-all.sh

tree:
	@find . -type f -not -path './.git/*' -not -name 'machine.md' | sort

# Refuse to publish anything that names its author or machine.
audit:
	@./tools/audit.sh

# Independent secret scanners. Both optional — install with:
#   curl -sL https://github.com/gitleaks/gitleaks/releases/latest/download/... (see README)
scan:
	@command -v gitleaks >/dev/null || { echo "gitleaks not installed — skipped"; exit 0; }
	@gitleaks git . --config .gitleaks.toml --no-banner --redact
	@command -v trufflehog >/dev/null || { echo "trufflehog not installed — skipped"; exit 0; }
	@trufflehog git "file://$$PWD" --no-update --fail || true
