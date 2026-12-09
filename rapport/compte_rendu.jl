try; import KaimonSlate; catch; error("This is a Kaimon Slate notebook — running it as plain Julia needs the KaimonSlate runtime in this environment. Add it with `import Pkg; Pkg.add(\"KaimonSlate\")`, or open it in Kaimon Slate."); end; KaimonSlate.standalone!(@__MODULE__; dir=@__DIR__)

#%% md id=titre
@md"""
# Projet : simulation de la Ligue des champions

Dans ce projet, on a voulu savoir quelles sont les chances de chaque club de gagner la Ligue des champions (ou d'aller en huitièmes, en quarts, etc.).

Pour ça, on simule toute la compétition (phase de ligue + phase finale) 10 000 fois sur ordinateur, avec des scores tirés au hasard. Ensuite on compte : si un club gagne dans 2 000 simulations sur 10 000, on dit qu'il a 20 % de chances de gagner. C'est la méthode de Monte-Carlo.
"""

#%% md id=lancement
@md"""
### Comment lancer le notebook

Le notebook est fait avec [KaimonSlate](https://github.com/kahliburke/KaimonSlate.jl) (Julia 1.12 ou plus).

1. Installer Slate (une seule fois) : dans le REPL Julia, `] app add KaimonSlate`
2. Dans le dossier du projet, installer les dépendances : `julia --project -e "using Pkg; Pkg.instantiate()"`
3. Lancer `slate -t auto,2 -- rapport/compte_rendu.jl`, le notebook s'ouvre dans le navigateur. `-t auto,2` donne plusieurs threads au calcul et en garde 2 pour le serveur de Slate, sinon la page peut se couper pendant les simulations. Il faut laisser le terminal ouvert.

Sous Windows, `slate.bat` coupe l'option `auto,2` à la virgule. On donne donc les threads avec une variable d'environnement, dans PowerShell : `$env:JULIA_NUM_THREADS = "auto,2"; ~/.julia/bin/slate.bat rapport/compte_rendu.jl`

Le notebook utilise directement le projet qui le contient (`Project.toml` à la racine), donc le code est toujours celui de cette version du dépôt. Slate est réactif : quand on modifie une cellule, les cellules qui en dépendent sont relancées toutes seules.

La première fois c'est long (compilation des paquets). Ensuite, toutes les simulations du notebook prennent environ une minute.
"""

#%% md id=chargement_titre
@md"""
## 1. On charge le projet
"""

#%% code id=chargement
using SimulationsProjet, DataFrames, CairoMakie, Base64
CairoMakie.activate!(type = "png")

# Slate n'affiche pas les figures Makie directement : on les transforme en image
afficher(fig) = HTML("<img src='data:image/png;base64,$(base64encode(io -> show(io, MIME("image/png"), fig)))'>")

N = 10000 # nombre de simulations

#%% md id=donnees
@md"""
## 2. Les données

On a récupéré trois fichiers :
- `classement_club.csv` : pour les 36 clubs, les coefficients UEFA (celui du club et celui de son pays) et le classement Elo
- `matchs.csv` : le calendrier des 8 journées de la phase de ligue
- `tirs_au_but.csv` : les séances de tirs au but de chaque club, avec le nombre de tirs tentés et réussis
"""

#%% code id=classement
first(CLASSEMENT, 10)

#%% code id=calendrier
first(CALENDRIER, 5)

#%% code id=tirs
first(STATS_TAB, 5)

