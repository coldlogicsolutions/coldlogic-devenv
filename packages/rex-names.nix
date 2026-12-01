# `coldlogic-rex-names` (rex-names.sh), the hooks that name the Rex session
# after the project and the Rex tab after the stage of the work (#178). Its
# test cases (rex-names-test.sh) run against the raw script at build time, with
# a stand-in for `rex`.
#
# `rex` is not an input: it is the user's, found on the PATH the hooks inherit.
# No bashOptions: writeShellApplication's default sets errexit, and a hook must
# exit 0 whatever fails.
{ pkgs }:
let
  tools = with pkgs; [
    coreutils
    findutils
    git
    jq
  ];
  tested =
    pkgs.runCommand "coldlogic-rex-names-test"
      {
        nativeBuildInputs = [
          pkgs.bash
          # The tests compare trees and read logs with these.
          pkgs.diffutils
          pkgs.gnugrep
          pkgs.gnused
        ]
        ++ tools;
      }
      ''
        bash ${./rex-names-test.sh} ${./rex-names.sh}
        touch $out
      '';
in
pkgs.writeShellApplication {
  name = "coldlogic-rex-names";
  runtimeInputs = tools;
  bashOptions = [ ];
  # The reference makes the build depend on the tests passing.
  text = ''
    # Tested by ${tested}
  ''
  + builtins.readFile ./rex-names.sh;
}
