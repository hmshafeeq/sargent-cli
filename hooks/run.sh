#!/usr/bin/env sh
# The pre-commit entry: hooks/run.sh <tag> <sargent arguments>.
# The tag comes from the hook entry, because pre-commit's clone holds no tags.
# It names the major version, and the signed channel file of that major version
# names the release to run, so a repo pins sargent once per major version. The
# file is read again after a day. With no channel file, the tag itself runs.
# Each binary is downloaded once per tag into a cache that this script alone
# writes. A sargent on PATH is never used. The cached copy is not hashed
# again on each run; README.md, "What the checks protect", says why.
set -eu
pinned=$1
shift
here=$(cd "$(dirname "$0")/.." && pwd)
. "$here/hooks/lib.sh"

sargent_valid_tag "$pinned" || sargent_die "the hook entry names $pinned, not a release tag."
target=$(sargent_target)
store=${XDG_CACHE_HOME:-$HOME/.cache}/sargent
binary_of() { echo "$store/$1/$target/sargent$(sargent_exe "$target")"; }

# recent FILE MINUTES: FILE was written in the last MINUTES.
recent() { [ -n "$(find "$1" -mmin "-$2" 2>/dev/null)" ]; }

channel=$(sargent_major "$pinned")
state=$store/channel/$channel
if ! recent "$state" 1440 && ! recent "$state.tried" 60; then
	sargent_need
	sargent_channel_fetch "$channel" "$here/allowed_signers" "$state" || {
		mkdir -p "$store/channel" && : >"$state.tried"
	}
fi
tag=$(sargent_channel_tag "$state" "$channel")
tag=${tag:-$pinned}

bin=$(binary_of "$tag")
if [ ! -x "$bin" ]; then
	sargent_need
	status=0
	sargent_install "$tag" "$bin" "$here/allowed_signers" || status=$?
	# A release that cannot be fetched must not stop a repo that has a
	# checked one. A failed check (status 1) still stops the commit.
	case $status in
	2 | 3)
		for old in "$(cat "$state.ran" 2>/dev/null)" "$pinned"; do
			sargent_valid_tag "$old" && [ -x "$(binary_of "$old")" ] || continue
			echo "sargent: cannot get $tag for $target yet; $old runs instead." >&2
			tag=$old
			bin=$(binary_of "$old")
			status=0
			break
		done
		;;
	esac
	case $status in
	0) ;;
	2)
		echo "sargent: cannot download $tag for $target." >&2
		echo "fix: check the network, then commit again. The binary downloads once per version." >&2
		exit 1
		;;
	3)
		case $target in
		windows-x64)
			echo "sargent: release $tag has no Windows build. A final release ships windows-x64 only while SARGENT_WINDOWS_FINAL=yes in dist/hooks/lib.sh." >&2
			echo "fix: pin a release-candidate tag (vX.Y.Z-rcN) in the hook entry and in rev, or commit from WSL2 (Ubuntu), where the linux-x64 release runs." >&2
			;;
		*)
			echo "sargent: release $tag has no build for $target." >&2
			echo "fix: pin a release that lists $target, or report this to the sargent maintainer." >&2
			;;
		esac
		exit 1
		;;
	*)
		echo "sargent: the $tag release failed the check above, so the hook did not run it." >&2
		echo "fix: report the lines above to the sargent maintainer. Do not skip the hook." >&2
		exit 1
		;;
	esac
fi
said=$("$bin" version) || said=""
[ "$said" = "$tag" ] || sargent_die "$bin reports '$said', not $tag. fix: rm -r $store/$tag"
[ "$(cat "$state.ran" 2>/dev/null)" = "$tag" ] ||
	{ mkdir -p "$store/channel" && echo "$tag" >"$state.ran"; }
exec "$bin" "$@"
