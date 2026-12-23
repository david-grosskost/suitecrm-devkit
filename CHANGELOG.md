# Changelog

Les versions du devkit sont des tags posés à la main (voir
[Développement](docs/developpement.md#version-et-propagation)). Ce fichier commence à la
v0.40.0 : les versions précédentes sont décrites par les pull requests de GitHub.

## v0.48.1

**Qui est concerné** : **le modèle de client et chaque client**, et **suitecrm-core**
(`@v0.48.1` dans leurs workflows). `composer.json` n'a rien à changer. Les extensions n'ont
rien à faire.

### Le test de régression ne s'arrête plus à cause du port 443

Certaines machines de GitHub ont un programme à elles, `outbound-proxy`, sur
`127.0.0.2:443`. `regression.yml` le prenait pour un conflit et s'arrêtait. Traefik écoute
sur `127.0.0.1` : les deux vivent ensemble. Seul un programme sur cette adresse, ou sur
toutes, arrête encore le test, avec un message qui dit quoi faire.

## v0.48.0

**Qui est concerné** : **le modèle de client et chaque client** (`@v0.48.0` dans leurs
workflows, devkit `^0.48`, les deux). suitecrm-core et les extensions n'ont rien à faire.

### La copie de secours réglable par client

`deploy.yml` lit la variable facultative `STANDBY_SETTING` de l'environnement `production`
(`default`, `off`, ou `15` à `1440` minutes) et l'ajoute au `.env` de la prod. Le Suite Manager
l'écrit. Sans elle, rien ne change. Voir `docs/workflows.md`, « La fréquence de la copie de
secours d'une prod ».

## v0.47.0

**Qui est concerné** : **suitecrm-core** (devkit `^0.47`, `@v0.47.0`, les deux). Les clients
et les extensions n'ont rien à faire.

### Mettre une démo à jour sans rien perdre

Nouveau workflow `demo-update.yml` : il passe une démo à une version plus récente du core et
garde ses données, ses comptes, son logo, ses extensions et sa boîte des e-mails. Il refuse
`demo-core`, une version plus ancienne, et une version à laquelle il manque une extension
installée.

- Les démos ne sont pas sauvegardées : une copie est faite à côté de la démo avant la mise à
  jour, puis remise en place si quelque chose échoue. Le retour arrière de `deploy.yml` ne
  remettait que l'ancien code.
- `server.sh` : nouvelles commandes `update-prepare`, `update-finish`, `update-cancel` et
  `update-done`. Voir `docs/workflows.md`, « Mettre une démo à jour ».

### Les e-mails d'une démo survivent à son conteneur

Mailpit gardait les e-mails dans son conteneur : ils disparaissaient quand celui-ci était
remplacé, par exemple avec une nouvelle version de Mailpit. Ils sont maintenant dans
`data/mailpit`. Au premier déploiement avec cette version, `server.sh` y recopie ceux de la
boîte en place.

## v0.46.0

**Qui est concerné** : **suitecrm-core, le modèle de client et chaque client** (devkit
`^0.46`, `@v0.46.0`, les deux). Les extensions n'ont rien à faire.

### Le test de régression revient, plus rapide et plus complet

`make test@regression` et `regression.yml` parcourent maintenant 15 écrans, en 2 à 7 secondes
chacun. Il était en pause depuis novembre : chaque écran attendait une minute.

- Un écran est prêt quand SuiteCRM n'affiche plus d'indicateur de chargement, et non plus
  quand le réseau se tait (`networkidle`) : une extension bavarde ne bloque plus le test.
- Nouveaux écrans : accueil, Prospects (liste et fiche), agenda, recherche globale, et un
  Compte enregistré pour de vrai, avec une apostrophe dans son nom. Le formulaire de création
  des Contacts n'est plus ouvert, pour rester à 15.
- Un code HTML affiché tel quel (`L&#039;Atelier`) fait échouer l'écran.
- Une seule connexion pour tous les écrans ; les fiches créées sont supprimées à la fin.
- Un tableau en français dans le résumé du job, et en cas d'échec l'artefact `regression`
  (captures et traces). Sur un poste : `.tools/regression/`.

Pour le remettre en route, dans `ci.yml` du core et de chaque client :

```yaml
  regression:
    uses: david-grosskost/suitecrm-devkit/.github/workflows/regression.yml@v0.46.0
```

Puis ajouter `regression / regression` aux contrôles obligatoires de la règle `main`
(`docs/reglages-github.md`).

## v0.45.0

**Qui est concerné** : **les 9 extensions et le modèle d'extension** (devkit `^0.45`,
`@v0.45.0`, les deux). Le core et les clients n'ont rien à faire : le nouveau job y passe
aussitôt.

### Chaque extension est installée dans SuiteCRM par sa CI

Nouveau job `install` de `checks.yml` : il fabrique le paquet de l'extension, l'installe dans
la dernière image publiée de suitecrm-core, avec une base vide, puis ouvre la connexion, les
Comptes et l'Administration. Il échoue sur une page en erreur ou une erreur fatale PHP, et
met les journaux dans le résumé du job. Compter 2 à 3 minutes, en parallèle du reste.

- Sur un poste : `make extension@install-check`.
- `install_check_paths` ajoute des pages de l'extension, `install_check: false` coupe
  l'essai. Voir `docs/extensions.md`, « L'essai d'installation ».
- Tant que `composer.json` reste en `^0.44`, le job passe avec un avertissement, sans essai.
- Une fois les extensions à jour : ajouter `checks / install` aux contrôles obligatoires de
  leur règle `main` (`docs/reglages-github.md`).

## v0.44.1

**Qui est concerné** : personne n'est obligé de suivre. Des corrections de confort, sans
changement de comportement pour une instance.

- `deploy.yml` déclare le secret facultatif `SMTP_PASSWORD` : `actionlint` ne signale plus
  rien. Les projets qui appellent avec `secrets: inherit` n'ont rien à changer.
- `client@init` annonce la bonne première version d'un client, 1.0.0 (message, commentaire
  et documentation disaient 0.1.0).
