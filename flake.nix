{
  description = "feedback_ui: the Basecamp Feedback app (QML view + backend:module); feedback_core does the work";

  nixConfig = {
    extra-substituters = [ "https://cache.nix.logos.co/public" ];
    extra-trusted-public-keys = [ "public:l4HrXgL4nw246+LBh2SOJyhz64BoGegOYLheT/iIAPU=" ];
  };

  inputs = {
    # The builder rev logos-blockchain-ui builds its backend:module app with (runs on Basecamp 0.4.x).
    logos-module-builder.url = "github:logos-co/logos-module-builder/a648b359eea0ac15f9928be825f3842caf5b1c13";
    # feedback_core's contract comes from contracts/feedback_core.lidl (dependency_overrides).
  };

  outputs = inputs@{ logos-module-builder, ... }:
    logos-module-builder.lib.mkLogosQmlModule {
      src = ./.;
      configFile = ./metadata.json;
      flakeInputs = inputs;
      excludeSystems = [ "x86_64-windows" ];
    };
}
