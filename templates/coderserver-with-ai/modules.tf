module "code-server" {
  count    = data.coder_workspace.me.start_count
  source   = "registry.coder.com/coder/code-server/coder"
  version  = "1.5.0"
  agent_id = coder_agent.main.id
  # Keep disconnected sessions (and their extensions, such as Claude Code) for 30 days.
  # --ignore-last-opened: always start with an empty window (do not reopen the last folder).
  additional_args         = "--locale ja --reconnection-grace-time 2592000 --ignore-last-opened"
  extensions              = ["MS-CEINTL.vscode-language-pack-ja", "anthropic.claude-code", "kiro.kiro-for-vscode"]
  auto_install_extensions = false
  # Explicit default location. With "" the module passes an empty argument to code-server,
  # which code-server takes as the folder to open ($PWD = /home/coder) when the URL has no folder.
  extensions_dir = "/home/coder/.local/share/code-server/extensions"
  # Open no folder on first connect. New projects default to ~/projects (see machine_settings).
  folder                = ""
  install_version       = ""
  offline               = false
  open_in               = "slim-window"
  port                  = 13337
  use_cached            = false
  use_cached_extensions = false
  workspace             = ""
  # Default User settings, written only when settings.json does not exist yet.
  settings = {
    "window.menuBarVisibility" = "classic"
  }
  # Machine settings, rewritten at every workspace start (so they also reach existing workspaces).
  # Folder dialogs (Open Folder / New Folder) and Git clone start in ~/projects instead of the home folder.
  # Built-in Copilot chat is turned off; Claude Code opens in the right pane (secondary side bar),
  # which is shown even when no folder is open.
  machine_settings = {
    "files.dialog.defaultPath"                     = "/home/coder/projects"
    "git.defaultCloneDirectory"                    = "/home/coder/projects"
    "chat.disableAIFeatures"                       = true
    "workbench.secondarySideBar.defaultVisibility" = "visible"
    "claudeCode.preferredLocation"                 = "sidebar"
  }
}