- `db@dump` ne laisse plus de fichier `.tmp` quand il échoue ou qu'on l'interrompt.
- `front@build` reconnaît un volume `suitecrm-front-<version>` abîmé et donne la commande
  pour le recréer.

## v0.44.0

**Qui est concerné** : **le modèle client et chaque client** (devkit `^0.44`, `@v0.44.0`),
pour leur nouveau workflow « Retirer le client ». Le core n'a rien à faire. Sur chaque
serveur, pour que le workflow oublie les sauvegardes : le dépôt `server` à jour et
`make sudo@install` (sans lui, le workflow donne la commande à lancer à la main).

### « Retirer le client » : `retire.yml`

Nouveau workflow réutilisable qui efface un client des serveurs, dans l'ordre : son
staging et ses adresses ; après l'approbation de `production`, sa prod (arrêtée puis
supprimée, nouvelle commande `server.sh close`) et ses adresses ; une ancienne copie
laissée par un déménagement (`MOVED_TO`) sur un autre serveur de `DEPLOY_KNOWN_HOSTS` ;
puis, si la case « supprimer aussi les sauvegardes » est cochée (par défaut), ses
sauvegardes et copies de secours (`make instance@forget` du dépôt `server`, sur chaque
serveur). Chaque étape se relance. Voir `docs/workflows.md`, « Retirer un client ».
Dans le dépôt client (`.github/workflows/retire.yml`) :

```yaml
name: Retirer le client
on:
  workflow_dispatch:
    inputs:
      confirm: {type: string, required: true}
      forget_backups: {type: boolean, default: true}
jobs:
  retire:
    permissions:
      contents: read
    uses: david-grosskost/suitecrm-devkit/.github/workflows/retire.yml@v0.44.0
    with:
      confirm: ${{ inputs.confirm }}
      forget_backups: ${{ inputs.forget_backups }}
    secrets: inherit
```

Rien à régler de plus : mêmes environnements et variables que le déploiement et le
staging, `DEPLOY_KNOWN_HOSTS` du dépôt listant tous les serveurs du client.

## v0.43.0

**Qui est concerné** : **suitecrm-core** (devkit `^0.43`, `@v0.43.0`), pour son nouveau
workflow « Copie d'une démo pour le support ». Les clients n'ont rien à faire : leur
`make app@install DATA=prod` marche comme avant, avec des messages plus clairs.

### Une démo en local : `make app@install DATA=demo DEMO=<démo>`

Le parcours de `DATA=prod`, pour une démo, dans le dépôt du core : copie par
`server.sh capture`, chiffrée pour l'ordinateur qui la demande, gardée un jour, installée
en local avec ses extensions réinstallées. Nouveau workflow réutilisable
`support-copy-demo.yml` (environnement `demo`, sans approbation ; `server_host` et
`server_host_key` comme les autres workflows de démo, donnés par `DEMO_HOST` et
`DEMO_HOST_KEY`). Dans le core :

```yaml
on:
  workflow_dispatch:
    inputs:
      demo: {type: string, required: true}
      recipient: {type: string, required: true}
      server_host: {type: string, default: ""}
      server_host_key: {type: string, default: ""}
jobs:
  copy:
    permissions:
      contents: read
    uses: david-grosskost/suitecrm-devkit/.github/workflows/support-copy-demo.yml@v0.43.0
    with:
      demo: ${{ inputs.demo }}
      recipient: ${{ inputs.recipient }}
      server_host: ${{ inputs.server_host }}
      server_host_key: ${{ inputs.server_host_key }}
    secrets: inherit
```