#%% md id=force
@md raw"""
### La force d'un club

Chaque club a un poids $w$ : plus il est grand, plus le club est fort. On a deux façons de le calculer, et dans les deux cas **le poids évolue pendant la compétition** selon les résultats du club.

**1. Avec les coefficients UEFA (par défaut).** Au départ, on compte surtout le coefficient du club (80 %) et un peu celui du pays (20 %) :

$$F = 0.8 \times \text{Coeff}_\text{club} + 0.2 \times \text{Coeff}_\text{pays}$$

Puis on ramène ça autour de 0, pour que les poids restent petits :

$$w = \frac{F - \overline{F}}{\max F - \min F}$$

Ensuite, comme pour le vrai coefficient UEFA, chaque match rapporte des points : 2 pour une victoire, 1 pour un nul, 0 pour une défaite. Un point fait monter le poids de

$$g = \frac{0.8 + 0.2 / n_\text{pays}}{\max F - \min F}$$

où $n_\text{pays}$ est le nombre de clubs du même pays (le coefficient du pays est partagé entre ses clubs). Il y a aussi des bonus : à la fin de la phase de ligue, le club classé $r$ (pour $r \le 24$) gagne $0.25 \times (25 - r)$ points, et chaque qualification pour les huitièmes, les quarts, les demies ou la finale rapporte 1,5 point.

**2. Avec le classement Elo.** Le poids vaut $w = \text{Elo} / 400$. Après chaque match, on applique la formule Elo classique :

$$E_A = \frac{1}{1 + 10^{(\text{Elo}_B - \text{Elo}_A)/400}}, \qquad \text{Elo}_A \leftarrow \text{Elo}_A + 40 \times (S_A - E_A)$$

où $S_A$ vaut 1 si $A$ gagne, 0,5 en cas de nul et 0 si $A$ perd. Un club qui bat un adversaire plus fort gagne beaucoup de points, un club qui bat un adversaire plus faible en gagne peu. Il n'y a pas de bonus.

### Les tirs au but

Pour chaque club, on regarde combien de tirs au but il a réussis. Mais certains clubs ont tiré très peu de fois, et ça ne suffit pas pour se faire une idée. On mélange donc avec 75 %, qui est à peu près la moyenne :

$$p = \frac{\text{réussis} + 0.75 \times 100}{\text{tentés} + 100}$$

C'est comme si chaque club avait déjà tiré 100 tirs au but « moyens ». Un club qui a tiré beaucoup de fois s'éloigne un peu de 75 %, un club qui a peu tiré reste proche de 75 %. Par exemple, Arsenal (53 réussis sur 63) a $p \approx 78{,}5\ \%$ et le Bayern (43 sur 55) a $p \approx 76{,}1\ \%$.

Pendant la séance, chaque équipe tire 5 fois (chaque tir est réussi avec la probabilité $p$), puis on passe à la mort subite tant qu'il y a égalité.
"""

#%% md id=scores
@md raw"""
## 3. Comment on tire les scores

Pour un match entre $A$ (à domicile) et $B$, on calcule d'abord la différence de force $\Delta = w_A - w_B$, puis le nombre moyen de buts de chaque équipe :

$$\lambda_A = \mu \times 1.2 \times e^{\Delta}, \qquad \lambda_B = \mu \times e^{-\Delta}$$

- plus $A$ est fort par rapport à $B$, plus $\lambda_A$ est grand ;
- le $1.2$ donne un petit avantage à l'équipe qui joue à domicile (il n'y en a pas en finale, qui se joue sur terrain neutre) ;
- $\mu$ règle le nombre de buts. On l'a choisi pour avoir environ 3 buts par match, comme en vrai en Ligue des champions ;
- pour une prolongation (30 minutes), on multiplie les deux moyennes par $1/3$.

On a ensuite testé 4 façons (4 modèles) de tirer les scores à partir de $\lambda_A$ et $\lambda_B$ :

| Modèle | Idée | Paramètres |
|---|---|---|
| Poisson | les buts de chaque équipe suivent une loi de Poisson, chacun de son côté | μ = 1.25 |
| Poisson bivariée | pareil, plus des buts « en commun » aux deux équipes, d'autant plus nombreux que les équipes sont proches (plus de matchs serrés) | μ = 1, λ commun = 0.4 |
| Binomiale négative | même moyenne que Poisson, mais les scores varient plus | μ = 1.25, p = 0.8 |
| Dixon-Coles | Poisson, mais corrigé sur les petits scores (0-0, 1-0, 0-1, 1-1), que Poisson ne prévoit pas assez bien | μ = 1.25, ρ = -0.1 |

Rappel, la loi de Poisson : $P(X = k) = \dfrac{\lambda^k e^{-\lambda}}{k!}$
"""

#%% md id=simulation
@md"""
## 4. Comment se passe une simulation

1. **Phase de ligue :** on joue les 8 journées du calendrier. Une victoire rapporte 3 points, un nul 1 point. Les poids des clubs évoluent après chaque match.
2. **Classement :** on classe aux points, puis à la différence de buts, puis aux buts marqués. Les 8 premiers vont directement en huitièmes, les places 9 à 24 passent par un barrage, les 12 derniers sont éliminés.
3. **Tableau final :** comme dans le vrai règlement, le tableau est fixé à l'avance et coupé en deux moitiés (voie argent et voie bleue). Pour chaque paire de places (1-2, 3-4, …, 23-24), on tire au sort quel club va de chaque côté. Les deux vainqueurs des moitiés se retrouvent en finale.
4. **Phase finale :** barrages, huitièmes, quarts et demies en aller-retour, le match retour chez le club le mieux classé. En cas d'égalité sur les deux matchs, il y a une prolongation puis des tirs au but. La finale se joue en un seul match.
"""

#%% md id=resultats_titre
@md"""
## 5. Résultats (modèle de Dixon-Coles, poids UEFA)
"""

