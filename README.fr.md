# claude-herdr-handoff

Un skill Claude Code qui passe la main à une session neuve **dans le même terminal** : vous validez un recap, puis le contexte est vidé, le modèle changé et le travail reprend tout seul.

![Démo : /handoff, recap validé, /clear, /model, /effort, réglages restaurés, reprise](assets/demo-fr.gif)

*Reconstitution animée, traduite en français : le skill, ses messages et son journal sont en anglais. Temps raccourcis.* · [English version](README.md)

## Pourquoi pas `/compact` ?

| | `/compact` | `/handoff` |
|---|---|---|
| Ce qui reste | Un résumé de la conversation | Un contexte vide et un fichier court |
| Contrôle | Le résumé est écrit sans vous être soumis | Vous validez le recap avant |
| Modèle et effort | Inchangés | Choisis pour la **prochaine** tâche |
| Ce qui a marché ou échoué | Selon le résumé | Lignes `Works:` et `Ruled out:`, recopiées d'un handoff à l'autre |

Pour continuer la même tâche avec le même modèle, `/compact` suffit.

## Prérequis

- **Linux** (voir [Limites](#limites-connues))
- **[Herdr](https://herdr.dev)**, avec Claude Code lancé dans un pane Herdr
- **L'intégration Herdr de Claude Code** : `herdr integration install claude`. Son hook a besoin de **`python3`** : sans lui, il ne fait rien et sans erreur. Dans les deux cas, le routeur refuse de partir.
- `bash`, `git`, `jq`, `python3`, `flock` et `setsid` (util-linux), `stat` (GNU coreutils)

Testé avec Claude Code 2.1.353 et Herdr 0.9.5 (intégration Claude v10 et v11), sur Fedora 44 et dans un conteneur Debian 13. Le routeur a aussi été essayé sur Ubuntu 24.04 et Alpine 3.24, avec un Herdr simulé.

## Installation

```bash
git clone https://github.com/jeromelabophy-gif/claude-herdr-handoff.git
mkdir -p ~/.claude/skills && cp -r claude-herdr-handoff/handoff ~/.claude/skills/
```

Si `~/.claude/skills/handoff` existe déjà, renommez-le avant : `cp` mélangerait les deux skills.

Dans une nouvelle session Claude Code, tapez `/handoff`.

## Ce qui se passe

1. Claude prépare un recap : état git, prochaine action, modèle conseillé. Vous choisissez **Launch** (lancer), **Edit** (modifier) ou **Cancel** (annuler).
2. Après **Launch**, il commite les fichiers annoncés (sans push), écrit `.herdr/handoff.json` et démarre `router.sh` en arrière-plan.
3. `router.sh` attend que Claude soit au repos, puis envoie `/clear`, `/model` et `/effort` dans le pane.
4. `/model` et `/effort` changent aussi vos réglages par défaut. Le script note donc `model`, `effortLevel` et `modelSettings` de `~/.claude/settings.json` avant, et les remet après. Un verrou évite que deux handoffs simultanés se gênent.
5. `handoff.json` devient `resume.json`, et la nouvelle session reçoit l'ordre de le lire puis de continuer.

Au moindre doute (agent occupé, texte en cours de saisie, `/clear` sans effet), le script s'arrête et note la raison dans `.herdr/router.log`.

## Limites connues

- **Linux seulement.** `stat -c %Y` est propre à GNU (macOS : `stat -f %m`), et macOS ne fournit ni `flock` ni `setsid`. Non testé sur macOS.
- **Le script tape dans votre terminal.** Ne tapez rien dans le pane pendant la bascule (une dizaine de secondes).
- **Il dépend de l'interface de Claude Code et de Herdr.** Une mise à jour peut le casser.
- **`/clear` est parfois ignoré.** Le script réessaie une fois, puis abandonne sans rien perdre.
- **`.herdr/` contient vos chemins et votre travail en cours.** Le skill l'ajoute à `.git/info/exclude` ; ne le publiez pas.
- Les noms de modèles (`opus`, `sonnet`, `haiku`) sont écrits dans `SKILL.md` : adaptez le tableau à votre usage.

## Maintenance

Outil personnel partagé **tel quel** (« as-is »), sans garantie ni support. Les issues et forks sont bienvenus, les réponses ne sont pas promises.

## Licence

[MIT](LICENSE)
