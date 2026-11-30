# Runs the real `openspec init` through packages/openspec-files.sh
# (packages/openspec-files-layout-test.sh), which pins the layout it writes
# against the next upgrade (#144). Build it with
#
#   nix build --impure --no-link -L -f scripts/openspec-layout-test.nix
#
# scripts/check.sh does. The package doesn't reference it: a project builds
# the package against its own nixpkgs, whose openspec may write another
# layout, and that must not fail its shell. Its openspec, and the rest of its
# tools, come from the nixpkgs revision devenv.lock pins, the same as
# scripts/check-tools.nix.
let
  pkgs = import ./pinned-nixpkgs.nix;
in
pkgs.runCommand "coldlogic-openspec-layout-test"
  {
    nativeBuildInputs = with pkgs; [
      bash
      coreutils
      diffutils
      findutils
      git
      gnugrep
      gnused
      openspec
    ];
  }
  ''
    ${pkgs.runtimeShell} ${../packages/openspec-files-layout-test.sh} ${../packages/openspec-files.sh} ${../packages/session-shell.sh} ${pkgs.openspec} ${../packages/prune-worktrees.sh}
    touch $out
  ''
