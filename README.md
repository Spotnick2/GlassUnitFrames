# Glass Unit Frames

Liquid-glass unit frames for **World of Warcraft: Forever**: your player, pet, target, target of
target (and its target), focus and focus target, in the glass look shared by the Glass addons.
It is a streamlined take on Shadowed Unit Frames: the parts that earn their place, and no party
or raid frames (that's Glass Raid Frames).

![Every frame in glass, in preview mode: the player with its pet below and a combat timer over the portrait, the target with its target and its target's target above it, the focus and focus target higher up, and two detached cast bars](https://raw.githubusercontent.com/Spotnick2/GlassUnitFrames/main/docs/screenshots/frames.png)

## Install

Install **Glass Unit Frames** from CurseForge or Wago (with their apps), or download the
zip from [GitHub Releases](https://github.com/Spotnick2/GlassUnitFrames/releases) and unzip it into
the `Interface\AddOns` folder inside your Forever game folder. Then `/reload`, or start the game.
Your Blizzard player, pet, target and focus frames are replaced at once; there is nothing to set
up. `/guf options` (or Esc > Options > AddOns > Glass Unit Frames) has every setting. (`/guf` was
`/glass` before; the old name still works.)

## What it does

**Seven frames in glass.** Player, pet, target, target of target, target of target of target,
focus and focus target. Each is a rounded glass body with the unit's name and health. The player,
target, pet and focus add a power bar; the player, target and pet a 3D portrait (or 2D, or none,
per frame); the target its level and classification. The target's target's target is just a name
over its health. Clicks work as on Blizzard's frames
(left to target, right for the menu), and hovering shows the unit's tooltip.

**The look.** **Pearl** glass by default, or **Clean** and **Classic**; a clear or **smoked**
body; the empty part of a bar either fading across the whole bar or just past the fill; two
fonts. With **Glass UI** installed you can let it set the glass for every Glass addon at once.

**What the frames show**:
- health and power text in a few fixed formats per frame (current, current/max, percent);
- a red segment for health just lost;
- on the player, target and focus, incoming heals and **absorb shields** (Power Word: Shield and
  the like): a darker shade of the health colour just past the fill, shrinking as the shield
  soaks damage;
- the target's buffs and debuffs in two rows under it (the game picks and sorts them);
- raid marks, leader and master looter, PvP and resting icons, AFK and your raid group number;
- neutral creatures turn red while they fight you or your group;
- combo points on the target for rogues and cat-form druids, and a thin mana strip under your
  frame for a druid in bear or cat form;
- your hunter pet's happiness;
- optionally, your **totems** (shaman) or the **hawks** you call with Summon Hawk (hunter): small
  icons above the right end of your frame, each with its timer and the seconds left (off by
  default);
- optionally, a **crowd-control icon** for your target and focus: a stun, fear or root with its
  timer, picked by the game, over the portrait or beside it (off by default).

**Cast bars** for you, your target, your focus and your pet, with these touches: spell icon,
"Spell -> Target", remaining / total time, a spark, a green flash when a cast lands and a red one
when it fails, pushback (`+0.4`), a craft count (`Heavy Linen Bandage (3/5)`) and one bar for a
whole craft batch. Your own bar shows a red **latency block**: roughly the end of the cast that is
too late to cancel, measured from your own key presses. Your bar also has a thin **global
cooldown line**, and turns grey while the target or focus you're casting on is **out of range**.
When your cast is kicked, your bar says who did it ("Interrupted by <name>"); the game doesn't
tell addons who kicked your target's. Each bar
can stay docked on its frame or be **detached** into its own glass bar you can drag, size and
scale. Colours for every part are on the Cast bars options page.

**Combat zoom.** In combat, your cast bar and your target's glide to a spot above your frames and
grow (1.5×), then glide home when the fight ends. Turn it on or off per bar, with your own spot
and scale, on the Combat zoom options page; a Healer, Tank or DPS role can have its own.

![In a fight: the player's cast bar, zoomed, sits above the player and target frames, with its spell icon, "Smite -> Scorpid Worker", the time and the latency in ms](https://raw.githubusercontent.com/Spotnick2/GlassUnitFrames/main/docs/screenshots/combat-zoom.png)

**Your flight on your cast bar.** On a flight master's flight, your cast bar shows "Flight to
Orgrimmar", the flight master's icon and the time left (`~` when it's an estimate, `+0:07` past
it), emptying as you fly, and zoomed like in combat when your cast bar's zoom is on. A cast you
make on the way takes the bar; the flight comes back after it. The game gives no flight times, so
they come from each route's length, then from your own landings (`/guf flight off` to turn it
off).

**Target threat.** In group combat, a small glass plate beside your target shows your threat rank
and how close you are to pulling aggro, shading from mint to amber at 90% and coral at 100%, with
an optional warning gong, which by default plays only when your group has a tank (a group role of
Tank, or your own Tank role on the Combat zoom page). Hover it for the top five; click it for the
whole ranking of players and pets. A tank isn't warned while holding aggro. It can also show in
solo combat, or not at all, on the Threat options page.

**Will my DoTs kill it?** On your target's and focus's health bars, a striped red marker shows how
much health your own damage-over-time spells will still take, with a thin line for each tick to
come. When it covers the whole bar, a skull appears on the portrait (beside the frame without
one): your DoTs will finish the mob on their own. The skull waits until it has seen one of your
DoTs tick. It knows Corruption, Bane of Agony, Immolate, Siphon Life, Shadow Word: Pain,
Devouring Plague, Holy Fire, Moonfire, Insect Swarm, Rip, Rake, Pounce, Rend, Rupture, Garrote,
Serpent Sting and Flame Shock. It's an estimate, not a promise, and it leans low: talents, crits
and debuffs on the mob aren't counted, a missed or resisted cast is dropped, and a cast it can't
pin to one mob isn't counted. The skull can still come too early: a heal, a shield or a dispel can
save the mob; a partial resist or a damage reduction makes the ticks smaller than the spell's
formula; spell power that drops mid-fight (a trinket or proc ending) makes later casts count high;
and another player's hit can pass for your DoT's tick (the game doesn't say whose damage it was).
Each part can be turned off on the DoTs options page.

**For casters and fighters**:
- a **swing timer** (main hand, off hand, ranged) inside your frame, or detached;
- the **five-second rule**: a thin red line on your mana bar while spirit regen is paused;
- your **next 2 seconds of mana regen**, a faint segment just past your mana fill;
- a **combat timer** over your portrait, counting the fight, with a gold glow when one starts
  (and a sound, if you turn it on);
- **breath, fatigue and feign death** bars in glass, in place of Blizzard's (movable in unlock
  mode).

**Place everything.** `/guf unlock` (or Unlock frames in the options) shows a handle on every
frame and detached bar. Drag them, or click one to type its position or nudge it with the arrows.
Frames snap to a grid and align to each other's edges (hold Alt to place freely), the target
carries its group and the player its pet, and moving the player or target mirrors the other while
the pair is symmetric. `/guf preview` shows every frame and bar with sample data, so you can
place and colour things without a target, a pet or a fight.

**Size them.** Two sliders under Positions set the size of your frames (yours and your pet's) and
of the target's (the target, its target, its target's target, focus and focus target), from 50%
to 200%; a tick marks 100%. Each group grows or shrinks around its main frame, and detached cast bars keep their own
size. `/guf scale` and the Scale field on the player's and target's handles do the same.

**With the other Glass addons**:
- When **Glass Raid Frames** shows its centred raid layout, your frame and your target's slide
  to sit just left and right of the raid grid, at their own height, and come back when it goes
  away (`/guf link off` to keep them where you put them). Your cast bars stay where you put
  them; if the grid would cover them, they're lifted just clear of it.
- **Glass Action Bars'** stance and pet bars follow your player and pet frames.
- **Glass Panel's** flight timer and your cast bar share the same flight times (below).
- Click-casting addons that use Clique's convention (Clique, Glass Raid Frames) bind the frames.

## Commands

`/guf help` lists them all; the same settings are on the options page.

- `/guf options` - the options page
- `/guf unlock`, `/guf lock` - move the frames and bars
- `/guf preview` - every frame and bar with sample data (out of combat)
- `/guf reset` - every frame and bar back to the default layout
- `/guf scale player|target 0.5-2` - the size of your frames or the target's (1 is 100%)
- `/guf look pearl|clean|classic`, `/guf body clear|smoked` - the glass (after a `/reload`)
- `/guf ramp whole|edge` - how the empty part of a bar shows
- `/guf font arial|friz`
- `/guf portrait player|target|pet 3d|2d|none`
- `/guf text <unit> curhp|curmaxhp|perhp|curmaxhp_perhp` - a frame's health text
- `/guf level power|name|portrait`, `/guf mark name|top|right`,
  `/guf happiness left|right|under` - where the target's level, raid marks and pet happiness go
- `/guf timer on|off`, `/guf regen on|off` - the combat timer and the mana regen segment
- `/guf timer glow on|off`, `/guf timer sound on|off|test` - the timer's glow and sound when a
  fight starts
- `/guf totems on|off` - a shaman's totems and a hunter's hawks over your frame
- `/guf breath on|off` - the glass breath and fatigue bars
- `/guf cc target|focus off|portrait|beside` - the crowd-control icon
- `/guf absorb on|off` - absorb shields on the health bars
- `/guf threat on|off|always` - target threat in group combat, always, or never (more options
  in `/guf help`)
- `/guf threat sound tank on|off` - in group combat, the warning gong only when the group has a
  tank, or in any group
- `/guf dots on|off`, `/guf dots marker|ticks|icon|focus on|off` - will your DoTs kill it
- `/guf flight on|off` - a taxi flight on your cast bar
- `/guf link on|off` - the frames beside Glass Raid Frames' layout
- `/guf mirror on|off`, `/guf snap grid|align on|off` - unlock mode's mirroring and snapping
- `/guf blizzard show|hide` - Blizzard's own frames back, or hidden again (after a `/reload`)

## Good to know

- **No party or raid frames.** Glass Raid Frames does those. Blizzard's party frames are left
  alone.
- **The glass is painted, not real.** The game gives addons no blur, so the glass is built from
  layered textures: it doesn't blur what's behind it.
- **The numbers stay the game's.** Forever hides many unit values from addons (health, power, cast
  times...): the frames hand them straight to the game to draw. That's why the text comes in a few
  fixed formats rather than a custom tag language, and why there are no aura filters: the game
  chooses and sorts the target's buffs and debuffs.
- **Some changes wait for combat to end:** moving or resizing frames, a portrait set to none,
  `/guf reset`. The game doesn't let addons move these frames in combat. You're told when one is
  waiting.
- **Large frames beside Glass Raid Frames' grid:** when a frame is too wide for the room next to
  the grid, it stops at the screen's edge, over the grid.
- **Totems and hawks are off by default,** and Blizzard's own icons for them go away with its player
  frame: `/guf totems on` shows ours. They're for looking only; clicking one doesn't dismiss the
  totem.
- **Not yet checked in game:** the combo points, the druid mana strip, the fatigue and feign death
  bars (the breath bar is), the crowd-control icon, the absorb shield segment, the totem and
  hawk icons and the combat timer's glow and sound are built and tested offline only (the game was checked to report
  shields). Target threat was checked in outdoor party combat, not yet in dungeons or raids, and the
  gong's wait for a tank is untested: a tank is a group role set in the group finder or with Set Role,
  or your own Tank role on the Combat zoom page, and a group with neither has no tank. The
  DoT kill estimate's marker and skull are not yet seen in game; its timings were measured
  with a priest's Shadow Word: Pain outdoors, and the other classes' DoTs, combo-point finishers,
  dungeons and raids are untested. The frame sizes were checked in game, but not yet beside
  Glass Raid Frames' grid or changed in combat. Reports welcome.

