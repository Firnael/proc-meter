<img src="logo.png" alt="" width="96" align="right">

# ProcMeter

Addon WoW Forever : mesure le **taux de proc** de l'arme en main (par coup et par minute) et le **DPS**, arme par arme, pour comparer deux armes sur des données réelles.

## Installation

Copier le dossier `ProcMeter/` dans `World of Warcraft\_forever_\Interface\AddOns\`, relancer le jeu, cocher « ProcMeter ».

Le compteur de dégâts de Blizzard doit être activé (il sert au DPS et au contrôle des procs).

## Premier essai

1. Tapez `/procs info` avec l'arme en main : le chat doit montrer la ligne « Chances quand vous touchez » de l'infobulle, avec l'id du sort.
2. Tapez `/procs debug`, puis jouez quelques combats seul, en gardant le mob en cible.
3. À la fin de chaque combat, le chat affiche « dégâts de proc X → N proc(s) ». Si cette ligne n'apparaît pas, le compteur de dégâts de Blizzard n'est pas lisible.

## Le panneau

- **En-tête** : l'arme en main et l'effet « chances quand vous touchez » suivi (lu dans l'infobulle de l'arme).
- **Dernier combat / Total arme** : DPS, coups qui touchent, procs, taux par coup, procs par minute, dégâts moyens par proc, part des procs dans vos dégâts.
- **Précision du taux** : marge d'erreur à 95 %. Verte sous ±1 point, dorée sous ±2,5, rouge au-delà. Il faut environ 300 coups pour descendre vers ±2 points à 3-4 % de taux.
- **Autres armes** : DPS et procs par minute des armes déjà mesurées, pour comparer.

Les données sont gardées par arme : changez d'arme, tapez des mobs, revenez à la première, tout s'additionne.

## Commandes

| Commande | Effet |
|---|---|
| `/procs` | afficher ou masquer le panneau (cliquer-glisser pour le déplacer) |
| `/procs liste` | résultats de toutes les armes dans le chat |
| `/procs reset` | remettre l'arme en main à zéro (`/procs reset tout` : toutes) |
| `/procs debug` | écrire dans le chat les procs vus et le décompte de fin de combat |
| `/procs info` | diagnostic de l'arme en main (nom, effet, infobulle) |
| `/procs taille 120` | taille du panneau (50 à 300 %) |
| `/procs position` | remettre le panneau à sa place d'origine |

## Comment ça compte

WoW Forever **ferme le journal de combat aux addons**. ProcMeter s'en passe :

1. `UNIT_COMBAT` signale chaque coup reçu par votre cible (type, critique, école ; le montant est secret). Un coup physique qui touche = un coup.
2. **Pendant le combat**, deux coups physiques dans la même image comptent comme un coup + un proc. Ce n'est qu'une estimation : certains procs arrivent dans une autre image, et deux coups rapprochés peuvent passer pour un proc.
3. **Après le combat**, le **compteur de dégâts de Blizzard** (lisible hors combat) donne les dégâts exacts du sort de proc. Un proc fait toujours à peu près les mêmes dégâts, donc nombre de procs = dégâts de proc ÷ dégâts d'un proc. La référence est apprise sur les combats où les paires vues correspondent au compteur.

## Limites

- **Jouez seul** : les coups des autres joueurs sur votre cible comptent aussi.
- Seule votre **cible** est suivie (pas les mobs touchés sans être ciblés).
- Les **saignements** (Griffure…) comptent comme des coups : ils gonflent le nombre de coups et baissent un peu le taux par coup (pas les procs par minute).
- Un proc **critique** compterait pour deux.
- Contre des mobs d'armure très différente, l'arrondi peut se tromper d'un proc quand un combat en contient beaucoup.

## Licence

MIT, voir [LICENSE](LICENSE).
