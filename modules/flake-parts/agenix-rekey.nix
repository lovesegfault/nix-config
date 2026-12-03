# agenix-rekey flake-parts integration
{ inputs, self, ... }:
{
  imports = [ inputs.agenix-rekey.flakeModule ];

  perSystem =
    { pkgs, ... }:
    {
      agenix-rekey = {
        # Configure agenix-rekey with our NixOS configurations
        inherit (self) nixosConfigurations;
        # rage can't read post-quantum identities.
        agePackage = pkgs.age;
      };
    };
}
