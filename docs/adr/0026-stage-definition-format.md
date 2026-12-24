# 26. Stage definition format

- Status: Accepted
- Date: 2026-10-25

## Context

Part of #350 (stage editor and Steam Workshop). Custom stages will arrive from
strangers, so the file that describes one must be data, never code. A `.tscn`
can embed scripts, which rules it out as the exchange format
([ADR-0008](0008-stage-authoring-format.md) keeps `.tscn` for the built-in
stages only).

## Decision

A **stage definition** is a versioned JSON document, parsed and checked by
`scripts/StageDef.gd` (preloaded by path, no `class_name`) before anything is
built from it. The validator returns ok, or exactly one human-readable reason.

Fields: `schema` (integer, currently 1), `name`, `parts` (each with `type`,
`pos`, and for sized parts `size` and optional `params`), `spawns` (list of
`[x, y]`), and optional `modes` (tags from `GameModes.IDS`). Unknown fields on
a part are rejected.

**Whitelisted part catalogue.** It starts with two entries, each backed by a
scene in `scenes/parts/` (the ADR-0008 amendment): `Platform` (size, param
`one_way`) and `KillFloor` (position only). Anything else is rejected as an
unknown type. Growing the catalogue is a later decision, one part at a time.

**Limits** (constants in `StageDef.gd`): at most 64 parts; 8 to 16 spawns
(one per possible player); exactly one `KillFloor`; every position within
+/-4000 x +/-3000 px, and a sized part's whole box inside that; part sides 8 px
to 2000 x 1000 px; name up to 40 characters.

Rejection reasons: malformed JSON, wrong schema version, unknown part type,
unknown param or field, out-of-bounds or oversize geometry, too many parts, too
few (or too many) spawns, missing (or duplicate) kill floor, unknown mode tag.

## Consequences