#%% code id=resultats
df = classement_stats(rand(N, ModeleDixonColes(); seed = 1))
show(df, allrows = true, allcols = true)

#%% code id=graphique
afficher(graphique_chances(df))

#%% code id=graphique_quarts
afficher(graphique_chances(df; etape = :Quart))

#%% md id=lecture
@md raw"""
**Comment lire le tableau :**
- `xPoints` : le nombre moyen de points en phase de ligue
- `Top8`, `Top24`, `Elimine` : les chances (en %) de finir dans les 8 premiers, dans les 24 premiers, ou d'être éliminé dès la phase de ligue
- `Huitieme`, `Quart`, `Demie`, `Finale`, `Vainqueur` : les chances (en %) d'arriver à cette étape

*(Si on relance, les chiffres peuvent un peu bouger selon le nombre de threads de Julia : les valeurs citées ci-dessous sont donc arrondies.)*

**Ce qu'on remarque :**

- **Il y a 4 favoris :** Arsenal (environ 21 %), le Bayern (environ 18 %), le Real Madrid (environ 14 %) et le PSG (environ 11 %). Même le favori gagne moins d'une fois sur 4 : avec les matchs à élimination directe, une mauvaise soirée suffit pour sortir.
- **C'est le Bayern qui fait le plus de points en phase de ligue (environ 17,8 contre 17,0), mais c'est Arsenal qui gagne le plus souvent.** Arsenal a le meilleur poids de départ (le championnat anglais a un gros coefficient : $F = 122{,}4$ contre $119{,}9$ pour le Bayern), donc il est un peu plus fort dans les matchs à élimination directe. Le Bayern fait sans doute plus de points en phase de ligue grâce à son calendrier. En plus, Arsenal est un peu meilleur aux tirs au but (environ 78,5 % contre 76,1 %).
- **Finir dans le top 8 aide beaucoup**, parce qu'on évite le barrage. Les gros clubs y arrivent dans 50 à 80 % des cas.
- **En bas du tableau**, Sabah FC, le LASK et Viking sont éliminés dès la phase de ligue environ 9 fois sur 10.
- Sur le graphique des quarts, les clubs sont plus proches : beaucoup arrivent souvent en quarts. C'est après que les favoris font la différence.
"""

#%% md id=elo_titre
@md"""
## 6. Poids UEFA ou poids Elo ?

On relance exactement la même simulation, mais avec les poids Elo à la place des coefficients UEFA.
"""

#%% code id=elo
df_elo = classement_stats(rand(N, ModeleDixonColes(), PoidsElo(); seed = 1))
comparaison = innerjoin(df[:, [:Club, :Vainqueur]], df_elo[:, [:Club, :Vainqueur]], on = :Club, renamecols = "_UEFA" => "_Elo")
first(sort(comparaison, :Vainqueur_Elo, rev = true), 10)

#%% code id=graphique_elo
afficher(graphique_chances(df_elo))

#%% md id=elo_remarques
@md"""
**Ce qu'on remarque :**

- Avec Elo, **le Bayern et Arsenal restent en tête** (environ 18 % chacun), mais ils sont presque à égalité.
- **Manchester City (environ 16 %) et le FC Barcelone (environ 14 %) montent beaucoup.** Leur coefficient UEFA est moyen (il compte les 5 dernières saisons), alors que leur Elo est parmi les plus hauts (2028 et 2024).
- À l'inverse, **le Real Madrid (environ 7 %) et le PSG (environ 6 %) baissent beaucoup** : leur coefficient UEFA est très bon grâce à leurs résultats passés, mais leur Elo est plus bas.
- Les petits clubs sont encore plus souvent éliminés en phase de ligue (Sabah FC environ 98 % du temps), car les écarts d'Elo entre les clubs sont plus grands.

**Le choix des poids change beaucoup plus les résultats que le choix du modèle de score** (voir la partie suivante) : c'est la donnée la plus importante du projet.
"""

#%% md id=modeles_titre
@md"""
## 7. On compare les 4 modèles (poids UEFA)
"""

#%% code id=modeles
afficher(comparaison_modeles(N; seed = 1))

