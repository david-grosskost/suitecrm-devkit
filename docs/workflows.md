# Workflows GitHub

Le devkit publie des workflows **réutilisables** : chaque projet les appelle depuis son
`.github/workflows/`, à la version du devkit de son `composer.json`.

```yaml
jobs:
  checks:
    uses: david-grosskost/suitecrm-devkit/.github/workflows/checks.yml@v0.29.0
```

Ils lancent les mêmes commandes `make` que sur un poste. Le détail de chaque paramètre est
en tête du fichier du workflow.

| Workflow | Quand | Ce qu'il fait |
|---|---|---|
| `checks.yml` | chaque pull request | format des commits et du titre, contrôles des hooks sur tous les fichiers, lint, PHPStan, format d'extension, paquet et scanner, module Angular, tests unitaires, failles des dépendances |
| `regression.yml` | chaque pull request (core, projets clients) | installe le reverse-proxy, une instance neuve avec **toutes** les extensions de l'image et les données de démo, puis `make test@regression` |
| `release.yml` | chaque push sur `main` | release-please tient à jour la pull request de version ; à son merge : tag, release GitHub, image Docker scannée puis publiée sur GHCR, paquet d'extension joint à la release |
| `deploy.yml` | à la demande, ou après une release | déploie une version sur un serveur en SSH ; sauvegarde le serveur avant, lance le smoke test après, remet la version précédente en cas d'échec |
| `seed.yml` | à la demande | charge les données de démo dans une démo déployée ; refusé en production |
| `demo-configure.yml` | à la demande, après `deploy.yml` | prépare une démo pour un client : extensions, administrateurs (commercial et prospect), logo |
| `demo-delete.yml` | à la demande | supprime une démo pour un client, données comprises, après confirmation par son nom |
| `promote.yml` | à la demande, après `deploy.yml` en production | passe une démo en prod : sa base et ses fichiers remplacent la prod neuve du client, données de démo retirées |
| `zap.yml` | planifié (hebdomadaire) | scan passif OWASP ZAP d'une instance en ligne ; échoue sur une alerte à haut risque |

## Contrôles obligatoires

La règle de `main` de chaque dépôt exige que les contrôles passent avant le merge (voir
[Réglages GitHub](reglages-github.md)) :

| Dépôt | Contrôles exigés |
|---|---|
| extension, devkit | `checks / commit-msg`, `checks / quality` |
| suitecrm-core, projet client | les mêmes, plus `regression / regression` |

## Test de régression dans la CI

`regression.yml` installe tout comme sur un poste, sur le runner :

