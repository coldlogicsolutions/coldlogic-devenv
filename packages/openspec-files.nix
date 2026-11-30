# `coldlogic-openspec-files` (openspec-files.sh): generates OpenSpec's Claude
# Code skills for a checkout, as devenv.nix's coldlogic:openspec-files task.
# Its cases (openspec-files-test.sh, with a stub openspec) run against the raw
# script at build time, so a script that fails them never reaches a shell.
# They run it under pkgs.runtimeShell, as installed: pkgs.bash is the
# interactive build, which has builtins (compgen) that one lacks. The test
# with the real openspec (openspec-files-layout-test.sh) runs only in the
# gate: scripts/openspec-layout-test.nix.
# `session-shell` is the module's own, for own-checkout and the notices.
{ pkgs, session-shell }:
let
  tested =
    pkgs.runCommand "coldlogic-openspec-files-test"
      {
        nativeBuildInputs = with pkgs; [
          bash
          coreutils
          diffutils
          findutils
          git
          gnugrep
          gnused
        ];
      }
      ''
        ${pkgs.runtimeShell} ${./openspec-files-test.sh} ${./openspec-files.sh} ${./session-shell.sh}
        touch $out
      '';
in
pkgs.writeShellApplication {
  name = "coldlogic-openspec-files";
  runtimeInputs =
    (with pkgs; [
      coreutils
      git
      gnugrep
      openspec
    ])
    ++ [ session-shell ];
  # The reference makes the build depend on the tests passing.
  text = ''
    # Tested by ${tested}
  ''
  + builtins.readFile ./openspec-files.sh;
}
