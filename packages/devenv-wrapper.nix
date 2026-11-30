# `devenv` (devenv-wrapper.sh), which the developer shell puts on PATH ahead
# of the developer's own: in a Claude Code session it moves devenv's runtime
# dir to the base runtime-base.nix names, which the sandbox can write, for
# devenv alone (#163). Its test cases (devenv-wrapper-test.sh) run against the raw scripts
# at build time, with the raw session-shell.sh and the fragment that puts the
# session's own value back (runtime-dir-restore.sh), so a wrapper that fails
# them never reaches a shell.
#
# No runtimeInputs: writeShellApplication exports them onto PATH, and
# everything devenv starts would inherit that PATH. mkdir, chmod and
# coldlogic-session-shell are named by their store paths instead. No nix
# devenv either: the real one is the developer's own, on PATH, with its
# evaluation cache.
{
  pkgs,
  session-shell ? import ./session-shell.nix { inherit pkgs; },
}:
let
  tested =
    pkgs.runCommand "coldlogic-devenv-wrapper-test"
      {
        nativeBuildInputs = with pkgs; [
          bash
          coreutils
        ];
      }
      ''
        bash ${./devenv-wrapper-test.sh} ${./devenv-wrapper.sh} ${./session-shell.sh} ${./runtime-dir-restore.sh}
        touch $out
      '';
  app = pkgs.writeShellApplication {
    name = "coldlogic-devenv-wrapper";
    runtimeInputs = [ ];
    # The reference makes the build depend on the tests passing.
    text = ''
      # Tested by ${tested}
      mkdir_bin=${pkgs.coreutils}/bin/mkdir
      chmod_bin=${pkgs.coreutils}/bin/chmod
      session_shell_bin=${session-shell}/bin/coldlogic-session-shell
      runtime_base=${pkgs.lib.escapeShellArg (import ./runtime-base.nix)}
    ''
    + builtins.readFile ./devenv-wrapper.sh;
  };
in
# One name on PATH: `devenv`.
pkgs.runCommand "coldlogic-devenv" { } ''
  mkdir -p $out/bin
  ln -s ${app}/bin/coldlogic-devenv-wrapper $out/bin/devenv
''
