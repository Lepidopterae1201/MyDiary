# Environnement de développement : `nix-shell`
{ pkgs ? import <nixpkgs> { } }:
pkgs.mkShell {
  # flutter apporte déjà les outils de build Linux (clang, cmake, ninja, gtk3).
  packages = [ pkgs.flutter pkgs.jdk17 ];

  ANDROID_HOME = "${builtins.getEnv "HOME"}/Android/Sdk";
  JAVA_HOME = pkgs.jdk17.home;
}
