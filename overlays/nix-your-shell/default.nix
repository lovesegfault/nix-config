# Adds --rom, which works like --nom.
# TODO: drop once https://github.com/mercury/nix-your-shell/issues/124 is done.
_: prev: {
  nix-your-shell = prev.nix-your-shell.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./rom.patch ];
  });
}
