# Réglages GitHub d'un dépôt

À appliquer **à la création de chaque dépôt** (core, extension, projet client), une fois
pour toutes. Ce qui est dans les fichiers du dépôt (workflows, Dependabot) arrive tout seul
depuis le modèle ; ce qui est ci-dessous vit dans les réglages GitHub et ne se copie pas.

Le propriétaire du dépôt est le seul à pouvoir les poser.

## Règle sur `main`

**Settings → Rules → Rulesets → New ruleset → New branch ruleset**, nommée `main`.

- **Enforcement status** : `Active`.
- **Target branches** : `Include default branch`.
- Cocher :
  - **Require a pull request before merging**, avec **0 approbation exigée** et sans
    relecture CODEOWNERS (voir ci-dessous).
  - **Require status checks to pass** → ajouter `checks / commit-msg` et `checks / quality`,
    plus `checks / install` pour les extensions (devkit 0.45 au moins, voir
    [Workflows](workflows.md#contrôles-obligatoires)), et `regression / regression` pour suitecrm-core et les projets clients (le test de
    régression, voir [Workflows](workflows.md#contrôles-obligatoires)).
  - **Block force pushes** (`non_fast_forward`) — l'historique ne se réécrit pas.
  - **Restrict deletions** — `main` ne se supprime pas par accident.

Ces contrôles n'apparaissent dans la liste qu'après avoir tourné au moins une fois :
ouvre une première pull request, puis reviens les ajouter.

### Zéro approbation, et pourquoi

Exiger une approbation paraît plus sûr, mais sur un dépôt tenu par une seule personne c'est
l'inverse : on ne peut pas approuver sa propre pull request, donc **plus rien ne se
fusionne** — et la seule issue est d'ajouter une dérogation, qui emporte alors *tous* les
contrôles de la règle, y compris la CI. C'est exactement ce qui est arrivé aux premières
extensions : elles exigeaient une approbation, la dérogation a été ajoutée pour débloquer,
et des pull requests de release sont passées sans qu'aucun contrôle ne tourne, sans que
personne ne s'en aperçoive.

Avec 0 approbation, la règle reste utilisable seul **et** mord vraiment : pull request
obligatoire, CI verte obligatoire. Le jour où une deuxième personne travaille sur le dépôt,
on monte le compteur à 1 et on retire la dérogation.

### La dérogation qui reste, et jusqu'à quand

**Bypass list** : le rôle **Repository admin**, en mode **Pull requests** uniquement.

Elle n'existe que pour une raison : release-please crée sa pull request de version avec le
jeton par défaut de GitHub Actions, et GitHub ne déclenche aucun workflow sur une pull
request créée par ce jeton — pour éviter les boucles. Les contrôles ne se posent donc
jamais sur une PR de release, qui resterait bloquée indéfiniment.

Les dépôts dont release-please passe par la **GitHub App** du suite-manager (ci-dessous)
n'ont pas ce problème et **ne doivent pas avoir de dérogation du tout** : retirer le rôle
de la *Bypass list* une fois leur première pull request de version passée avec l'App.

Jamais le mode **Always** : il autorise aussi les pushes directs sur `main`.

## Règle sur les tags de version

**New ruleset → New tag ruleset**, nommée `tags`.

- **Target tags** : `Include` → `v*`.
- Cocher **Block force pushes** et **Restrict updates** : une version publiée ne bouge
  plus. Un tag posé par erreur se supprime, il ne se déplace pas.

## Jeton de release : la GitHub App

release-please (`release.yml`) ouvre ses pull requests de version avec le premier jeton
qu'il trouve :

1. **La GitHub App du suite-manager** (`suite-manager-david-grosskost`, installée sur tous
   les dépôts du compte) : la variable `SUITE_MANAGER_APP_CLIENT_ID` (son *Client ID*, pas
   secret) et le secret `SUITE_MANAGER_APP_PRIVATE_KEY` (sa clé privée), dans **Settings →
   Secrets and variables → Actions** du dépôt. Le suite-manager les pose lui-même ; à la main,
   la clé se colle **dans l'interface de GitHub uniquement**. Le workflow en tire un jeton
   d'une heure, limité au dépôt, avec `Contents` et `Pull requests` en écriture.
2. **`RELEASE_TOKEN`**, l'ancienne façon : un *fine-grained personal access token* (mêmes
   permissions), à retirer du dépôt une fois l'App en place.
3. À défaut, le jeton de GitHub Actions : la CI des pull requests de version ne démarre
   pas seule et la dérogation ci-dessus est nécessaire.

Les noms commencent par `SUITE_MANAGER_` : GitHub refuse les secrets et variables qui
commencent par `GITHUB_`.

## Actions

**Settings → Actions → General** :

- **Workflow permissions** : `Read repository contents and packages permissions`. Chaque
  workflow demande lui-même ce dont il a besoin.
- **Allow GitHub Actions to create and approve pull requests** : coché, pour release-please.

## Divers

- **Settings → General → Pull Requests** : ne garder que **Allow squash merging**, avec
  *Default to pull request title*. Une pull request = un commit sur `main`, dont le titre
  devient le message — c'est ce que lit release-please. Un merge commit ou un rebase
  ferait arriver sur `main` des messages qu'il ne sait pas lire, et la version suivante
  sortirait fausse, ou pas du tout. En une commande :

  ```bash
  gh api repos/david-grosskost/<depot> -X PATCH \
    -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false \
    -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY \
    -F delete_branch_on_merge=true --jq '.name + " : regle"'
  ```
- **Automatically delete head branches** : coché.
- **Settings → Code security** : activer **Dependabot alerts** et **Dependabot security
  updates**.

## Vérifier un dépôt existant

```bash
gh api repos/david-grosskost/<depot>/rulesets --jq '.[] | {name, target, enforcement}'
gh api repos/david-grosskost/<depot> --jq '{squash: .allow_squash_merge, merge: .allow_merge_commit, rebase: .allow_rebase_merge, suppression: .delete_branch_on_merge}'
```

La première commande doit montrer deux règles `active`, une `branch` et une `tag` ; la
seconde, `squash: true` et les deux autres à `false`.
