# Dépannage

## Commandes

### `make: command not found` (Windows)

Installer make pour Git Bash : `winget install ezwinports.make`, puis rouvrir Git Bash.

### `Permission denied` en lançant une commande, ou commit refusé pour un script non exécutable

Windows ne garde pas le droit d'exécution des fichiers. Après avoir ajouté un script
(`git add`), lancer `make git@chmod`. Le hook `pre-commit` le fait aussi pour les scripts
du commit.

### `/usr/bin/env: 'bash\r': No such file or directory`

Le script a été enregistré avec des fins de ligne Windows. Le `.gitattributes` du dépôt
impose LF : `git add --renormalize .`, puis recommiter.

### `réseau « proxy » absent`

Le [reverse-proxy](https://github.com/david-grosskost/reverse-proxy) n'est pas démarré :
`make app@start` dans son dossier (ou `make app@install` la première fois).

## Workflows GitHub

### `429 Too Many Requests` ou `authentication required` en téléchargeant une image

Docker Hub limite les téléchargements anonymes par adresse, et les machines de GitHub
partagent les leurs : un workflow tombait au hasard, souvent dès « Install the devkit »
(le `Makefile` du projet téléchargeait `composer:2`). C'est arrivé à « Supprimer une
démo » le 16 décembre 2026.

Depuis la **v0.40.0**, les workflows n'en dépendent plus (voir
[Workflows GitHub](workflows.md#sans-docker-hub)) : le devkit s'installe avec le PHP de la
machine de GitHub, et les images viennent du miroir `mirror.gcr.io`. Si l'erreur revient :

- le projet appelle-t-il les workflows en v0.40.0 ou après (`@v0.40.0` dans
  `.github/workflows/`) ? Sinon, monter le devkit ;
- l'image en cause est-elle sur le miroir ?
  `docker manifest inspect mirror.gcr.io/library/<image>:<tag>` (`library/` pour les images
  officielles). Le miroir ne garde que les images courantes : une version ancienne ou rare
  peut manquer, Docker la prend alors sur Docker Hub. Monter vers une version courante, ou
  relancer le workflow.

Sur un poste, rien ne change : les images viennent de Docker Hub. En cas de 429 en local,
`docker login` (un compte gratuit relève la limite).

## Composer et versions

### `composer@update` ne prend pas la nouvelle version du devkit

En 0.x, `^0.29` n'accepte que les 0.29.x. Monter la contrainte dans `composer.json`
(`^0.30`) en même temps que les `@v0.30.0` des workflows (voir
[Développement](developpement.md#version-et-propagation)).

## Commits et pull requests

### `commit-msg : première ligne trop longue (80 caractères, 72 maximum)`

Raccourcir le message. Pour une pull request, c'est son **titre** qui est vérifié (il
devient le message du commit sur `main`) : le modifier sur GitHub relance la vérification.
Viser 65 caractères, GitHub ajoutant ` (#NN)` au merge.

### La CI d'une pull request de release ne démarre pas

La pull request a été ouverte par le jeton de GitHub Actions, qui ne déclenche pas de
workflow. Cliquer sur **Approve workflows to run** dans la pull request, ou donner au
dépôt les réglages de la GitHub App du suite-manager (voir
[Réglages GitHub](reglages-github.md#jeton-de-release--la-github-app)).

## Base et données de démo

### `db@seed` échoue

Le message dit quel seeder et quelle ligne. Cas déjà rencontré : un seeder d'extension qui
charge une classe par un chemin relatif vers `legacy/` du dépôt, absent de l'image (voir
[Extensions](extensions.md#les-données-de-démo)).

### `db@restore : commande réservée à l'environnement local`

Normal : restaurer une démo ou une production passe par les procédures du serveur, jamais
par cette commande.

## Tests

### `test@regression : ADMIN_PASSWORD absent de .env.local`

L'instance n'a pas été installée par `make app@install`, ou `.env.local` a été modifié.
Le mot de passe de l'administrateur doit y figurer.

### Les tests « fiche » du test de régression sont ignorés (`skipped`)

Le module n'a aucun enregistrement : charger les données de démo (`make db@seed`), puis
relancer.

### Un écran du test de régression échoue

Sur GitHub : **Details** du job `regression / regression`, puis **Summary** pour le tableau
(écran, résultat, temps, problème). En bas de la même page, l'artefact `regression` contient
la capture et la trace de chaque écran en échec. Sur un poste : `.tools/regression/`.

Le message nomme l'écran et la cause :

- `libellé non traduit : LBL_…` : un libellé manque en français ; l'ajouter dans
  l'extension concernée (ou dans french-locale) ;
- `erreur PHP : …` ou `HTTP 500` : regarder `make app@logs` et `public/legacy/suitecrm.log`
  dans le conteneur ;
- `erreur JavaScript : … (/extensions/<slug>/…)` : l'adresse entre parenthèses dit quelle
  extension est en cause ; sans `/extensions/`, c'est SuiteCRM ;
- `code HTML affiché : L&#039;Atelier` : une valeur encodée deux fois, ou affichée sans être
  décodée ;
- `chargement sans fin : scrm-…` : un élément de l'écran charge toujours après 25 secondes ;
- `toBeVisible` ou délai dépassé : l'écran n'a pas affiché ce qu'il devait ;
  l'ouvrir dans un navigateur pour voir.

## Module Angular

### Le premier `front@build` est très long

Il prépare les sources de SuiteCRM (2,5 Go) dans le volume Docker
`suitecrm-front-<version>` : quelques minutes la première fois, moins d'une minute ensuite.
Pour repartir de zéro : `docker volume rm suitecrm-front-<version>`.

### « le volume Docker suitecrm-front-… est abîmé »

Les dépendances Node.js gardées dans le volume sont incomplètes ou illisibles (Docker
arrêté pendant une installation, disque plein…). Le code de l'extension n'est pas en
cause : lancer la commande affichée, `docker volume rm suitecrm-front-<version> && make
front@build`. Le volume est recréé en quelques minutes ; il ne contient que des sources
téléchargées, rien à sauvegarder.
