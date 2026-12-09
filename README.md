# SimulationsProjet

Simule la Ligue des champions (phase de ligue puis phase finale) des milliers de fois pour estimer les chances de chaque club.

## Utilisation

```julia
using SimulationsProjet

classement_stats(rand(10000, ModeleDixonColes()))                  # poids UEFA
classement_stats(rand(10000, ModeleDixonColes(), "Elo"))           # poids Elo
classement_stats(rand(10000, ModeleDixonColes(); seed = 1))        # mêmes résultats à chaque fois
classement_stats(rand(10000, ModeleDixonColes(μ = 1.1)))           # moins de buts par match
```

Graphiques :

```julia
df = classement_stats(rand(10000, ModeleDixonColes()))
graphique_chances(df)                     # chances de gagner par club
graphique_chances(df; etape = :Quart)     # autre étape
comparaison_modeles(10000)                # les 4 modèles côte à côte
```
Les graphiques utilisent WGLMakie : ils s'affichent dans le navigateur (ou dans le panneau de tracés de VS Code), sans fenêtre OpenGL native.

Exemples complets dans `exemples/simulation.jl`.

Pour lancer l'interface WGLMakie, exécutez la ligne `serveur = launch()` du fichier `exemples/interface.jl`. Le serveur reste actif tant que la ligne `close(serveur)` n'est pas exécutée ou que la session Julia reste ouverte.

Les simulations sont réparties sur plusieurs cœurs si Julia est lancé avec plusieurs threads : `julia -t auto` (ou réglage « Julia: Num Threads » à `auto` dans VS Code). Avec une `seed`, les résultats sont les mêmes tant que le nombre de threads ne change pas.

## Compte rendu (KaimonSlate)

Le compte rendu est le notebook [KaimonSlate](https://github.com/kahliburke/KaimonSlate.jl) `rapport/compte_rendu.jl` (Julia 1.12 ou plus).

Une seule fois :

1. Installer Slate : dans le REPL Julia, `] app add KaimonSlate`
2. Installer les dépendances du projet : `julia --project -e "import Pkg; Pkg.instantiate()"`

Puis, dans le dossier du projet :

```
slate -t auto,2 -- rapport/compte_rendu.jl
```

Sous Windows, `slate.bat` coupe l'option `auto,2` à la virgule (même entre guillemets). On donne donc les threads avec une variable d'environnement, dans PowerShell :

```powershell
$env:JULIA_NUM_THREADS = "auto,2"; ~/.julia/bin/slate.bat rapport/compte_rendu.jl
```

Le notebook s'ouvre dans le navigateur (sinon aller sur http://127.0.0.1:8765/). `-t auto,2` donne plusieurs threads au calcul et en garde 2 pour le serveur de Slate, sinon la page peut se couper pendant les simulations. Il faut laisser le terminal ouvert.

## Modèles

| Modèle | Idée | Paramètres par défaut |
|---|---|---|
| `ModelePoisson` | buts indépendants, loi de Poisson | `μ = 1.25` |
| `ModelePoissonBivariee` | Poisson + une partie commune aux deux équipes | `μ = 1.0`, `λ_commun = 0.4` |
| `ModeleBinomialeNegative` | plus dispersé que Poisson | `μ = 1.25`, `p = 0.8` |
| `ModeleDixonColes` | Poisson corrigé sur les petits scores | `μ = 1.25`, `ρ = -0.1` |

`μ` multiplie les moyennes de buts : avec les valeurs par défaut on a environ 3 buts par match, comme en Ligue des champions.

## Données (`fichier/`)

- `matchs.csv` : calendrier des 8 journées de la phase de ligue.
- `classement_club.csv` : coefficients UEFA (club et pays) et Elo des 36 clubs.
- `tirs_au_but.csv` : tirs au but tentés et réussis par club.

## Tests automatiques

Les tests (`test/runtests.jl`) se lancent tout seuls sur GitHub :

- à chaque PR ouverte ou mise à jour,
- à chaque push sur `dev` ou `main`.

Le résultat s'affiche sur la PR : ✅ si tout passe, ❌ si un test casse (cliquer sur « Details » pour voir l'erreur).

Pour fusionner une PR vers `dev` ou `main`, il faut :

- que les tests passent,
- que la branche soit à jour avec la branche visée (sinon cliquer sur « Update branch »),
- une validation d'un des responsables (voir `.github/CODEOWNERS`).

La configuration est dans `.github/workflows/tests.yml`. Pour lancer les tests en local : `using Pkg; Pkg.test()`.
