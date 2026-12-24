# Commandes

`make` sans argument liste les commandes disponibles dans le projet : celles du devkit et
celles que le projet ajoute dans son `.make/*.mk` (par exemple `i18n@missing` dans
suitecrm-core). Toutes suivent la forme `make <domaine>@<action>`
et affichent les commandes Docker qu'elles lancent.

Nommer une commande : un domaine générique (`app`, `db`, `user`…) plutôt qu'un domaine par
commande, pour qu'elles restent regroupées ; un mot de chaque côté de `@`, ou des mots
séparés par des tirets s'il en faut deux (`user@password-hash`, jamais `userPasswordHash`
ni `user_password_hash`).

Une commande qui n'a pas de sens pour le projet (par exemple `front@build` sans module
Angular, `test@unit` sans `phpunit.xml.dist`) s'arrête sans erreur, avec un message.

## Paramètres

Les paramètres se passent sur la ligne de commande : `make app@logs SERVICE=db`.

| Paramètre | Commandes | Rôle |
|---|---|---|
| `APP_ENV` | `app@*`, `db@dump`, `test@smoke` | `local` (défaut), `demo` ou `prod` ; enregistré dans `.env.local` à l'installation |
| `APP_HOST` | `app@install` | adresse de l'instance, obligatoire hors local |
| `DATA` | `app@install` | `prod` ou `demo` : une copie pour le support (voir plus bas) ; avec `demo`, `DEMO`, `DEMO_HOST` et `DEMO_HOST_KEY` |
| `SERVICE` | `app@logs` | service suivi : `app` (défaut), `db`, `cron`… |
| `PACKAGES` | `composer@update` | paquets à mettre à jour ; tous sans lui |
| `NAME` | `db@dump` | étiquette ajoutée au nom du dump |
| `FILE` | `db@restore`, `logo@set` | dump à restaurer (le plus récent sans lui) ; image du logo |
| `SEEDERS`, `COUNT` | `db@seed` | seeders à charger ; nombre de comptes générés |
| `SLUGS` | `extensions@install`, `extensions@uninstall` | extensions, séparées par des espaces |
| `CORE_VERSION`, `KEEP` | `extension@install-check` | version de l'image essayée ; `1` garde l'instance |
| `IMAGE` | `security@image` | image Docker à scanner |
| `URL` | `security@zap` | adresse de l'instance à scanner |
| `SMOKE_IP` | `test@smoke` | adresse IP d'un serveur : l'instance y est testée quoi que dise le DNS (déménagement) |

Les réglages d'une instance vivent dans deux fichiers : `.env` (versionné : identité du
projet, `APP_SLUG`…) et `.env.local` (jamais versionné : environnement et mots de passe,
générés par `app@install`).

Les fichiers qui décrivent une instance SuiteCRM (`compose.yaml`, `compose.local.yaml`,
`compose.demo.yaml`, `compose.prod.yaml`, `.env.local.example`) sont dans le dossier
`instance/` du devkit, partagés par suitecrm-core et les projets clients : leurs mises à
jour arrivent avec celles du devkit. Un projet qui a le sien à sa racine l'emporte (même
nom) ; le déploiement suit la même règle. En local, l'adresse vaut `<APP_SLUG>.dev.localhost`
sans `APP_HOST`.

## app : l'instance SuiteCRM

| Commande | Rôle |
|---|---|
| `app@check` | vérifie que la machine peut faire tourner SuiteCRM (Docker, réseau du reverse-proxy…) et dit comment corriger chaque problème |
| `app@install` | installation complète, relançable sans risque : crée `.env.local` et ses mots de passe, active les hooks Git, démarre les conteneurs, installe SuiteCRM |
| `app@start` / `app@stop` / `app@restart` | démarre (en attendant que tout soit sain), arrête (les données restent), redémarre |
| `app@status` | état des conteneurs |
| `app@logs` | suit les logs d'un service (`SERVICE=app` par défaut) |
| `app@update` | récupère les images à jour, reconstruit l'image et recrée les conteneurs |
| `app@repair` | réparation rapide de SuiteCRM (comme Administration → Réparer → Réparation rapide et reconstruction), puis vidage du cache de SuiteCRM 8 |
| `app@config` | configuration Compose finale ; **affiche les mots de passe en clair** |
| `app@uninstall` | supprime l'instance locale : conteneurs, base, fichiers, dumps de l'instance, `.env.local` (demande confirmation ; le code reste) ; en local uniquement |

