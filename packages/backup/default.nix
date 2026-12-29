{
  pkgs,
  lib,
}:

pkgs.writeShellApplication {
  name = "backup-persist";

  runtimeInputs = with pkgs; [
    coreutils
    findutils
    gawk
    gitMinimal
    gnugrep
    rsync
    util-linux
  ];

  # On NixOS, sudo must resolve to the setuid wrapper in /run/wrappers rather
  # than the unprivileged binary from the Nix store.

  text = ''
    # shellcheck shell=bash

    readonly DEFAULT_SOURCE="/persist"
    readonly DEFAULT_BACKUP_MOUNT="/home/nikola/backup"
    readonly DEFAULT_BACKUP_BASE="/home/nikola/backup/backups/linux"
    readonly BACKUP_PREFIX="nixos-persist-"
    readonly DEFAULT_MAX_FILE_SIZE="100M"
    readonly MAX_BACKUPS=5
    readonly LOW_SPACE_BYTES=10737418240
    readonly CACHEDIR_SIGNATURE="Signature: 8a477f597d28d172789f06886806bc55"

    source_dir=$DEFAULT_SOURCE
    backup_mount=$DEFAULT_BACKUP_MOUNT
    backup_base=$DEFAULT_BACKUP_BASE
    max_file_size=$DEFAULT_MAX_FILE_SIZE
    dry_run=0
    verbose=0
    include_bulk=0
    skip_cleanup=0
    allow_unencrypted=0
    assume_yes=0
    unprivileged=0
    original_args=("$@")

    usage() {
      cat <<'EOF'
    Usage: backup-persist [OPTIONS]

    Create a lean, selective snapshot of /persist using hard-linked rsync
    snapshots. Caches, package-manager stores, generated build/Unity/Godot/browser
    artifacts, AI transcript dumps, bulk scraped corpora, temporary files, and
    files larger than --max-size (default: 100M) are excluded, while git-tracked
    files inside repositories are automatically protected from generic build/log
    exclude rules.

    Options:
      --dry-run, -n              Preview the backup without changing any files
      --verbose, -v              List every transferred file instead of a progress bar
      --max-size SIZE            Skip files larger than SIZE (default: 100M)
      --include-bulk             Include bulk scraped corpora, datasets, and benchmark runs
      --no-cleanup               Keep all existing snapshots and stale .partial dirs
      --allow-unencrypted        Proceed without detected block-device encryption
      --yes, -y                  Auto-confirm cleanup of old snapshots and stale .partial dirs
      --source DIR               Override /persist (primarily for testing)
      --backup-mount DIR         Override the expected backup mount point
      --destination DIR          Override the snapshot base directory
      --unprivileged             Do not elevate with sudo; refused for /persist
      --help, -h                 Show this help message
    EOF
    }

    die() {
      printf 'Error: %s\n' "$*" >&2
      exit 1
    }

    warn() {
      printf 'WARNING: %s\n' "$*" >&2
    }

    confirm() {
      local prompt=$1
      local response

      if (( assume_yes )); then
        return 0
      fi
      [[ -t 0 ]] || return 1
      read -r -p "$prompt [y/N] " response || return 1
      [[ $response =~ ^[Yy]$ ]]
    }

    format_size() {
      numfmt --to=iec-i --suffix=B "$1"
    }

    escape_rsync_literal() {
      local path=$1
      if [[ $path == *[\*\?\[]* ]]; then
        path=''${path//\\/\\\\}
        path=''${path//\*/\\*}
        path=''${path//\?/\\?}
        path=''${path//\[/\\[}
      fi
      printf '%s\n' "$path"
    }

    while (( $# > 0 )); do
      case $1 in
        --dry-run|-n)
          dry_run=1
          shift
          ;;
        --verbose|-v)
          verbose=1
          shift
          ;;
        --max-size)
          [[ $# -ge 2 ]] || die "--max-size requires a size (e.g. 50M, 100M, 1G)"
          max_file_size=$2
          shift 2
          ;;
        --max-size=*)
          max_file_size=''${1#*=}
          [[ -n $max_file_size ]] || die "--max-size requires a size (e.g. 50M, 100M, 1G)"
          shift
          ;;
        --include-bulk)
          include_bulk=1
          shift
          ;;
        --no-cleanup)
          skip_cleanup=1
          shift
          ;;
        --allow-unencrypted)
          allow_unencrypted=1
          shift
          ;;
        --yes|-y)
          assume_yes=1
          shift
          ;;
        --source)
          [[ $# -ge 2 ]] || die "--source requires a directory"
          source_dir=$2
          shift 2
          ;;
        --source=*)
          source_dir=''${1#*=}
          [[ -n $source_dir ]] || die "--source requires a directory"
          shift
          ;;
        --backup-mount)
          [[ $# -ge 2 ]] || die "--backup-mount requires a directory"
          backup_mount=$2
          shift 2
          ;;
        --backup-mount=*)
          backup_mount=''${1#*=}
          [[ -n $backup_mount ]] || die "--backup-mount requires a directory"
          shift
          ;;
        --destination)
          [[ $# -ge 2 ]] || die "--destination requires a directory"
          backup_base=$2
          shift 2
          ;;
        --destination=*)
          backup_base=''${1#*=}
          [[ -n $backup_base ]] || die "--destination requires a directory"
          shift
          ;;
        --unprivileged)
          unprivileged=1
          shift
          ;;
        --help|-h)
          usage
          exit 0
          ;;
        --)
          shift
          (( $# == 0 )) || die "positional arguments are not supported"
          ;;
        *)
          die "unknown option: $1"
          ;;
      esac
    done

    [[ $max_file_size =~ ^[0-9]+([KkMmGgTtPp][Ii]?[Bb]?)?$ ]] ||
      die "invalid --max-size value: $max_file_size"

    if (( unprivileged )); then
      if resolved_source=$(realpath -m -- "$source_dir" 2>/dev/null); then
        if [[ $resolved_source == /persist || $resolved_source == /persist/* ]]; then
          die "--unprivileged cannot be used for /persist"
        fi
      fi
    elif (( EUID != 0 )); then
      self_path=$(readlink -f -- "''${BASH_SOURCE[0]}")
      if [[ -x /run/wrappers/bin/sudo ]]; then
        sudo_command=/run/wrappers/bin/sudo
      elif ! sudo_command=$(command -v sudo); then
        die "sudo is required to back up $source_dir"
      fi
      exec "$sudo_command" -- "$self_path" "''${original_args[@]}"
    fi

    if ! source_dir=$(realpath -e -- "$source_dir" 2>/dev/null); then
      die "source directory does not exist"
    fi
    [[ -d $source_dir ]] || die "source is not a directory: $source_dir"

    if (( unprivileged )) && [[ $source_dir == /persist || $source_dir == /persist/* ]]; then
      die "--unprivileged cannot be used for /persist"
    fi

    if ! backup_mount=$(realpath -e -- "$backup_mount" 2>/dev/null); then
      die "backup mount point does not exist"
    fi
    [[ -d $backup_mount ]] || die "backup mount is not a directory: $backup_mount"
    mountpoint -q -- "$backup_mount" || die "backup disk is not mounted at $backup_mount"

    if ! backup_base=$(realpath -m -- "$backup_base" 2>/dev/null); then
      die "could not resolve destination path"
    fi
    [[ $backup_base != / ]] || die "refusing to use / as the destination"

    relative_destination=$(realpath -m --relative-to="$backup_mount" -- "$backup_base")
    if [[ $relative_destination == .. || $relative_destination == ../* || $relative_destination == /* ]]; then
      die "destination must be inside the backup mount: $backup_mount"
    fi

    relative_to_source=$(realpath -m --relative-to="$source_dir" -- "$backup_base")
    if [[ $relative_to_source != .. && $relative_to_source != ../* && $relative_to_source != /* ]]; then
      die "destination must not be inside the source directory"
    fi

    source_device_id=$(stat -c %d -- "$source_dir")
    destination_device_id=$(stat -c %d -- "$backup_mount")
    [[ $source_device_id != "$destination_device_id" ]] ||
      die "source and backup destination are on the same filesystem"

    mount_source=$(findmnt -nro SOURCE --mountpoint "$backup_mount" | head -n 1)
    mount_fstype=$(findmnt -nro FSTYPE --mountpoint "$backup_mount" | head -n 1)
    mount_options=$(findmnt -nro OPTIONS --mountpoint "$backup_mount" | head -n 1)
    [[ -n $mount_source ]] || die "could not identify the backup filesystem"
    case ,$mount_options, in
      *,rw,*) ;;
      *) die "backup filesystem is not mounted read-write" ;;
    esac

    encryption_state=unknown
    block_source=''${mount_source%%\[*}
    if [[ -b $block_source ]]; then
      block_types=$(lsblk -sno TYPE -- "$block_source" 2>/dev/null || true)
      if [[ -n $block_types ]]; then
        if grep -Eq '^[[:space:]]*crypt[[:space:]]*$' <<< "$block_types"; then
          encryption_state=encrypted
        else
          encryption_state=unencrypted
        fi
      fi
    fi

    printf '=== Backup destination ===\n'
    printf 'Mount:      %s\n' "$backup_mount"
    printf 'Device:     %s (%s)\n' "$mount_source" "$mount_fstype"
    printf 'Snapshots:  %s\n' "$backup_base"
    printf 'Max file:   %s (larger files are intentionally skipped)\n' "$max_file_size"
    if (( include_bulk )); then
      printf 'Bulk data:  included (--include-bulk)\n'
    else
      printf 'Bulk data:  excluded (pass --include-bulk to include corpora/benchmarks)\n'
    fi

    if [[ $encryption_state == encrypted ]]; then
      printf 'Encryption: block-device encryption detected\n'
    else
      if [[ $encryption_state == unencrypted ]]; then
        warn "no block-device encryption was detected for $mount_source"
      else
        warn "could not determine whether $mount_source is encrypted"
      fi

      if (( ! dry_run && ! allow_unencrypted )); then
        if (( assume_yes )); then
          die "use --allow-unencrypted to run non-interactively without detected block-device encryption"
        fi
        if ! confirm "Continue with a destination that is not known to be encrypted?"; then
          [[ -t 0 ]] || die "use --allow-unencrypted to acknowledge this risk"
          printf 'Backup cancelled.\n'
          exit 0
        fi
      fi
    fi

    disk_info=$(df -B1 --output=size,used,avail,pcent -- "$backup_mount" | tail -n 1)
    read -r disk_total disk_used disk_avail disk_percent <<< "$disk_info"
    [[ $disk_total =~ ^[0-9]+$ && $disk_used =~ ^[0-9]+$ && $disk_avail =~ ^[0-9]+$ ]] ||
      die "could not read destination disk usage"
    printf 'Disk:       %s total, %s used, %s available (%s used)\n' \
      "$(format_size "$disk_total")" \
      "$(format_size "$disk_used")" \
      "$(format_size "$disk_avail")" \
      "$disk_percent"

    if (( disk_avail < LOW_SPACE_BYTES )); then
      warn "only $(format_size "$disk_avail") is available on the backup disk"
      if (( ! dry_run )); then
        if (( assume_yes )); then
          die "refusing an unattended backup (--yes) with low disk space"
        fi
        if ! confirm "Continue despite low disk space?"; then
          [[ -t 0 ]] || die "refusing a non-interactive backup with low disk space"
          printf 'Backup cancelled.\n'
          exit 0
        fi
      fi
    fi

    backups=()
    partial_backups=()
    refresh_backups() {
      backups=()
      partial_backups=()
      if [[ -d $backup_base ]]; then
        mapfile -t backups < <(
          find "$backup_base" -mindepth 1 -maxdepth 1 -type d -name "''${BACKUP_PREFIX}*" -print |
            LC_ALL=C sort
        )
        mapfile -t partial_backups < <(
          find "$backup_base" -mindepth 1 -maxdepth 1 -type d -name ".''${BACKUP_PREFIX}*.partial" -print |
            LC_ALL=C sort
        )
      fi
    }

    refresh_backups
    printf 'Existing:   %d completed snapshot(s)\n' "''${#backups[@]}"
    if (( ''${#partial_backups[@]} > 0 )); then
      printf 'Stale:      %d incomplete .partial snapshot(s)\n' "''${#partial_backups[@]}"
    fi

    if (( ! dry_run )); then
      mkdir -p -- "$backup_base"
      exec {lock_fd}>"$backup_base/.backup-persist.lock"
      flock -n "$lock_fd" || die "another backup is already running"
      refresh_backups
    fi

    timestamp=$(date '+%Y-%m-%d_%H-%M-%S.%N')
    backup_name="''${BACKUP_PREFIX}''${timestamp}"
    final_destination="$backup_base/$backup_name"
    partial_destination="$backup_base/.''${backup_name}.partial"

    [[ ! -e $final_destination && ! -e $partial_destination ]] ||
      die "a backup with this timestamp already exists"

    latest_backup=
    if (( ''${#backups[@]} > 0 )); then
      latest_backup=''${backups[''${#backups[@]} - 1]}
    fi

    temp_dir=$(mktemp -d)
    partial_created=0
    on_exit() {
      local status=$?
      rm -rf -- "$temp_dir"
      if (( status != 0 && partial_created )); then
        warn "backup failed; incomplete data remains at $partial_destination"
      fi
    }
    trap on_exit EXIT

    includes_file="$temp_dir/git-protected-includes.txt"
    cachedir_excludes_file="$temp_dir/cachedir-excludes.txt"
    : > "$includes_file"
    : > "$cachedir_excludes_file"

    collect_dynamic_filters() {
      local raw_includes="$temp_dir/git-protected-raw.txt"
      local raw_cachedirs="$temp_dir/cachedir-raw.txt"
      local entry base parent rel header repo_rel
      : > "$raw_includes"
      : > "$raw_cachedirs"

      while IFS= read -r -d ''' entry; do
        base=$(basename -- "$entry")
        parent=$(dirname -- "$entry")

        if [[ $base == "CACHEDIR.TAG" ]]; then
          [[ $parent != "$source_dir" ]] || continue
          header=$(head -c 43 -- "$entry" 2>/dev/null || true)
          [[ $header == "$CACHEDIR_SIGNATURE" ]] || continue
          rel=''${parent#"$source_dir"/}
          [[ -n $rel && $rel != "$parent" ]] || continue
          printf '/%s/\n' "$(escape_rsync_literal "$rel")" >> "$raw_cachedirs"
          continue
        fi

        if [[ $parent == "$source_dir" ]]; then
          repo_rel=""
        else
          repo_rel="''${parent#"$source_dir"/}/"
        fi

        GIT_CONFIG_COUNT=2 \
        GIT_CONFIG_KEY_0=safe.directory \
        GIT_CONFIG_VALUE_0='*' \
        GIT_CONFIG_KEY_1=core.fsmonitor \
        GIT_CONFIG_VALUE_1=false \
          git --no-optional-locks -C "$parent" ls-files -z 2>/dev/null |
          gawk -v RS='\0' -v repo_rel="$repo_rel" '
            function matches_dir_exclude(seg) {
              return (seg ~ /^(\.cache|Cache|Caches|build|\.build|dist|target|\.output|storybook-static|playwright-report|Library|Logs|Builds|Temp|obj|Obj|UserSettings|MemoryCaptures|Recordings|ExportedObj|tmp|\.tmp|datasets|backups|shows)$/ ||
                      seg ~ /[-_.]caches?$/ ||
                      seg ~ /Cache$/)
            }
            function matches_file_exclude(seg) {
              return (matches_dir_exclude(seg) ||
                      seg ~ /\.(log|tmp|swp|swo|tsbuildinfo|qcow2|vdi|vmdk|vhdx|ova|iso|AppImage)$/ ||
                      seg ~ /^(mono_crash\..*|\.lycheecache|Desktop\.ini|Thumbs\.db|\.DS_Store)$/)
            }
            NF > 0 {
              n = split($0, parts, "/")
              prefix = ""
              for (i = 1; i < n; i++) {
                seg = parts[i]
                prefix = (prefix == "") ? seg : (prefix "/" seg)
                if (matches_dir_exclude(seg)) {
                  print repo_rel prefix
                }
              }
              leaf = parts[n]
              full = (prefix == "") ? leaf : (prefix "/" leaf)
              if (matches_file_exclude(leaf)) {
                print repo_rel full
              }
            }
          ' >> "$raw_includes" || true
      done < <(
        find "$source_dir" -xdev \
          \( -type d \( \
            -name ".cache" -o -name "Cache" -o -name "Caches" -o -name "CacheStorage" \
            -o -name "node_modules" -o -name ".pnpm-store" -o -name ".pnpm" -o -name ".npm" -o -name ".yarn" \
            -o -name ".cargo" -o -name ".rustup" -o -name ".go" -o -name ".gradle" -o -name ".venv" -o -name "venv" \
            -o -name ".direnv" -o -name ".devenv" -o -name ".devbox" \
            -o -name "Library" -o -name "Logs" -o -name "Builds" -o -name "Temp" -o -name ".godot" -o -name ".import" \
            -o -name ".autoresearch" -o -name "blobs" -o -name "audio-jobs" -o -name "speech-attempts" \
            -o -name "docker" -o -name "libvirt" -o -name "ollama" -o -name "coredump" -o -name "pstore" \
            -o -name "datasets" -o -name "backups" -o -name "shows" -o -name "marketplaces" \
            -o -name "tmp" -o -name ".tmp" -o -name ".Trash" -o -name ".Trash-*" \
          \) -prune \) -o \
          \( -type d -name ".git" -print0 -prune \) -o \
          \( -type f -name ".git" -print0 \) -o \
          \( -type f -name "CACHEDIR.TAG" -print0 \) 2>/dev/null || true
      )

      if [[ -s $raw_includes ]]; then
        while IFS= read -r rel; do
          [[ -n $rel ]] || continue
          printf '/%s\n' "$(escape_rsync_literal "$rel")"
        done < <(LC_ALL=C sort -u -- "$raw_includes") > "$includes_file"
      fi

      if [[ -s $raw_cachedirs ]]; then
        LC_ALL=C sort -u -- "$raw_cachedirs" > "$cachedir_excludes_file"
      fi
    }

    collect_dynamic_filters
    protected_count=$(wc -l < "$includes_file")
    cachedir_count=$(wc -l < "$cachedir_excludes_file")
    printf 'Filters:    %d git-tracked path(s) protected, %d CACHEDIR.TAG dir(s) excluded\n\n' \
      "$protected_count" "$cachedir_count"

    excludes=(
      # System / root persisted caches & runtime state
      "/.cache/"
      "/.dotfiles/"
      "/var/cache/"
      "/var/tmp/"
      "/var/log/"
      "/var/lib/docker/"
      "/var/lib/containers/"
      "/var/lib/libvirt/"
      "/var/lib/private/ollama/"
      "/var/lib/ollama/"
      "/var/lib/github-runner/"
      "/var/lib/systemd/coredump/"
      "/var/lib/systemd/pstore/"
      "/var/lib/systemd/catalog/"
      "/var/lib/systemd/ephemeral-trees/"

      # General, app, and browser/Electron caches
      # Note: bare lowercase "cache" is intentionally omitted so source code
      # modules like src/cache/ are never dropped.
      ".cache"
      "Cache"
      "Caches"
      "*[-_.]cache"
      "*[-_.]caches"
      "*Cache"
      "/home/*/.config/**/cache/"
      "/home/*/.local/**/cache/"
      "Code Cache"
      "GPUCache"
      "ShaderCache"
      "DawnCache"
      "DawnWebGPUCache"
      "DawnGraphiteCache"
      "GrShaderCache"
      "GraphiteDawnCache"
      "CacheStorage"
      "ScriptCache"
      "CachedData"
      "CachedExtensionVSIXs"
      "CachedConfigurations"
      "CachedProfilesData"
      "Crashpad"
      "Crash Reports"
      "BrowserMetrics"
      "BrowserMetrics-spare.pma"
      "component_crx_cache"
      "extensions_crx_cache"
      "Safe Browsing"
      "OptimizationHints"
      "Subresource Filter"
      "blob_storage"
      "WEBRTC_LOGS"

      # JS / Node / npm / Web frameworks & bundlers
      "node_modules"
      ".pnpm-store"
      ".pnpm"
      ".npm"
      "_cacache"
      ".yarn"
      ".pnp.*"
      "/home/*/.bun/install/cache/"
      ".deno"
      ".turbo"
      ".vite"
      ".parcel-cache"
      ".webpack-cache"
      "metro-cache"
      ".expo"
      ".wrangler"
      ".vercel"
      ".netlify"
      ".next"
      ".nuxt"
      ".output"
      ".svelte-kit"
      ".astro"
      ".angular"
      ".nx"
      ".docusaurus"
      ".rollup.cache"
      ".esbuild"
      "storybook-static"
      "playwright-report"
      ".nyc_output"
      ".eslintcache"
      ".stylelintcache"
      ".prettiercache"
      ".sass-cache"
      "*.tsbuildinfo"
      ".lycheecache"

      # Other package managers, languages & build outputs
      "**/.cargo/registry/"
      "**/.cargo/git/"
      ".rustup"
      ".go"
      ".gradle"
      "**/.m2/repository/"
      "**/.ivy2/cache/"
      ".sbt"
      ".nuget"
      ".terraform"
      ".terragrunt-cache"
      ".dart_tool"
      ".pub-cache"
      ".bundle"
      "elm-stuff"
      ".uv"
      ".pixi"
      ".conda"
      "target"
      "dist"
      "build"
      ".build"
      ".stack-work"
      ".cabal"
      "zig-cache"
      ".zig-cache"

      # Python
      "__pycache__"
      "*.py[cod]"
      ".venv"
      "venv"
      ".tox"
      ".nox"
      ".eggs"
      "*.egg-info"
      ".mypy_cache"
      ".pytest_cache"
      ".ruff_cache"
      ".hypothesis"
      ".coverage"
      ".coverage.*"
      "htmlcov"

      # GameDev (Unity & Godot generated directories)
      ".godot"
      ".import"
      ".mono"
      "Library"
      "Logs"
      "Builds"
      "Temp"
      "obj"
      "Obj"
      "UserSettings"
      "MemoryCaptures"
      "Recordings"
      "ExportedObj"
      "mono_crash.*"
      ".unity-project.lock"
      "~UnityDirMonSyncFile~*"

      # Dev environments, containers, VMs, editors & downloadable binaries
      ".direnv"
      ".devenv"
      ".devbox"
      ".vagrant"
      "/home/*/.docker/buildx/"
      "/home/*/.local/share/docker/"
      "/home/*/.local/share/images/"
      "overlay2"
      "*.qcow2"
      "*.vdi"
      "*.vmdk"
      "*.vhdx"
      "*.ova"
      "*.iso"
      "*.AppImage"
      "/home/*/.cursor/extensions/"
      "/home/*/.vscode/extensions/"
      "/home/*/.vscode-oss/extensions/"
      "/home/*/.config/Cursor/User/History/"
      "/home/*/.config/Cursor/User/workspaceStorage/"
      "/home/*/.config/Code/User/History/"
      "/home/*/.config/Code/User/workspaceStorage/"
      "/home/*/.local/state/nvim/swap/"
      "/home/*/.local/state/nvim/undo/"

      # Claude Code ephemeral state & transcripts (preserves settings, skills & projects/*/memory/)
      "/home/*/.claude/debug/"
      "/home/*/.claude/telemetry/"
      "/home/*/.claude/session-env/"
      "/home/*/.claude/paste-cache/"
      "/home/*/.claude/shell-snapshots/"
      "/home/*/.claude/file-history/"
      "/home/*/.claude/statsig/"
      "/home/*/.claude/todos/"
      "/home/*/.claude/tmp/"
      "/home/*/.claude/backups/"
      "/home/*/.claude/transcripts/"
      "/home/*/.claude/plugins/cache/"
      "/home/*/.claude/plugins/marketplaces/"
      "/home/*/.claude/projects/*.jsonl"
      "/home/*/.claude/projects/**/*.jsonl"
      "/home/*/.claude/projects/**/subagents/"
      "/home/*/.claude/projects/**/tool-results/"
      "/home/*/.claude/projects/**/model-calls/"

      # Codex ephemeral state, binaries & transcripts (preserves config, auth, env, skills & memories)
      "/home/*/.codex/log/"
      "/home/*/.codex/shell_snapshots/"
      "/home/*/.codex/mcp-oauth-locks/"
      "/home/*/.codex/thread-writer-locks/"
      "/home/*/.codex/packages/"
      "/home/*/.codex/sessions/"
      "/home/*/.codex/backups/"
      "/home/*/.codex/tmp/"
      "/home/*/.codex/generated_images/"
      "/home/*/.codex/models_cache.json"
      "/home/*/.codex/logs_*.sqlite*"
      "/home/*/.codex/state_*.sqlite*"
      "/home/*/.codex/thread_history_*.sqlite*"

      # Personal bulk media & transient job scratch
      "shows"
      "audio-jobs"
      "speech-attempts"

      # Misc temporary & OS junk
      "*.log"
      "*.tmp"
      "*.swp"
      "*.swo"
      "*~"
      ".DS_Store"
      "Desktop.ini"
      "Thumbs.db"
      "._*"
      ".Trash"
      ".Trash-*"
      ".Trashes"
      "Trash"
      "tmp"
      ".tmp"
      "lost+found"
      "__snapshots__"
    )

    if (( ! include_bulk )); then
      excludes+=(
        # Reproducible or bulk scraped corpora, datasets & benchmark runs
        "datasets"
        "backups"
        ".autoresearch"
        "**/benchmarking/results/"
        "**/benchmarking/data/"
        "**/research/harness_runs/"
        "**/research/runs/"
        "/home/*/files/personal/creator-research/media/"
        "/home/*/files/personal/creator-research/models/"
        "/home/*/files/personal/creator-research/data/experiments/"
        "/home/*/files/personal/creator-research/data/pilots/"
        "/home/*/files/personal/creator-research/data/libraries/*/media/"
        "/home/*/files/personal/creator-research/data/libraries/*/data/blobs/"
        "/home/*/files/personal/creator-research/data/libraries/*/data/raw/"
        "/home/*/files/gamedev/tog/review/*/runs/"
        "/home/*/files/gamedev/tog/review/run-*/"
      )
    fi

    exclude_args=()
    for pattern in "''${excludes[@]}"; do
      exclude_args+=(--exclude="$pattern")
    done

    rsync_args=(
      --archive
      --no-devices
      --no-specials
      --hard-links
      --acls
      --xattrs
      --numeric-ids
      --one-file-system
      --max-size="$max_file_size"
      --human-readable
      --stats
      --mkpath
    )

    if (( verbose )); then
      rsync_args+=(--verbose)
    else
      rsync_args+=(--info=progress2)
    fi

    if [[ -n $latest_backup ]]; then
      rsync_args+=(--link-dest="$latest_backup")
      printf 'Link base:  %s\n' "$(basename -- "$latest_backup")"
    fi

    if (( dry_run )); then
      rsync_args+=(--dry-run)
      rsync_destination="$final_destination/"
      printf 'Dry run:    %s/ -> %s\n\n' "$source_dir" "$final_destination"
    else
      mkdir -- "$partial_destination"
      partial_created=1
      rsync_destination="$partial_destination/"
      printf 'Backing up: %s/ -> %s\n\n' "$source_dir" "$final_destination"
    fi

    rsync_status=0
    rsync \
      "''${rsync_args[@]}" \
      --include-from="$includes_file" \
      --exclude-from="$cachedir_excludes_file" \
      "''${exclude_args[@]}" \
      "''${source_dir%/}/" \
      "$rsync_destination" || rsync_status=$?

    if (( rsync_status == 24 )); then
      warn "some transient files vanished while rsync was running (exit 24); continuing"
    elif (( rsync_status != 0 )); then
      exit "$rsync_status"
    fi

    if (( dry_run )); then
      printf '\nDry run complete. No files, directories, or backups were changed.\n'
      exit 0
    fi

    current_mount_source=$(findmnt -nro SOURCE --mountpoint "$backup_mount" | head -n 1)
    [[ $current_mount_source == "$mount_source" ]] ||
      die "backup mount changed while rsync was running; leaving the partial snapshot in place"

    mv -- "$partial_destination" "$final_destination"
    partial_created=0
    sync -f -- "$final_destination"
    printf '\nBackup complete: %s\n' "$final_destination"

    refresh_backups
    backup_count=''${#backups[@]}
    partial_count=''${#partial_backups[@]}
    if (( skip_cleanup )); then
      printf 'Retention cleanup skipped (%d snapshot(s) retained).\n' "$backup_count"
      exit 0
    fi

    if (( partial_count > 0 )); then
      printf '\n%d stale incomplete .partial snapshot(s) found:\n' "$partial_count"
      for candidate in "''${partial_backups[@]}"; do
        printf '  - %s\n' "$(basename -- "$candidate")"
      done
      if confirm "Delete these stale .partial snapshots?"; then
        for candidate in "''${partial_backups[@]}"; do
          candidate_parent=$(realpath -e -- "$(dirname -- "$candidate")")
          candidate_name=$(basename -- "$candidate")

          [[ $candidate_parent == "$backup_base" ]] || die "unsafe cleanup path: $candidate"
          [[ $candidate_name == ".''${BACKUP_PREFIX}"*.partial ]] || die "unsafe cleanup name: $candidate_name"
          [[ -d $candidate && ! -L $candidate ]] || die "refusing to remove a non-directory snapshot"

          printf 'Deleting %s...\n' "$candidate_name"
          rm -rf --one-file-system -- "$candidate"
        done
      else
        printf 'Stale .partial snapshots retained.\n'
      fi
    fi

    if (( backup_count <= MAX_BACKUPS )); then
      printf 'Retention: %d/%d snapshots retained.\n' "$backup_count" "$MAX_BACKUPS"
      exit 0
    fi

    excess=$((backup_count - MAX_BACKUPS))
    printf '\n%d old snapshot(s) can be removed now that the new backup succeeded:\n' "$excess"
    for ((i = 0; i < excess; i++)); do
      printf '  - %s\n' "$(basename -- "''${backups[$i]}")"
    done

    if ! confirm "Delete these old snapshots?"; then
      printf 'Old snapshots retained.\n'
      exit 0
    fi

    for ((i = 0; i < excess; i++)); do
      candidate=''${backups[$i]}
      candidate_parent=$(realpath -e -- "$(dirname -- "$candidate")")
      candidate_name=$(basename -- "$candidate")

      [[ $candidate_parent == "$backup_base" ]] || die "unsafe cleanup path: $candidate"
      [[ $candidate_name == "$BACKUP_PREFIX"* ]] || die "unsafe cleanup name: $candidate_name"
      [[ -d $candidate && ! -L $candidate ]] || die "refusing to remove a non-directory snapshot"

      printf 'Deleting %s...\n' "$candidate_name"
      rm -rf --one-file-system -- "$candidate"
    done

    printf 'Retention cleanup complete; %d snapshots retained.\n' "$MAX_BACKUPS"
  '';

  meta = with lib; {
    description = "Create selective, versioned backups of /persist";
    mainProgram = "backup-persist";
    license = licenses.mit;
    maintainers = [ ];
    platforms = platforms.linux;
  };
}
