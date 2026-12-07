{ config, pkgs, ... }:
{
  age.secrets.acme.rekeyFile = ../../../secrets/acme.age;

  environment.persistence."/nix/state".directories = [
    {
      directory = "/var/lib/acme";
      user = "acme";
      group = "acme";
    }
  ];

  security.acme = {
    acceptTerms = true;
    defaults = {
      email = "bernardo@meurer.org";
      environmentFile = config.age.secrets.acme.path;
      dnsProvider = "cloudflare";
      # lego waits until it can see its own challenge record. unbound holds on to
      # old answers for that name long enough that the wait times out.
      dnsResolver = "1.1.1.1:53";
      # Let's Encrypt doesn't issue ML-DSA certificates; P-384 is the interim
      # choice over the default P-256.
      keyType = "ec384";
    };
  };

  services.nginx = {
    enable = true;
    recommendedOptimisation = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    recommendedGzipSettings = true;
    package = pkgs.nginxMainline;
  };

  users.groups.acme.members = [ "nginx" ];
}
