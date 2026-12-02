# zniw-adventure-fr

Ensemble de scripts permettant de traduire en français le jeu [Zniw Adventure](https://zidandzniw.pl/).

Ce projet permet de modifier les ressources du jeu original (sprites, polices, arrière-plans, dialogues et vidéos) afin d'obtenir une version française.

## Pré-requis

Une version officielle de **Zniw Adventure** est nécessaire dans tous les cas.

La traduction a été testée avec la version Steam du jeu. Elle devrait également fonctionner avec les autres éditions, mais celles-ci n'ont pas été vérifiées.

Deux méthodes d'installation sont possibles :

- **Installation avec Docker (recommandée)** : Docker et un terminal Linux.
- **Installation native** : GNU/Linux, Python 3, FFmpeg, agsutils et les autres dépendances utilisées par les scripts.

## TL;DR

Pour appliquer la traduction avec Docker, exécutez la commande suivante en remplaçant `/chemin/vers/Zniw Adventure` par le chemin du répertoire d'installation du jeu :

```bash
docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "/chemin/vers/Zniw Adventure:/input:ro" \
    -v "$PWD:/work" \
    ghcr.io/mithweth/zniw-adventure-fr:latest
```

Le jeu traduit sera disponible dans le répertoire `$PWD/output`.

L'installation originale est conservée : le patch est appliqué à une copie du jeu.

## Pour aller plus loin

La traduction a été réalisée à l'aide d'outils existants, notamment [agsutils](https://github.com/rofl0r/agsutils), ainsi que de plusieurs scripts développés spécifiquement pour ce projet.

Le dépôt contient à la fois les ressources nécessaires à l'application du patch et les outils permettant de modifier ou de régénérer certaines traductions graphiques et textuelles.

### Scripts additionnels

Les scripts présents dans `scripts/` remplissent différentes fonctions. Certains participent directement à l'application du patch, tandis que d'autres permettent de créer ou de modifier les ressources traduites.

- **`ags_v11_splice.py`** : `agsutils` prend uniquement en charge le format AGS v6, alors que Zniw Adventure utilise le format v11. Ce script réorganise les sprites et adapte leur indexation dans `sprindex.dat` afin d'assurer la compatibilité avec cette version.

- **`convert_trs_to_tra.sh`** : convertit un fichier TRS au format TRA. Ce script est utile pour modifier les traductions existantes. Il nécessite [AGS Translation Editor](https://github.com/Taktloss/AGS_TranslationEditor).

- **`copy_assets.sh`** : copie les fichiers de dialogues CDF ainsi que le fichier de traduction TRA dans le répertoire du jeu.

- **`fix_ags35_tra.py`** : le format TRA généré par AGS Translation Editor n'est pas directement compatible avec la version d'AGS utilisée par Zniw Adventure. Ce script corrige le fichier TRA afin qu'il soit accepté par le moteur du jeu.

- **`patch_bg.py`** : extrait et réinjecte les images d'arrière-plan des scènes AGS. Après extraction du fichier AGS avec `agstract` (fourni par `agsutils`), on obtient des fichiers CRM contenant les ressources des différentes scènes. Ce script permet notamment de modifier les arrière-plans pour traduire les éléments visuels qui y figurent.

- **`patch_videos.sh`** : décompose les vidéos en images, remplace les images concernées par leurs versions modifiées, puis reconstitue les vidéos.

- **`translate_text_images.sh`** : génère des images à partir des entrées du fichier `patches/text_images/text_images_list.csv`. Ces images permettent notamment de créer des phylactères contenant du texte noir sur fond transparent. Après chaque ajout ou modification d'une entrée dans le fichier CSV, ce script doit être réexécuté pour régénérer les images correspondantes.

### apply_full_patch.sh

Il s'agit du script principal d'installation de la traduction.

Il exécute successivement les trois scripts suivants :

1. `build_ags.sh`
2. `copy_assets.sh`
3. `patch_videos.sh`

C'est le script à utiliser pour appliquer l'ensemble de la traduction sans intervenir manuellement sur les différentes ressources du jeu.

### build_ags.sh

Ce script constitue le cœur du processus de modification des ressources AGS.

Il effectue les opérations suivantes, dans l'ordre :

1. Extrait le contenu du fichier AGS dans le répertoire de travail à l'aide de `agstract`.
2. Extrait les sprites du fichier `acsprset.spr` dans un répertoire temporaire à l'aide de `agsprite`.
3. Remplace les sprites extraits par leurs versions traduites.
4. Reconstruit l'archive `acsprset.spr` avec les sprites modifiés à l'aide de `agsprite`.
5. Réindexe les sprites dans le fichier `acsprset.spr`, toujours avec `agsprite`.
6. Adapte le fichier de sprites au format AGS v11 à l'aide de `ags_v11_splice.py`.
7. Copie les polices modifiées dans le répertoire de travail.
8. Copie les fichiers de scènes (*rooms*) modifiés, notamment ceux contenant les arrière-plans traduits.
9. Reconstruit le fichier AGS à partir des ressources modifiées à l'aide de `agspack`.
10. Modifie le message de sélection de la langue dans le fichier AGS à l'aide de `patch_ags.py`.

## Compatibilité

La traduction a été développée et testée avec la version Steam de Zniw Adventure.

Les autres distributions du jeu n'ont pas encore été testées. Si vous rencontrez un problème de compatibilité, vous pouvez le signaler en ouvrant une [issue GitHub](https://github.com/Mithweth/zniw-adventure-fr/issues).

## Avertissement et droits

Ce projet est une traduction française non officielle de Zniw Adventure. Il n'est pas affilié aux développeurs ou éditeurs du jeu original.

Une copie légitime du jeu est nécessaire pour utiliser le patch.

Les droits sur le jeu et ses ressources originales restent la propriété de leurs ayants droit respectifs.

## Traduction assistée par IA

La traduction du polonais vers le français a été réalisée avec l'aide de ChatGPT, puis relue, corrigée et adaptée manuellement.

Malgré le soin apporté à cette traduction, des erreurs peuvent subsister, qu'il s'agisse de fautes de français, de contresens ou de textes dépassant les limites d'affichage du jeu.

N'hésitez pas à signaler les erreurs rencontrées en ouvrant une [issue sur GitHub](https://github.com/Mithweth/zniw-adventure-fr/issues).