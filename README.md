# fpga_build

This directory stores the project-local FPGA build framework.

Each project should keep its own copy of `fpga_build/` so old releases remain
rebuildable even when newer projects need different build scripts.

## Version Rule

Keep `VERSION.md` updated whenever the build framework changes.

Recommended workflow:

1. Copy `fpga_build/` from a known-good project.
2. Update `VERSION.md` if scripts are changed.
3. Record the `fpga_build` version in release notes or `manifest.md`.
4. Upgrade older projects only when needed, instead of forcing every project to use the newest scripts.

This gives each project a clear build-framework version without needing Git submodules yet.

