try; import KaimonSlate; catch; error("This is a Kaimon Slate notebook - running it as plain Julia needs the KaimonSlate runtime in this environment. Add it with `import Pkg; Pkg.add(\"KaimonSlate\")`, or open it in Kaimon Slate."); end; KaimonSlate.standalone!(@__MODULE__; dir=@__DIR__)

#%% md id=titre
@md"""
# Projet : simulation de la Ligue des champions

Dans ce projet, nous cherchons à estimer les chances de qualification et de victoire des 36 clubs engagés en Ligue des champions. Pour cela, nous simulons l'ensemble de la compétition : les huit journées de la phase de ligue, puis les rencontres à élimination directe.

Une simulation produit un scénario complet à partir de scores aléatoires. En répétant l'expérience 10 000 fois et en comptant la fréquence à laquelle un événement se produit, nous obtenons une estimation de Monte-Carlo de sa probabilité. Par exemple, si un club gagne 2 000 simulations sur 10 000, sa probabilité estimée de victoire est de 20%. Cette estimation dépend toutefois des hypothèses du modèle et comporte une incertitude liée au nombre fini de simulations.
"""

#%% md id=chargement_titre
@md"""
## 1. Chargement du projet
"""

#%% code id=chargement
using SimulationsProjet, DataFrames

N = 10000 # nombre de simulations

#%% md id=donnees
@md"""
## 2. Les données

Le simulateur lit trois fichiers :
- `classement_club.csv` : pour les 36 clubs, les coefficients UEFA (celui du club et celui de son pays) et le classement Elo
- `matchs.csv` : le calendrier des 8 journées de la phase de ligue
- `tirs_au_but.csv` : les séances de tirs au but de chaque club, avec le nombre de tirs tentés et réussis

Les données décrivent une édition précise de la compétition. Les simulations conservent son calendrier et les clubs fournis dans les fichiers : elles ne prédisent donc pas une édition future avec une composition ou un calendrier différents.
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

**1. Avec les coefficients UEFA (par défaut).** Un coefficient UEFA résume les résultats obtenus dans les compétitions européennes. Le coefficient de club porte sur les performances du club sur plusieurs saisons. Le coefficient d'association résume les résultats des clubs du même pays. Les coefficients sportifs sont calculés sur une période de cinq saisons et servent notamment au classement des clubs et des associations par l'UEFA. [La méthode du coefficient de club](https://www.uefa.com/nationalassociations/uefarankings/club/) et [celle du coefficient d'association](https://www.uefa.com/nationalassociations/uefarankings/country/) sont définies par l'UEFA.

Dans notre simulateur, ces deux valeurs sont combinées avec des poids choisis pour le projet : 80% pour le club et 20% pour son pays. **Cette moyenne pondérée est notre construction, pas la formule officielle utilisée par l'UEFA pour calculer le coefficient d'un club.**

$$F = 0.8 \times \text{Coeff}_\text{club} + 0.2 \times \text{Coeff}_\text{pays}$$

On centre ensuite les forces et on les divise par leur étendue afin de construire des poids initiaux de faible amplitude :

$$w = \frac{F - \overline{F}}{\max F - \min F}$$

Après chaque match, le poids évolue selon le résultat : une victoire rapporte deux unités, un nul une unité et une défaite aucune. Le gain est ajusté en fonction du pays du club. Un point fait monter le poids de

$$g = \frac{0.8 + 0.2 / n_\text{pays}}{\max F - \min F}$$

où $n_\text{pays}$ est le nombre de clubs du même pays. Le code ajoute aussi un bonus de classement aux 24 premiers à la fin de la phase de ligue, puis un bonus à chaque qualification en huitièmes, quarts, demi-finales ou finale. Ces coefficients sont des choix de modélisation : ils ne sont pas estimés à partir d'une série historique de matchs.

**2. Avec le classement Elo.** Le poids initial vaut $w = \text{Elo} / 400$. Après chaque match, le code actualise les notes avec la formule Elo :

$$\text{Elo}_A = \text{Elo}_A + 40 \times (S_A - E_A) \qquad \text{avec} \quad E_A = \frac{1}{1 + 10^{(\text{Elo}_B - \text{Elo}_A)/400}}$$

où $S_A$ vaut 1 si $A$ gagne, 0.5 en cas de nul et 0 si $A$ perd. Elo est un système de classement dynamique : avant le match, $E_A$ est le score attendu de $A$ compte tenu de l'écart de notes. Après le match, la note augmente si le résultat dépasse cette attente et diminue s'il lui est inférieur. Un club qui bat un adversaire mieux noté gagne donc davantage de points qu'en battant un adversaire moins bien noté. Le facteur 400 fixe l'échelle de comparaison et $K = 40$ règle l'amplitude des mises à jour dans notre projet (Elo, 1978).

Dans cette formule, $E_A$ est un **score attendu** - la probabilité de victoire plus la moitié de la probabilité de nul - et non directement la probabilité de gagner le match de football. Le classement Elo du fichier sert de valeur initiale. Nous l'actualisons ensuite nous-mêmes à partir des résultats simulés. Il n'y a pas de bonus de parcours.

### Les tirs au but

Pour chaque club, on estime la probabilité de réussir un tir au but à partir des tirs réussis et tentés. Comme certains clubs ont peu d'observations, on rapproche leur taux de la valeur de référence 75% :

$$p = \frac{\text{réussis} + 0.75 \times 100}{\text{tentés} + 100}$$

Cela revient à ajouter 100 tirs fictifs réussis à 75%. Un club avec peu d'observations reste donc proche de 75%, tandis qu'un taux observé sur davantage de tirs pèse plus dans l'estimation. Cette régularisation est une hypothèse simple. L'incertitude sur $p$ n'est pas propagée dans les simulations.

Pendant la séance, chaque équipe tire 5 fois (chaque tir est réussi avec la probabilité $p$), puis on passe à la mort subite tant qu'il y a égalité.
"""

