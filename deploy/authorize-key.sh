#!/usr/bin/env bash
# Authorizes, or revokes, the deploy key of a client's repository on this
# server, in the authorized_keys of the user running it (deploy). Run over SSH
# by authorize-key.yml, from suitecrm-core, whose key opens every server.
#
# A client's key is one line, always written by this script:
#   restrict ssh-ed25519 <base64> deploy@suitecrm-client-<slug>
# restrict: no port forwarding, no agent, no terminal. The comment names the
# repository: it is how a key is found again, and how it is removed. Every
# other line is left as it is, never read further than its last field.
#
# authorize: adds the line, or replaces the line with that comment when it
#            holds another key (a new key for the client).
# revoke:    removes the line with that comment, and no other.
#
# The file is rewritten through a copy beside it (mode 600), then mv. A line
# with that comment but not in the expected format, or two of them: refused,
# nothing changed. Prints one word: added, present, replaced, removed, absent.
#
# @usage bash authorize-key.sh authorize suitecrm-client-acme 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI…'
# @usage bash authorize-key.sh revoke suitecrm-client-acme
# Environment: AUTHORIZED_KEYS (default ~/.ssh/authorized_keys).
set -euo pipefail

die () { printf 'authorize-key : %s\n' "$*" >&2; exit 1; }

# An Ed25519 public key: 51 bytes, 68 base64 characters, always this prefix.
KEY_PATTERN='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI[A-Za-z0-9+/]{43}'
REPOSITORY_PATTERN='suitecrm-client-[a-z0-9]+(-[a-z0-9]+)*'

mode="${1:-}" repository="${2:-}" key="${3:-}"
file="${AUTHORIZED_KEYS:-$HOME/.ssh/authorized_keys}"

[[ $mode =~ ^(authorize|revoke)$ ]] || die "usage : authorize-key.sh authorize|revoke suitecrm-client-<client> [clé]"
{ [[ $repository =~ ^${REPOSITORY_PATTERN}$ ]] && [ "${#repository}" -le 60 ]; } \
  || die "dépôt invalide : « $repository » (attendu : suitecrm-client-<client>)"
if [ "$mode" = authorize ]; then
  [[ $key =~ ^${KEY_PATTERN}$ ]] || die "clé invalide : une ligne « ssh-ed25519 AAAA… », sans option ni commentaire"
else
  [ -z "$key" ] || die "revoke ne prend pas de clé"
fi
# Never created here: the file holds at least the key of suitecrm-core.
[ -f "$file" ] || die "$file introuvable"

comment="deploy@$repository"
wanted="restrict $key $comment"

tmp="$(mktemp "$file.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
# The rights of the file kept (600 if they cannot be read).
chmod --reference="$file" "$tmp" 2>/dev/null || chmod 600 "$tmp"

found=0 same=0
while IFS= read -r line || [ -n "$line" ]; do
  last="${line##* }"
  if [ "$last" != "$comment" ]; then
    printf '%s\n' "$line" >> "$tmp"
    continue
  fi
  [[ $line =~ ^restrict\ ${KEY_PATTERN}\ ${comment}$ ]] \
    || die "ligne inattendue pour $comment : rien n'est modifié"
  found=$((found + 1))
  [ "$found" = 1 ] || die "plusieurs lignes pour $comment : rien n'est modifié"
  [ "$line" = "$wanted" ] && same=1
  # authorize: the line at its place, with the given key; revoke: left out.
  [ "$mode" = revoke ] || printf '%s\n' "$wanted" >> "$tmp"
done < "$file"

case "$mode:$found:$same" in
  authorize:1:1) result=present ;;
  authorize:1:0) result=replaced ;;
  authorize:0:*) printf '%s\n' "$wanted" >> "$tmp"; result=added ;;
  revoke:1:*) result=removed ;;
  revoke:0:*) result=absent ;;
esac

if [ "$result" = present ] || [ "$result" = absent ]; then
  rm -f "$tmp"
else
  mv -f "$tmp" "$file"
fi
trap - EXIT
echo "$result"
