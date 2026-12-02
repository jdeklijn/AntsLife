# AntsLife

Een 3D mierenkolonie-game in Godot 4.7, met een stylized look (à la Timberborn):
blokkerige grond, laagjes weggraven en mieren die rondlopen en opdrachten uitvoeren.

## Nu in het spel

- **3D level**: een blok grond van 20 × 22 × 20 cellen, opgebouwd uit gras- en grondblokken.
- **Graniet eromheen**: het level ligt in een massa graniet. De blokken die aan de grond grenzen zijn echte 3D-blokken (niet weg te graven). Waar de camera de grond opensnijdt vult een platte steendoorsnede de rest van het beeld met dezelfde graniet, zodat de ondergrond als 2D-speelveld leest en niet als een grot met horizon. De kant waar de camera staat blijft open, zodat je het zand altijd ziet.
- **Graven in lagen**: met de ogen aan de zijkant schakel je lagen uit, per zijde en per hoek. Bij de start is de voorste helft van het veld al verborgen, zodat de mier halverwege het veld begint; met **Alt+V** zet je die lagen één voor één weer aan.
- **Graven en dumpen**: zet de Dig-tool aan met **1**, kies eerst de bronblokken (oranje) en daarna de lege dumpplek (blauw). Eén klik kiest één blok; sleep over een wand of de grond om in één keer een rechthoek van maximaal **4 blokken** te kiezen (vier op een rij of een 2×2-vlak). Sleep je een rij of kolom, dan graaft de mier van het vrije uiteinde naar binnen: zo maak je in één opdracht een gang of een schacht, ook als de blokken aan de andere kant nog vast zitten. Alle gekozen blokken gaan naar dezelfde dumpplek, want een hoop neemt maximaal 4 blokken op; is de hoop al deels vol, dan moet de hele lading er nog bij passen. Na één opdracht gaat de tool weer uit, zodat je de mier kunt selecteren. De dichtstbijzijnde mier draagt het blok in **4 ladingen** naar de dumpplek en stort het daar in een zandhoop. Het bronblok wordt een gat, de dumpplek blijft leeg en de hoop groeit per gestort blok (`dirt_pile_1` t/m `dirt_pile_4`). Een hoop neemt **maximaal 4 blokken** op en is daarna vol; de mier loopt om een hoop heen en een blok onder een hoop kan niet weggegraven worden. Elk gestort blok levert **+1 zand en +1 hout** op. De mier graaft alleen blokken waar ze **naast, bovenop of recht eronder** kan staan: zo graaft ze ook een blok weg dat boven haar hoofd hangt. Ze stapt weg voordat het blok verdwijnt en loopt na de laatste opdracht terug naar de plek van het laatst uitgegraven blok. Staat ze zelf op het blok en is er een vaste vloer onder, dan blijft ze staan en zakt ze na het weghalen één cel mee: zo graaf je een gat of gang dieper. Onderweg naar de hoop draagt ze een klompje zand in haar kaken: met die lading loopt ze iets langzamer dan leeg en loopt haar vermoeidheid langzaam op.
- **Mijngang-look**: wanden, vloer en plafond van weggegraven cellen krijgen hun eigen wand-, vloer- en plafondtextuur, zodat tunnels en schachten als mijngangen lezen.
- **Daglicht onder de grond**: de ondergrond is standaard gedimd en wordt met de diepte donkerder. Daglicht dat via een echte schacht of open gat naar binnen valt, stroomt door de open cellen naar beneden en maakt daar de wanden en de vloer lichter. Zo blijft een dichte gang donker, terwijl er onder een schacht een heldere plek ontstaat.
- **Rooms**: selecteer een mier om het rooms-paneel rechts te openen. Sleep een kamerkaart (Storage, Sleep of Fungus) met de linkermuisknop het veld in: een groene ghost past, een rode niet. Rechtermuisknop draait de kamer een kwartslag, zodat breedte en diepte wisselen. Laat los om te plaatsen; past de kamer niet, dan verdwijnt de ghost zonder iets te veranderen. Alle cellen van de kamer moeten al weggegraven zijn, de bovenkant blijft minstens één blok onder het gras en kamers overlappen elkaar niet. Geplaatste kamers komen mee in de save. Elke kamer krijgt een houten frame van steunpilaren en balken, zodat hij als echte kamer leest; de mier kan er dwars doorheen lopen. De voorraadkamer krijgt ook beklede wanden: de lange zijden gebruiken de longside-textuur en de korte zijden de shortside-textuur, ook na een kwartslag. Klik op een geplaatste kamer om het kamermenu te openen: daarin kies je wat er in de kamer komt. Bij de voorraadkamer staat het opslagrek uit Blockbench op de vloer; je kiest zelf langs welke wand en in welk vak tussen de steunpilaren het komt te staan, en je kunt later meer rekken bijplaatsen. Een vak waar al iets staat of waar de ingang van de kamer is, kleurt rood. De wandbekleding stopt bij een uitgegraven ingang, zodat er een echte deuropening ontstaat.
- **Camera**: opent iets van rechts op het veld, zodat de grond als 3D leest; draaien naar de vier zijden, bovenaanzicht en onderaanzicht, pannen en zoomen.
- **Mier**: het echte geanimeerde 3D-model, met idle/walk-clips, selectie en een hitbox. Klik op de mier om haar te selecteren; klik daarna ergens op het speelveld en ze loopt erheen, gangen in en langs wanden omhoog of omlaag. Een nieuwe klik onderweg verandert het doel; een graafopdracht gaat voor.
- **Opdrachten**: een radiaal menu met Dig, Carry en Defend, afhankelijk van het mier-type.
- **Dag/nacht-kaart**: in de zijbalk loopt de mier over een granieten pad, met pauze en 1x/2x/3x.
- **UI**: mier-info-paneel, grondstoffenlijst en een main menu met startwereld.

## Zo start je het

1. Open `project.godot` in Godot 4.7 (Forward+).
2. Druk op **F5**; de main scene is `scenes/main/main_scene.tscn`.
3. Het level zelf is `scenes/level/playfield.tscn`.

## Projectstructuur

```
assets/
  characters/ants/player_ant/   het mierenmodel (glTF)
  themes/                       het UI-thema
  ui/{fonts,icons,cursors,levels}
  world/textures/               gras-, grond- en graniettexturen
scenes/
  main/                         main menu, startwereld en UI
  level/                        het speelveld
  ant/                          de mier-scene
scripts/
  ant/                          mier, acties, radiaal menu, infopaneel
  ant/actions/                  de actie-resources
  core/                         events, ant-register, level-data
  level/                        level-opbouw, camera, 3D-weergave
  main/                         startwereld en level-wissel
  ui/                           zijbalk, laag-HUD, quit-knop
  world/                        grasveld en achtergrond
```

## Credits

- Mierenmodel: `assets/characters/ants/player_ant/ant_v4.glb` (gerigged, 3.960 driehoeken)
- Font: Nunito (SIL Open Font License, zie `assets/ui/fonts/Nunito/OFL.txt`)
