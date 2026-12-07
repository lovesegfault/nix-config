# agenix-rekey flake-parts integration
{ inputs, self, ... }:
{
  imports = [ inputs.agenix-rekey.flakeModule ];

  perSystem =
    { lib, pkgs, ... }:
    {
      agenix-rekey = {
        # Configure agenix-rekey with our NixOS configurations
        inherit (self) nixosConfigurations;
        # Takes the master key from the environment, so that it only ever has to
        # be stored in 1Password. Where there's no `op`, paste it:
        #   read -rs AGENIX_MASTER_KEY && export AGENIX_MASTER_KEY
        #   agenix rekey -a
        # Elsewhere:
        #   AGENIX_MASTER_KEY=op://<vault>/<item>/<field> op run -- agenix rekey -a
        agePackage = pkgs.writeShellApplication {
          name = "age";
          text = ''
            age=${lib.getExe' pkgs.age "age"}
            if [[ "''${1-}" != -d ]]; then
              exec "$age" "$@"
            fi
            if [[ -z "''${AGENIX_MASTER_KEY-}" ]]; then
              echo "Set AGENIX_MASTER_KEY to the master key from 1Password." >&2
              exit 1
            fi
            exec "$age" -d -i <(printf '%s\n' "$AGENIX_MASTER_KEY") "''${@:2}"
          '';
        };
      };
    };
}
