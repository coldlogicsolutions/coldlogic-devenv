# Where a session's devenv keeps its runtime dirs, relative to HOME, which only
# the scripts know, at run time. The one definition: devenv-wrapper.nix and
# devenv.nix pass it to devenv-wrapper.sh and runtime-dir-restore.sh.
# scripts/check.sh spells the path out on purpose, so a change here fails the
# gate until that is changed too. The sandbox's allowWrite must cover it.
".cache/devenv/run"