1. clone de [reverse-proxy](https://github.com/david-grosskost/reverse-proxy) et
   `make app@install` (Traefik, certificat local, réseau `proxy`) ;
2. `make` puis `make app@install` dans le projet : image construite, SuiteCRM installé,
   mots de passe générés ;
3. installation de **toutes** les extensions du catalogue de l'image (`packages.php install`),
   pas seulement celles installées d'office ;
4. `make db@seed` (désactivable : `with: { seed: false }`) ;
5. `make test@regression`.

En cas d'échec, les dernières lignes des logs du conteneur et de `suitecrm.log` sont
affichées. Compter 10 à 15 minutes.

## Release

Une release se fait en mergeant la pull request « chore(main): release x.y.z » que
release-please ouvre et tient à jour. Sa version vient des commits depuis la précédente
(`feat` → mineure, `fix` → correctif ; en 0.x, `feat` monte le deuxième chiffre).

Sans `RELEASE_TOKEN`, cette pull request est ouverte avec le jeton de GitHub Actions : sa
CI ne démarre qu'après **Approve workflows to run**, et la règle de `main` demande une
dérogation pour la merger (voir [Réglages GitHub](reglages-github.md)).

Le devkit lui-même ne passe pas par release-please : ses versions sont des tags posés à la
main (voir [Développement](developpement.md)).

## Déploiement

`deploy.yml` copie dans `/srv/suitecrm/<APP_SLUG>` du serveur les fichiers Compose, `.env`
et `.env.local.example` de la release, avec `deploy/server.sh` du devkit, puis lance
`server.sh deploy`. Le serveur n'a besoin que de Docker : ni Git ni le devkit n'y sont
installés. Les mots de passe sont générés sur le serveur au premier déploiement et ne le
quittent jamais.

Réglages attendus : environnement GitHub (`demo` ou `production`, avec relecteur obligatoire
pour la production) portant `APP_SLUG` et `APP_HOST` ; au niveau du dépôt, le secret
`DEPLOY_SSH_KEY` et les variables `DEPLOY_HOST`, `DEPLOY_USER`, `DEPLOY_KNOWN_HOSTS`.

## Démos pour un client

Une démo pour un client est une instance de plus de l'environnement `demo`, à côté de la
démo du projet lui-même (`demo-core` pour suitecrm-core). Son nom vient du nom du client :
« Cyclo Simon » donne `demo-cyclo-simon`, à l'adresse `demo-cyclo-simon.<domaine>`, sur le
domaine de l'`APP_HOST` de l'environnement `demo`. Le même nom, passé en entrée `demo`, fait
retrouver la même démo à `deploy.yml`, `seed.yml`, `demo-configure.yml` et
`demo-delete.yml` ; une seule opération à la fois par démo.

Le workflow « Créer une démo » du projet les enchaîne :

1. `deploy.yml` avec `demo` : déploie la version demandée, la dernière publiée sans elle ;
2. `demo-configure.yml` : installe les extensions choisies, crée les deux administrateurs,
   pose le logo du client ;
3. `seed.yml` avec `demo`, si des données de démo sont demandées.

Les deux administrateurs :

- **le commercial**, qui peaufine la démo : le même identifiant et le même mot de passe sur
  toutes les démos. Le mot de passe n'est écrit nulle part : seule son empreinte est dans le
  secret `SALES_PASSWORD_HASH` (`make user@password-hash` du projet). Nom et adresse dans les
  variables `SALES_FIRST_NAME`, `SALES_LAST_NAME`, `SALES_EMAIL` (`SALES_LOGIN` en option :
  `prenom.nom` par défaut) ;
- **le prospect** : un mot de passe à usage unique, généré sur le serveur et gardé dans le
  `.env.local` de la démo ; SuiteCRM lui demande le sien à la première connexion. Pour le lui
  transmettre, sur le serveur :

  ```bash
  sudo -u deploy bash /srv/suitecrm/demo-cyclo-simon/server.sh prospect
  ```

  Une fois qu'il a choisi le sien, la commande le dit et oublie le premier.

Le logo est une adresse https (PNG, JPEG ou GIF, 2 Mo au plus) : le workflow le télécharge
et le vérifie avant de toucher au serveur, SuiteCRM le vérifie de nouveau et le pose.

`demo-delete.yml` supprime la démo, ses conteneurs, son dossier et ses données, après
confirmation : l'entrée `confirm` doit redonner le nom de la démo (`demo-cyclo-simon`).
Jamais la démo du projet lui-même, jamais une production. Pas de sauvegarde avant : les
serveurs ne sauvegardent que les productions, et une démo se recrée.

Sur le serveur, ces workflows passent par `deploy/server.sh` : `extensions`, `user`,
`prospect`, `logo` et `remove`, décrites en tête du script.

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

Après le passage : régler le serveur d'envoi des e-mails du client (Administration ›
Paramètres des e-mails) ; celui de la démo (Mailpit) n'existe pas en prod.

Réglages du dépôt client, en plus de ceux de `deploy.yml` pour l'environnement
`production` : la variable de dépôt `DEMO_DEPLOY_HOST` (le serveur de la démo). Sa clé
`DEPLOY_SSH_KEY` ouvre les deux serveurs, et `DEPLOY_KNOWN_HOSTS` les connaît tous les deux.

