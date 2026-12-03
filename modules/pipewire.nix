{ config, lib, pkgs, ... }:

with lib;
let
  cfg = config.programs.pipewire;
in {
  options.programs.pipewire = {
    enable = mkEnableOption ''
      the PipeWire sound server
    '';
  };

  config = mkIf cfg.enable {
    services.pipewire.enable = true;
    services.pipewire.pulse.enable = true;
    security.rtkit.enable = true;
  };
}
