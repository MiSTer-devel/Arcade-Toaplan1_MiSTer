<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Toaplan_1_Dark.png">
  <img src="Toaplan_1_Light.png" alt="Toaplan 1" height="300">
</picture>


# 
|Title                                            |
|--------------|
| [**Rally Bike**](https://en.wikipedia.org/wiki/Rally_Bike) |
| [**Truxton - Tatsujin**](https://en.wikipedia.org/wiki/Truxton_(video_game)) |
| [**Hellfire**](https://en.wikipedia.org/wiki/Hellfire_(video_game)) |
| [**Demon's World**](https://en.wikipedia.org/wiki/Demon's_World) |
| [**Zero Wing**](https://en.wikipedia.org/wiki/Zero_Wing) |
| [**Fire Shark**](https://en.wikipedia.org/wiki/Fire_Shark) |
| [**Out Zone**](https://en.wikipedia.org/wiki/Out_Zone) |
| [**Vimana**](https://en.wikipedia.org/wiki/Vimana_(video_game)) |

**This core adds `[MD]` to the MRA names, allowing them be installed alongside the original versions**

## Development

This is an LLM-assisted consolidation of Erin Olafson's original [Toaplan 1 Arcade Cores](https://github.com/va7deo). Eight games, one core.

When approaching this project, it was very important that the measurements made by Erin and her collaborators were preserved. Those measurements serve as the foundation for this core. With that said, I also took the opportunity to improve the accuracy of the cores where any hard evidence existed. None of this new evidence was ever allowed to overwrite the original measurements done by Erin and team.

The heirarchy of design decisions was
`Original Core's measurements > Hardware photos and schematics > Original Core's decisions (where no hardware measurement existed)`

You can read an LLM-written list of the changes in [core_updates.md](https://github.com/MiSTer-devel/Arcade-Toaplan1_MiSTer/blob/main/rtl/core_updates.md).

Codex and Claude were used throughout this refactoring. If that bothers you, and you'd rather not engage with it, add this to your `downloader.ini` file under the `[mister]` category:

```ini
filter = !arcade-toaplan1
```

_If you have a board for one of the games in this core, and want to help improve it, please get in touch!_

### Save states

Standard arcade save states based on wickerwaka's [TaitoF2 core](https://github.com/MiSTer-devel/Arcade-TaitoF2_MiSTer).

### High score saving

High scores are saved automatically to `config/nvram/<MRA name>.nvm` when the OSD is opened and `Autosave Scores` is set to **ON**.

## Modules
| Module | Author | URL |
|---|---|---|
| fx68k | Jorge Cwik | https://github.com/ijor/fx68k |
| T80 | Daniel Wallner, Mike J, Sorg + more | https://github.com/mist-devel/T80 |
| opl2_fpga_MiSTer | Greg Taylor | https://github.com/gtaylormb/opl2_fpga_MiSTer |
| mem | Josh Bassett | https://github.com/MiSTer-devel/Arcade-Rygar_MiSTer/tree/master/src/mem |
| IKA32010 | Sehyeon Kim | https://github.com/ika-musume/IKA32010 |
| Save States | Martin Donlon | https://github.com/MiSTer-devel/Arcade-TaitoF2_MiSTer |
| Pause_MiSTer | Jim Gregory | https://github.com/JimmyStones/Pause_MiSTer |

## Erin Olafson's Original Cores
- [Rally Bike](https://github.com/va7deo/rallybike)
- [Demon's World](https://github.com/va7deo/demonswld)
- [Zero Wing](https://github.com/va7deo/zerowing) (Truxton, Hellfire, Zero Wing, Out Zone)
- [Vimana](https://github.com/va7deo/vimana) (Fire shark, Vimana)

## Thanks
- Big thanks to Erin Olafson for her cores (and allowing me to sully them up with my garbage)
  - Thanks as well to atrac17, Blackwine, and the folks who contributed to the original cores
- Jorge Cwik, Daniel Wallner, Greg Taylor, Josh Bassett, Raki, Martin Donlon, Jim Gregory, and sorg for the modules and frameworks that allow this core to run
- The MiSTer community for continuing to tolerate me despite every instinct telling them to run the other direction

Say "Hi" to your mother for me.
