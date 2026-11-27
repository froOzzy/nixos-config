{ pkgs, ... }:

{
  programs.lazygit = {
    enable = true;
    package = pkgs.lazygit.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        helper=pkg/gui/controllers/helpers/working_tree_helper.go
        # Closing the commit dialog already saves the draft.
        # Keep it when a commit from that dialog succeeds.
        sed -i '/^func .* handleCommit(/,/^}/ {
          s/self\.commitsHelper\.ClearPreservedCommitMessage()/\/\/ Keep the draft for the next commit./
        }' "$helper"
        grep -q 'Keep the draft for the next commit\.' "$helper"
      '';
    });
  };
}
