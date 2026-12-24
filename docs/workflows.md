# Workflows GitHub

Le devkit publie des workflows **réutilisables** : chaque projet les appelle depuis son
`.github/workflows/`, à la version du devkit de son `composer.json`.

```yaml
jobs:
  checks:
    uses: david-grosskost/suitecrm-devkit/.github/workflows/checks.yml@vX.Y.Z
```

Ils lancent les mêmes commandes `make` que sur un poste. Le détail de chaque paramètre est
en tête du fichier du workflow.

**Dans cette page :**

- La CI : [Sans Docker Hub](#sans-docker-hub), [Contrôles obligatoires](#contrôles-obligatoires),
  [Essai d'installation d'une extension](#essai-dinstallation-dune-extension),
  [Test de régression](#test-de-régression-dans-la-ci), [Release](#release)
- [Déploiement](#déploiement) : [e-mails d'une prod](#les-e-mails-dune-prod),
  [copie de secours](#la-fréquence-de-la-copie-de-secours-dune-prod),
  [adresse (DNS)](#ladresse-de-linstance-dns)
- [Démos pour un client](#démos-pour-un-client) : [mettre à jour](#mettre-une-démo-à-jour)
- La vie d'un client : [passage en prod](#passage-dune-démo-en-prod),
  [clés de déploiement](#clés-de-déploiement-des-clients), [staging](#staging-dun-client),
  [livrer un lot d'extensions](#livrer-un-lot-dextensions),
  [déménager](#déménager-une-instance), [retirer](#retirer-un-client),
  [support](#support-dun-client)

| Workflow | Quand | Ce qu'il fait |
|---|---|---|
| `checks.yml` | chaque pull request | format des commits et du titre, contrôles des hooks sur tous les fichiers, lint, PHPStan, format d'extension, paquet et scanner, module Angular, tests unitaires, failles des dépendances ; pour une extension, essai d'installation dans SuiteCRM |
| `regression.yml` | chaque pull request (core, projets clients) | installe le reverse-proxy, une instance neuve avec **toutes** les extensions de l'image et les données de démo, puis `make test@regression` |
| `release.yml` | chaque push sur `main` | release-please tient à jour la pull request de version ; à son merge : tag, release GitHub, image Docker scannée puis publiée sur GHCR, paquet d'extension joint à la release |
| `deploy.yml` | à la demande, ou après une release | déploie une version sur un serveur en SSH ; sauvegarde le serveur avant, lance le smoke test après, remet la version précédente en cas d'échec |
| `seed.yml` | à la demande | charge les données de démo dans une démo déployée ; refusé en production |
| `demo-configure.yml` | à la demande, après `deploy.yml` | prépare une démo pour un client : extensions, administrateurs (commercial et prospect), logo |
| `demo-extensions.yml` | à la demande, depuis le Suite Manager | ajoute des extensions du catalogue de l'image à une démo existante, et rien d'autre (ni administrateurs, ni mot de passe, ni logo) |
| `demo-update.yml` | à la demande, depuis le Suite Manager | met une démo à jour vers une version plus récente, sans rien perdre de ce qui y a été saisi ; la remet telle qu'avant en cas d'échec |
| `demo-delete.yml` | à la demande | supprime une démo pour un client, ou le staging d'un client, données comprises, après confirmation par son nom |
| `staging-refresh.yml` | à la demande, après `deploy.yml` en staging | recopie la prod d'un client dans son staging (approbation de la prod), la prod n'est que lue |
| `support-copy-demo.yml` | `make app@install DATA=demo DEMO=…` (dans le core) | copie d'une démo, chiffrée pour un seul ordinateur, gardée un jour (environnement `demo`, sans approbation) |
| `support-copy.yml` | `make app@install DATA=prod` | copie de la prod d'un client, chiffrée pour un seul ordinateur, gardée un jour (environnement `support`, sans approbation) |
| `extensions.yml` | à la demande | installe des extensions du catalogue de l'image dans le staging ou la prod (approbation de la prod) |
| `promote.yml` | à la demande, après `deploy.yml` en production | passe une démo en prod : sa base et ses fichiers remplacent la prod neuve du client, données de démo retirées |
| `scan.yml` | planifié (hebdomadaire), ou à la demande | rescanne l'image de la dernière version (ou d'une version donnée) : échoue, et GitHub l'envoie par e-mail, sur une faille critique corrigeable du système ; rapport `scan-report` pour le suite-manager |
| `zap.yml` | planifié (hebdomadaire) | scan passif OWASP ZAP d'une instance en ligne ; échoue sur une alerte à haut risque |
| `authorize-key.yml` | à la demande, depuis suitecrm-core (approbation) | autorise ou retire la clé de déploiement d'un dépôt client sur les serveurs |
| `move.yml` | à la demande, depuis le Suite Manager (approbation de la prod) | déménage la prod ou le staging d'un client vers un autre serveur ; coupure courte pour une prod, l'ancienne instance reste arrêtée |
| `retire.yml` | à la demande, depuis le Suite Manager (approbation de la prod) | retire un client des serveurs : staging, prod et adresses, ancienne copie d'un déménagement, sauvegardes et copies de secours |

## Sans Docker Hub

Les machines de GitHub partagent leurs adresses, et Docker Hub limite les téléchargements
anonymes par adresse : un workflow tomberait au hasard sur « authentication required » ou
« 429 Too Many Requests ». Pour l'éviter :

- **Le devkit s'installe sans Docker** : l'étape « Install the devkit » prend le PHP 8.4 et
  le Composer de la machine de GitHub (`shivammathur/setup-php`), puis
  `composer install`. Le `Makefile` du projet ne télécharge donc plus `composer:2`.
- **Les images des outils** (`.make/scripts/lib.sh` : PHP, Composer, Node.js, hadolint,
  Trivy, ZAP, alpine) viennent du miroir de Google, `mirror.gcr.io`, qui sert les mêmes
  images, digests compris, sans cette limite. Les workflows posent
  `DOCKER_HUB_MIRROR=mirror.gcr.io/` ; sur un poste, la variable est vide et rien ne
  change.
- **Les images que Docker tire lui-même** passent aussi par le miroir : dans
  `regression.yml`, Docker est réglé pour (`registry-mirrors` : Traefik, MariaDB,
  phpMyAdmin, Mailpit et les `FROM` du Dockerfile) ; dans `release.yml`, BuildKit (les
  `FROM` de l'image publiée). Une image absente du miroir est alors prise sur Docker Hub.

Les images de `ghcr.io` (celles des projets) et de `mcr.microsoft.com` (Playwright) ne sont
pas concernées. Une nouvelle image d'outil, ou une nouvelle version, se vérifie sur le
miroir avant d'être ajoutée : `docker manifest inspect mirror.gcr.io/library/php:8.4-cli`
(`library/` pour les images officielles ; `@sha256:…` pour une image épinglée).

Les serveurs ne sont pas concernés : `deploy/server.sh` y tire MariaDB, phpMyAdmin et
Mailpit depuis Docker Hub, rarement, depuis une adresse fixe.

## Contrôles obligatoires

La règle de `main` de chaque dépôt exige que les contrôles passent avant le merge (voir
[Réglages GitHub](reglages-github.md)) :

| Dépôt | Contrôles exigés |
|---|---|
| devkit | `checks / commit-msg`, `checks / quality` |
| extension | les mêmes, plus `checks / install` |
| suitecrm-core, projet client | ceux du devkit, plus `regression / regression` |

## Essai d'installation d'une extension

Le job `install` de `checks.yml` installe l'extension dans un vrai SuiteCRM, puis ouvre
quelques pages : `make extension@install-check`, détaillé dans
[Extensions](extensions.md#lessai-dinstallation). Il tourne en parallèle des autres
contrôles, en 2 à 3 minutes. Un projet sans `extension.json` (core, client, devkit) le passe
aussitôt.

```yaml
jobs:
  checks:
    uses: david-grosskost/suitecrm-devkit/.github/workflows/checks.yml@v0.45.0
    with:
      # Facultatif : des pages de l'extension, une par ligne.
      install_check_paths: |
        /legacy/index.php?module=Home&action=index
      # Facultatif : couper l'essai, pour une extension qui ne s'y prête pas.
      # install_check: false
```

Coupé, `checks / install` apparaît « Skipped », et GitHub le compte comme passé.

Il faut le devkit `^0.45` dans `composer.json` **aussi**. Dependabot ouvre une pull request
par fichier : tant que seuls les workflows sont montés, le job passe avec un avertissement
« Essai d'installation non fait ».

## Test de régression dans la CI

`regression.yml` installe tout comme sur un poste, sur le runner :

1. Docker réglé pour tirer les images de Docker Hub par `mirror.gcr.io` (voir « Sans
   Docker Hub ») ;
2. clone de [reverse-proxy](https://github.com/david-grosskost/reverse-proxy) et
   `make app@install` (Traefik, certificat local, réseau `proxy`), une fois vérifié que rien
   n'occupe les ports 80 et 443 de `127.0.0.1` (le programme `outbound-proxy` de GitHub, sur
   `127.0.0.2`, ne gêne pas) ;
3. `composer install` (le devkit), puis `make app@install` dans le projet : image
   construite, SuiteCRM installé, mots de passe générés ;
4. installation de **toutes** les extensions du catalogue de l'image (`packages.php install`),
   pas seulement celles installées d'office ;
5. `make db@seed` (désactivable : `with: { seed: false }`) ;
6. `make test@regression` ;
7. le tableau des écrans dans le résumé du job ; en cas d'échec, captures et traces dans
   l'artefact `regression`, gardé 7 jours.

En cas d'échec, les dernières lignes des logs du conteneur et de `suitecrm.log` sont
affichées. Compter 6 à 8 minutes, dont 1 à 2 pour les écrans : le reste construit l'image et
installe SuiteCRM et ses extensions.

## Release

Une release se fait en mergeant la pull request « chore(main): release x.y.z » que
release-please ouvre et tient à jour. Sa version vient des commits depuis la précédente
(`feat` → mineure, `fix` → correctif ; en 0.x, `feat` monte le deuxième chiffre).

Elle est ouverte au nom de la GitHub App du suite-manager, dont le dépôt a les réglages
(`SUITE_MANAGER_APP_CLIENT_ID`, `SUITE_MANAGER_APP_PRIVATE_KEY`). Sans eux, c'est le jeton de
GitHub Actions : sa CI ne démarre qu'après **Approve workflows to run** (voir
[Réglages GitHub](reglages-github.md#jeton-de-release--la-github-app)).

Une image n'est scannée qu'à sa construction : une faille publiée après n'est vue que par
le scan hebdomadaire (`scan.yml`), que le core et chaque client appellent :

```yaml
on:
  schedule:
    - cron: "17 6 * * 1"
  workflow_dispatch:
    inputs:
      version: { description: "Version (vide : la dernière publiée)", type: string, default: "" }
jobs:
  scan:
    permissions: { contents: read, packages: read }
    uses: david-grosskost/suitecrm-devkit/.github/workflows/scan.yml@vX.Y.Z
    with:
      version: ${{ inputs.version || '' }}
```

Faille critique corrigeable : le scan échoue, GitHub envoie l'échec par e-mail à qui a
fusionné le dernier changement de ce fichier. Correction : une nouvelle version (elle
reconstruit l'image avec les mises à jour Debian, `SECURITY_REFRESH`), puis son
déploiement. Le rapport (`scan-report.json`, gardé 90 jours) donne les nombres de failles
corrigeables, critiques et élevées, du système et des bibliothèques, et la liste des
critiques : le suite-manager le lit par l'API de GitHub, et peut lancer le scan d'une
version précise (celle d'une prod).

Le devkit lui-même ne passe pas par release-please : ses versions sont des tags posés à la
main (voir [Développement](developpement.md)).

## Déploiement

`deploy.yml` copie dans `/srv/suitecrm/<APP_SLUG>` du serveur les fichiers Compose, `.env`
et `.env.local.example` de la release, avec `deploy/server.sh` du devkit, puis lance
`server.sh deploy`. Le serveur n'a besoin que de Docker : ni Git ni le devkit n'y sont
installés. Les mots de passe sont générés sur le serveur au premier déploiement et ne le
quittent jamais.

Réglages attendus : environnement GitHub (`demo`, `staging` ou `production`, avec relecteur
obligatoire pour la production) portant `APP_SLUG` et `APP_HOST` ; au niveau du dépôt, le
secret `DEPLOY_SSH_KEY` et les variables `DEPLOY_HOST`, `DEPLOY_USER`, `DEPLOY_KNOWN_HOSTS`.
`DEPLOY_HOST` peut aussi être posé dans un environnement : il l'emporte sur celui du dépôt
(ex. un staging sur un autre serveur que la prod). Facultative : la variable `SUITE_MANAGER_PUBLIC_KEY`
(clé publique du suite-manager, pas un secret), copiée dans le `.env.local` à chaque
déploiement, pour ouvrir le phpMyAdmin de l'instance depuis le suite-manager
([commandes](commandes.md#parcourir-la-base--phpmyadmin)).

### Les e-mails d'une prod

Une démo ou un staging n'envoie aucun e-mail (Mailpit). Une prod envoie par le serveur
d'envoi du client, réglé dans l'environnement GitHub `production` : variables `SMTP_HOST`,
`SMTP_PORT` (587 par défaut), `SMTP_SECURITY` (`tls` par défaut, `ssl` ou `none`),
`SMTP_USER`, `SMTP_FROM_ADDRESS`, `SMTP_FROM_NAME`, et le secret `SMTP_PASSWORD`. Chaque
déploiement les vérifie et les écrit dans le `.env.local` de la prod (le mot de passe passe
par l'entrée standard, jamais par une ligne de commande, et reste en base64) ; SuiteCRM les
applique à son compte d'envoi « système » et à l'expéditeur des notifications à chaque
démarrage (`scripts/smtp.php` du core). Les comptes d'envoi des utilisateurs et les boîtes
de réception ne sont pas touchés. Sans `SMTP_HOST`, rien n'est appliqué : l'administrateur
règle l'envoi dans SuiteCRM (Administration › Paramètres e-mails), et le bouton « Envoyer
un e-mail de test » de cet écran vérifie le réglage. Le pare-feu des serveurs ne laisse
sortir les e-mails que des prods (réseau `smtp-out`, dépôt server).

### La fréquence de la copie de secours d'une prod

Facultative : la variable `STANDBY_SETTING` de l'environnement GitHub `production`, écrite
par le Suite Manager. Chaque déploiement de la prod la vérifie dès sa première étape, puis
ajoute les lignes correspondantes à la fin du `.env` copié sur le serveur :

| Valeur | Effet au déploiement |
|---|---|
| absente, vide ou `default` | rien n'est ajouté : le `.env` du dépôt client, sinon le réglage du serveur |
| `15`, `30`, `60`, `120`, `240`, `720`, `1440` | `STANDBY=on` et `STANDBY_EVERY=<minutes>` |
| `off` | `STANDBY=off` : pas de copie de cette prod |

Toute autre valeur arrête le déploiement avant de toucher au serveur. Une démo ou un staging
l'ignore. Le serveur de secours lui-même ne se choisit pas ici : un `STANDBY_HOST` du `.env`
du dépôt client continue de s'appliquer (voir « [La copie de secours](#la-copie-de-secours) »).

### L'adresse de l'instance (DNS)

À chaque déploiement, l'adresse de l'instance est pointée vers son serveur, chez OVH, avec
une durée de vie d'une minute (`deploy/dns.sh`), avec celle de son phpMyAdmin
(`db-<adresse>`) ; pour une démo ou un staging, l'adresse de son Mailpit (`mail-<adresse>`)
aussi. Une entrée explicite l'emporte sur l'entrée générique
de la zone (`*.david-grosskost.fr`) : une instance peut vivre sur n'importe quel serveur,
sans rien régler à la main, et une bascule de secours se voit en une minute.
`demo-delete.yml` retire les adresses de l'instance qu'il supprime (seulement si elles
mènent à son serveur).

Réglages : les secrets `OVH_APPLICATION_KEY`, `OVH_APPLICATION_SECRET` et
`OVH_CONSUMER_KEY` du dépôt (une clé créée avec le formulaire de l'API OVH, nom
`deploiement-github`, validité illimitée, quatre droits sur `/domain/zone/<zone>/*` : GET,
POST, PUT, DELETE ; un lien pré-rempli n'en garde que le premier) ; la variable `DNS_ZONE`
si la zone n'est pas les deux dernières parties de l'adresse. Sans ces secrets, rien n'est
fait : l'entrée générique doit alors mener au bon serveur.

## Démos pour un client

Une démo pour un client est une instance de plus de l'environnement `demo`, à côté de la
démo du projet lui-même (`demo-core` pour suitecrm-core). Son nom vient du nom du client :
« Cyclo Simon » donne `demo-cyclo-simon`, à l'adresse `demo-cyclo-simon.<domaine>`, sur le
domaine de l'`APP_HOST` de l'environnement `demo`. Le même nom, passé en entrée `demo`, fait
retrouver la même démo à `deploy.yml`, `seed.yml`, `demo-configure.yml`,
`demo-extensions.yml`, `demo-update.yml` et `demo-delete.yml` ; une seule opération à la fois par démo.

Le serveur est celui de l'environnement (`DEPLOY_HOST`), sauf si le suite-manager en choisit
un autre : les entrées `server_host` (son adresse) et `server_host_key` (sa clé publique SSH,
une ligne de `known_hosts` sans l'adresse) remplacent alors `DEPLOY_HOST` et
`DEPLOY_KNOWN_HOSTS`. Les mêmes, passées à ces workflows, font retrouver la démo sur son
serveur. L'adresse de la démo pointe vers ce serveur par l'API OVH (secrets `OVH_*`, voir
`deploy/dns.sh`).

Le workflow « Créer une démo » du projet les enchaîne :

1. `deploy.yml` avec `demo` : déploie la version demandée, la dernière publiée sans elle ;
2. `demo-configure.yml` : installe les extensions choisies, crée les deux administrateurs,
   pose le logo du client ;
3. `seed.yml` avec `demo`, si des données de démo sont demandées.

Les deux administrateurs :

- **le commercial**, qui peaufine la démo : le même identifiant et le même mot de passe sur
  toutes les démos. Il se règle dans le Suite Manager (**Projets › Configuration › Compte
  commercial des démos**), qui écrit l'empreinte du mot de passe dans le secret
  `SALES_PASSWORD_HASH`, et le nom et l'adresse dans les variables `SALES_FIRST_NAME`,
  `SALES_LAST_NAME`, `SALES_EMAIL` (`SALES_LOGIN` en option, à la main : `prenom.nom` par
  défaut) ;
- **le prospect** : un mot de passe à usage unique ; SuiteCRM lui demande le sien à la
  première connexion. Depuis le suite-manager, seule son empreinte arrive
  (`prospect_password_hash`) : le mot de passe a été affiché une fois au commercial et n'est
  gardé nulle part. Sans empreinte, il est généré sur le serveur et gardé dans le `.env.local`
  de la démo ; pour le transmettre, sur le serveur :

  ```bash
  sudo -u deploy bash /srv/suitecrm/demo-cyclo-simon/server.sh prospect
  ```

  Une fois qu'il a choisi le sien, la commande le dit et oublie le premier.

La boîte des e-mails de la démo (Mailpit, `https://mail-<adresse>`), identifiant `demo` :
depuis le suite-manager, son mot de passe est choisi par lui et seule son empreinte bcrypt
arrive (entrée `mailpit_password_hash` de `deploy.yml`) ; le suite-manager le garde chiffré
pour le redonner au commercial et au prospect. Sans empreinte, le mot de passe est
`MAILPIT_PASSWORD` du `.env.local` (généré au premier déploiement). Sur le serveur, Mailpit
ne lit que des empreintes, dans `mailpit.auth` (écrit par `server.sh`, gardé d'un
déploiement à l'autre). Les e-mails sont dans `data/mailpit` : ils restent quand le conteneur
est remplacé.

Le logo est une adresse https (PNG, JPEG ou GIF, 2 Mo au plus) : le workflow le télécharge
et le vérifie avant de toucher au serveur, SuiteCRM le vérifie de nouveau et le pose.

`demo-extensions.yml` ajoute des extensions à une démo déjà prête (« Ajouter des
extensions » du Suite Manager) : seulement `server.sh extensions`, après avoir vérifié
qu'elles sont toutes au catalogue de l'image de la démo. Il ne reçoit que la clé de
déploiement : il ne peut toucher ni aux administrateurs (un `demo-configure.yml` sans
empreinte donnerait un nouveau mot de passe au prospect), ni au logo, ni aux données. Une
extension déjà installée est passée.

### Mettre une démo à jour

Une démo garde la version avec laquelle elle a été créée. `demo-update.yml` (« Mettre à
jour » du Suite Manager) la passe à une version plus récente, la dernière publiée sans
l'entrée `version`. Tout ce qui y a été saisi reste : données, comptes et mots de passe, logo,
extensions installées, y compris celles ajoutées après la création, boîte des e-mails.
Relancer « Créer une démo » ne le ferait pas : il réécrit le prospect et le logo.

1. **Contrôles.** Refusés, sans rien toucher : la démo du projet lui-même (`demo-core`), une
   version qui n'est pas plus récente, une extension installée qui manque à la nouvelle image
   (le message la nomme). Un staging ou une prod sont refusés aussi, par `server.sh`.
2. **Copie** de la démo à côté d'elle, dans `update/` (base, application, fichiers Compose).
   Refusée s'il ne resterait pas 1 Go libre sur le serveur.
3. **`deploy.yml`**, comme pour tout déploiement.
4. **Extensions réinstallées** depuis la nouvelle image (son code vient de passer par-dessus ce
   qu'elles avaient modifié), réparation rapide, smoke test. La copie est alors supprimée.

Si l'étape 3 ou 4 échoue, la démo est remise telle qu'à l'étape 2, à l'ancienne version, et le
workflow finit en échec. Cette copie est nécessaire : les serveurs ne sauvegardent que les
productions, et le retour arrière de `deploy.yml` (`server.sh rollback`) ne remet que l'ancien
code, sur une base et des extensions que la nouvelle version a pu modifier. Ce qui est saisi
pendant une mise à jour qui échoue est perdu : prévenir le prospect avant.

Si le retour échoue lui aussi, la copie reste. Pour le relancer, sur le serveur :

```bash
sudo -u deploy bash /srv/suitecrm/demo-cyclo-simon/server-update.sh update-cancel
```

`demo-delete.yml` supprime la démo, ses conteneurs, son dossier et ses données, après
confirmation : l'entrée `confirm` doit redonner le nom de la démo (`demo-cyclo-simon`).
Jamais la démo du projet lui-même, jamais une production. Pas de sauvegarde avant : les
serveurs ne sauvegardent que les productions, et une démo se recrée.

Sur le serveur, ces workflows passent par `deploy/server.sh` : `extensions`, `user`,
`prospect`, `logo`, `update-…` et `remove`, décrites en tête du script.

## Passage d'une démo en prod

Quand le prospect signe, sa démo devient la prod de son dépôt client
(`suitecrm-client-<client>`, créé depuis suitecrm-client-template). Le workflow « Passer en
prod » du dépôt client enchaîne `deploy.yml` (environnement `production` : une prod neuve,
avec ses propres mots de passe) puis `promote.yml` :

1. **capture** de la démo sur son serveur (`server.sh capture`) : la base et les fichiers
   (`custom/`, `upload/`, `config_override.php`), jamais ses secrets ;
2. **transport** par la machine de GitHub, effacée à la fin, vers le serveur de la prod ;
3. **sauvegarde** du serveur de la prod (étiquette `pre-promote`), puis **restauration**
   (`server.sh restore`) : base et fichiers remplacent ceux de la prod neuve, réparation
   rapide, données de démo retirées (`unseed.php`), mot de passe de `admin` remis à celui
   de la prod (à usage unique) ;
4. **test de fumée** de la prod.

Ce que le prospect a saisi reste, comme les comptes du commercial et du prospect, le logo et
les extensions installées. **Une seule fois** : la prod est marquée (`PROMOTED_AT` dans son
`.env.local`) et une seconde restauration est refusée, pour ne jamais écraser les saisies
du client. La démo reste intacte : on la supprime quand le client est content.

Le serveur d'envoi des e-mails du client se pose avant le passage, dans l'environnement
`production` (voir « Les e-mails d'une prod ») : la restauration redémarre l'application,
qui l'applique alors à la base venue de la démo (celle-ci envoyait vers Mailpit, absent en
prod). Sans ces réglages, l'administrateur le règle après le passage dans SuiteCRM
(Administration › Paramètres e-mails).

Réglages du dépôt client, en plus de ceux de `deploy.yml` pour l'environnement
`production` : le serveur de la démo. Le Suite Manager, qui sait où vit chaque démo, le
donne en entrées : `demo_host` et `demo_host_key` (sa clé d'hôte, une ligne de
`known_hosts` sans l'hôte), vérifiées comme `server_host` dans `deploy.yml` ; la ligne
`<demo_host> <demo_host_key>` s'ajoute alors au `known_hosts` de la machine de GitHub.
Sans ces entrées, la variable de dépôt `DEMO_DEPLOY_HOST`, dont la clé doit être dans
`DEPLOY_KNOWN_HOSTS`. Dans les deux cas, `DEPLOY_SSH_KEY` ouvre les deux serveurs.

**Risque** : une démo sur un autre serveur que celui prévu suppose que la clé du dépôt
client y soit autorisée (« Autoriser une clé », ci-dessous) ; sinon la capture échoue avant
toute modification de la prod.

## Clés de déploiement des clients

Chaque dépôt client a **sa propre** clé de déploiement (`DEPLOY_SSH_KEY`), autorisée sur
les serveurs par `authorize-key.yml`. Il est lancé dans **suitecrm-core**, dont la clé est
déjà sur tous les serveurs, par son workflow « Autoriser une clé » (lancé par le Suite
Manager) :

- `mode` : `authorize` ou `revoke` ;
- `repository` : `suitecrm-client-<client>` ;
- `public_key` (pour `authorize`) : une seule ligne `ssh-ed25519 <base64>`, **sans option
  ni commentaire** ; tout le reste est refusé ;
- `servers` : une ligne par serveur, `<hôte> <type de clé> <base64>`, exactement une ligne
  de `known_hosts` (le format de `DEPLOY_KNOWN_HOSTS`), séparées par des retours à la
  ligne : dans une liste séparée par des espaces seulement, on ne distinguerait pas l'hôte
  de sa clé. Ces lignes forment tout le `known_hosts` de la machine de GitHub : un serveur
  dont la clé ne correspond pas n'est pas joint. Hôte : un nom DNS ou une adresse IPv4,
  sans joker, port ni entrée hachée ; 10 serveurs au plus.

Sur chaque serveur, en SSH avec la clé du core (utilisateur `DEPLOY_USER`), le script
`deploy/authorize-key.sh` du devkit (celui de la version du core) tient dans
`~deploy/.ssh/authorized_keys` la ligne :

```
restrict ssh-ed25519 <base64> deploy@suitecrm-client-<client>
```

- `authorize` l'ajoute ; si une ligne porte déjà ce commentaire avec une autre clé, elle
  est remplacée (avertissement dans le journal) ;
- `revoke` retire la ligne qui porte ce commentaire, **jamais une autre** ;
- une ligne qui porte ce commentaire sans avoir ce format, ou deux lignes : refus, rien
  n'est modifié ;
- le fichier est réécrit par une copie à côté (mêmes droits, `600`), puis `mv` ;
- `restrict` : ni redirection de ports, ni agent, ni terminal.

Le résumé du job donne, par serveur : ajoutée, déjà présente, remplacée, retirée (ou
absente). Un serveur en échec n'arrête pas les autres ; le job finit alors en échec.
Toutes les valeurs passent par des variables d'environnement et sont vérifiées avant de
joindre un serveur ; aucune n'est écrite dans un script.

**Réglages de suitecrm-core** : l'environnement GitHub `servers`, avec **David comme
relecteur obligatoire** (le job attend son approbation, jamais donnée par le Suite Manager)
et limité à `main` ; la variable `DEPLOY_USER` et le secret `DEPLOY_SSH_KEY` (la clé du
core).

**Risques** :

- `deploy` est dans le groupe `docker` sur les serveurs : **sa clé équivaut à root**.
  Autoriser une clé, c'est donner le serveur entier à qui détient la clé privée (ici, les
  secrets du dépôt client et ceux qui peuvent lancer ses workflows). L'approbation de David
  protège cet ajout : vérifier le dépôt, la clé et les serveurs avant d'approuver.
- Une clé par client sert à **retirer un client** (`revoke`, sans toucher aux autres) et à
  **savoir qui s'est connecté** : le commentaire `deploy@suitecrm-client-<client>`
  apparaît dans le journal de `sshd` (`Accepted publickey … ED25519 SHA256:…`, que l'on
  rapproche de l'empreinte de la clé).
- Le core lui-même garde sa clé sur tous les serveurs : son secret `DEPLOY_SSH_KEY` et son
  environnement `servers` sont les plus sensibles de la plateforme.

## Staging d'un client

Le staging d'un client (`staging-<client>`) est une **copie de sa prod** où l'on essaie
une nouvelle version et de nouvelles extensions avant de les livrer. C'est une instance de
démo : **aucun e-mail ne part** (tous restent dans son Mailpit, protégé par mot de passe),
elle n'est pas sauvegardée et se supprime à tout moment. Elle contient les **vraies données
du client**, au moment de la copie, avec ses comptes et mots de passe de la prod.

Son environnement GitHub `staging` (dans le dépôt client) porte `APP_SLUG`
(`staging-<client>`), `APP_HOST` et son `DEPLOY_HOST` : le serveur du staging, qui peut ne
pas être celui de la prod (répartir les stagings de nombreux clients sur plusieurs
serveurs). La clé `DEPLOY_SSH_KEY` ouvre les serveurs de la prod et du staging, et
`DEPLOY_KNOWN_HOSTS` les connaît.

Le workflow « Staging » du dépôt client enchaîne :

1. `deploy.yml` en `staging` : la version choisie (la dernière release par défaut) ;
2. `staging-refresh.yml`, si demandé : capture de la prod (`server.sh capture`, lue
   seulement), transport par la machine de GitHub, puis `server.sh refresh` dans le
   staging (base et fichiers remplacés, extensions réinstallées depuis l'image du staging,
   réparation rapide). Dans l'environnement `production` : **la copie des données du client
   attend l'approbation de son relecteur** ;
3. `extensions.yml` en `staging`, si des extensions sont indiquées : celles du lot à
   essayer.

« Supprimer le staging » (`demo-delete.yml`, environnement `staging`) le retire, données et
adresses comprises.

### Livrer un lot d'extensions

1. Une pull request ajoute les extensions du lot au `composer.json` du dépôt client
   (`feat: lot 1, …` : release-please en fait une version et son changelog).
2. Fusion, release (ex. `v0.3.0`), puis **Staging** avec cette version, la copie de la
   prod et les extensions du lot. Recette par le client.
3. **Deploy** en `production` avec la même version, puis **Installer des extensions**
   (`extensions.yml`, environnement `production`, approbation) avec le même lot.

## Déménager une instance

« Déménager » (`move.yml`) change le serveur de la **prod** ou du **staging** d'un client.
Le Suite Manager le lance (bouton « Modifier l'emplacement sur les serveurs ») avec :
l'environnement (`production` ou `staging`), le nom de l'instance retapé (`confirm`), le
nouveau serveur et sa clé d'hôte (`server_host`, `server_host_key` : même format que
`demo_host` et `demo_host_key` de `promote.yml`). L'ancien serveur est le `DEPLOY_HOST`
actuel de l'environnement.

**Le workflow ne change pas `DEPLOY_HOST`.** C'est le Suite Manager qui l'écrit, avec la
ligne du nouveau serveur dans `DEPLOY_KNOWN_HOSTS`, une fois le déménagement réussi. Avant
de le lancer, il autorise la clé du dépôt client sur le nouveau serveur (« Autoriser une
clé ») ; sinon le workflow s'arrête avant toute modification.

Réglages : ceux de `deploy.yml`, et les secrets OVH du DNS **obligatoires** ici
(l'adresse doit suivre l'instance).

### La prod

Dans l'environnement `production` : le job attend l'approbation de son relecteur.

1. **Vérifications**, sans rien modifier : la prod est sur l'ancien serveur, pas déjà
   déménagée, l'ancien serveur a `/srv/server` (sauvegarde), la clé du dépôt ouvre le
   nouveau serveur, et celui-ci n'a pas d'instance de ce nom (sauf la copie inachevée d'un
   essai précédent, retirée d'abord).
2. **Sauvegarde** de l'ancien serveur (étiquette `pre-move`) : pas de sauvegarde, pas de
   déménagement.
3. **Installation sur le nouveau serveur**, pas encore exposée : les fichiers de
   l'instance tels que l'ancien serveur les fait tourner, **`.env.local` et ses secrets
   compris**, passent par la machine de GitHub (effacés à la fin). `server.sh
   move-prepare` marque l'arrivée (`MOVE_FROM`) et déploie la même version avec les mêmes
   mots de passe ; son administrateur a un mot de passe aléatoire en attendant les
   données. Test de fumée par ce serveur (`SMOKE_IP` : son adresse IP, quoi que dise le
   DNS ; son Traefik a déjà le certificat générique).
4. **La coupure** : sur l'ancien serveur, `server.sh move-out` arrête l'application, les
   tâches planifiées et phpMyAdmin, exporte la base, archive `custom/`, `upload/` et
   `config_override.php`, puis arrête la base. La capture passe par la machine de GitHub.
5. **Restauration** sur le nouveau serveur, `server.sh move-in` : base et fichiers à la
   place de l'installation neuve, extensions réinstallées depuis l'image, caches, réparation
   rapide. Rien n'est retiré, aucun mot de passe ne change (au contraire de `restore` du
   passage en prod). Une seule fois par arrivée (`MOVED_IN_AT`).
6. **Test de fumée** sur le nouveau serveur, puis **bascule de l'adresse** (et de celle de
   phpMyAdmin), une minute de durée de vie. Fin de la coupure.
7. **L'ancienne instance reste arrêtée, jamais supprimée** : `server.sh move-done` la
   marque `MOVED_TO` (et `MOVED_AT`) dans son `.env.local`. Un `deploy` y est alors refusé :
   elle ne peut pas repartir par erreur (ses tâches planifiées enverraient des e-mails).
8. **Test de fumée par l'adresse** (il attend que l'adresse mène au nouveau serveur), puis
   sauvegarde du nouveau serveur (étiquette `post-move`).

**Durée de la coupure** : de l'arrêt à la bascule, l'export, le transport, la restauration
(surtout la réinstallation des extensions et la réparation) et un test de fumée. Pour une
prod comme Cyclo Simon (petite base, trois extensions) : **3 à 4 minutes**, d'après la
copie de sa prod dans son staging (2 min 20 s pour transporter et restaurer) ; plus une
minute au plus pour que les visiteurs suivent l'adresse. Les utilisateurs se reconnectent
(les sessions ne suivent pas). Le résumé du job donne la durée mesurée.

**Supprimer l'ancienne instance**, quand tout va bien (quelques jours plus tard), sur
l'ancien serveur :

```bash
cd /srv/suitecrm/<instance> && bash server.sh retire <instance>
```

Refusé si l'instance n'a pas déménagé (`MOVED_TO`) ou si elle tourne ; données comprises,
après confirmation par son nom. Les données sont sur le nouveau serveur et dans les
sauvegardes `pre-move` et `post-move`.

Le déménagement laisse à l'ancienne instance un `server.sh` qui connaît `retire`. Pour une
instance déménagée avec la v0.42.0, le sien est l'ancien : prendre d'abord celui du
devkit :

```bash
cd /srv/suitecrm/<instance> && curl -fsSL -o server.sh https://raw.githubusercontent.com/david-grosskost/suitecrm-devkit/v0.42.1/deploy/server.sh
```

### Les échecs

- **Avant la bascule de l'adresse** (vérifications, sauvegarde, installation, coupure,
  restauration, test de fumée sur le nouveau serveur) : l'ancienne instance redémarre
  (`server.sh move-cancel`, sans retélécharger l'image) et la copie du nouveau serveur est
  supprimée (`server.sh move-discard`). **Rien n'a changé pour le client**, sauf la
  coupure si elle avait commencé. On relance quand la cause est réglée.
- **L'ancienne instance ne redémarre pas** (résumé 🚨) : la prod est arrêtée. Sur l'ancien
  serveur : `cd /srv/suitecrm/<instance> && bash server-move.sh move-cancel` ; à défaut,
  `make -C /srv/server backup@restore` avec la sauvegarde `pre-move`.
- **Pendant ou après la bascule** (DNS, marque `MOVED_TO`, test par l'adresse, sauvegarde
  du nouveau serveur) : **rien n'est défait automatiquement**, car des saisies ont pu
  arriver sur le nouveau serveur. La prod tourne sur le nouveau serveur avec toutes ses
  données. À vérifier, selon l'étape :
  - **DNS** : l'adresse et `db-<adresse>` mènent-elles au nouveau serveur ?
    `make dns@point NAME=<adresse>` sur le nouveau serveur (dépôt server) ;
  - **marque `MOVED_TO`** : l'ancienne instance est arrêtée mais pas marquée ; la marquer :
    `cd /srv/suitecrm/<instance> && MOVE_TO=<nouveau serveur> bash server-move.sh move-done`,
    puis `mv server-move.sh server.sh` ;
  - **test par l'adresse** : ouvrir l'adresse ; un navigateur peut garder l'ancienne
    quelques minutes (Chrome : le redémarrer).
  Dans tous ces cas, le Suite Manager met à jour `DEPLOY_HOST` : la prod est sur le nouveau
  serveur.

### Revenir en arrière

- **Revenir pour de bon** : relancer « Déménager » vers l'ancien serveur. Il faut d'abord
  y supprimer l'ancienne instance (`server.sh retire`) : une instance existante n'est jamais
  écrasée. Même coupure, aucune donnée perdue.
- **En urgence, juste après** (le nouveau serveur ne convient pas) : les saisies faites sur
  le nouveau serveur depuis la bascule sont **perdues**. Sur le nouveau serveur
  `make -C /srv/server instance@stop INSTANCE=<instance>` ; sur l'ancien, retirer les
  lignes `MOVED_TO` et `MOVED_AT` de `/srv/suitecrm/<instance>/.env.local`, puis
  `bash server.sh move-cancel` (avec la v0.42.0 : `server-move.sh`, s'il est encore là) et
  `make -C /srv/server dns@point NAME=<adresse>` et `NAME=db-<adresse>`. `DEPLOY_HOST`
  reste l'ancien serveur.

### La copie de secours

Elle suit le serveur **toute seule** : chaque serveur copie ses prods **en service** vers
son serveur de secours (dépôt server, `docs/secours.md`), avec son `STANDBY_HOST` (ou celui
du `.env` du dépôt client). Sa fréquence, ou son absence, se choisit par client
(`STANDBY_SETTING`, voir « [La fréquence de la copie de secours d'une prod](#la-fréquence-de-la-copie-de-secours-dune-prod) ») :
un déménagement la garde, car il recopie le `.env` de l'ancien serveur. Après un déménagement :

- le nouveau serveur copie la prod au quart d'heure suivant (jamais copiée : son tour
  vient tout de suite ; `make standby@run INSTANCE=<instance>` pour ne pas attendre),
  **s'il a une copie de secours en place** (`STANDBY_HOST`,
  `standby@init`, `standby@authorize`, `standby@schedule`). Sinon, aucune copie : la
  mettre en place avant de déménager. Son serveur de secours télécharge l'image la nuit
  suivante (`standby@prepare`) ; d'ici là, une bascule la télécharge ;
- l'ancien serveur ne la copie plus (instance arrêtée) ;
- **ses anciennes copies** restent sur l'ancien serveur de secours (les règles de
  rétention gardent toujours les dernières) : une bascule depuis elles ramènerait des
  données du jour du déménagement. Les supprimer après `retire`, sur l'ancien serveur :
  `cd /srv/server && make standby@forget INSTANCE=<instance>` (refusé tant que le dossier
  de l'instance existe) ;
- si le `.env` du dépôt client fixe `STANDBY_HOST` et qu'il vaut le nouveau serveur, la
  copie est refusée (la prod se copierait sur son propre serveur) : le changer dans le dépôt
  client (pull request) avant de déménager.

### Le staging

Pas de données à garder : c'est une copie de la prod.

1. Dans l'environnement `staging` : vérifications, puis **suppression sur l'ancien
   serveur** (`server.sh remove`) ; **déploiement sur le nouveau** de la même version,
   avec les mêmes fichiers mais de nouveaux mots de passe (dont celui de sa boîte Mailpit) ;
   adresses (`<adresse>`, `db-`, `mail-`) basculées ; test de fumée et contrôle de la boîte
   Mailpit.
2. Dans l'environnement `production` (**approbation**) : copie de la prod dans le staging,
   comme `staging-refresh.yml`.

Si la copie échoue, le staging tourne sur le nouveau serveur, vide de données : relancer
« Staging » avec la copie, une fois `DEPLOY_HOST` de l'environnement `staging` changé.

## Retirer un client

« Retirer le client » (`retire.yml`, appelé par le workflow du même nom du dépôt client,
lancé par le Suite Manager ou à la main dans *Actions*, sur `main`) efface un client des
serveurs, à la fin d'un essai ou d'un contrat. Entrées :

- **confirmation** : le nom de la prod (`APP_SLUG`), retapé ;
- **supprimer aussi les sauvegardes** : cochée par défaut. Décochée, les sauvegardes et
  les copies de secours restent (elles suivent la rétention de chaque serveur), et une
  dernière sauvegarde est faite avant la suppression (étiquette `pre-retire`).

Dans l'ordre :

1. **Le staging** (environnement `staging`, `staging-<client>`), s'il existe, et ses
   adresses (`staging-…`, `mail-…`, `db-…`). Sans approbation : c'est une copie de la
   prod, qui se recrée. Refusé si le staging du dépôt n'est pas `staging-<confirmation>`.
2. **La prod**, après **l'approbation de l'environnement `production`** : sur son
   serveur (`DEPLOY_HOST`), arrêtée puis supprimée avec ses données (`server.sh close`),
   puis ses adresses (`…` et `db-…`, celles qui mènent à ce serveur, `deploy/dns.sh`).
   Refusé si l'instance de `DEPLOY_HOST` a déménagé (`MOVED_TO`) : `DEPLOY_HOST` n'est
   alors pas à jour.
3. **Une ancienne copie** laissée par un déménagement (`MOVED_TO`), sur un autre serveur
   de `DEPLOY_KNOWN_HOSTS` : supprimée (`server.sh retire`). Une prod **en service** sur
   un autre serveur (une bascule de secours) n'est jamais touchée : le résumé la signale.
4. **Les sauvegardes**, si la case est cochée : `make instance@forget` du dépôt `server`,
   pour la prod et le staging, sur chaque serveur de `DEPLOY_KNOWN_HOSTS` et celui du
   staging. Il oublie l'instance dans les sauvegardes restic du serveur (les autres
   instances n'y sont jamais touchées), supprime le dump de sa base et ses copies sur
   les serveurs de secours. Il refuse une instance en marche. Il passe par la règle
   `sudo` de l'utilisateur `deploy` (`make sudo@install` sur chaque serveur, dépôt
   `server`, `docs/sauvegardes.md`) : sans elle, le workflow le dit, donne la commande à
   lancer à la main, et continue.

Chaque étape se relance : une instance déjà absente, une adresse déjà retirée, une
sauvegarde déjà oubliée ne sont pas des erreurs. Le résumé du job liste ce qui a été
effacé, serveur par serveur, et marque d'un ⚠️ ce qui reste à faire à la main.

**À la main, si le résumé le demande** (sur le serveur nommé, avec l'utilisateur du
serveur) :

```bash
cd /srv/server && git pull --ff-only && make sudo@install          # une fois par serveur
make instance@forget INSTANCE=<client>
make instance@forget INSTANCE=staging-<client>
```

Une prod en service sur un serveur de secours : `make instance@stop INSTANCE=<client>`,
puis `cd /srv/suitecrm/<client> && bash server.sh close <client>`, puis
`make instance@forget INSTANCE=<client>`. Un serveur que `DEPLOY_KNOWN_HOSTS` ne liste
pas n'est pas vu : y chercher `/srv/suitecrm/<client>`.

**Ensuite, hors de ce workflow** (le Suite Manager) : retirer la clé de déploiement du
client des serveurs (`authorize-key.yml`, mode `revoke`, dans suitecrm-core), puis
supprimer le dépôt et son image.

## Support d'un client

Pour reproduire un problème d'un client **sur son poste**, avec ses vraies données, **sans
accès au serveur ni attente de personne**, dans le dépôt du client :

```bash
make app@install DATA=prod
```

1. L'instance locale s'installe comme d'habitude.
2. La commande lance le workflow « Copie pour le support » du projet
   (`support-copy.yml`) avec la clé publique de l'ordinateur, créée au premier usage
   ([age](https://age-encryption.org), `.tools/support/age-key.txt`, jamais envoyée) :
   la prod est capturée (`server.sh capture`, lue seulement), chiffrée pour cet ordinateur
   seul et gardée **un jour** comme artefact du run. La copie en clair ne quitte jamais la
   machine de GitHub, qui l'efface.
3. Dès que la copie est prête (quelques minutes), elle est téléchargée et mise à la place
   de la base et des fichiers de l'instance locale ; les extensions sont réinstallées
   depuis l'image locale.
4. On corrige, on essaie ; la correction suit le chemin habituel : pull request, version,
   **Staging** (recette sur la copie de la prod), puis la prod.
5. Dès que le problème est compris : `make app@uninstall` supprime l'instance locale et
   tout ce qui reste de la copie.

**Qui peut prendre une copie** : toute personne qui peut lancer les workflows du dépôt du
client ; pas d'approbation, pour ne faire attendre personne. Chaque copie reste dans
l'historique d'Actions (qui, quand). Le déploiement en prod et la copie vers le staging
gardent leur approbation.

**Réglages, une fois par client** : l'environnement GitHub `support`, avec les mêmes
variables que `production` (`APP_SLUG`, `APP_HOST`, `DEPLOY_HOST`), **sans relecteur**, et
limité à la branche `main` (*Deployment branches and tags › Selected branches › main* : le
workflow d'une branche modifiée ne peut pas s'en servir) ;
`DEPLOY_USER`, `DEPLOY_KNOWN_HOSTS` et `DEPLOY_SSH_KEY` comme pour le déploiement. Sur le
poste, une fois : GitHub CLI (`winget install --id GitHub.cli`, ou `make git@gh`), puis
`gh auth login --web`. `gh` est vérifié avant l'installation : installé, connecté, avec
accès au dépôt et à son workflow ; sinon la commande dit quoi faire et s'arrête.

**Depuis le Suite Manager** : « Installer en local », sur la fiche du client, donne les
prérequis et la commande complète : cloner le dépôt s'il n'est pas là, se placer sur la
version déployée en prod (le code local est celui de la prod), puis
`make app@install DATA=prod`. Le workflow, lui, tourne toujours depuis `main`.

### Une démo

Le même parcours pour une démo, dans le dépôt du core :

```bash
make app@install DATA=demo DEMO=atelier-martin
```

Le workflow « Copie d'une démo pour le support » du core (`support-copy-demo.yml` du devkit)
capture la démo (`server.sh capture`, lue seulement), la chiffre pour l'ordinateur, la garde
un jour ; elle est installée en local et ses extensions réinstallées depuis l'image locale.
Environnement `demo`, **sans approbation** : une démo n'a que ce qu'un prospect a saisi,
jamais la prod d'un client. Son serveur : celui de l'environnement `demo`, ou
`DEMO_HOST=<serveur> DEMO_HOST_KEY="ssh-ed25519 AAAA…"` (passés en `server_host` et
`server_host_key`, comme pour les autres workflows de démo). Le Suite Manager donne la
commande complète, serveur compris, sur la fiche d'une démo prête.