#%% md id=scores
@md raw"""
## 3. Comment on tire les scores

Pour un match entre $A$ (équipe à domicile) et $B$ (équipe à l'extérieur), on calcule d'abord la différence de force $\Delta = w_A - w_B$, puis le nombre moyen de buts de chaque équipe :

$$\lambda_A = \mu \times 1.2 \times e^{\Delta}, \qquad \lambda_B = \mu \times e^{-\Delta}$$

- plus $A$ est fort par rapport à $B$, plus $\lambda_A$ est grand;
- le $1.2$ donne un petit avantage à l'équipe qui joue à domicile (il n'y en a pas en finale car le match se joue sur terrain neutre);
- $\mu$ règle le nombre de buts. On l'a choisi pour avoir environ 3 buts par match, comme en vrai en Ligue des champions;
- pour une prolongation (30 minutes soit 1/3 du temps d'un match), on multiplie les deux moyennes par $1/3$.

Nous comparons quatre mécanismes de génération des scores à partir de $\lambda_A$ et $\lambda_B$ :

| Modèle | Hypothèse | Paramètres par défaut |
|---|---|---|
| Poisson | Les buts des deux équipes sont indépendants et suivent chacun une loi de Poisson | μ = 1,25 |
| Poisson bivariée | Une composante commune peut augmenter les deux scores. Son intensité diminue lorsque l'écart de force augmente | μ = 1, λ commun = 0,4 |
| Binomiale négative | Même moyenne paramétrée que le modèle de Poisson, avec une dispersion plus forte | μ = 1,25, p = 0,8 |
| Dixon-Coles | Une correction $\tau$ modifie les probabilités des scores 0-0, 1-0, 0-1 et 1-1 | μ = 1,25, ρ = -0,1 |

Le nom Dixon-Coles renvoie à une famille de modèles de scores de football. Ici, le code reprend la correction des petits scores avec une valeur fixe de $\rho$. Il n'estime pas les paramètres par maximum de vraisemblance comme dans l'article d'origine [Dixon et Coles (1997)](https://doi.org/10.1111/1467-9876.00065). Les modèles de Poisson pour les scores de football ont notamment été étudiés par [Maher (1982)](https://doi.org/10.1111/j.1467-9574.1982.tb00782.x), et les modèles bivariés par [Karlis et Ntzoufras (2003)](https://doi.org/10.1111/1467-9884.00366).

Pour une variable $X$ suivant une loi de Poisson de paramètre $\lambda$, la probabilité d'observer $k$ buts est $P(X = k) = \dfrac{\lambda^k e^{-\lambda}}{k!}$.
"""