- Nothing here is player-facing yet; building a scene from a definition and
  loading one in a lobby are separate tickets (#1046 onward).
- A new schema version means a new validator branch; old versions are rejected
  until one is written.
- The numeric limits are first guesses (the ticket named none) and are cheap to
  change in one place.

## Amendment: Online sync (#1049, 2026-11-12)

The definition is also the Online wire format. A built stage carries its
definition in JSON shape (`StageDef.to_json_data()`) as metadata, which survives
`StageBuilder.pack()` into the PackedScene the rotation holds. Custom stages take
stage ids after the built-in list. When a round moves to one, the host sends
`{"t": "stage_def", "id", "def"}` to every Online PC joiner before any snapshot
names the id, and again to a PC joiner who binds while it is in play. Phones
draw no stage and are never sent one; a built-in stage sends nothing.

The client validates the definition with the same `StageDef` limits before
keeping it, so a hostile host cannot push a bad stage, and builds it with the
host's own `StageBuilder`, so it sees exactly what the host sees. The id must
be a whole number past the built-in list, within the snapshot's u16. It keeps
the checked, normalised definition (unknown keys dropped) for the last four
ids, so a mid-round stage change can arrive while the old stage is on screen;
that bounds its memory. Only the stage in play is sent, never the whole set, so
a frame stays small: the largest definition the limits allow is about 7.5 KB,
well inside a client's 256 KB inbound buffer. The relay's 4 KB cap applies only
to client-to-host frames. The host stops sharing when the stage is cleared (back
to the lobby), so a joiner arriving then is sent nothing stale.

## Amendment: custom stages in the rotation (#1047, 2026-11-12)

The host's custom stages live in `user://stages/<key>.json` (`CustomStages.gd`).
Each file is checked by `StageDef` on every read and write. A stage's key is its
file name, the same as `HostSettings.name_of()` gives a built-in stage, so a
name that would match a built-in stage's key is refused. RoundManager's rotation
is the built-in stages, in their order with their ids unchanged (Online clients
index them), followed by each valid custom stage packed into a PackedScene whose
`resource_path` is its file. It is rebuilt at start-up, on entering the lobby
and at match start, never mid-match.

Unlike built-in stages, custom stages are off until switched on: a per-mode
whitelist (`HostSettings.custom_stages_on`) rather than the built-in
"disabled" lists. They are offered in the general modes only, never fill the
all-off fallback, and are left out of World Tour (`builtin_stages()`).

The editor and the game are separate scenes. `StageTestPlay.gd` carries the
stage under test and the editor's state across the swap; Main plays an offline
Solo Classic round on that stage alone and swaps back to the editor afterwards.

## Amendment: schema 2, typed settings and capacity (#1398)

- **Version.** Definitions are schema 2. A schema 1 file still loads and comes back
  as schema 2; schema 1 accepts only Platform and KillFloor, bool settings and no
  rotation, so an older build never reads a part it does not know.
- **One catalogue.** `StageDef.CATALOGUE` holds each part's scene, label, palette
  category, whether it is sized and rotatable, its capacity cost, and its settings.
  The validator and `StageBuilder` both read it; the builder sets each setting on
  the node by its spec's property name.
- **Setting types.** `bool`; `number` with a min and max; `choice` from a list;
  `point`; `points` (1 to 8 points). Each value is checked in `StageDef.validate()`,
  on the host and again on each Online client.
- **Rotation.** A part may carry `rotation` in degrees (-180 to 180) only when its
  catalogue entry is rotatable (BouncePad is). A part with a non-zero rotation
  is bounds-checked by its rotated extents (`StageDef.half_extents()`, with 0.01
  of float slack); an unrotated part is checked as before. The editor's move
  clamp uses the same extents, so a moved rotated part stays valid.
- **Capacity.** Each part costs its catalogue `cost` (Platform and KillFloor 1,
  BouncePad 2). The kill floor counts, and shows on the editor's meter. A stage's total may not exceed `MAX_CAPACITY` (100). A stage of
  64 plain parts always fits.
- **First new part.** BouncePad: `size`, and `launch_speed` (200 to 4000 px/s, default 2000).
- **What the editor reads (catalogue fields).** `label` and each setting's `label`
  are translation keys; `placeable` says whether the palette offers the part
  (KillFloor is not); `category` is its palette tab, one of `CATEGORIES`;
  `default_size` is the size a click places; `color` is used by the editor and the
  drawn preview; `icon` is the palette icon; `shows_direction` draws a chevron
  along the part's local up in the editor, so a half-turned pad does not look
  like an unturned one; a number setting's `step` is its
  slider's step. None of these changes what `validate()` accepts, and an off-step
  number stays as written until the slider is moved.
- **One geometry.** `StageDef.part_geometry()` gives a part's place, size and
  angle to `StageBuilder`, the editor's canvas and picking, and the previews.
- **Online protocol 5.** A released joiner reads only schema 1 and would silently
  drop a schema 2 `stage_def`, drawing no stage, so `PROTOCOL_VERSION` is 5 and
  the host refuses an older joiner when it joins.

## Amendment: turned parts (#1400)

- **Format.** `Platform` is now `rotatable` (BouncePad already was). `rotation`
  stays degrees from -180 to 180 (a value that is no finite number, such as
  `0e999`, is refused), and the schema stays 2.
- **One-way tilt limit.** A `one_way` part may be turned at most
  `MAX_ONE_WAY_TILT` (45 degrees) either way; upside down is past it.
  `validate()` refuses a steeper one, so the host and each Online client refuse
  it alike, and the editor refuses the turn or the switch with the reason.
- **What was tried.** A real fighter under a 320x16 one-way platform (floor top
  150 px below its centre) vaulted up with the stick held down, then was watched
  for 2 to 4 s after landing:

  | Turned (degrees) | Result |
  | --- | --- |
  | 0, 15, 30 (both ways) | Passes up through and stays where it lands |
  | 45 (both ways) | Passes up through; settles within a few px of where it lands |
  | 46 | Passes up through, then slides steadily downhill |
  | 50, 55, 60, 65, 70 | Passes up through, slides downhill until the pickaxe reaches the floor below and props it |
  | 75 (both ways) | Never gets on top |
  | 90 (both ways), 180 | Nothing to stand under and go up through |

  The limit is the steepest tilt at which the fighter stays put.
  `stage_one_way_tilt_limit_is_vaulted_and_stood_on_1400` holds it at both ends.
- **Walking up.** A fighter swinging its pickaxe round gets up a solid 15 or 30
  degree platform in either direction. At 30 degrees only some swing rhythms
  make it, so the scenario tries three.
- **Bot walk slope.** `BotRoutes` takes the most upward face of a fixed
  rectangle tilted no more than `MAX_WALK_SLOPE` (30 degrees) as a sloped
  surface, and links it by walking to whatever it meets; steeper faces stay
  ignored. 30 degrees is what a bot is shown to climb
  (`bot_crosses_a_stage_by_its_only_ramp_1400`). On a ramp that rises the way it
  is heading, the bot turns its pushes with the slope and does not vault. It
  does so only on a turned rectangle: level terrain, and slopes drawn as
  polygons on built-in stages, are played as before.
- **Online protocol 6.** A protocol 5 joiner refuses a turned platform and would
  draw no stage, so the host refuses it when it joins.

## Amendment: platform shapes (#1401)

- **Format.** Six new part types, the schema still 2. `Ramp`, `Triangle`,
  `Circle`, `HalfCircle` and `RoundedSlab` are sized parts: their outline comes
  from `size` (`Ramp` has a `flipped` switch so it rises either way). `Polygon`
  has no size; its `corners` setting is a list of `[x, y]` points about `pos`.
  All are solid and rotatable.
- **One outline.** `StageDef.local_outline()` / `world_outline()` give a part's
  outline. The validator, the builder, the editor canvas and its picking, and
  the drawn previews all read it, so none of them keeps a second copy.
- **Limits**, all enforced by `validate()` before any work that grows with the
  square of the corners: 3 to 32 corners a polygon; 256 corners over all the
  shapes of a stage; an area of at least 256 px²; edges of at least 4 px; no
  outline that crosses or touches itself; the outline's box within the largest
  part size; every turned corner within bounds; the outline must split into
  convex pieces.
- **Building.** One script (`ShapePart.gd`): a `StaticBody2D` with a
  `ConvexPolygonShape2D` for each convex piece and one `Polygon2D` with the
  outline, coloured, tinted and rimmed as `Platform` is.
- **Convex pieces.** A convex outline is one piece. A concave one is cut along
  lines that stand upright in the stage as the part is turned, and neighbouring
  trapezoids are joined while they stay convex. Godot's own decomposition was
  tried first: it left long thin wedges under flat tops, and a swung fighter
  sank up to 27 px into them and sometimes could not cross. With upright seams
  it goes no deeper than into a plain platform.
  `fighter_stands_and_walks_across_each_shape_1401` holds this.
- **Bots.** `BotRoutes` takes the runs of an outline's edges that face up within
  `MAX_WALK_SLOPE` as surfaces; a run rising under 4 px is level.
- **Online protocol 7.** A protocol 6 joiner refuses the new types, so the host
  refuses it when it joins.

## Amendment: weapon spawn points (#1402)

- **Format.** An optional top-level `weapon_spawns`, a list of `[x, y]` points:
  at most `MAX_WEAPON_SPAWNS` (16), each a finite pair inside the stage bounds,
  checked by `validate()` on the host and again on each Online client. A
  normalised definition always holds the list; `to_json_data()` writes it only
  when it is not empty, so a file without the key reads and writes back as
  before.
- **No new schema, no new protocol.** The schema stays 2 and the Online protocol
  stays 7. The key is outside the parts, where unknown fields are ignored: an
  older build or joiner skips it and draws the same stage, and pickups are the
  host's, carried by the snapshot, so a joiner needs the points for nothing it
  shows. A schema 1 file's `weapon_spawns` is ignored like any unknown top-level
  key.
- **Known limit.** A stage re-saved in an older build loses its weapon spawns.
- **Building.** `StageBuilder` adds `PickupSpawn0`, `PickupSpawn1`, ... markers,
  which `Stage.get_pickup_spawn_points()` already reads; with none,
  `PickupDirector`'s fallback above the centre applies. Its spot rules are
  unchanged.
- **The editor's warning** (a point inside terrain, or with no part below it
  above the kill floor's surface, 20 px above its `pos`) is advice only:
  `validate()` accepts such a point.

## Amendment: wind tunnels, fans and stage gusts (#1403)

- **Parts.** `WindZone` (sized, never turned), `Fan` and `StageGust` (unsized,
  one gust per stage). The schema stays 2. Settings are data with limits in
  `CATALOGUE`; `direction` is in degrees and built as a vector, `warning_sec`
  becomes a tunnel's `tell_sec`. A point setting may carry `min` and `max`
  (a fan's `travel`, whose far end must also be inside the stage bounds).
  A stage gust is built over `GUST_SIZE` (2400 x 1350, a custom stage's view
  x1.5) about the origin, wherever its marker is.
- **The stage gust blows level.** Its `direction` is 0 (right, the default), 180
  or -180; `validate()` refuses any other, and the editor's controls only give
  left or right. Nobody can leave it, and side wind with any lift takes away the
  grip that lets a fighter walk against it.
- **Cost limits.** At most 8 tunnels and fans together, and 4,000,000 px² of
  tunnel and fan column area (the streaks drawn grow with area). The one stage
  gust has a fixed size and is not counted. `wind_fault()` checks them all, for
  `validate()` and for each editor edit.
- **Strength and limits.** A part's `strength` is 400 to 3000, step 100,
  whatever its direction. What custom wind really pushes with is limited by
  direction (`WindLimits.gd`), scaling the whole vector so the arrow's direction
  is kept: sideways and downward at most S, upward at most 3000. S is 700 for
  steady wind (a steady tunnel, every fan) and 1800 for gusting wind (a tunnel
  with steady off, the stage gust). A sweeping fan is limited tick by tick. The
  editor's settings card says when a part is held below its strength.
- **Gust timing.** Calm 2 to 20 s, warning 1 to 5 s, gust 0.5 to 2 s, for the
  tunnel and the stage gust, so a gusting part pushes at most 40% of the time.
- **Overlap cap.** `StageBuilder` marks custom wind `capped`. Per body per tick,
  before the umbrella multiplier: the steady pushes (each already limited) are
  summed and held to x in [-700, 700] and y <= 700; the gusting pushes are added
  and the total held to x in [-1800, 1800] and y in [-3000, 1800], and its
  length to 3000. Built-in
  stages and the Gale modifier's gust have no limit and take the unchanged path,
  so a Gale round adds to a custom stage as it does to a built-in one.
- **Geometry.** `wind_areas()` gives each part's pushed areas and `wind_swept()`
  all a moving fan passes over, which the editor draws: a travelling fan's is the
  convex hull of both ends (exact without a sweep, generous with one). The
  swept shapes are cached, so redrawing during a drag does not join them again.
- **Defaults.** Tunnel: up, 2500, steady. Fan: sideways, 1800. Stage gust:
  sideways, 1500. A part's push acts on the fighter's body while the weapon's
  mass rides along, so a pickaxe fighter feels about 0.68 of it: standing in a
  default-sized updraft, 1900 does not lift it at all, 2100 lifts it about
  125 px, 2200 about 195 px and 2500 carries it out of the top, which is why the
  tunnel is placed at 2500. A heavier weapon needs more; only the pickaxe was
  measured.
- **Measured.** A fighter with the pickaxe on a flat floor, swinging round in
  the rhythms of the #1400 walk test (0.6, 0.7 and 0.9 s a turn), the best
  counting. Side wind: px upwind of the start where the fighter **ends** (not the
  furthest it got), pass at 200 or more. Steady: after 6 s. Gusting: after 10 s
  at the worst timing (calm 2, warning 1, gust 2), from a standing start as a
  warning begins. Updraft: from standing in a 192 x 384 tunnel, out sideways and
  back on the floor within 8 s. Negative is blown back. The probe zones are
  unlimited, to see past the limits.

  Steady probe and updraft:

  | strength (px/s²) | side: px upwind after 6 s | updraft: s to get out | umbrella: side px | umbrella: updraft s |
  | --- | --- | --- | --- | --- |
  | 400 | 867 | 1.22 | -430 | never |
  | 500 | 830 | 1.27 | -773 | 2.57 |
  | 600 | 399 | 1.27 | -1154 | never |
  | **700** | **478** | 1.28 | -1339 | never |
  | 800 | 46 (fail) | 1.28 | -1879 | 1.90 |
  | 900 | 48 (fail) | 2.87 | -2111 | 1.48 |
  | 1000 | -86 (fail) | 2.97 | -3212 | 1.52 |
  | 1500 | -1383 (fail) | 2.82 | -3828 | 1.48 |
  | 1800 | -1968 (fail) | 1.48 | -3722 | never |
  | 2000 | -2885 (fail) | 1.53 | -3896 | never |
  | 2500 | -3464 (fail) | 2.03 | -3934 | never |
  | 3000 | -3496 (fail) | 2.28 | -4466 | never |

  Gust probe:

  | strength (px/s²) | px upwind after 10 s | umbrella |
  | --- | --- | --- |
  | 400 | 1872 | 1202 |
  | 500 | 2383 | 1183 |
  | 600 | 1924 | 503 |
  | 700 | 1738 | 73 |
  | 800 | 1624 | -51 |
  | 900 | 1563 | -602 |
  | 1000 | 1218 | -669 |
  | 1100 | 1199 | -698 |
  | 1200 | 1068 | -1255 |
  | 1300 | 841 | -1773 |
  | 1400 | 547 | -1997 |
  | 1500 | 516 | -2293 |
  | 1600 | 448 | -2411 |
  | 1700 | 480 | -3790 |
  | **1800** | **367** | -3287 |
  | 1900 | 32 (fail) | -3835 |
  | 2000 | -629 (fail) | -3751 |
  | 2500 | -1388 (fail) | -3667 |
  | 3000 | -2063 (fail) | -4203 |

  S = 700 is the last steady step that passes, and 1800, the strongest built-in
  zone, passes the gust probe; `wind_strength_limit_1403` holds both (700 passes,
  800 fails, 1800 gusting passes, a 3000 updraft passes). An open umbrella's
  multiplier applies after the limits, and its holder is carried off. The probe
  is a blind swing, so a skilled player does better than it does.
- **Tilted wind.** The walk-against-it limit holds for level wind only. Tunnels
  and fans may be tilted, and a fighter does not walk upwind along the ground in
  tilted wind: it carries them out of its area, as an updraft does. That is why
  the stage gust, which covers everything, is level only. Measured in a 192 x 384
  tunnel at 3000: aimed -30, -45 or -60, a fighter who does not move keeps their
  footing and stays; one who swings is lifted off and is out within 3 s (mostly
  downwind; at -45 the 0.9 s rhythm hopped out of the upwind side). Aimed -75, or
  a side tunnel over an up tunnel, a standing fighter is out within 1 s.
  `wind_strength_limit_1403` holds the -45 and overlapping cases.
- **Online protocol 8.** A protocol 7 joiner refuses the new types, so the host
  refuses it when it joins. The parts move and gust on the joiner from the
  host's state (`NET_VARS`, #976).

## Amendment: moving and rotating platforms (#1404)

`MovingPlatform` and `RotatingPlatform` are schema 2 parts (no schema bump; a
schema 1 file still loads).

- **A path is data on the part.** `params.points` holds 1 to 8 offsets from
  `pos`, which is the path's first point. `speed` is in px/s (a speed, not a
  travel time, so moving a point does not change how fast the platform goes).
  `motion` is `back_and_forth` or `loop`; `start` is how far along the platform
  begins, in percent of one way out or of one lap. An offset is measured from
  `pos`, so it may be up to twice the stage bounds (a path right across the
  stage); the point it names must still lie inside them.
- **Bounds cover everything the part covers.** The platform's box at every path
  point, or for a rotating platform the circle it turns through (also for a
  see-saw, which is more than it needs), must lie inside the stage bounds. A
  moving platform's box is checked with the same float slack as a turned part's:
  its `pos` is worked back from where it starts, which can round a float step out.
- **At least 64 by 24 px**, both parts.
- **Drawn where it starts.** The editor, the preview and `world_outline()` put a
  moving platform at its start position, not at `pos`.
- **Online protocol 9.** A protocol 8 joiner refuses the new types. Both parts
  follow the host's state (`NET_VARS`, #976).

## Amendment: surface patches (#1405)

`IcePatch`, `MudPatch`, `SpeedStrip` and `Conveyor` are schema 2 parts (no schema
bump; a schema 1 file still loads).

- **The file does not say what a patch lies on.** A patch is an ordinary part with
  its own `pos`, `size` and `rotation`. The editor works out which platform it is
  stuck to from where they are: its underside on one of the platform's tops, at
  the same angle, within half a pixel (`PatchSnap.gd`). So a hand-written file
  behaves like a drawn one, there is no reference to go stale, and the round and
  the Online joiner need to know nothing about it.
- **Laid on still ground only**: platforms and shapes, tops up to 60 degrees. Not
  on movers, since the patch would stay behind when the platform moves.
- **A belt's direction is a setting, not a signed speed.** `direction` is `right`
  or `left` along the strip, `speed` is 40 to 240. `Conveyor.reversed` turns the
  speed round once as the belt starts; everything after reads the one signed
  `belt_speed` as before.
- **The top speed is one a fighter can walk against.** The blind walking swing used
  for the wind limit gains ground against level belts at 140, 180 and 240 in 4 s,
  and loses it at 300. Built-in belts run at 140 and 150.
- **At least 32 by 8 px**, all four; ice, mud and strip have no settings.
- **Online protocol 10.** A protocol 9 joiner refuses the new types.

## Amendment: hazards and breakable floors (#1406)

`Spikes`, `Saw`, `FallingRock`, `BreakableWall`, `CollapsingFloor` and
`CrumblingLedge` are schema 2 parts (no schema bump; a schema 1 file still
loads). Each is the built-in stages' own scene and script.

- **Only place, size, angle and timing are settings.** Damage, knockback, hit
  cooldown and shove speed are not params, so a file naming one is refused as an
  unknown param. A wall's `toughness` is its HP, what it takes to break it.
- **Limits.** Rocks come at least 3 s apart after at least 1 s of warning; a saw
  takes at least 1 s each way; a floor or ledge warns for at least 0.5 s; a timed
  floor holds for at least 5 s.
- **Stacked hazards.** Each hazard has its own per-player cooldown, so several on
  one spot would all land at once. A custom stage's hazards are `capped` (as its
  wind is): they also share one grace per player, `DamageHazard.take_turn()`.
  Built-in stages do not set it.
