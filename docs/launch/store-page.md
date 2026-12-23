# PickFight: Steam store page

**Text approved by the owner on Dec 23, 2026 (#1317), not yet entered in Steamworks.** Facts come from `docs/FEATURES.md`, `docs/launch/owner-decisions.md`, `docs/launch/digest.md` and `project.godot`. Counts: 47 stages and 6 game modes are from FEATURES.md; 13 weapons in rotation = the pickaxe everyone starts with plus the 12 on-stage pickups (staff, sword, dagger, axe, shield, umbrella, boomstick, grappling hook, flail, boomerang, fishing rod, magnet). The spear and pogo stick stay in the code but are retired from rotation (#642, #655), so they are not counted. Recount from FEATURES.md before submitting.

| Field | Value |
| --- | --- |
| Title | PickFight |
| Developer | SQL Monkey Studios |
| Publisher | SQL Monkey Studios |
| Price | $6.99 USD, $4.99 for a 14-day launch discount (partner meeting, Nov 11, #685; was $9.99 and 20% on Oct 18) |
| Release | Thu Jul 22 2027 (full 1.0, no Early Access) |
| Platforms | Windows, macOS, Linux (aiming for Steam Deck Verified) |

## Short description

Inspired by Getting Over It and Stick Fight, PickFight is a party brawler where your weapon is your arm: swing, climb and fling yourself across dozens of stages. Play online, each on your own computer, or in one room with phones as controllers. Both are the full game, and bots cover solo play.

(294 characters; Steam's limit is 300.)

## Long description

PickFight is a physics platform fighter for up to eight players, and you can play it two ways. Online, everyone plays on their own computer with a mouse or gamepad and joins the room with a code. In one room, a computer (or a Steam Deck) runs the shared screen and everyone else scans a QR code to use the phone already in their pocket as a controller, with no app to install and no account to make.

You drag your weapon with your thumb, mouse or stick, and that weapon is your arm: swing it, plant it in a wall, haul yourself up a cliff, knock your friends into the lava.

Movement is physics, not buttons. Your weapon is a jointed arm that bites into the ground, so climbing, swinging and throwing yourself across gaps are all the same drag. It is scrappy, a bit clumsy on purpose, and funny to watch.

**A whole pack of stuff to fight over**
- 47 rotating stages built from hazards: lava, spikes, saws, moving platforms, crumbling ledges, bounce pads, wind zones, fans, falling rocks.
- 13 weapons: everyone starts with a pickaxe, and the rest drop onto the stage as pickups. Sword, axe, dagger, staff, shield, umbrella, boomstick, grappling hook, flail, boomerang, fishing rod, magnet.
- 6 game modes: Classic, King of the Hill, Sudden Death, Stock, Soccer and Capture the Flag, with Free-for-all or Red vs Blue teams.
- Round modifiers now and then: low gravity, double damage, meteor shower, slippery floors and more.

**Play your way**
- **Couch:** phones and gamepads in one room, joined by QR code.
- **Online:** every player on their own computer, joined by a room code. Invite Steam friends straight from the lobby.
- **Solo with bots:** practise or play alone against bots on Easy, Normal or Hard.

A match is Couch or Online, never mixed. If your Wi-Fi blocks phones from reaching the host, they can join over the internet relay instead.

## Feature bullets

- Up to 8 players, online on their own computers or in one room with phones joined by QR code.
- Your weapon is your arm: drag to swing, climb and fling yourself around.
- 47 stages with lava, spikes, saws, moving platforms, bounce pads and wind.
- 13 weapons, from the pickaxe everyone starts with to the grappling hook, boomerang, fishing rod and magnet.
- 6 modes: Classic, King of the Hill, Sudden Death, Stock, Soccer, Capture the Flag.
- Couch, Online by room code, or Solo against bots (Easy, Normal, Hard).
- Gamepads work too, including Steam Deck as the host.
- Hats, eye styles and colours, picked on your phone.
- 18 Steam achievements and Steam Timeline markers for every KO and round win.
- Slow-motion final KO and a "play of the round" replay.
- Comfort options: screen shake off, reduce flashes, bigger name tags, colour-blind-safe player colours.
- Interface and subtitles in nine languages.

## Suggested Steam tags (20)

Check each against Steam's current tag list before entering them. Order is rough priority.

1. Local Multiplayer
2. Party Game
3. Local Co-Op
4. Multiplayer
5. Fighting
6. Physics
7. Funny
8. Casual
9. 2D
10. 2D Platformer
11. Arena Shooter
12. Online Co-Op
13. PvP
14. Competitive
15. Controller
16. Cartoony
17. Colorful
18. Short
19. Replay Value
20. Indie

## Supported languages

Interface and subtitles only; there is no voiced audio. The announcer is a synthesised voice and is not localised.

| Language | Interface | Full audio | Subtitles |
| --- | --- | --- | --- |
| English | yes | no | yes |
| Simplified Chinese (zh-Hans) | yes | no | yes |
| Russian (ru) | yes | no | yes |
| Spanish, Latin America (es-419) | yes | no | yes |
| Portuguese, Brazil (pt-BR) | yes | no | yes |
| German (de) | yes | no | yes |
| French (fr) | yes | no | yes |
| Japanese (ja) | yes | no | yes |
| Korean (ko) | yes | no | yes |

Translations are machine-made (Claude) with volunteer proofreading credited in-game (owner decision, Oct 18). The owner's AI-disclosure choice for Steam is recorded in `owner-decisions.md` (translations only).

## Controller support

**Partial.** Gamepads can drive a seat on the host machine (right stick moves the arm; the left stick works for a lone Joy-Con), and the lobby, settings and host menus work from a gamepad. Phones are the main controller and are not Steam-recognised controllers, and the PC join screen and feedback box need a keyboard. Steam Input's default layout for the Deck still needs setting and testing (`docs/steam-deck-readiness.md`, D15). Remote Play Together is off at launch.

## System requirements

**All numbers are estimates: verify on low-end hardware before publishing.** Derived from the engine and renderer, not from measurement. `project.godot` sets `renderer/rendering_method="gl_compatibility"` on Godot 4.6 (the OpenGL Compatibility renderer, 2D art and 2D physics), so no Vulkan card is needed. The Compatibility renderer needs OpenGL 3.3 on desktop. The Steam Deck target is 30 fps at 800p (`docs/steam-deck-readiness.md`, D17, not yet measured).

Phones need a modern browser and the same Wi-Fi as the host (Couch), or any internet connection (relay fallback and Online). The host needs a network that lets devices talk to each other; guest Wi-Fi often blocks this.

A dash under Recommended means leave that field blank in Steamworks: it would only repeat the minimum.

### Windows

| | Minimum | Recommended |
| --- | --- | --- |
| OS | Windows 10 64-bit | Windows 10 or 11 64-bit |
| Processor | Dual-core, about 2.0 GHz | Quad-core, about 3.0 GHz |
| Memory | 4 GB RAM | — |
| Graphics | OpenGL 3.3 capable (Intel HD 4000 class) | Any dedicated or recent integrated GPU |
| Storage | 500 MB | — |
| Network | Wi-Fi or LAN for phones | Broadband for Online |

### macOS

| | Minimum | Recommended |
| --- | --- | --- |
| OS | macOS 10.13 or later (verify against the 4.6 export) | macOS 12 or later |
| Processor | Intel dual-core or Apple Silicon | Apple Silicon or Intel quad-core |
| Memory | 4 GB RAM | — |
| Graphics | OpenGL 3.3 capable (Intel HD 4000 class) | Apple Silicon integrated |
| Storage | 500 MB | — |

The build is a universal app; notarization is planned for Steam launch.

### Linux

| | Minimum | Recommended |
| --- | --- | --- |
| OS | 64-bit (x86_64) distribution with glibc, SteamOS 3 / Steam Deck | — |
| Processor | Dual-core, about 2.0 GHz | Quad-core, about 3.0 GHz |
| Memory | 4 GB RAM | — |
| Graphics | OpenGL 3.3 capable (Mesa or proprietary) | Any recent GPU |
| Storage | 500 MB | — |

Storage is a guess (the GodotSteam libraries alone add about 30 MB to each export); replace it with the real depot size.
