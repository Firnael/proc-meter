# ProcMeter

Addon WoW Forever : mesure le **taux de proc** de l'arme en main (par coup et par minute) et le **DPS**, arme par arme, pour comparer deux armes sur des données réelles.

## Installation

Copier le dossier `ProcMeter/` dans `World of Warcraft\_forever_\Interface\AddOns\`, relancer le jeu, cocher « ProcMeter ».

Le compteur de dégâts de Blizzard doit être activé (il sert au DPS et au contrôle des procs).

## À tester en jeu (premier essai)

L'addon n'a pas encore tourné dans le jeu. Le point à vérifier : le proc arrive-t-il bien dans la même image que le coup qui l'a déclenché ?

1. Tapez `/procs debug` **avant** le premier combat.
2. Jouez seul, gardez le mob en cible, évitez Griffure (son saignement compte comme des coups).
3. Après quelques combats, notez :
   - les lignes « proc vu » dans le chat ;
   - la note en bas du panneau, s'il y en a une ;
   - les erreurs BugSack, s'il y en a.
4. Signalez aussi si le panneau reste vide ou si le DPS manque : ce serait le signe que le compteur de dégâts de Blizzard n'est pas lisible.

Comment lire le résultat :
- des lignes « proc vu » apparaissent et le panneau ne signale rien en bas : la méthode fonctionne ;
- le panneau indique que le compteur voit des dégâts de proc non détectés : l'hypothèse de la même image est fausse, il faut changer de méthode.

## Le panneau

- **En-tête** : l'arme en main et l'effet « chance quand vous touchez » suivi.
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
| `/procs debug` | écrire chaque proc détecté dans le chat |
| `/procs taille 120` | taille du panneau (50 à 300 %) |
| `/procs position` | remettre le panneau à sa place d'origine |

## Comment ça compte

WoW Forever **ferme le journal de combat aux addons**. ProcMeter s'en passe :

1. `UNIT_COMBAT` signale chaque coup reçu par votre cible (type, critique, école ; le montant est secret). Un coup physique qui touche = un coup.
2. Un proc arrive dans la **même image** que le coup qui l'a déclenché. Deux coups physiques dans la même image = un coup + un proc.
3. Après le combat, le **compteur de dégâts de Blizzard** (lisible hors combat) donne les dégâts exacts du sort de proc. S'il n'en voit aucun, les paires du combat étaient des coïncidences et sont annulées. S'il en voit sans paire détectée, le pied du panneau le signale (taux sous-estimé).

## Limites

- **Jouez seul** : les coups des autres joueurs sur votre cible comptent aussi.
- Seule votre **cible** est suivie (pas les mobs touchés sans être ciblés).
- Les **saignements** (Griffure…) comptent comme des coups et peuvent tomber dans la même image qu'un coup blanc. Pour une mesure propre, évitez-les.
- Une attaque spéciale qui tombe dans la même image qu'un coup blanc peut passer pour un proc ; le contrôle par le compteur de Blizzard rattrape les combats sans aucun proc réel, pas les autres. Avec beaucoup de combats, l'effet reste faible.
