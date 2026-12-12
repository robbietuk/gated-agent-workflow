# Import boundaries (Python, fast)

- **Adds:** an import-linter config with two contracts: layers `ui -> services -> device`, and "UI must not
  import device code directly". File: [`.importlinter`](.importlinter).
- **Layer:** fast, `lint-imports` in `LINT_CMD` (seconds; it builds the import graph once).
- **Retro keys it answers:** `review:` keys about layering, the UI reaching into drivers, circular imports.
- **Hazard it helps with:** a screen that reads the device directly skips the service that validates the
  value and raises the alarm.

**Agent-facing message:** the contract name is the message, so write it as the instruction:
"UI must not import device or driver code directly; go through monitor.services". import-linter prints
it with the offending import chain and line.

**Proof:** in `bad/`, `PYTHONPATH=. lint-imports ../.importlinter` breaks the contract
(`monitor.ui.screen -> monitor.device.driver (l.2)`); in `good/` both contracts are kept.

**Adopt:** rename `monitor` and the layers to your packages. Tests sit outside the package and may import
anything. A legacy import that cannot move yet goes in `ignore_imports` with a cleanup work item.
