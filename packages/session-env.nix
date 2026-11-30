# `coldlogic-session-env` (session-env.sh), the SessionStart hook that puts the
# `devenv` wrapper's directory first on a session's PATH, through
# CLAUDE_ENV_FILE (#163). Its test cases (session-env-test.sh) run against the
# raw script at build time.
#
# It also makes the base of a session's runtime dirs (runtime-base.nix). No
# runtimeInputs: mkdir, chmod and timeout are named by their store paths. No
# bashOptions: writeShellApplication's default sets errexit, and the hook must
# exit 0 whatever fails.
#
# devenv-wrapper: the package whose bin directory goes on PATH
# (devenv-wrapper.nix).
{ pkgs, devenv-wrapper }:
let
  tested =
    pkgs.runCommand "coldlogic-session-env-test"
      {
        nativeBuildInputs = with pkgs; [
          bash
          coreutils
        ];
      }
      ''
        bash ${./session-env-test.sh} ${./session-env.sh}
        touch $out
      '';
in
pkgs.writeShellApplication {
  name = "coldlogic-session-env";
  runtimeInputs = [ ];
  bashOptions = [ ];
  # The reference makes the build depend on the tests passing.
  text = ''
    # Tested by ${tested}
    wrapper_dir=${devenv-wrapper}/bin
    mkdir_bin=${pkgs.coreutils}/bin/mkdir
    chmod_bin=${pkgs.coreutils}/bin/chmod
    timeout_bin=${pkgs.coreutils}/bin/timeout
    runtime_base=${pkgs.lib.escapeShellArg (import ./runtime-base.nix)}
  ''
  + builtins.readFile ./session-env.sh;
}
