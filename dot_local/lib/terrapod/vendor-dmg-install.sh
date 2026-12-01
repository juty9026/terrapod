#!/bin/sh

vendor_dmg_work_dir=
vendor_dmg_stage_dir=
vendor_dmg_mount_dir=
vendor_dmg_install_step=

vendor_dmg_cleanup() {
  cleanup_status=0

  if [ -n "$vendor_dmg_stage_dir" ]; then
    rm -rf "$vendor_dmg_stage_dir" || cleanup_status=1
    vendor_dmg_stage_dir=
  fi

  if [ -n "$vendor_dmg_mount_dir" ]; then
    mounted_dir="$vendor_dmg_mount_dir"
    vendor_dmg_mount_dir=

    if ! hdiutil detach "$mounted_dir" -quiet && ! hdiutil detach "$mounted_dir" -quiet -force; then
      # Leave the working directory in place while it holds a mount.
      vendor_dmg_work_dir=
      return 1
    fi
  fi

  if [ -n "$vendor_dmg_work_dir" ]; then
    rm -rf "$vendor_dmg_work_dir" || cleanup_status=1
    vendor_dmg_work_dir=
  fi

  return "$cleanup_status"
}

vendor_dmg_bundle_id() {
  plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null
}

vendor_dmg_install() {
  app_name="$1"
  app_slug="$2"
  app_bundle="$3"
  bundle_id="$4"
  system_applications="${TERRAPOD_MACOS_APPLICATIONS_DIR:-/Applications}"
  destination="$system_applications/$app_bundle"
  occupied_step="$destination is occupied. Move it aside"

  for installed_app in "$destination" "$HOME/Applications/$app_bundle"; do
    [ "$(vendor_dmg_bundle_id "$installed_app")" != "$bundle_id" ] || return 0
  done

  if [ -e "$destination" ] || [ -L "$destination" ]; then
    vendor_dmg_install_step="$occupied_step"
    return 1
  fi

  vendor_dmg_install_step="unsupported architecture"
  case "$(terrapod_homebrew_hardware_arch darwin)" in
    arm64) dmg_url="$5" ;;
    x86_64) dmg_url="$6" ;;
    *) return 1 ;;
  esac

  # Stage beside the destination for a same-volume rename.
  vendor_dmg_install_step="write access to $system_applications"
  vendor_dmg_stage_dir="$(mktemp -d "$system_applications/.terrapod-$app_slug.XXXXXX")" || return 1

  echo "Installing $app_name..."
  vendor_dmg_install_step="download"
  vendor_dmg_work_dir="$(mktemp -d "${TMPDIR:-/tmp}/terrapod-$app_slug.XXXXXX")" || return 1
  dmg_path="$vendor_dmg_work_dir/$app_slug.dmg"
  curl -fsSL --retry 3 "$dmg_url" -o "$dmg_path" || return 1

  vendor_dmg_install_step="DMG mount"
  mount_dir="$vendor_dmg_work_dir/mount"
  mkdir "$mount_dir" || return 1
  hdiutil attach "$dmg_path" -nobrowse -noautoopen -readonly -mountpoint "$mount_dir" >/dev/null || return 1
  vendor_dmg_mount_dir="$mount_dir"

  vendor_dmg_install_step="DMG identity check"
  source_app="$mount_dir/$app_bundle"
  [ ! -L "$source_app" ] && [ "$(vendor_dmg_bundle_id "$source_app")" = "$bundle_id" ] || return 1

  vendor_dmg_install_step="copy"
  staged_app="$vendor_dmg_stage_dir/$app_bundle"
  ditto "$source_app" "$staged_app" || return 1

  # Pass the parent directory to keep a concurrently installed bundle from
  # being interpreted as a directory to move the staged bundle into.
  if [ ! -e "$destination" ] && [ ! -L "$destination" ]; then
    mv -n "$staged_app" "$system_applications/" || true
  fi
  [ "$(vendor_dmg_bundle_id "$destination")" = "$bundle_id" ] && return 0
  if [ -e "$destination" ] || [ -L "$destination" ]; then
    vendor_dmg_install_step="$occupied_step"
  fi
  return 1
}
