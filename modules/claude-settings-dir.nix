# Where the Claude Code settings link points: a regular file in a store
# directory of its own, not a file directly in the store. For a settings
# file that is a symlink, Claude Code resolves it, lists the directory the
# target is in and watches that directory; devenv's own target is a file
# directly in the store, so that directory was the whole store (#157).
#
# Imported by every module here that generates the settings (devenv.nix's
# developer profile). It reads the entry's `format` and `data`, internal
# options of devenv's src/modules/files.nix (read at rev e874a14), which
# sets `file` from them at plain priority. Nothing that feeds the settings
# (a hook command, claude.code.env) may read this entry's `file`: it would
# recurse.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  path = config.claude.code.settingsPath;
  # Read only where claude.code is enabled: devenv's claude.nix defines the
  # entry under the same condition.
  entry = config.files.${path};
  # What devenv would link: the same call files.nix makes.
  generated = entry.format.generate path entry.data;
  # A copy, never a link: a link here (ln -s, linkFarm, symlinkJoin) would
  # resolve back to a file directly in the store.
  settingsDir = pkgs.runCommand "claude-settings" { } ''
    mkdir "$out"
    cp -L ${generated} "$out/settings.json"
    if [ -L "$out/settings.json" ] || [ ! -f "$out/settings.json" ]; then
      echo "coldlogic: $out/settings.json must be a regular file, not a link: a link resolves back to a file directly in the store (#157)" >&2
      exit 1
    fi
    cmp ${generated} "$out/settings.json"
  '';
  expected = "${settingsDir}/settings.json";
  target = toString entry.file;
  linked = (entry.copyMode or "symlink") == "symlink";
in
{
  # The condition is on `files`, not on `file`, so nothing is defined where
  # claude.code is off; and it is never a test of `config.files`' names,
  # which this definition is part of. mkForce: files.nix's own definition
  # of `file` has plain priority.
  files = lib.mkIf config.claude.code.enable {
    ${path}.file = lib.mkForce expected;
  };

  # Fails the shell's evaluation, so the gate's shell builds, when the
  # override above is lost or outranked. Of the evaluated target, not the
  # link on disk: a session's worktree may have no settings link.
  assertions = lib.optional config.claude.code.enable {
    assertion = !linked || target == expected;
    message = "coldlogic: the settings link ${path} targets ${target}, not ${expected}, the one file in a store directory of its own; every Claude Code session would list and watch the target's directory, which for a file directly in ${builtins.storeDir} is the whole store (#157)";
  };
}