- **A saw's whole travel stays in bounds**, like a mover's reach.
- **Where a rock lands is not in the file.** The game finds it at each warning;
  `StageDef.rock_landing()` finds the same place for the editor.
- **A hazard on a spawn warns, and does not block a save.**
- **Online protocol 11.** A protocol 10 joiner refuses the new types. They follow
  the host's state (`NET_VARS`, #976).

## Amendment: teleporter pairs (#1407)

`TeleporterPair` is a schema 2 part (no schema bump; a schema 1 file still
loads).

- **One part holds both ends.** `pos` is one end; the `exit` setting is the other,
  an offset from `pos` (so up to twice a bound). A file cannot hold half a pair.
  `StageBuilder` makes two `Teleporter.tscn` nodes, `PartN` and `PartNB`, each
  the other's `twin`.
- **Number and colour are not in the file.** Both come from the pair's order among
  the file's pairs.
- **Limits** (`StageDef.pair_fault()`): at most 4 pairs; every two ends at least
  160 px apart, a pair's own too, so a fighter is never in two rings or sent
  straight on; no end where a fighter (24 px round) would overlap solid ground as
  the round starts; every ring inside the stage bounds.
- **Online protocol 12.** A protocol 11 joiner refuses the new type.

## Amendment: fan sweep direction (#1408)

