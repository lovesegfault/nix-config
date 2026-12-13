# tmux-window-name is not packaged in nixpkgs; build it with mkTmuxPlugin and
# bake in a python interpreter that has libtmux available, mirroring how
# nixpkgs wraps python-based tmux plugins (extrakto, tmux-which-key).
final: prev:
let
  # These tests don't expect /tmp to be a symlink or the build directory to be
  # too long for a socket path, and on macOS both are the case.
  libtmux =
    ps:
    ps.libtmux.overridePythonAttrs (old: {
      disabledTests =
        (old.disabledTests or [ ])
        ++ final.lib.optionals final.stdenv.hostPlatform.isDarwin [
          "test_long_symlinked_tmpdir_is_measured_after_resolving"
          "test_server_context_manager_spares_the_default_socket"
          "test_server_sessions_missing_socket_returns_empty"
          "test_unusable_tmux_tmpdir_falls_back_to_tmp"
        ];
    });
  pythonEnv = final.python3.withPackages (ps: [ (libtmux ps) ]);
in
{
  tmuxPlugins = prev.tmuxPlugins // {
    tmux-window-name = prev.tmuxPlugins.mkTmuxPlugin {
      pluginName = "tmux-window-name";
      rtpFilePath = "tmux_window_name.tmux";
      version = "0-unstable-2026-04-20";
      src = final.fetchFromGitHub {
        owner = "ofirgall";
        repo = "tmux-window-name";
        rev = "e98189f9a9487d2cdaa2d207b06780d1f5f58a41";
        hash = "sha256-YI2s/OtywKJQAPpb07dCbWA/6+sWAl+DB+QQbvZOG5k=";
      };
      postPatch = ''
        substituteInPlace tmux_window_name.tmux \
          --replace-fail 'python -c' '${pythonEnv}/bin/python -c'
        substituteInPlace scripts/rename_session_windows.py \
          --replace-fail '#!/usr/bin/env python3' '#!${pythonEnv}/bin/python3'
      '';
      meta = {
        description = "Name your tmux windows smartly, like IDE tabs";
        homepage = "https://github.com/ofirgall/tmux-window-name";
        license = final.lib.licenses.mit;
        platforms = final.lib.platforms.unix;
      };
    };
  };
}