#%% md id=simulation
@md"""
## 4. Comment se passe une simulation

1. **Phase de ligue :** on joue les 8 journées du calendrier. Une victoire rapporte 3 points, un nul 1 point. Les poids des clubs évoluent après chaque match.
2. **Classement :** le code départage les clubs par les points, la différence de buts, puis les buts marqués. Les 8 premiers vont directement en huitièmes, les places 9 à 24 passent par un barrage, les 12 derniers sont éliminés. Si ces trois critères sont encore égaux, le code ne met pas en œuvre tous les critères officiels et l'ordre résiduel dépend de l'ordre des équipes dans le dictionnaire Julia.
3. **Tableau final :** comme dans le vrai règlement, le tableau est fixé à l'avance et coupé en deux moitiés (voie argent et voie bleue). Pour chaque paire de places (1-2, 3-4, …, 23-24), on tire au sort quel club va de chaque côté. Les deux vainqueurs des moitiés se retrouvent en finale.
4. **Phase finale :** barrages, huitièmes, quarts et demies en aller-retour, le match retour chez le club le mieux classé. En cas d'égalité sur les deux matchs, il y a une prolongation puis des tirs au but. La finale se joue en un seul match.
"""

#%% md id=resultats_titre
@md"""
## 5. Résultats (modèle de Dixon-Coles, poids UEFA)
"""

#%% md id=interface_intro
@md"""
### Explorer les résultats

On utilise ici l'interface déjà présente dans `src/interface.jl`. Elle permet de choisir le modèle, la force des clubs, l'affichage et l'étape à observer. Le tableau ou le graphique se met à jour selon les choix. Pour retrouver la configuration commentée dans cette partie, sélectionnez "Dixon-Coles" et "Coefficient UEFA".
"""

#%% code id=precalcul_interface
empty!(RESULTATS)
resultats_precalcul = calculer_resultats(seed = 1)

#%% code id=interface
# L'interface est celle du projet (src/interface.jl), et non un second tableau
# de bord construit spécifiquement pour le compte-rendu.
serveur_interface = launch(port = 8080)
HTML("""<div style="position:relative;width:100%;height:666px;overflow:hidden"><iframe src="http://127.0.0.1:8080" title="Interface de simulation" style="position:absolute;top:0;left:0;width:1360px;height:900px;border:0;transform:scale(.74);transform-origin:top left"></iframe></div>""")

#%% code id=resultats
df = resultats_precalcul[("Dixon-Coles", "Coefficient UEFA")]

#%% md id=incertitude_intro
@md raw"""
### Lire les résultats avec leur incertitude

La probabilité affichée pour un club correspond au nombre de titres obtenus sur les 10 000 simulations. Par exemple, 2 000 titres donnent une estimation de 20%. Si on relançait la simulation, ce pourcentage pourrait changer un peu. Nous calculons donc un intervalle de confiance à 95% pour voir la précision de cette estimation.

Nous utilisons l'intervalle de Wilson, qui est plus adapté qu'une approximation normale simple lorsque la probabilité est proche de 0% ou de 100%. Pour une probabilité autour de 20%, avec 10 000 simulations, l'intervalle a une demi-largeur d'environ 0,8 point. Il permet de voir si les écarts entre clubs sont grands par rapport aux variations dues aux tirages.

Cet intervalle concerne seulement l'incertitude due au nombre de simulations. Il ne tient pas compte des choix faits dans le modèle, comme les paramètres, les données utilisées ou la méthode de calcul de la force des clubs. Le tableau ci-dessous montre les cinq meilleures estimations avec leurs intervalles. Tous les résultats restent consultables dans l'interface au-dessus.
"""

