# Molhe

A game about designing and building rubble-mound breakwaters, made in Godot 4.

You get a site brief (a stretch of coast, its seabed, its storms and a quarry), then you
shape a breakwater in cross-section: crest height, slopes, armour stones or concrete units,
underlayers, toe and crown wall. The game checks the design the way a coastal engineer would
sketch it out, shows the working on a whiteboard, prints drawing sheets, lets you plan the
quarry and the build, and then throws storms at the section to see what moves and what goes
over the top.

![A storm wave breaking on the armour of the breakwater's cross-section](docs/storm.png)

![The design page: the section on top, the design controls and the checks below](docs/design.png)

![The whiteboard: every check on the design worked out step by step, with its equation number](docs/whiteboard.png)

## This is a game, not an engineering tool

Molhe is a hobby project made for fun. It borrows formulas from real coastal engineering
references so that the game behaves in a believable way, but:

- it simplifies them, combines them in ways the sources never meant, and sometimes stretches
  them outside the range they were fitted to;
- the wave and water animation is a game model, not a validated simulation;
- the sites, storms, quarries and prices are made up;
- nothing in it has been checked by a qualified engineer.

**Do not use it to design, check or estimate anything real.** For real work, go to the
sources below and to a qualified coastal engineer.

## Running it

Open this folder in [Godot 4.7](https://godotengine.org) (the standard build, GDScript only,
no add-ons) and press Play. Or from a terminal:

```sh
godot --path .
```

Headless tests (each prints `ALL PASS` or the failures):

```sh
godot --headless --path . --import          # first time only
godot --headless --path . -s tests/test_stability.gd
```

## Where the formulas come from

The game uses published formulas and coefficient values; it does not include any text,
figures or tables copied from these works. Each step on the in-game whiteboard names its source.

- CIRIA, CUR, CETMEF (2007). *The Rock Manual. The use of rock in hydraulic engineering*
  (2nd edition), C683, CIRIA, London. The main source: Hudson and Van der Meer armour
  stability, Pedersen's crown wall loads, toe and berm rules, gradings, wave run-up,
  depth-limited waves, scour.
- EurOtop (2007). *Wave overtopping of sea defences and related structures: assessment
  manual.* Mean overtopping discharge.
- Molines, J. and Medina, J.R. (2016). Explicit wave-overtopping formula for mound
  breakwaters with crown walls using CLASH neural network-derived data. *Journal of Waterway,
  Port, Coastal, and Ocean Engineering* 142(3). The Q6 formula, used as a second opinion.
- Mares-Nasarre, P., Molines, J., Gómez-Martín, M.E. and Medina, J.R. (2021). Explicit
  Neural Network-derived formula for overtopping flow on mound breakwaters in depth-limited
  breaking wave conditions. *Coastal Engineering* 164, 103810. Water layer thickness and
  speed on the crest.
- Goda, Y. (2000). *Random Seas and Design of Maritime Structures.* World Scientific.
  Breaker index on a sloping bed.
- Fenton, J.D. and McKee, W.D. (1990). On calculating the lengths of water waves.
  *Coastal Engineering* 14, 499-513. Wavelength approximation.
- Hasselmann, K. et al. (1973). The JONSWAP wave spectrum, for the storms' wave trains.

## Licence

[MIT](LICENSE). The licence covers this code only, not the works cited above.

## Made with

[Godot Engine](https://godotengine.org) (MIT licence).
