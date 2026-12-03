#!/usr/bin/env bash
# Points the address of an instance to its server, or removes it, in its DNS
# zone at OVH (API), from the GitHub runner: deploy.yml points it at each
# deployment (one minute of life, so that a failover is seen within a
# minute), demo-delete.yml removes it. An explicit A record wins over the
# zone's wildcard (*.example.com): the instance may live on any server.
#
# The key: secrets OVH_APPLICATION_KEY, OVH_APPLICATION_SECRET and
# OVH_CONSUMER_KEY (a key created with the form of the OVH API, rights GET,
# POST, PUT and DELETE on /domain/zone/<zone>/*). Without them, nothing is
# done: the wildcard alone must then point to the right server.
#
# @usage bash dns.sh point cyclo-simon.example.com 203.0.113.7
# @usage bash dns.sh delete demo-cyclo-simon.example.com 203.0.113.7
#        (removes the A records of that name pointing to that address only)
# Environment: DNS_ZONE (default: the last two parts of the name),
#              DNS_TTL (default 60), DNS_API (default the OVH Europe API).
set -euo pipefail

die () { printf 'dns : %s\n' "$*" >&2; exit 1; }
info () { printf '  %s\n' "$*"; }

DNS_API="${DNS_API:-https://eu.api.ovh.com/1.0}"
DNS_TTL="${DNS_TTL:-60}"

action="${1:-}" name="${2:-}" ip="${3:-}"
[[ $action =~ ^(point|delete)$ ]] || die "usage : dns.sh point|delete <adresse> <adresse IP>"
[[ $name =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "adresse invalide : « $name »"
[[ $ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || die "adresse IP invalide : « $ip »"
zone="${DNS_ZONE:-$(printf '%s' "$name" | awk -F. '{print $(NF-1)"."$NF}')}"
sub="${name%."$zone"}"
{ [ "$sub" != "$name" ] && [ -n "$sub" ]; } || die "$name n'est pas dans la zone $zone"

if [ -z "${OVH_APPLICATION_KEY:-}" ] || [ -z "${OVH_APPLICATION_SECRET:-}" ] || [ -z "${OVH_CONSUMER_KEY:-}" ]; then
  echo "::notice::DNS : pas de clé OVH (secrets OVH_*) : $name n'est pas géré ici, l'entrée générique de la zone doit mener au bon serveur"
  exit 0
fi

# Calls the OVH API, signed as it asks; prints its answer, or fails with it.
#
# @param string $1 Method
# @param string $2 Path
# @param string $3 Body (JSON), may be empty
ovh () {
  local method="$1" url="$DNS_API$2" body="${3:-}" time signature answer code
  time="$(curl -fsS -m 10 "$DNS_API/auth/time")" || die "API OVH injoignable"
  signature="\$1\$$(printf '%s+%s+%s+%s+%s+%s' "$OVH_APPLICATION_SECRET" "$OVH_CONSUMER_KEY" "$method" "$url" "$body" "$time" | sha1sum | cut -d' ' -f1)"
  answer="$(curl -sS -m 20 -X "$method" "$url" -w '\n%{http_code}' \
    -H "Content-Type: application/json" \
    -H "X-Ovh-Application: $OVH_APPLICATION_KEY" \
    -H "X-Ovh-Consumer: $OVH_CONSUMER_KEY" \
    -H "X-Ovh-Timestamp: $time" \
    -H "X-Ovh-Signature: $signature" \
    ${body:+--data-raw "$body"})" || die "API OVH injoignable ($method $2)"
  code="${answer##*$'\n'}"
  answer="${answer%$'\n'*}"
  [ "${code:0:1}" = 2 ] || die "OVH refuse $method $2 (HTTP $code) : $answer"
  printf '%s\n' "$answer"
}

# The ids of the A records of the name: JSON list of numbers.
ids="$(ovh GET "/domain/zone/$zone/record?fieldType=A&subDomain=$sub" | tr -d '[] ' | tr ',' ' ')"

if [ "$action" = point ]; then
  read -ra found <<< "$ids"
  set -- "${found[@]}"
  [ "$#" -le 1 ] || die "plusieurs entrées A pour $name ($*) : à régler à la main chez OVH"
  if [ "$#" = 0 ]; then
    ovh POST "/domain/zone/$zone/record" "{\"fieldType\":\"A\",\"subDomain\":\"$sub\",\"target\":\"$ip\",\"ttl\":$DNS_TTL}" >/dev/null
    info "DNS : $name créée → $ip (durée de vie $DNS_TTL s)"
  else
    ovh PUT "/domain/zone/$zone/record/$1" "{\"target\":\"$ip\",\"ttl\":$DNS_TTL}" >/dev/null
    info "DNS : $name → $ip (durée de vie $DNS_TTL s)"
  fi
else
  removed=0
  read -ra found <<< "$ids"
  for id in "${found[@]}"; do
    target="$(ovh GET "/domain/zone/$zone/record/$id" | sed -n 's/.*"target":"\([^"]*\)".*/\1/p')"
    if [ "$target" = "$ip" ]; then
      ovh DELETE "/domain/zone/$zone/record/$id" >/dev/null
      removed=$((removed + 1))
    else
      info "DNS : $name → $target gardée (pas ce serveur, $ip)"
    fi
  done
  [ "$removed" = 0 ] || info "DNS : $name retirée"
  [ "$removed" -gt 0 ] || [ -n "$ids" ] || info "DNS : pas d'entrée pour $name, rien à retirer"
fi
# The zone is published only once refreshed.
ovh POST "/domain/zone/$zone/refresh" >/dev/null
