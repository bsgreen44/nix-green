{ lib, config, ... }:

let
  # Out of the store: herdr-app hot-reloads these and its agents edit them in
  # place. Hardcodes ~/nix-green, as packages.nix does for the agent files.
  herdrApp = "${config.home.homeDirectory}/nix-green/herdr-app";

  link = path: {
    name = "herdr-app/${path}";
    value.source = config.lib.file.mkOutOfStoreSymlink "${herdrApp}/${path}";
  };

  mods = builtins.attrNames
    (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../herdr-app/mods));
in
{
  # The herdr-app window's own layout, theme and mods. Linux and macOS read the same
  # directory; on macOS the app itself is /Applications/Herdr.app, not a nix package.
  # Only these are linked - herdr-app writes its shipped mods and layouts, state
  # and bookkeeping into the same ~/.config/herdr-app directory.
  xdg.configFile = builtins.listToAttrs (
    map link ([
      "layouts/omarchy-catppuccin.json"
      "themes/catppuccin-mocha.json"
    ] ++ map (mod: "mods/${mod}") mods)
  );
}
