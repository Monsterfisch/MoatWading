# Moat Wading

Les fantassins peuvent traverser les douves à pied. Ils s'y déplacent lentement, comme dans un marais.

- Seulement s'il n'y a aucun chemin par la terre : une unité disposant d'un trajet terrestre le suit.
- Le curseur de déplacement n'affiche plus « impossible d'y aller » sur des douves ou le terrain derrière lorsqu'un fantassin mène la sélection.
- Cliquer sur des douves avec des soldats capables de les combler continue de les combler (l'ordre natif du jeu). Cliquez sur le terrain derrière les douves pour les traverser.
- Vous pouvez cliquer dans les douves ou au-delà. Un groupe mené par un fantassin traverse directement ; les chevaliers de ce groupe ne peuvent pas suivre et restent sur place.
- « Journaliser les ordres de douves » (désactivé par défaut) écrit chaque étape d'un ordre de douves dans ucp3.log pour voir où il s'arrête.
- Les chevaliers, archers montés, engins de siège, ouvriers et animaux restent bloqués par les douves.
- Les unités du joueur et de l'IA suivent les mêmes règles.
- **Vitesse dans les douves** : en % de la vitesse en marais, 50 par défaut (deux fois plus lent qu'en marais). **Armure lourde** (piquiers, épéistes, épéistes arabes, le seigneur) : 33 par défaut (trois fois plus lent). S'applique dès qu'un soldat entre dans l'eau.
- Vos propres douves aussi : lorsqu'une porte permet de contourner, les fantassins ne traversent que si le détour par la porte prend beaucoup plus de temps, en comptant leur lenteur dans l'eau (réglable, au moins 4 fois plus long par défaut).
- **L'IA attaque les murs à travers les douves** : les fantassins de l'IA attaquent les murs depuis des douves remplies. Les chevaliers et engins de siège ont toujours besoin de terre ferme. Un fantassin qui ne peut atteindre son emplacement dans les douves n'est pas perdu ; cet emplacement est ignoré pendant un moment.
