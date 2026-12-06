{ pkgs, config, lib, osConfig, options, ... }:
let
  fzfFiles = "fd --type f --hidden --strip-cwd-prefix";
  fzfFilesPreview = [ "--preview 'bat --color=always --style=plain,numbers --line-range=:500 {}'" ];
in

{
  # System utilities
  home.packages = with pkgs; [
    eza
    bat
    ripgrep
    fd
    fzf
    zoxide
    # mpv with MPRIS: stock mpv ships silent to the session — no MPRIS means
    # the OPTIONS media module (pills, media box, play/pause/seek) can't see
    # it at all. The mpris script closes that hole (found live: the VM's mpv
    # never published a player while VLC did).
    (mpv.override { scripts = [ mpvScripts.mpris ]; })
    lf
  ];

  # Starship Prompt
  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    
    settings = {
      "$schema" = "https://starship.rs/config-schema.json";
      add_newline = true;
      # The 30 ms default scan budget is too short for a cold spinning
      # disk (ThinkPad on its USB HDD, 2026-10-01: every new terminal said
      # "[WARN] Scanning current directory timed out"). 300 ms is still
      # instant on SSDs, where the scan takes a few ms.
      scan_timeout = 300;
      format = "$directory$os$git_branch$git_status$nodejs$rust$golang$php $character";

      os = {
        disabled = false;
        format = "[$symbol](#blue) ";
        symbols.NixOS = "";
      };

      directory = {
        format = "[$path](cyan) ";
        truncation_length = 4;
        truncate_to_repo = true;
      };

      git_branch = {
        symbol = "";
        format = "[$symbol $branch](bold purple) ";
      };

      git_status = {
        format = "($ahead_behind$staged$modified$untracked$deleted$conflicted)";
        ahead = "[⇡$count ](bold cyan)";
        behind = "[⇣$count ](bold cyan)";
        diverged = "[⇡$ahead_count⇣$behind_count ](bold cyan)";
        staged = "[+$count ](bold green)";
        modified = "[●$count ](bold yellow)";
        untracked = "[?$count ](bold white)";
        deleted = "[✘$count ](bold red)";
        conflicted = "[⚡$count ](bold red)";
      };

      nodejs.format = "[$symbol $version](green) ";
      rust.format = "[$symbol $version](red) ";
      golang.format = "[$symbol $version](cyan) ";
      php.format = "[$symbol $version](purple) ";

      character = {
        success_symbol = "[❯](green)";
        error_symbol = "[❯](red)";
      };
    };
  };

  # Integrations
  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
  };

programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    defaultCommand = "fd --type f --hidden --strip-cwd-prefix";
    defaultOptions = [
      # (The terminal's sixteen, the palette's — its own 256-colour scheme
      # kept a dark selection in the Light look.)
      "--color=16"
      "--height=60%"
      "--layout=reverse"
      "--border=rounded"
      "--prompt=  "
      "--pointer=  "
      "--preview-window=right:65%:wrap:border-left"
    ];
  }
  # (Ctrl+T's files: home-manager 26.11 moved these under `fileWidget`; the
  # same values in each release's own spelling.)
  // (if options.programs.fzf ? fileWidget then {
    fileWidget.command = fzfFiles;
    fileWidget.options = fzfFilesPreview;
  } else {
    fileWidgetCommand = fzfFiles;
    fileWidgetOptions = fzfFilesPreview;
  });


  # bat (cat, man, the fzf preview) in the terminal's own colours, which are
  # THE PALETTE's (Controls → Colours; foot includes the dock's file) — for
  # every shell: a new install's is bash, and set in zsh's alone, bat wore its
  # own dark theme there (the legibility audit, 2026-10-23).
  home.sessionVariables = {
    MANPAGER = "bat -l man -p";
    BAT_THEME = "ansi";
  };

  # Main Zsh Configuration
  programs.zsh = {
    enable = true;

    # Dedicated module integrations for plugins
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    historySubstringSearch.enable = true;

    history = {
      size = 100000;
      save = 100000;
      path = "${config.xdg.stateHome}/zsh/history";
      append = true;
      share = true;
      ignoreDups = true;
      ignoreSpace = true;
      expireDuplicatesFirst = true;
    };

    autocd = true;

    sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
      GPG_TTY = "$(tty)";
      VIRTUAL_ENV_DISABLE_PROMPT = "1";
      _FZF_PREVIEW_CMD = "bat --color=always --style=plain,numbers --line-range=:500 {}";
      LF_ICONS = "di=📁:fi=📄:ln=🔗:or=❌:ex=⚡"; 
    };

    shellAliases = {
      # Nixos 
      build = "rebuild && hyprctl reload";

      # Better ls. (`--icons=auto`: a bare --icons takes the next word as its
      # WHEN, so `ls Documents` failed — the manual's findings, 22-Nov.)
      ls = "eza --icons=auto";
      ll = "eza -lh --icons=auto --git";
      la = "eza -lah --icons=auto --git";
      tree = "eza --tree --icons=auto";

      # Core utilities
      cat = "bat";
      grep = "rg --color=auto";
      diff = "diff --color=auto";
      df = "df -h";

      # Navigation
      "-" = "cd -";

      # Editor
      edit  = "sudo -E nvim";

      # Git
      glog = "PAGER=\"less -F -X\" git log";
      gadog = "PAGER=\"less -F -X\" git log --all --decorate --oneline --graph";
      dotfiles = "git --git-dir=$HOME/.dotfiles --work-tree=$HOME";

      # Video
      stream = "mpv av://v4l2:/dev/video4 --fullscreen --demuxer-lavf-o=input_format=mjpeg,framerate=30 --profile=low-latency --untimed";
    } // lib.optionalAttrs (!(osConfig.standard ? machine)) {
      # `update` is a command of every Standard machine (the /etc/nixos
      # layout, system/machine): an alias of that name would hide it there.
      # A machine outside the layout (the dev box) keeps this one.
      update = "sudo nixos-rebuild switch --upgrade && hyprctl reload";
    };

    # Updated to initContent (Home Manager 26.05+)
    initContent = ''
      # ── OPTIONS app-bridge (Standard's Brain) ──────────────────────────────
      # Feed the shell's last command + exit code to the options-engine bridge
      # socket, so OPTIONS can sense terminal context (a failed build → "Search
      # the error", friction → skill calibration). Uses zsh's built-in unix
      # socket module — no external dependency. Silent + best-effort: if the
      # socket isn't there (no daemon) it does nothing.
      zmodload zsh/net/socket 2>/dev/null
      _golem_bridge_last=""
      _golem_bridge_send() {
        local sock="''${XDG_RUNTIME_DIR:-/run/user/$UID}/options/bridge.sock"
        [[ -S "$sock" ]] || return
        local fd
        zsocket "$sock" 2>/dev/null || return
        fd=$REPLY
        print -u $fd -r -- "$1" 2>/dev/null
        exec {fd}>&- 2>/dev/null
      }
      _golem_bridge_preexec() { _golem_bridge_last="$1" }
      _golem_bridge_precmd() {
        local ec=$?
        [[ -n "$_golem_bridge_last" ]] || return
        local c="''${_golem_bridge_last//\\/\\\\}"; c="''${c//\"/\\\"}"
        local d="''${PWD//\\/\\\\}"; d="''${d//\"/\\\"}"
        _golem_bridge_send "{\"v\":1,\"kind\":\"shell\",\"last_cmd\":\"$c\",\"exit_code\":$ec,\"cwd\":\"$d\"}"
        _golem_bridge_last=""
      }
      autoload -Uz add-zsh-hook
      add-zsh-hook preexec _golem_bridge_preexec
      add-zsh-hook precmd _golem_bridge_precmd

      # Shell options
      setopt NOBEEP
      setopt NUMERIC_GLOB_SORT

      # Completion setup
      zstyle ':completion:*' menu select
      zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
      compdef eza=ls

      # Custom lf wrapper function
      lf() {
        tmp="$(mktemp)"
        command lf -last-dir-path="$tmp" "$@"
        if [ -f "$tmp" ]; then
          dir="$(cat "$tmp")"
          rm -f "$tmp"
          [ -d "$dir" ] && [ "$dir" != "$(pwd)" ] && cd "$dir"
        fi
      }

      # Custom fzf file picker (no hidden files)
      _fzf_file_no_hidden() {
        local cmd result
        cmd="fd --type f --strip-cwd-prefix"
        result=$(eval "$cmd" | fzf --preview "$_FZF_PREVIEW_CMD") && LBUFFER+="$result"
        zle reset-prompt
      }
      zle -N _fzf_file_no_hidden

      # The line is edited the ordinary way: no vi mode (Max, 2026-10-08:
      # "i want to get rid of the vim-mode, i dont like it" — it was the
      # zsh-vi-mode plugin). Said outright with `bindkey -e`, because zsh
      # picks its vi keymap by itself when EDITOR names vi/nvim, which ours
      # does.
      bindkey -e
      bindkey '^[[1;5C' forward-word
      bindkey '^[[1;5D' backward-word
      bindkey '^[[H' beginning-of-line
      bindkey '^[[F' end-of-line
      bindkey '^[[3~' delete-char
      bindkey '^F' _fzf_file_no_hidden
      bindkey '^\' autosuggest-toggle
      bindkey '^[[A' history-substring-search-up
      bindkey '^[[B' history-substring-search-down
    '';
  };
}
