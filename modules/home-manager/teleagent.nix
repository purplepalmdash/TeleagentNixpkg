{ config, lib, pkgs, ... }:

let
  cfg = config.programs.teleagent;
in
{
  options.programs.teleagent = {
    enable = lib.mkEnableOption "TeleAgent 桌面应用（Home-Manager 版）";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../../pkgs/teleagent { };
      defaultText = lib.literalExpression "pkgs.callPackage ../../pkgs/teleagent { }";
      description = ''
        TeleAgent 包。默认使用本 flake 内置的 pkgs/teleagent 推导；
        因上游许可为 unfree，使用默认包时需放行 unfree（如 nixpkgs.config.allowUnfree = true;）。
      '';
    };

    registerProtocolHandler = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "通过 xdg.mimeApps 将 x-scheme-handler/teleai-cowork 的默认处理程序设为 teleagent.desktop。";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    xdg.mimeApps = lib.mkIf cfg.registerProtocolHandler {
      enable = true;
      defaultApplications = {
        "x-scheme-handler/teleai-cowork" = "teleagent.desktop";
      };
    };
  };
}