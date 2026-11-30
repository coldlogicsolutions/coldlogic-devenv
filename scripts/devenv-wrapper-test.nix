# The `devenv` wrapper, built with its test cases. Build it with
#
#   nix build --impure --no-link --print-out-paths -f scripts/devenv-wrapper-test.nix
#
# scripts/check.sh does, for its `runtime dir` steps: CI runs the gate with no
# devenv shell around it, so the wrapper isn't on PATH there. From the nixpkgs
# revision devenv.lock pins, the same as scripts/check-tools.nix.
import ../packages/devenv-wrapper.nix { pkgs = import ./pinned-nixpkgs.nix; }