- **Format.** `Fan` gains the bool `sweep_reverse` (default false): a sweeping fan
  swings the other way, which mirroring needs. The schema stays 2.
- **Written only when true.** `to_json_data()` leaves the key out when it is
  false, so a fan stage that was not mirrored stays readable by older builds.
- **Online protocol 13.** A protocol 12 joiner refuses a definition with a
  setting it does not know, so the host refuses it when it joins.

## Amendment: size, background and modes (#1409)

Optional top-level keys; the schema stays 2 and a schema 1 file's are ignored.

- **`size`** is `"large"` or absent (the normal view). Large shows 2240x1260, as
  most built-in large stages do, so the rotation's large-stage player minimum
  applies to it through `Stage.view_size`.
- **`background`** is an object with any of `layers` (a subset of
  `StageBackground.KINDS`, no repeats, kept far to near; `[]` is a bare sky),
  `sky` (a `Palette.SKIES` id) and `seed` (a whole number from 1 to 999999).
  A preset replaces the rotation mood, platform colour and rim included, so a
  dark sky never hides the dark platforms; players keep the place's ink, and the
  Night modifier still wins. Any chosen background drops the flat dressing
  (#257), so a stage shows just what was picked.
- **Presets, not colours**, so fighters and platforms stay easy to see.
- **`modes`** (already in the format) is now set by the editor.
- **Written only off their defaults**, so a file without them reads, writes,
  looks and plays as before.
- **Online protocol 14.** A protocol 13 joiner drops unknown top-level keys and
  would show another size and backdrop, so the host refuses it.

## Amendment: mode objects (#1410)

Custom stages can carry what Soccer, Capture the Flag and King of the Hill are
played on. Protocol 15.

- Parts `Goal` and `Base` (sized, at least 96x96, no rotation), and points
  `Flag`, `BallSpawn` and `HillSpot`. `Goal`, `Base` and `Flag` name a `team`,
  `red` or `blue`. They cost nothing and count towards the part limit. They are
  never ground.
- A stage holds at most one goal, base and flag per team, one ball spawn and
  eight hill spots, checked by `StageDef.validate()` on the host and on every
  Online client. The hill starts on the first hill spot in the list.
- `hill_moves` (optional, written only when true) moves the King of the Hill
  hill between the spots. Schema stays 2; schema 1 ignores it.
- What each mode needs is `StageDef.mode_missing()`: King of the Hill a hill
  spot (two if it moves); Soccer both goals and a ball spawn outside them, Red's
  goal left of the ball and Blue's right, a player spawn on each side; Capture
  the Flag both flags and bases, Red's left of Blue's, a spawn on each side of
  the flags' midpoint and each flag out of reach of the enemy base. Every object
  the mode needs is inside the stage's view.
- A stage with a tag it cannot yet play is still valid and keeps the tag. An
  incomplete Soccer or Capture the Flag tag gives it no rotation weight and
  lists it nowhere; King of the Hill lists every custom stage, as before.
- A custom stage ticked for Soccer or Capture the Flag that has everything is
  offered in that mode's stage list, off until the host switches it on. Before
  this, those two modes offered only their built-in stages.
- A round shows only the objects of the mode being played. The host builds the
  round's stage from `StageDef.for_mode()` and sends that same definition to
  Online joiners, so part ids (node paths) match. Mode objects are built under
  the names `Stage.gd` reads (`Goal0`, `Base1`, `Flag0`, `BallSpawn`,
  `HillSpot0`..), so no mode reads a custom stage differently.
