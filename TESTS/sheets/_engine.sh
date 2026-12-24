#!/bin/sh
# TESTS/sheets/_engine.sh -- a stand-in for docker, podman, nerdctl and wsl that remembers what it was told. Not a
# container engine: a container is a line in a file and a folder below $S, nothing is isolated, nothing is downloaded.
# TESTS/sheets/_engine.lua copies it under those names into a folder of its own and puts that first on the PATH.
# Each call is written to calls.log (program, cwd, argv, environment) before it is answered.
# It deletes only below its own state folder: every path is built with ${x:?}, so an empty part ends the script.
S=$(dirname "$0")/state
[ -d "$S" ] || exit 70
me=$(basename "$0")
D=$S/$me
mkdir -p "$D/c" "$D/i" "$D/root" "$D/volume" "$D/network"
{
  printf 'program=%s\ncwd=%s\n' "$me" "$(pwd)"
  for a in "$@"; do printf 'arg=%s\n' "$a"; done
  env | sed 's/^/env=/'
  echo end
} >"$S/rec.$$"
cat "$S/rec.$$" >>"$S/calls.log"

die() { echo "$1" >&2; exit "${2:-1}"; }
[ -e "$D/stopped" ] && die "Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?"

# A container: $D/c/<name> holds id|state|image|host folder|folder in the container
read_c() { IFS='|' read -r id state image host target <"$1"; }
find_c() {
  c=
  for f in "$D"/c/*; do
    [ -e "$f" ] || continue
    read_c "$f"
    n=$(basename "$f")
    case "$n" in "$1") c=$n; return 0 ;; esac
    case "$id" in "$1"*) c=$n; return 0 ;; esac
  done
  die "Error response from daemon: No such container: $1"
}
put_c() { printf '%s|%s|%s|%s|%s\n' "$id" "$state" "$image" "$host" "$target" >"$D/c/$1"; }
drop_c() { rm -f "${D:?}/c/${1:?}"; }
new_id() { printf '%s' "$1" | cksum | awk '{ printf "%08xfeed", $1 }'; }
# An image: $D/i/<n> holds id|repository|tag|size
ref_of() { case "$1" in *:*) echo "$1" ;; *) echo "$1:latest" ;; esac; }
read_i() { IFS='|' read -r iid repo tag size <"$1"; }
find_i() {
  want=$(ref_of "$1")
  for f in "$D"/i/*; do
    [ -e "$f" ] || continue
    read_i "$f"
    [ "$repo:$tag" = "$want" ] && return 0
    [ "$iid" = "$1" ] && return 0
  done
  return 1
}
put_i() { # id ref size
  r=$(ref_of "$2")
  printf '%s|%s|%s|%s\n' "$1" "${r%:*}" "${r##*:}" "$3" >"$D/i/$(printf '%s' "$r" | cksum | cut -d' ' -f1)"
}
drop_i() { rm -f "${D:?}/i/$(basename "${1:?}")"; }
# Folder $1 of container $c on this machine: below its mount, or below its own root.
inside() {
  if [ -n "$target" ]; then
    case "$1" in "$target" | "$target"/*) echo "$host${1#"$target"}"; return ;; esac
  fi
  echo "$D/root/$c$1"
}

if [ "$me" = wsl ]; then
  # wsl.exe answers in UTF-16 LE with CR LF. A distro: $D/c/<name> holds state|version
  say() { printf '%s\r\n' "$1" | iconv -f UTF-8 -t UTF-16LE; }
  known() { [ -e "$D/c/$1" ] || { say "There is no distribution with the supplied name."; exit 1; }; }
  case "$1" in
  --list)
    say "  NAME            STATE           VERSION"
    for f in "$D"/c/*; do
      [ -e "$f" ] || continue
      IFS='|' read -r state version <"$f"
      n=$(basename "$f")
      mark=' '
      [ "$(cat "$D/default" 2>/dev/null)" = "$n" ] && mark='*'
      say "$(printf '%s %-15s %-15s %s' "$mark" "$n" "$state" "$version")"
    done
    ;;
  -d | --distribution) known "$2"; echo "Running|2" >"$D/c/$2" ;;
  --terminate) known "$2"; echo "Stopped|2" >"$D/c/$2" ;;
  --set-default | -s) known "$2"; echo "$2" >"$D/default" ;;
  --set-version) known "$2"; echo "Stopped|$3" >"$D/c/$2" ;;
  --export) known "$2"; echo "distro $2" >"$3" ;;
  --import) [ -f "$4" ] || { say "The system cannot find the file specified."; exit 1; }; echo "Stopped|2" >"$D/c/$2" ;;
  --shutdown) for f in "$D"/c/*; do echo "Stopped|2" >"$f"; done ;;
  esac
  exit 0
fi

verb=$1
[ $# -gt 0 ] && shift
case "$verb" in
version | info) echo "$me stand-in" ;;
ps)
  [ -s "$D/slow" ] && sleep "$(cat "$D/slow")"
  sep=
  [ "$me" = podman ] && printf '['
  for f in "$D"/c/*; do
    [ -e "$f" ] || continue
    read_c "$f"
    n=$(basename "$f")
    if [ "$me" = podman ]; then
      printf '%s{"Id":"%s","Names":["%s"],"State":"%s","Image":"%s"}' "$sep" "$id" "$n" "$state" "$image"
      sep=,
    else
      printf '{"ID":"%s","Names":"%s","State":"%s","Image":"%s"}\n' "$id" "$n" "$state" "$image"
    fi
  done
  [ "$me" = podman ] && echo ']'
  exit 0
  ;;
start | restart | unpause | stop | kill | pause)
  while [ "${1#-}" != "$1" ]; do shift; done
  find_c "$1"
  case "$verb" in stop | kill) state=exited ;; pause) state=paused ;; *) state=running ;; esac
  put_c "$c"
  [ "$verb" = kill ] && [ -s "$D/$c.pid" ] && kill "$(cat "$D/$c.pid")" 2>/dev/null # what runs in it ends with it
  echo "$1"
  ;;
rm)
  force=
  [ "$1" = -f ] && { force=1; shift; }
  find_c "$1"
  [ "$state" = running ] && [ -z "$force" ] &&
    die "Error response from daemon: cannot remove container \"/$c\": container is running: stop the container before removing or force remove"
  drop_c "$c"
  echo "$1"
  ;;
rename) find_c "$1"; put_c "$2"; drop_c "$c"; mv "$D/root/$c" "$D/root/$2" ;;
run)
  name= host= target= gone=
  while :; do
    case "$1" in
    -d) shift ;;
    --rm) gone=1; shift ;;
    --name) name=$2; shift 2 ;;
    -v) host=${2%:*}; target=${2##*:}; shift 2 ;;
    -p | -e | --network | -w) shift 2 ;;
    -*) die "unknown flag: $1" 125 ;;
    *) break ;;
    esac
  done
  image=$1
  shift
  [ -n "$name" ] || name=quiet_noether
  [ -e "$D/c/$name" ] && die "Conflict. The container name \"/$name\" is already in use" 125
  id=$(new_id "$name") state=running
  put_c "$name"
  mkdir -p "$D/root/$name/tmp"
  if [ -n "$gone" ]; then # attached: the command runs here, the container goes with it
    "$@" &
    echo $! >"$D/$name.pid"
    wait $!
    code=$?
    drop_c "$name"
    exit $code
  fi
  echo "$id"
  ;;
exec)
  dir=/
  while :; do
    case "$1" in
    -it) shift ;;
    -w) dir=$2; shift 2 ;;
    -*) die "unknown flag: $1" 125 ;;
    *) break ;;
    esac
  done
  find_c "$1"
  shift
  [ "$state" = running ] || die "Error response from daemon: container $c is not running"
  cd "$(inside "$dir")" || die "OCI runtime exec failed: no such directory: $dir" 126
  echo "inside $c at $dir"
  PS1='box$ ' exec "$@"
  ;;
cp)
  for side in 1 2; do
    p=$1
    case "$p" in
    /* | .*) ;;
    *:*) find_c "${p%%:*}"; p=$(inside "${p#*:}") ;;
    esac
    [ $side = 1 ] && from=$p || to=$p
    shift
  done
  cp -r -- "$from" "$to"
  ;;
inspect)
  if find_i "$1"; then
    printf '[{"Id":"sha256:%s","RepoTags":["%s:%s"]}]\n' "$iid" "$repo" "$tag"
  else
    find_c "$1"
    mounts=
    [ -n "$host" ] && mounts=$(printf '{"Type":"bind","Source":"%s","Destination":"%s"}' "$host" "$target")
    [ -e "$D/nomounts" ] && mounts=
    printf '[{"Id":"%s","Name":"/%s","State":{"Status":"%s"},"Mounts":[%s]}]\n' "$id" "$c" "$state" "$mounts"
  fi
  ;;
top) find_c "$1"; printf 'UID PID CMD\nroot 1 sleep infinity\n' ;;
stats) printf 'CONTAINER CPU MEM\n%s 0.42%% 7MiB\n' "$2" ;;
images)
  sep=
  [ "$me" = podman ] && printf '['
  for f in "$D"/i/*; do
    [ -e "$f" ] || continue
    read_i "$f"
    if [ "$me" = podman ]; then
      printf '%s{"Id":"%s","Names":["%s:%s"],"Size":7340032}' "$sep" "$iid" "$repo" "$tag"
      sep=,
    else
      printf '{"ID":"%s","Repository":"%s","Tag":"%s","Size":"%s"}\n' "$iid" "$repo" "$tag" "$size"
    fi
  done
  [ "$me" = podman ] && echo ']'
  exit 0
  ;;
pull)
  case "$1" in --help) echo "Usage: $me pull [OPTIONS] NAME"; exit 0 ;; -*) die "unknown flag: $1" 125 ;; esac
  echo "Pulling from library/$1"
  [ -s "$D/slow" ] && sleep "$(cat "$D/slow")"
  put_i "$(new_id "$1")" "$1" 7.8MB
  echo "Status: Downloaded newer image for $1"
  ;;
logs)
  case "$1" in -f | --follow) shift ;; *) die "the stand-in only follows logs" ;; esac
  find_c "$1"
  echo $$ >"$D/follow.pid"
  n=0
  while :; do n=$((n + 1)); echo "tick $n"; sleep 0.2; done
  ;;
tag) find_i "$1" || die "No such image: $1"; put_i "$iid" "$2" "$size" ;;
rmi) find_i "$1" || die "No such image: $1"; drop_i "$f"; echo "Untagged: $1" ;;
build)
  file=
  while [ $# -gt 1 ]; do
    case "$1" in -t) name=$2 ;; -f) file=$2 ;; *) die "unknown flag: $1" 125 ;; esac
    shift 2
  done
  [ -d "$1" ] || die "unable to prepare context: path \"$1\" not found"
  [ -f "${file:-$1/Dockerfile}" ] || die "failed to read dockerfile: ${file:-$1/Dockerfile}"
  echo "STEP 1/1: $(head -n 1 "${file:-$1/Dockerfile}")"
  put_i "$(new_id "$name")" "$name" 9.1MB
  echo "Successfully tagged $name"
  ;;
save) find_i "$3" || die "No such image: $3"; cp -- "$f" "$2" ;;
load)
  [ -f "$2" ] || die "open $2: no such file or directory"
  read_i "$2"
  put_i "$iid" "$repo:$tag" "$size"
  ;;
push)
  find_i "$1" || die "No such image: $1"
  [ -s "$D/login" ] || die "denied: requested access to the resource is denied"
  echo "$1" >>"$D/pushed"
  ;;
login)
  IFS= read -r word
  [ "$word" = "$(cat "$D/secret")" ] || die "unauthorized: incorrect username or password"
  echo "$2" >"$D/login"
  ;;
logout) : >"$D/login" ;;
container) # prune
  for f in "$D"/c/*; do
    [ -e "$f" ] || continue
    read_c "$f"
    [ "$state" = exited ] && drop_c "$(basename "$f")"
  done
  exit 0
  ;;
image) # prune
  for f in "$D"/i/*; do
    [ -e "$f" ] || continue
    read_i "$f"
    [ "$repo" = "<none>" ] && drop_i "$f"
  done
  exit 0
  ;;
volume | network)
  sub=$1
  shift
  case "$sub" in
  ls) for f in "$D/$verb"/*; do [ -e "$f" ] && printf '{"Name":"%s","Driver":"local"}\n' "$(basename "$f")"; done ;;
  create) : >"$D/$verb/$1"; echo "$1" ;;
  rm)
    [ -e "$D/$verb/$1" ] || die "no such $verb: $1"
    rm -f "${D:?}/${verb:?}/${1:?}"
    echo "$1"
    ;;
  esac
  exit 0
  ;;
compose)
  file=$2
  [ -f "$file" ] || die "open $file: no such file or directory"
  shift 2
  sub=$1
  project=$(basename "$(dirname "$file")" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9_-' | sed 's|^[_-]*||')
  names=$(sed -n '/^services:/,/^[a-r]/s/^  \([A-Za-z0-9_-]*\):.*$/\1/p' "$file")
  [ -s "$D/slow" ] && sleep "$(cat "$D/slow")"
  for n in $names; do
    full=$project-$n-1
    case "$sub" in
    up) id=$(new_id "$full") state=running image=alpine host= target=; put_c "$full"; echo "Container $full  Started" >&2 ;;
    down) drop_c "$full"; echo "Container $full  Removed" >&2 ;;
    ps) [ -e "$D/c/$full" ] && echo "$full" ;;
    esac
  done
  exit 0
  ;;
*) die "$me: '$verb' is not a command of the stand-in" ;;
esac
