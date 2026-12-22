# Tests à faire soi-même (co-op Genesis Alpha One)

Liste à jour au 22/12/2026 (mod v120). Tout ce qui tient sur un PC avec deux fenêtres, Claude le teste seul.
Ce qui reste ici demande soit un deuxième PC, soit des modules ou une sauvegarde que la partie de test n'a pas,
soit un geste que Claude ne peut pas faire (clic droit maintenu, écouter le son, marcher longtemps au clavier).

Avant chaque séance : générer le kit (`pwsh tools/make_kit.ps1`), l'installer dans une **copie** du jeu des deux
côtés (jamais dans l'installation Epic, jamais sur les vraies sauvegardes), puis vérifier à la fin que les vraies
sauvegardes n'ont pas bougé. Noter pour chaque test : OK / pas OK / plantage, et garder les `probe_*.log` des deux PC.

## 1. Mise en place sur deux PC (Radmin VPN)

- [ ] L'ami installe le kit, met l'adresse Radmin de l'hôte (26.x.x.x) dans `host.txt`, lance `Jouer_coop.bat`.
- [ ] L'hôte autorise le jeu dans le pare-feu (UDP 7777).
- [ ] HÉBERGER (CO-OP) chez l'hôte, choix d'une partie dans la liste, puis REJOINDRE (CO-OP) chez l'ami.
- [ ] L'invité apparaît debout dans le vaisseau, pas « perdu dans l'espace », pas figé en l'air (v96, v99).
- [ ] Le vaisseau de l'invité est celui de l'hôte (modules, couleurs, panneaux des portes, portes ouvertes au même endroit).

## 2. Base du jeu à deux (avec la vraie latence)

- [ ] Déplacements, chacun voit l'autre marcher (corps animé).
- [ ] Armes : tir de l'invité, dégâts dans les deux sens, barre de vie, retour visuel des coups.
- [ ] Tir automatique avec une vraie arme automatique (v59) : l'invité tient la gâchette, ça s'arrête au relâchement.
- [ ] Casier (v58, v84) : l'invité prend une **arme**, une tourelle, un chargeur ; le stock baisse des deux côtés.
- [ ] Écrans, PDA, carte (TAB), menu pause de l'invité qui reste local.
- [ ] Mort de l'invité, promotion d'un membre d'équipage ; mort sans équipage : attente d'un clone avec le message (v80, v81).
- [ ] L'invité quitte et revient : il garde son clone et sa vie (v110).
- [ ] Aliens : ils visent le joueur le plus proche, l'invité les tue, ils tuent l'invité (v85, v86).
- [ ] Explosions (v98) : grenade ou MiniRak près de l'invité ; il voit **et entend** l'explosion, dégâts une seule fois.
- [ ] Échantillons (v95) : l'invité tue un alien et les aspire en **maintenant le clic droit** ; la biomasse monte.
- [ ] Infestations (v87, v88) : nids et lichens vus des deux côtés, l'invité détruit un nid.
- [ ] Rogues (v110) : ils tuent l'invité, l'invité les tue.

## 3. Construction et terminaux (vrais clics de l'invité)

- [ ] Carte de construction de l'invité : placer un module (aperçu vert/rouge), le payer, le démolir (v68, v69, v71).
- [ ] Peindre un module et choisir une couleur depuis le PDA de l'invité (v72).
- [ ] Travailler à un poste en maintenant E (v76).
- [ ] Rayon tracteur depuis le terminal de l'invité (v77).
- [ ] Terminal galaxie : carte, HYPERVOYAGE et annulation depuis l'invité (v111).
- [ ] Terminaux de production depuis l'invité : laboratoire de clonage, recherche alien, recherche médicale, serre,
      atelier, raffinerie (élément préféré), portes de sécurité (v114, v115). L'hôte doit voir la commande partir.
- [ ] Terminal d'affectation de l'équipage chez l'invité : il montre les bons postes, une affectation change chez l'hôte (v116).
- [ ] Jeter un objet depuis le terminal de stockage et depuis le terminal de dépôt de l'invité (v116).
- [ ] Module d'assaut (v117, v119, v120) : après un abordage avec un clone sauvé, la cuve montre le même clone chez
      les deux (nom, rang dans le terminal) ; l'invité le libère : **un seul** clone sort, chez les deux.
- [ ] Sas (v97) : pendant un abordage, un joueur sort par le sas ; celui resté dedans n'a **pas** le masque à oxygène.

## 4. Expéditions sur une planète

- [ ] L'hôte entre **à pied** dans la navette, décolle depuis le vrai terminal du hangar, l'invité reste à bord et
      joue normalement ; retour, l'hôte remarche (v101).
- [ ] L'invité entre à pied dans la navette (seul, puis avec l'hôte) et descend (v102) ; il voit le sol et le ciel (v93).
- [ ] Sur la planète : roches autour de la navette chez les deux, récolte par chacun, la roche disparaît chez l'autre,
      la cargaison de la navette monte (v103, v104) ; vague d'aliens à deux.
- [ ] Sites : scan de 30 s, plan ramassé par l'un, débloqué chez les deux ; un joueur utilise un site scanné par l'autre (v105).
- [ ] Pilote d'équipage : il sort de la navette, récolte, fuit les aliens ; il ne reste plus bloqué dans la navette (v106, v118).
- [ ] Retour depuis le terminal de la navette posée (par l'invité aussi) ; l'invité remarche au clavier après le retour.
- [ ] Passager clandestin dans la cargaison, vu des deux côtés au déchargement (v107, v108).

## 5. Parties et sauvegardes

- [ ] Plusieurs parties dans la liste HÉBERGER, bouton RETOUR (v112, v113).
- [ ] Menu pause : nom de partie, SAUVEGARDER (CO-OP), puis la reprendre au lancement suivant (v112).
- [ ] Nouvelle partie par le vrai bouton du jeu ; une fin de partie (game over) retire bien la partie de la liste.
- [ ] Fin de partie à deux : l'invité voit le texte de fin (v91).

## 6. Ce qui demande autre chose que deux PC

- [ ] **DLC** : lancer les deux jeux par le lanceur Epic avec des DLC différents ; la note d'avertissement s'affiche
      chez les deux (v113) ; voir ce qui casse vraiment. Demande d'abord l'installation du mod dans le jeu Epic (accord à donner).
- [ ] **Mission Genesis à deux** : demande une sauvegarde près d'une planète Genesis (et la suite du travail de Claude).
- [ ] **Tests avec bots** (outils coop-anything) : plus tard.
- [ ] **Relais sur le serveur dédié** : quand il existera.
- [ ] **Tunnel Steam (Spacewar)** : si on le fait un jour (accord pour le kit Steamworks).

Astuce : une copie d'une sauvegarde plus avancée (avec atelier, portes de sécurité, module d'assaut, clones sauvés),
déposée par toi dans la copie de test, permettrait à Claude de faire seul une bonne partie de la section 3.
