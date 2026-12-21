{
  description = "TeleAgent 3.2.0 desktop package for NixOS (private, unfree)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/dd3cfcafd3168dacca0c76edcb40f60247041ade";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      # 许可为 unfree（License: unknown，闭源），仅私有使用；在 flake 内显式放行以便直接 nix build
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      teleagent = pkgs.callPackage ./pkgs/teleagent { };
      testsDir = ./tests;
      homeModules = {
        teleagent = import ./modules/home-manager/teleagent.nix;
        default = self.homeModules.teleagent;
      };
    in {
      packages.${system} = {
        inherit teleagent;
        default = teleagent;
      };

      overlays.default = final: prev: {
        teleagent = final.callPackage ./pkgs/teleagent { };
      };

      # Phase 3：把静态检查固化进 flake checks，随 `nix flake check` 一起运行
      # 基线文件按当前包版本选择 tests/baseline-${version}.filelist（升级版本时由 update.sh 生成）
      checks.${system}.static-check = pkgs.runCommand "teleagent-static-check" {
        nativeBuildInputs = [ pkgs.patchelf pkgs.binutils ];
      } ''
        mkdir -p "$out"
        bash ${testsDir}/static-check.sh \
          ${teleagent} \
          "${testsDir}/baseline-${teleagent.version}.filelist" | tee "$out/report.txt"
      '';

      # Phase 5：可选 NixOS / Home-Manager 模块
      nixosModules = {
        teleagent = import ./modules/nixos/teleagent.nix;
        default = self.nixosModules.teleagent;
      };
      inherit homeModules;
    };
}