#%% code id=ic_wilson
# Intervalle de Wilson à 95% pour une proportion estimée par N simulations.
function ic_wilson(pourcentage::Float64, n::Int64; z = 1.96)
    p = pourcentage/100
    denominateur = 1 + z^2/n
    centre = (p + z^2/(2*n))/denominateur
    marge = z*sqrt(p*(1 - p)/n + z^2/(4*n^2))/denominateur
    return (100*(centre - marge), 100*(centre + marge))
end

ic = [ic_wilson(p, N) for p in df.Vainqueur]
df.Vainqueur_IC95_bas = round.([x[1] for x in ic], digits = 2)
df.Vainqueur_IC95_haut = round.([x[2] for x in ic], digits = 2)
resume_favoris = select(first(sort(df, :Vainqueur, rev = true), 5),
    :Club, :Vainqueur, :Vainqueur_IC95_bas, :Vainqueur_IC95_haut)
rename!(resume_favoris,
    :Vainqueur => "Chance de titre (%)",
    :Vainqueur_IC95_bas => "Borne basse IC 95 (%)",
    :Vainqueur_IC95_haut => "Borne haute IC 95 (%)")
slate_table(resume_favoris)

#%% md id=lecture
@md raw"""
Dans cette simulation, **Arsenal et le Bayern sont les deux principaux favoris**, avec environ 21% et 18% de chances de titre. Ces pourcentages restent des estimations calculées à partir de 10 000 simulations. Le club classé premier n'est donc pas assuré de gagner le tournoi. Même pour le favori, le titre est obtenu dans moins d'une simulation sur quatre.

Le Bayern obtient davantage de points en phase de ligue, tandis qu'Arsenal remporte plus souvent le tournoi. Ces deux résultats ne mesurent pas la même chose : le titre dépend aussi du tableau et des matchs à élimination directe. Nous ne pouvons pas expliquer cet écart avec un seul paramètre. L'interface permet de regarder les autres étapes et de changer de modèle.
"""

#%% md id=elo_titre
@md"""
## 6. Poids UEFA ou poids Elo ?

Dans cette partie, nous gardons le modèle Dixon-Coles et nous changeons la façon de calculer la force des clubs. Le diagramme compare les chances de titre des 36 clubs avec les coefficients UEFA et avec Elo. Les barres sont regroupées par club et les clubs sont rangés selon le résultat obtenu avec les coefficients UEFA. Le survol d'une barre affiche sa valeur précise.
"""

#%% code id=elo
df_elo = resultats_precalcul[("Dixon-Coles", "Elo")]
comparaison = innerjoin(df[:, [:Club, :Vainqueur]], df_elo[:, [:Club, :Vainqueur]], on = :Club, renamecols = "_UEFA" => "_Elo")
sort!(comparaison, :Vainqueur_UEFA, rev = true)
echart(
    title = "Probabilité de titre selon les poids des clubs",
    tooltip = (trigger = "axis", axisPointer = (type = "shadow",)),
    legend = (data = ["Coefficient UEFA", "Elo"],),
    grid = (left = 120, right = 35, top = 60, bottom = 55, containLabel = true),
    xAxis = (type = "value", name = "Chance de titre (%)"),
    yAxis = (type = "category", data = comparaison.Club, inverse = true),
    series = [
        (name = "Coefficient UEFA", type = "bar", data = comparaison.Vainqueur_UEFA),
        (name = "Elo", type = "bar", data = comparaison.Vainqueur_Elo),
    ],
    height = 1100,
)

