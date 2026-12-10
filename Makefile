.PHONY: docs release

# The repo's checks run in GitHub Actions: .github/workflows/ci.yml.

# Rebuild docs/guide and docs/slides from their sources.
docs:
	python3 tools/build_docs.py

# Set a new version everywhere it is recorded: make release VERSION=1.2.0
release:
	bash tools/release.sh $(VERSION)