### La prod d'un client en local (support)

```bash
make app@install DATA=prod
```

Installe l'instance comme d'habitude, puis y met une copie de la prod du client, avec ses
vraies données : pour reproduire un problème sur son poste, sans accès au serveur ni
attente de personne (détail : [workflows](workflows.md#support-dun-client)). Une fois pour
toutes avant : GitHub CLI (`winget install --id GitHub.cli`, ou `make git@gh`), puis
`gh auth login --web`. `gh` est vérifié **avant** l'installation : s'il manque, s'il n'est
pas connecté ou s'il n'a pas accès au dépôt, la commande le dit et s'arrête. Comptes et mots
de passe : ceux de la prod (`make user@create` donne un administrateur à soi) ; les e-mails
restent dans le Mailpit local. Dès que le problème est compris : `make app@uninstall`.

### Une démo en local (support)

Dans le dépôt du core :

```bash
make app@install DATA=demo DEMO=atelier-martin
```

Le même parcours pour une démo (`DEMO` : son nom, comme dans son adresse
`demo-atelier-martin.<domaine>`). Si elle n'est pas sur le serveur de l'environnement
`demo`, `DEMO_HOST=<serveur> DEMO_HOST_KEY="ssh-ed25519 AAAA…"` : le Suite Manager donne la
commande complète (« Installer en local » sur la fiche de la démo).

## db : la base de l'instance

| Commande | Rôle |
|---|---|
| `db@dump` | écrit la base dans `.tools/dumps/<slug>-<date>[-<NAME>].sql.gz` (jamais versionné) |
| `db@restore` | restaure un dump, **en local uniquement** : demande confirmation, fait d'abord un dump `before-restore`, puis vide le cache de SuiteCRM 8 |
| `db@seed` | charge les données de démo de l'image (`SEEDERS="core/contacts"`, `COUNT=200`) ; jamais en prod |
| `db@unseed` | retire les données de démo, et elles seules : ce qui a été saisi à la main reste |

Les données de démo sont celles de l'image de suitecrm-core et de ses extensions
(`database/README.md` du core).

### Parcourir la base : phpMyAdmin

Chaque instance a son phpMyAdmin, qui ne voit que sa base : `https://db-<adresse>`
(`https://db-suitecrm-core.dev.localhost` en local, `https://db-demo-core.david-grosskost.fr`
pour la démo du core). **En local**, il s'ouvre directement sur la base, sans page de
connexion : seule la machine elle-même peut le joindre. Sur un serveur, on s'y connecte avec `DB_USER` et `DB_PASSWORD` du `.env.local` de
l'instance ; `root` est refusé, la session se ferme après une heure sans activité. Sur un
serveur :

```bash
sudo grep -E '^DB_(USER|PASSWORD)=' /srv/suitecrm/<instance>/.env.local
```

**Depuis le suite-manager** : quand l'instance connaît sa clé publique
(`PHPMYADMIN_SIGNON_KEY` du `.env.local`, posée par le déploiement depuis la variable
GitHub `SUITE_MANAGER_PUBLIC_KEY`), il n'y a plus de page de connexion. Le bouton « Ouvrir
la base » du suite-manager donne un lien signé, valable 2 minutes au plus et une seule
fois ; phpMyAdmin (`signon.php`) vérifie la signature et ouvre la session avec
l'utilisateur et le mot de passe de la base, lus sur place : ils ne quittent jamais le
serveur. Chaque ouverture est écrite dans les journaux du conteneur
(`docker logs <instance>-phpmyadmin`).

Jeton : `base64url(charge) "." base64url(signature)`, la signature Ed25519 portant sur les
octets de la charge, un JSON `{"instance": "<APP_SLUG>", "user": "<qui>", "exp": <heure
Unix>, "jti": "<identifiant aléatoire, 16 à 64 caractères [A-Za-z0-9_-]>"}`. Lien :
`https://db-<adresse>/signon.php?token=<jeton>`.

Secours, si le suite-manager est en panne : `PHPMYADMIN_LOGIN=form` dans le `.env.local`,
puis redémarrer l'instance ; la page de connexion revient. Retirer la ligne ensuite.

Exemple, avant un essai risqué :

```bash
make db@dump NAME=avant-essai
# … essai …
make db@restore FILE=.tools/dumps/suitecrm-core-20261125-180105-avant-essai.sql.gz
```

## user, logo, extensions : l'instance comme dans l'administration

Elles passent par les scripts de l'image de suitecrm-core, comme les workflows de démo
sur un serveur.

| Commande | Rôle |
|---|---|
| `user@create` | crée ou met à jour un administrateur (`USER_FIRST_NAME`, `USER_LAST_NAME`, `USER_EMAIL`, `USER_NAME` facultatif : `prenom.nom`) ; mot de passe tapé masqué, ou Entrée pour un mot de passe à usage unique |
| `user@password-hash` | empreinte d'un mot de passe, au format de SuiteCRM. Le compte commercial des démos, lui, se règle dans le Suite Manager |
| `logo@set` | pose le logo de l'instance (`FILE=…`, PNG, JPEG ou GIF ; sous Git Bash, `F:` s'écrit `/f/`) |
| `extensions@list` / `@install` / `@uninstall` | extensions de l'instance (`SLUGS="pwa login-background"`), comme le Chargeur de module |

## client : un dépôt client

| Commande | Rôle |
|---|---|
| `client@init CLIENT="LudoGeek" [ABOUT="…"]` | une fois, dans un dépôt tout juste créé depuis `suitecrm-client-template` : `APP_SLUG` et `APP_IMAGE` (`.env`), nom du paquet (`composer.json`), titre du `README.md`, et l'historique du modèle laissé derrière (`CHANGELOG.md` vidé, première version 1.0.0). Le slug est celui de la démo, tiré du même nom |

## composer : les dépendances PHP

| Commande | Rôle |
|---|---|
| `composer@install` | installe exactement les versions de `composer.lock` |
| `composer@update` | met à jour dans les contraintes de `composer.json` et réécrit `composer.lock` |

## quality : la qualité du code

| Commande | Rôle |
|---|---|
| `quality@lint` | vérifie sans rien modifier : Dockerfiles (hadolint), style PHP (PHP-CS-Fixer), scripts (shellcheck) |
| `quality@fix` | corrige le style PHP sur place ; relire avec `git diff` avant de commiter |
| `quality@stan` | analyse statique PHPStan au niveau max |
| `quality@baseline` | enregistre les erreurs PHPStan actuelles comme tolérées ; jamais pour cacher une nouvelle erreur |

## test : les tests

| Commande | Rôle |
|---|---|
| `test@unit` | tests unitaires (PHPUnit) |
| `test@smoke` | l'instance répond, affiche sa page de connexion et accepte l'administrateur |
| `test@regression` | réparation rapide, puis parcours des écrans principaux en administrateur (local uniquement) |

Détails dans [Qualité et tests](qualite-et-tests.md).

## extension, package, front : les extensions

| Commande | Rôle |
|---|---|
| `extension@validate` | vérifie le format : manifeste `extension.json`, `composer.json`, place des fichiers |
| `extension@install-check` | installe l'extension dans l'image publiée de suitecrm-core, avec une base vide, et ouvre quelques pages (lancé par la CI) ; `KEEP=1` garde l'instance |
| `package@build` | fabrique le paquet du Chargeur de module dans `build/<slug>-<version>.zip` |
| `package@scan` | passe le paquet au scanner du Chargeur de module de SuiteCRM |
| `front@build` | compile le module Angular de l'extension (`app/` → `public/`, versionné) |
| `front@check` | vérifie que `public/` correspond bien à `app/` (lancé par la CI) |

Détails dans [Extensions](extensions.md).

## security : la sécurité

| Commande | Rôle |
|---|---|
| `security@deps` | échoue si une dépendance PHP a une faille connue (`composer audit`) |
| `security@image` | scanne une image Docker (Trivy) ; échoue sur une faille critique corrigeable |
| `security@zap` | scan passif d'une instance en ligne (OWASP ZAP), sans rien attaquer |

## git : l'outillage du dépôt

| Commande | Rôle |
|---|---|
| `git@hooks` | active les hooks Git du devkit et installe leurs outils ; une fois par clone (`app@install` le fait) |
| `git@pr` | pousse la branche et ouvre sa pull request, titrée d'après le premier commit |
| `git@chmod` | marque les scripts comme exécutables dans Git (Windows perd ce droit) |
| `git@gh`, `git@gitleaks`, `git@shellcheck` | installent ces outils dans `.tools/bin/`, en version fixée et vérifiée |