## Bugs and ideas

Open an issue on [GitHub](https://github.com/Spotnick2/GlassUnitFrames/issues). With
`/console scriptErrors 1` on, the error text helps a lot; `/guf secrets` lists anything the
frames failed to draw.

## Credits

- The design follows [Shadowed Unit Frames](https://github.com/Nevcairiel/ShadowedUnitFrames) and
  its Forever port, DinoUnitFrames. No code is copied from them.
- The glass comes from [LibGlass-1.0](https://github.com/Spotnick2/LibGlass), and the flight times
  from [LibTaxiTime-1.0](https://github.com/Spotnick2/LibTaxiTime), both included in the download.
  The flight times were checked against InFlight's measured Classic times.

## Development

Lua 5.1, no build step. The tests run with a plain Lua 5.1 and checkouts of LibGlass and
LibTaxiTime next to this one (`..\LibGlass` and `..\LibTaxiTime`, or `$env:LIBGLASS` and
`$env:LIBTAXITIME`):

```powershell
pwsh tests\run.ps1        # syntax check plus every tests\test_*.lua
pwsh Tools\deploy.ps1 -SiblingLibs   # the addon and those two libraries into your AddOns folder
```

## Licence

MIT; see [LICENSE](LICENSE). LibGlass-1.0, LibTaxiTime-1.0 and LibStub ship under their own terms (listed there).