#%% md id=elo_remarques
@md"""
**On peut remarquer que :**

- Avec Elo, **le Bayern et Arsenal restent en tête**, autour de 18% chacun dans l'exécution de référence.
- **Manchester City et le FC Barcelone montent** dans ce scénario, tandis que le Real Madrid et le PSG baissent. Les coefficients UEFA et Elo résument des historiques et des échelles différents. Cette variation traduit d'abord un changement d'entrée du modèle.
- Les petits clubs sont plus souvent éliminés avec ces poids Elo, car les écarts de notes initiaux sont plus marqués dans les données utilisées.

Les résultats changent selon la méthode utilisée pour mesurer la force des clubs. Il faut toutefois rester prudent : les notes UEFA et Elo n'ont pas la même échelle. On ne peut donc pas attribuer toutes les différences à la méthode de classement elle-même.
"""

#%% md id=modeles_titre
@md"""
## 7. On compare les 4 modèles (poids UEFA)
"""

#%% code id=modeles
tableaux_comparaison = DataFrame[]
for nom_modele in NOMS_MODELES
    tableau = select(resultats_precalcul[(nom_modele, "Coefficient UEFA")], :Club, :Vainqueur)
    rename!(tableau, :Vainqueur => Symbol(nom_modele))
    push!(tableaux_comparaison, tableau)
end
df_comparaison_modeles = reduce((gauche, droite) -> innerjoin(gauche, droite; on = :Club), tableaux_comparaison)
slate_table(sort(df_comparaison_modeles, Symbol("Dixon-Coles"), rev = true))

#%% md id=modeles_remarques
@md"""
Le tableau compare les quatre modèles avec leurs paramètres par défaut. On voit ainsi comment les résultats changent selon le modèle choisi. Cependant, les paramètres ne sont pas les mêmes, notamment $\mu$. Il est donc difficile de savoir si les écarts viennent du modèle ou de ses paramètres. Les probabilités sont à regarder avec leur incertitude, pas seulement selon le classement des clubs.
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
Quand $\mu$ augmente, le nombre moyen de buts augmente aussi. Cela ne signifie pas seulement qu'il y aura moins de matchs nuls et moins de tirs au but. Les chances de victoire et la variabilité des scores changent également.

Les valeurs de $\mu$ sont choisies à la main. Cette comparaison montre donc comment les résultats réagissent à ce choix, mais elle ne permet pas de dire quelle valeur est la meilleure.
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
On compare les résultats obtenus avec 1 000, 10 000 et 50 000 simulations. Plus le nombre de simulations augmente, plus la fréquence estimée varie peu d'une exécution à l'autre. Pour une probabilité proche de 20%, l'erreur-type et la marge approximative à 95% sont :

| $n$ | Erreur-type | Demi-largeur approximative d'un IC à 95% |
|---|---|---|
| 1 000 | 1,26 point | 2,47 points |
| 10 000 | 0,40 point | 0,78 point |
| 50 000 | 0,18 point | 0,35 point |

L'erreur-type indique la variation attendue autour de la fréquence estimée. Pour obtenir une marge à 95%, on la multiplie environ par 1,96. Avec 10 000 simulations et une probabilité proche de 20%, cette marge est d'environ ±0,8 point. Les intervalles de Wilson présentés plus haut donnent une estimation plus adaptée lorsque la probabilité est proche de 0% ou de 100%.

Ces calculs concernent seulement les variations dues aux simulations. Ils ne prennent pas en compte l'incertitude sur les poids des clubs, les taux de buts, l'avantage du terrain, les tirs au but ou le choix du modèle.
"""

