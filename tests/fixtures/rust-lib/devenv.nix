# Nothing of its own, except a plain enterShell fragment that records what it
# sees, for the gate's `runtime dir` step: see devenv.yaml and
# scripts/check.sh.
{ ... }:
{
  enterShell = ''
    export COLDLOGIC_FIXTURE_XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR-unset}"
  '';
}