### `gh` vérifié avant l'installation

Avec `DATA=prod` ou `DATA=demo`, `gh` est vérifié **avant** d'installer l'instance :
installé (sinon : `winget install --id GitHub.cli`, ou `make git@gh`), connecté (sinon :
`gh auth login --web`), avec accès au dépôt et à son workflow. Avant, ces erreurs
n'arrivaient qu'après l'installation.

## v0.42.1 (à venir)

**Qui est concerné** : **suitecrm-core** (devkit `@v0.42.1`), pour son nouveau workflow
« Ajouter des extensions à une démo », lancé par le Suite Manager. Les clients peuvent
monter à `@v0.42.1` quand ils veulent (le correctif de `retire`) : rien ne change sinon.

### `demo-extensions.yml` : ajouter des extensions à une démo

Un workflow réutilisable dédié, plutôt qu'un mode de `demo-configure.yml` : il ne reçoit
que la clé de déploiement et ne fait que `server.sh extensions`, après avoir vérifié que
toutes les extensions sont au catalogue de l'image de la démo. Il ne peut donc changer ni
les administrateurs (un `demo-configure.yml` sans empreinte donne un nouveau mot de passe
au prospect), ni le logo, ni les données. Même groupe de concurrence que les autres
workflows de la même démo.

```yaml
jobs:
  extensions:
    permissions: {}
    uses: david-grosskost/suitecrm-devkit/.github/workflows/demo-extensions.yml@v0.42.1
    with:
      demo: ${{ inputs.client }}
      extensions: ${{ inputs.extensions }}
      server_host: ${{ inputs.server_host }}
      server_host_key: ${{ inputs.server_host_key }}
    secrets: inherit
```

### `retire` après un déménagement

`move.yml` effaçait le `server.sh` du devkit après `move-done` : l'ancienne instance
gardait le sien, qui pouvait ne pas connaître `retire`. Il le garde maintenant comme
`server.sh` de l'instance. Pour une instance déménagée avec la v0.42.0, prendre d'abord le
`server.sh` de la v0.42.1 (commande dans [Workflows](docs/workflows.md)).

## v0.42.0 (à venir)

**Qui est concerné** : **le modèle client (suitecrm-client-template) et les clients**
(Cyclo Simon, LudoGeek). Ils montent le devkit (`composer.json` et `@v0.42.0`) et ajoutent
un workflow « Déménager » qui appelle `move.yml` (lancé par le Suite Manager, bouton
« Modifier l'emplacement sur les serveurs ») :

```yaml
on:
  workflow_dispatch:
    inputs:
      environment: {type: choice, options: [production, staging], required: true}
      confirm: {type: string, required: true}
      server_host: {type: string, required: true}
      server_host_key: {type: string, required: true}
jobs:
  move:
    permissions:
      contents: read
    uses: david-grosskost/suitecrm-devkit/.github/workflows/move.yml@v0.42.0
    with:
      environment: ${{ inputs.environment }}
      confirm: ${{ inputs.confirm }}
      server_host: ${{ inputs.server_host }}
      server_host_key: ${{ inputs.server_host_key }}
    secrets: inherit
```

Rien d'autre ne change pour eux : sans « Déménager », tout marche comme avant.

### `move.yml` : déménager une prod ou un staging

- **Prod** (approbation de la prod) : sauvegarde `pre-move` de l'ancien serveur ; même
  version installée sur le nouveau, avec le `.env.local` de l'ancien (mêmes mots de passe),
  pas encore exposée ; coupure courte : arrêt, capture complète (base, `custom/`,
  `upload/`, `config_override.php`), restauration sur le nouveau serveur, test de fumée,
  bascule de l'adresse, test par l'adresse. L'ancienne instance reste arrêtée, marquée
  `MOVED_TO`, jamais supprimée. Un échec avant la bascule remet tout comme avant.
- **Staging** : supprimé sur l'ancien serveur, recréé sur le nouveau, puis rempli d'une
  copie de la prod (approbation de la prod).
- Le workflow ne change pas `DEPLOY_HOST` : le Suite Manager le fait une fois le
  déménagement réussi.

### `server.sh` : les commandes du déménagement

`move-prepare`, `move-out`, `move-in` (nouveau mode de restauration : rien retiré, aucun
mot de passe changé), `move-cancel`, `move-done`, `move-discard`, et `retire` pour
supprimer plus tard l'ancienne instance. `deploy` refuse une prod marquée `MOVED_TO`.

### Test de fumée sur un serveur donné

`SMOKE_IP=<adresse IP> make test@smoke` teste l'instance sur ce serveur, quoi que dise le
DNS (le nouveau serveur, avant la bascule).

Voir [Workflows GitHub](docs/workflows.md#déménager-une-instance).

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