#%% md id=validation
@md raw"""
## 10. Le modèle a-t-il été validé sur des matchs réels ?

Nous n'avons pas encore vérifié le modèle sur des matchs réels. Les valeurs de $\mu$, $\rho$, l'avantage à domicile, les gains UEFA et $K = 40$ sont définis dans le code. Elles ne sont pas estimées à partir de résultats historiques. La comparaison porte donc sur les résultats des simulations, pas sur la capacité du modèle à prévoir des matchs réels.

Pour vérifier cette capacité, il faudrait utiliser des saisons déjà jouées. On pourrait régler les paramètres sur les saisons précédentes, puis comparer les prévisions aux résultats d'une saison qui n'a pas servi au réglage. Le score de Brier ou la log-vraisemblance permettraient de comparer les probabilités prévues aux matchs observés. Il faudrait faire cette comparaison pour les différents modèles et pour les deux méthodes de calcul de la force.

La source et la date de mise à jour des trois fichiers CSV ne sont pas indiquées dans le dépôt. Il faudrait les ajouter pour savoir d'où viennent les données. Il faut aussi garder en tête que les notes UEFA et Elo n'ont pas la même échelle. Comme elles influencent directement les nombres moyens de buts, leur comparaison reste difficile tant que ces échelles ne sont pas ajustées.
"""

#%% md id=conclusion
@md raw"""
## 11. Conclusion

Nous avons simulé cette édition de la Ligue des champions 10 000 fois. Dans la configuration de référence (Dixon-Coles avec les poids UEFA), **Arsenal et le Bayern sont les principaux favoris**, avec environ 21% et 18% de chances de gagner le tournoi. Ces résultats dépendent des hypothèses du modèle et comportent une incertitude liée aux simulations.

- Avec 10 000 simulations, une probabilité proche de 20% a une marge d'environ ±0,8 point à 95%.
- Les résultats changent quand on modifie le modèle de score ou la méthode utilisée pour calculer la force des clubs. Comme les échelles UEFA et Elo ne sont pas les mêmes, cette comparaison ne permet pas encore de séparer leurs effets.
- Même les équipes les mieux classées ont moins d'une chance sur quatre de gagner le tournoi. Les matchs à élimination directe laissent une place importante au hasard.

**Les limites de notre projet :**
- les poids de départ proviennent de coefficients UEFA ou Elo, puis évoluent avec les résultats simulés. Le modèle n'intègre pas la forme récente, les effectifs, les blessures ou les absences;
- les critères de départage sont simplifiés. En cas d'égalité parfaite sur les trois critères utilisés, l'ordre du dictionnaire intervient;
- les paramètres ($\mu$, $\rho$, l'avantage à domicile de 1,2, les gains et bonus UEFA, $K = 40$) ne sont pas ajustés sur des matchs historiques;
- l'incertitude sur la probabilité de réussite aux tirs au but n'est pas intégrée;
- l'intervalle de confiance présenté mesure l'erreur de Monte-Carlo seulement. Il ne valide pas les hypothèses statistiques ni la qualité prédictive du simulateur.

Pour aller plus loin, nous pourrions tester le modèle sur plusieurs éditions déjà jouées, puis ajuster ses paramètres et vérifier si les probabilités prévues correspondent aux résultats observés.
"""

#%% md id=references
@md"""
## 12. Références

- DIXON M.-J. et COLES S.-G., « Modelling Association Football Scores and Inefficiencies in the Football Betting Market », *Journal of the Royal Statistical Society: Series C (Applied Statistics)*, vol. 46(2), 1997, p. 265-280. 
- ELO A.-E., « The Rating of Chessplayers, Past and Present », Arco Publishing, 1978.
- KARLIS D. et NTZOUFRAS I., « Analysis of sports data by using bivariate Poisson models », *Journal of the Royal Statistical Society: Series D (The Statistician)*, vol. 52(3), 2003, p. 381-393.
- MAHER M.-J., « Modelling association football scores », *Statistica Neerlandica*, vol. 36(3), 1982, p.109-118.
"""

# ╔═╡ Slate.config · per-notebook settings (Settings panel)
#   docid = 24161c59-f98d-43ca-b282-95bc3d839edd
# ╚═╡