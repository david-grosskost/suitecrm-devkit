# Changelog

Les versions du devkit sont des tags posés à la main (voir
[Développement](docs/developpement.md#version-et-propagation)). Ce fichier commence à la
v0.40.0 : les versions précédentes sont décrites par les pull requests de GitHub.

## v0.41.0 (à venir)

**Qui est concerné** :

- **suitecrm-core**, pour « Autoriser une clé » : le nouveau workflow réutilisable
  `authorize-key.yml` (son workflow appelant viendra au lot 4) ;
- **le modèle client (suitecrm-client-template) et les clients**, pour `promote.yml` : ils
  en profitent en montant le devkit (`composer.json` et `@v0.41.0`). Rien à changer pour
  Cyclo Simon et LudoGeek : sans les nouvelles entrées, rien ne change.

### `promote.yml` : la démo sur n'importe quel serveur

Deux entrées facultatives, `demo_host` et `demo_host_key`, sur le modèle de `server_host`
et `server_host_key` de `deploy.yml` et vérifiées de même : données (par le Suite
Manager), elles remplacent la variable `DEMO_DEPLOY_HOST`, et leur ligne s'ajoute au
`known_hosts` de la machine de GitHub.

### `authorize-key.yml` : autoriser ou retirer la clé d'un dépôt client

Lancé dans suitecrm-core (environnement `servers`, approbation de David) : sur chaque
serveur donné, ajoute, remplace ou retire la ligne
`restrict ssh-ed25519 <base64> deploy@suitecrm-client-<client>` de l'`authorized_keys` de
`deploy` (`deploy/authorize-key.sh`), sans jamais toucher une autre ligne. Résumé par
serveur.

Voir [Workflows GitHub](docs/workflows.md#passage-dune-démo-en-prod) et
[Clés de déploiement des clients](docs/workflows.md#clés-de-déploiement-des-clients).

## v0.40.0 (à venir)

**Qui est concerné** : tous les dépôts qui appellent les workflows réutilisables du devkit
(suitecrm-core, projets clients, extensions). Ils en profitent en montant le devkit
(`composer.json` et `@v0.40.0` dans `.github/workflows/`, la pull request de Dependabot du
groupe `devkit`). Rien à changer dans les projets, rien ne change sur un poste.

### Les workflows ne dépendent plus de Docker Hub

Docker Hub limite les téléchargements anonymes par adresse, et les machines de GitHub
partagent les leurs : « Supprimer une démo » a échoué le 16 décembre 2026 sur
« 429 Too Many Requests » avant même de joindre le serveur.

- « Install the devkit » utilise le PHP 8.4 et le Composer de la machine de GitHub
  (`shivammathur/setup-php`) puis `composer install`, au lieu de `make`, qui téléchargeait
  `composer:2` : checks, demo-delete, deploy, promote, regression, release, scan,
  staging-refresh, support-copy, zap.
- Les images des outils (`.make/scripts/lib.sh`) passent par le miroir de Google
  `mirror.gcr.io` quand `DOCKER_HUB_MIRROR` est posée, ce que font les workflows. Vide sur
  un poste : rien ne change en local.
- `regression.yml` règle Docker pour tirer par ce miroir (images des fichiers Compose,
  `FROM` du Dockerfile) ; `release.yml` règle BuildKit de même pour l'image publiée.

Voir [Workflows GitHub](docs/workflows.md#sans-docker-hub) et
[Dépannage](docs/depannage.md).