#%% md id=modeles_remarques
@md"""
**Ce qu'on remarque :**

- **Les 4 modèles donnent le même classement** : Arsenal, Bayern, Real Madrid, PSG, puis Inter, City et Liverpool. Les différences entre modèles sont petites (au plus 2 à 3 points).
- **Dixon-Coles est très proche de Poisson**, ce qui est normal : il ne change que les petits scores. Il donne un peu plus de chances à Arsenal (environ 21 %).
- Avec la **binomiale négative**, les favoris gagnent un peu moins souvent (Arsenal environ 20 %) : les scores varient plus, donc il y a plus de surprises.
- C'est avec la **Poisson bivariée** que les favoris gagnent le moins (Arsenal environ 19 %) : les buts « en commun » sont les mêmes pour les deux équipes, et la partie qui dépend de la force est plus petite ($\mu = 1$), donc l'écart de buts dépend moins de la force des clubs.
- Donc **le choix du modèle ne change pas grand-chose** au résultat final.
"""

#%% md id=mu_titre
@md raw"""
## 8. Et si on change le nombre de buts ($\mu$) ?
"""

#%% code id=mu
for μ in [1.0, 1.25, 1.5]
    d = classement_stats(rand(N, ModeleDixonColes(μ = μ); seed = 1))
    println("μ = $μ : ", first(sort(d, :Vainqueur, rev = true), 3)[:, [:Club, :Vainqueur]])
end

#%% md id=mu_remarques
@md raw"""
**Ce qu'on remarque :**

- Les 3 favoris restent les mêmes quel que soit $\mu$ (Arsenal, Bayern, Real Madrid).
- Avec plus de buts, les meilleurs clubs gagnent un peu plus souvent, car il y a moins de matchs nuls et donc moins de tirs au but (où tout peut arriver). Par exemple, Arsenal passe d'environ 19 % à 22 % et le Bayern d'environ 18,5 % à 20 % quand $\mu$ passe de 1 à 1,5.
- Mais l'effet reste petit (2 à 3 points), donc ce n'est pas grave si $\mu$ n'est pas réglé parfaitement.
"""

#%% md id=n_titre
@md"""
## 9. Est-ce que 10 000 simulations, c'est assez ?
"""

#%% code id=n
for n in [1000, 10000, 50000]
    d = classement_stats(rand(n, ModeleDixonColes(); seed = 2))
    println("n = $n : ", first(sort(d, :Vainqueur, rev = true), 3)[:, [:Club, :Vainqueur]])
end

#%% md id=n_remarques
@md raw"""
On a relancé avec 1 000, 10 000 et 50 000 simulations pour comparer.

L'erreur faite en estimant une probabilité $p$ avec $n$ essais est d'environ $\sqrt{p(1-p)/n}$. Pour $p = 0{,}2$ :

| $n$ | erreur |
|---|---|
| 1 000 | environ 1,3 point |
| 10 000 | environ 0,4 point |
| 50 000 | environ 0,2 point |

**Ce qu'on remarque :** on retrouve bien ça. Avec 1 000 simulations, les chiffres peuvent s'écarter d'environ 1 point des valeurs avec 50 000 simulations (par exemple le Real Madrid est à environ 14,6 % au lieu de 13,3 %), ce qui est trop imprécis pour départager des clubs proches. Entre 10 000 et 50 000, les chiffres ne bougent presque plus (moins de 0,5 point). **10 000 simulations suffisent** : l'erreur (0,4 point) est bien plus petite que les écarts entre les clubs.
"""

#%% md id=conclusion
@md raw"""
## 10. Conclusion

En simulant 10 000 fois la Ligue des champions, on a pu estimer les chances de chaque club à chaque étape. D'après nos simulations (modèle de Dixon-Coles, poids UEFA), **Arsenal est le favori avec environ 21 % de chances**, devant le Bayern (environ 18 %), le Real Madrid (environ 14 %) et le PSG (environ 11 %).

- Les résultats sont **stables** quand on change de modèle de score ou de nombre de buts (2 à 3 points au plus), et 10 000 simulations donnent une bonne précision.
- En revanche, **le choix de la force de départ compte beaucoup** : avec le classement Elo, le Bayern et Arsenal sont à égalité, Manchester City et le Barça passent devant le Real Madrid et le PSG.
- Même le favori gagne moins d'une fois sur 4 : en Ligue des champions, il y a beaucoup de hasard.

**Les limites de notre projet :**
- la force d'un club ne dépend que de ses résultats dans la compétition : on ne prend pas en compte les blessures, l'effectif ou le championnat national ;
- les départages de la phase de ligue sont simplifiés (points, différence de buts, buts marqués), le vrai règlement a plus de critères ;
- certains paramètres ($\mu$, $\rho$, l'avantage à domicile de 1,2, les points et bonus UEFA, le $K = 40$ d'Elo) ont été choisis à la main, on ne les a pas calculés à partir de vrais matchs.
"""

# ╔═╡ Slate.config · per-notebook settings (Settings panel)
#   docid = 24161c59-f98d-43ca-b282-95bc3d839edd
# ╚═╡
