![Deathrun banner](https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/banner.png)

This is a game to demonstrate the capabilities of the [**GameSpice collection**](https://gamespice.net) built on-top of [Godot 4](https://godotengine.org/) and [**GameSpice**](https://gamespice.net). In this 3D game, most players are **runners** racing down a long course full of traps, while one or more **activators** stand beside it with a button for every trap and try to kill them. Whoever makes it to the end gets a weapon and fights the activators. This is inspired by the classic deathrun minigame maps!

**This project and the assets under it are COMPLETELY OPEN SOURCE**. You are free to use, modify, and distribute them under the terms of the MIT license. The only thing not open source is the back-end web infrastructure. So if you opt into using your own authentication backend instead of integrating with GameSpice, you will need to build and integrate your own back-end infrastructure.

Deathrun belongs to [Zee's Games](https://zeesgames.com), a set of open source multiplayer games that share the GameSpice platform and run on live servers. It was built with Claude Code, and the whole project is MIT. Bug reports go on the issue tracker and are welcome.

## Screenshots

<table>
<tr>
<td align="center"><img src="https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/screenshots/runner-course.png" width="400" alt="A runner's view down The Temple, blades and pits ahead"><br><sub>A runner's view down The Temple, blades and pits ahead</sub></td>
<td align="center"><img src="https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/screenshots/trap-in-action.png" width="400" alt="Ice Works: the jaws close on a runner"><br><sub>Ice Works: the jaws close on a runner</sub></td>
</tr>
<tr>
<td align="center"><img src="https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/screenshots/activator-view.png" width="400" alt="The activator on the walkway, with the list of traps still to spring"><br><sub>The activator on the walkway, with the list of traps still to spring</sub></td>
<td align="center"><img src="https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/screenshots/course-overview.png" width="400" alt="Ice Works from above: one long corridor of traps and the end arena"><br><sub>Ice Works from above: one long corridor of traps and the end arena</sub></td>
</tr>
<tr>
<td align="center"><img src="https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/screenshots/round-start.png" width="400" alt="Round start: the runners wait behind the gate as the countdown ends"><br><sub>Round start: the runners wait behind the gate as the countdown ends</sub></td>
<td align="center"><img src="https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/screenshots/scoreboard.png" width="400" alt="The Tab scoreboard: runners against activators"><br><sub>The Tab scoreboard: runners against activators</sub></td>
</tr>
<tr>
<td align="center"><img src="https://raw.githubusercontent.com/zees-games/game-deathrun/main/docs/screenshots/temple-overview.png" width="400" alt="The Temple from above, with its blades and the walkway beside the course"><br><sub>The Temple from above, with its blades and the walkway beside the course</sub></td>
</tr>
</table>

## How it plays
Everybody starts at once: the runners behind the start gate, the activators at the start of a walkway that runs beside the course. When the gate drops:

- **Runners** run. A trap does nothing until somebody presses its button, so the danger is the activator: watch them, bait a trap, wait for it to be used up, then go. If a trap gets you, you watch the rest of the round.
- **Activators** walk along their walkway and press **E** at a button while somebody is in that trap: trapdoors, closing spike walls, a crusher, a rolling log, sinking ice, saws and fire. Most traps work once a round. The list on the right of the screen shows which are left.
- **The end.** The first runner across the finish gets a weapon in the end arena, and the activators are called down to fight them (armed, and a little tougher, since it's one against several). Anybody who makes it after them arrives armed too.

The runners win if every activator is killed or leaves. The activators win if every runner is caught, or if the clock runs out. A new set of activators is drawn each round, from people who weren't one last round. By default there is one activator for every 8 players, and never more than 6 (both are settings, see below). Some stretches of the courses are bunny-hop jumps.

Partway through each course, players vote for the next one (`!vote 2`, `!rtv`, `!nominate dr_foundry`).

The game has a short practice course built in. Many more courses (Ice Works, The Foundry, The Temple and others) come in the separate [mg-deathrun-maps](https://github.com/zees-games/mg-deathrun-maps) pack, which lists them all. A server holds 24 players by default (`max_players` in `game.yml`).

## Controls

| Key | Action |
| --- | --- |
| **WASD** / mouse | Run and look |
| **Space** | Jump |
| **Shift** | Walk (for a narrow ledge) |
| **Ctrl** | Crouch |
| **F** | Flashlight, runners and activators alike while still in the round (on at the start of a dark course: horror, cave and night ones). A lit beam is seen by everyone who can see you |
| **E** | Press the button in front of you (activators) |
| **Mouse 1** | Fire, at the end |
| **Mouse 2** / **R** / **1**-**5** | Alt-fire / reload / weapon slots |
| **F5** | First or third person |
| **G** | Free camera while out (move keys fly, Sprint fast, Walk slow); `mp_freeroam 0` or `mp_forcecamera 1` refuses it |
| **H** | Help: the rules and every key as you have it bound |
| **Esc** | Menu: settings (every key above can be rebound), help, and leave |

## Getting started
You need [Godot 4.7](https://godotengine.org/download). The game is built from many GameSpice addons, each in its own repository, so the easiest way to get everything is [gs-bootstrap](https://github.com/gamespice-platform/bootstrap). It clones every project and links the addons into each one:

```bash
git clone https://github.com/gamespice-platform/bootstrap.git
cd gs-bootstrap
./bootstrap.sh
cd projects/mg-deathrun
./game.sh
```

On Windows, run `bootstrap.ps1` instead and open the project in Godot.

The courses come from the mg-deathrun-maps checkout, which bootstrap links into `courses/` for you. On a deployed server they come from the server instead: the game ships only its built-in practice course, and the server owner picks the courses pack (`gamemann/mg-deathrun-maps`, or their own) in gs-server-deploy's `cfg/content.yml`.

`game.sh` does everything else:

| Command | What it does |
| --- | --- |
| `./game.sh` | Play offline against bots (one of them works the traps when you run, and they run when you are the activator) |
| `./game.sh online` | Start a local server and the browser client, and print the link to open |
| `./game.sh online down` | Stop them |
| `./game.sh server` | Start a local dedicated server only |
| `./game.sh test` | Check every script and run every test suite |
| `./game.sh shot` | Save a screenshot to `screenshots/`. `./game.sh shot --help` lists the views |
| `./game.sh help` | All of the options |

`online` and `server` use [gs-server-deploy](https://github.com/gamespice-platform/server-deploy), which bootstrap clones next to this one. Run its `./setup.sh` once first.

## Running a server
Settings are cvars. Set them in the server's config, on the command line, or live from the console. Most of them take effect from the next round.

```
dr_round_seconds 300           // the longest a round runs (a course may ask for less)
dr_countdown_seconds 5         // seconds behind the start gate (default 5, any value of 0 or more)
dr_players_per_activator 8     // one activator for every this many players (default 8, any value of 2 or more)
dr_max_activators 6            // most activators a round has (default 6, any value; 0 = no limit)
dr_activator_repeat 0          // 1 = last round's activator may be drawn again
dr_timeout_winner 2            // who wins when the clock runs out: 0 draw, 1 runners, 2 activators
dr_activator_health 1.5        // how much tougher activators are at the end
dr_autobhop 0                  // 1 = hold jump to keep hopping
dr_bot_trap_delay 0.25         // how late bot activators press, in seconds (at bot_difficulty medium; scaled by bot_reaction)
mp_teammate_passthrough 1      // shots and team-mates: 0 a team-mate is hit and blocks, 1 through one at the muzzle, 2 through every team-mate
bot_quota 3                    // players a round is kept at with bots; each person who joins replaces one
bot_quota_mode fill            // fill (as above), fixed (that many bots), per_player (that many per person) or off
dr_bots 1                      // 0 = no bots
bot_difficulty medium          // easy, medium, hard or nightmare: how bots aim, react and fire at the end (every bot_* setting is a cvar too)
dr_vote_after 20               // seconds into a course before the vote for the next one opens
```

The bot cvars are the family's shared ones (gs-server's `GSBotQuota`, gs-bot's `bot_difficulty` and `bot_*`; solo they are console variables, or `-- --bot_difficulty hard` at launch). `dr_min_players` still works and sets `bot_quota`, and `dr_bot_spread` sets `bot_aim_error`; both are deprecated.

Dead runners fall as ragdolls ([gs-player-char](https://github.com/gamespice-platform/player-char)); the server picks how each one goes down and everybody sees the same fall. `sv_ragdoll 0` makes it a quick fall with no physics, `sv_ragdoll_style` picks ragdoll, stiff, topple or hide, `sv_ragdoll_time` and `sv_ragdoll_max` say how long and how many, and `sv_ragdoll_reactions` weights the falls (`limp`, `face_plant`, `crumple`, `headshot_launch`, `power_launch`; 0 turns one off).

`mp_teammate_passthrough` is the family's shared one from gs-combat, live from the next shot. At 2 a team-mate in the line never stops a shot; splash still reaches them.

`--dr-course-ids=<ids>` limits a server to some courses. The vote's settings go in `user://cfg/deathrun_vote.json` (`{"enabled": false}` turns it off); gs-vote's README lists them.

Console commands:

| Command | |
| --- | --- |
| `dr_status` | What the server is doing |
| `dr_courses` | The courses the server has, and any it refused (with the reason) |
| `dr_traps` | This course's traps, and which are used up |
| `dr_reload` | Read the course folder again, for the next round |
| `dr_net` | What the network code is doing |

### Admin commands
These come from [gs-moderation](https://github.com/gamespice-platform/moderation): `noclip`, `freeze`, `speed`, `gravity`, `god`, `buddha`, `hp`, `slay`, `slap`, `rename`, the teleports, `blind` and `beacon`. `respawn` puts somebody back at the start of their side. `give` and `strip` are turned off, because the weapons are what the end hands out.

## Writing a course
A course is a JSON file: a start, a corridor of pieces and traps, a walkway with a button for every trap, a finish and an end arena. The courses are in [mg-deathrun-maps](https://github.com/zees-games/mg-deathrun-maps), whose `tools/build_courses.py` writes them section by section (so the corridor and the walkway always line up). That is also the easiest way to write a new one. [`courses/README.md`](https://github.com/zees-games/mg-deathrun-maps/blob/main/courses/README.md) in that repository describes the format. The server sends the course to each player when the round starts, so players don't need the course files.

## Testing

```bash
./game.sh test                      # every script parses, then every suite runs
./game.sh test headless_courses     # one suite
```

| Suite | What it covers |
| --- | --- |
| `headless_run` | The game itself: sides, traps, deaths, the end fight |
| `headless_courses` | Every course: a bot runs it, every trap is sprung on somebody, every button is reached |
| `headless_net` | A server and a client in one process, over the network code |
| `dedicated` | A real server: boots, loads the game, runs its commands |

[`CLAUDE.md`](CLAUDE.md) has the design decisions and the reasoning behind them.

[`docs/not-yet.md`](docs/not-yet.md) lists what the game does not do yet.

## Built on

The game vendors these GameSpice addons, each in its own repository: [gs-core](https://github.com/gamespice-platform/core), [gs-input](https://github.com/gamespice-platform/input), [gs-profile](https://github.com/gamespice-platform/profile), [gs-profiler](https://github.com/gamespice-platform/profiler), [gs-lighting](https://github.com/gamespice-platform/lighting), [gs-entity](https://github.com/gamespice-platform/entity), [gs-physics](https://github.com/gamespice-platform/physics), [gs-player](https://github.com/gamespice-platform/player), [gs-player-controller](https://github.com/gamespice-platform/player-controller), [gs-combat](https://github.com/gamespice-platform/combat), [gs-match](https://github.com/gamespice-platform/match), [gs-weapon](https://github.com/gamespice-platform/weapon), [gs-ui](https://github.com/gamespice-platform/ui), [gs-settings](https://github.com/gamespice-platform/settings), [gs-menu](https://github.com/gamespice-platform/menu), [gs-console](https://github.com/gamespice-platform/console), [gs-fx](https://github.com/gamespice-platform/fx), [gs-net](https://github.com/gamespice-platform/net), [gs-sim](https://github.com/gamespice-platform/sim), [gs-server](https://github.com/gamespice-platform/server), [gs-game](https://github.com/gamespice-platform/game), [gs-workbench](https://github.com/gamespice-platform/workbench), [gs-chat](https://github.com/gamespice-platform/chat), [gs-voice](https://github.com/gamespice-platform/voice), [gs-moderation](https://github.com/gamespice-platform/moderation), [gs-spectate](https://github.com/gamespice-platform/spectate), [gs-audio](https://github.com/gamespice-platform/audio), [gs-stats](https://github.com/gamespice-platform/stats), [gs-achievements](https://github.com/gamespice-platform/achievements), [gs-cloud](https://github.com/gamespice-platform/cloud), [gs-auth](https://github.com/gamespice-platform/auth), [gs-user](https://github.com/gamespice-platform/user), [gs-user-avatar](https://github.com/gamespice-platform/user-avatar), [gs-platform](https://github.com/gamespice-platform/platform), [gs-map](https://github.com/gamespice-platform/map), [gs-vote](https://github.com/gamespice-platform/vote), [gs-replay](https://github.com/gamespice-platform/replay), [gs-bot](https://github.com/gamespice-platform/bot), [gs-spawn](https://github.com/gamespice-platform/spawn), [gs-player-char](https://github.com/gamespice-platform/player-char), [gs-animation](https://github.com/gamespice-platform/animation), [gs-save](https://github.com/gamespice-platform/save), [gs-camera](https://github.com/gamespice-platform/camera), [gs-props](https://github.com/gamespice-platform/props), [gs-team](https://github.com/gamespice-platform/team), [gs-flashlight](https://github.com/gamespice-platform/flashlight), [gs-mobile](https://github.com/gamespice-platform/mobile), [gs-bot-record](https://github.com/gamespice-platform/bot-record), [gs-sql](https://github.com/gamespice-platform/sql), [gs-player-class](https://github.com/gamespice-platform/player-class), [gs-server-query](https://github.com/gamespice-platform/server-query), [gs-npc](https://github.com/gamespice-platform/npc); and the shared packs [zee-gs-weapons](https://github.com/zees-games/zee-gs-weapons). The addon list is the manifest that [gs-bootstrap](https://github.com/gamespice-platform/bootstrap) reads to link them in.

## More from Zee's Games

These games all run on the same GameSpice addons, so they are the best place to see what the platform can do.

| Game | What it is | Source |
| --- | --- | --- |
| [Fatal Contact](https://zeesgames.com/fatal-contact) | Fast first-person deathmatch with GunGame and classic Surf Deathmatch maps. | [game-fatal-contact](https://github.com/zees-games/game-fatal-contact) |
| [Airdrift](https://zeesgames.com/airdrift) | Bunny hop and surf timer runs with Source-style movement and leaderboards. | [game-airdrift](https://github.com/zees-games/game-airdrift) |
| [Playlot](https://zeesgames.com/playlot) | A physics sandbox: spawn props, NPCs and weapons and build whatever you like. | [game-playlot](https://github.com/zees-games/game-playlot) |
| [Hungario](https://zeesgames.com/hungario) | Steer a hungry monster, eat to grow and outlast everyone else. | [game-hungario](https://github.com/zees-games/game-hungario) |
| [Buses From Hell](https://zeesgames.com/buses-from-hell) | Survive one or more crazy bus drivers trying to run you over. | [mg-buses-from-hell](https://github.com/zees-games/mg-buses-from-hell) |
| [Smash Copter](https://zeesgames.com/smash-copter) | Stay on wobbly platforms while a cannon rains props down on you. | [mg-smash-copter](https://github.com/zees-games/mg-smash-copter) |
| [Zombie Zone](https://zeesgames.com/zombie-zone) | Co-op zombie survival: escape through the city or survive waves. | [game-zombie-zone](https://github.com/zees-games/game-zombie-zone) |
| [Hide n Seek](https://zeesgames.com/hide-n-seek) | Hide as yourself; every hider caught joins the hunt. | [game-hide-n-seek](https://github.com/zees-games/game-hide-n-seek) |
| [Prop Hunt](https://zeesgames.com/prop-hunt) | Disguise as furniture and keep still while blindfolded hunters search. | [game-prop-hunt](https://github.com/zees-games/game-prop-hunt) |
| [Murder Mystery](https://zeesgames.com/murder-mystery) | Everybody looks the same. One of them has a knife. | [game-murder-mystery](https://github.com/zees-games/game-murder-mystery) |
| [Wipeout](https://zeesgames.com/wipeout) | Obstacle courses over water: sweeper arms, big balls and a fight at the finish. | [mg-wipeout](https://github.com/zees-games/mg-wipeout) |
| [Dangerous Delivery](https://zeesgames.com/dangerous-delivery) | Haul loads up mountain roads with no guard rails. Riskier runs pay more. | [mg-dangerous-delivery](https://github.com/zees-games/mg-dangerous-delivery) |
| [Look At Me](https://zeesgames.com/look-at-me) | Two dark houses, fifty levels, and witches walking every room. | [mg-look-at-me](https://github.com/zees-games/mg-look-at-me) |

Every game, its maps and its servers: [zeesgames.com](https://zeesgames.com).

## Credits

| Asset | Author / source | License | Where |
| --- | --- | --- | --- |
| Godot Engine logo (boot splash) | Andrea Calabró, [godotengine.org](https://godotengine.org/press/) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `branding/splash.png` |
| Surfaces | Kenney, Prototype Textures, tinted per course | CC0 | each kit's licence |
| Players | Quaternius, [Zombie Apocalypse Kit](https://quaternius.com/packs/zombieapocalypsekit.html), skinned from Kenney's blocky characters | CC0 1.0 | gs-player-char |
| Weapons | [zee-gs-weapons](https://github.com/zees-games/zee-gs-weapons) | see that repo | that repo |
| Footsteps | Kenney, Impact Sounds | CC0 | `addons/gs_audio/stock/CREDITS.md` |
| Ambience beds | Generated by gs-audio | CC0 | `addons/gs_audio/stock/CREDITS.md` |
| Spikes, blades, fire, pools | Drawn in code | none | in code |
| Toys (balls, barrels, a tyre) | [gs-props](https://github.com/gamespice-platform/props), drawn in code; sounds by Kenney | CC0 | `addons/gs_props/toys/sounds/CREDITS.md` |

If you made one of these assets and want it removed, open an issue.

## Documentation

- [`docs/bots.md`](docs/bots.md): stand-in runners (landings, settling, take-off, the air brake) and activators.
- [`docs/comment-notes.md`](docs/comment-notes.md): Longer reasoning that used to sit above the code, kept here so the source carries only the short why.
- [`docs/design.md`](docs/design.md): the round: drawing sides and choosing one, how a round is decided, the end, credit, points and the Tab board, unseen activators, the course vote,...
- [`docs/history.md`](docs/history.md): bugs worth recognising again.
- [`docs/not-yet.md`](docs/not-yet.md): what the game does not do yet: the Workshop's limits.
- [`docs/soak.md`](docs/soak.md): the bot soak: ./game.sh soak, what it judges, the linked gs_spawn it needs, results per course.
- [`docs/testing.md`](docs/testing.md): the five suites, their rules, renders and the audio probe, the delivered-pack check.
- [`docs/traps.md`](docs/traps.md): a trap as a function of the tick and its press, killers measured and carriers solid, static bodies, parts on a timeline, the tell, the course as...

## License
MIT. See [LICENSE](LICENSE). The Kenney art is CC0, which is public domain.

## Choosing which courses are played
The file `cfg/game/mg-deathrun/gs_map/maps.yml` says which installed courses are drawn, voted on and nominated. A server operator can replace it with `cfg/server/addons/gs_map/maps.yml` in the `--config` directory. Start that file with `merge: true` to add to the shipped list, and use `remove: [ids]` to drop courses.

| Setting or command | What it does |
| --- | --- |
| `map_rotation_file` in `config_courses/game.yml` | Names a different rotation file |
| `dr_rotation <name>` | Switches to a named rotation (the shipped file has `main`, every course, and `short`, which plays in written order); with no name it lists them |
| `dr_maps_reload` | Reads the file again |
| `shuffle_courses` in `config_courses/game.yml` | Random or in-order choice when no rotation file names rotations (default on) |

A course left out of the rotation stays installed: the map menu and an admin can still load it, marked "not in rotation". The file can also rename the vote commands. The format is gs-map's `GSMapRotationFile`.
