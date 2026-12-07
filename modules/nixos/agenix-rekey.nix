# agenix-rekey configuration for automatic secret rekeying
{
  config,
  flake,
  lib,
  ...
}:
let
  inherit (flake) inputs self;
in
{
  imports = [
    inputs.agenix-rekey.nixosModules.default
  ];

  age.rekey = {
    # The private half is in 1Password, and modules/flake-parts/agenix-rekey.nix
    # takes care of decrypting with it.
    extraEncryptionPubkeys = [ (lib.fileContents (self + "/secrets/master.pub")) ];

    # Store rekeyed secrets locally per-host
    storageMode = "local";
    localStorageDir = lib.mkDefault (self + "/secrets/rekeyed/${config.networking.hostName}");

    # Host pubkey must be set per-host in configurations/nixos/<host>/default.nix:
    # age.rekey.hostPubkey = ./age.pub;
  };
}
