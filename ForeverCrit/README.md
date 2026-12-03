# ForeverCrit

> **Locally modified (November 2026).** Since the release of WoW Forever the
> game keeps the hit numbers of `UNIT_COMBAT` secret from addons, and the
> original 0.2.1 recorded nothing. This copy counts hits and casts during a
> fight and reads the game's own damage meter (`C_DamageMeter`) a few seconds
> after it: a spell's damage for the fight is the size of one hit whenever
> the spell landed exactly once. Damage only, no healing. Records can be
> wrong in rare cases; shift-click a row in the list to remove it. The rules
> are described at the top of `Core.lua`. The sections "How it works" and
> "Known limits" below describe the beta version and no longer apply.
>
> Complete records come from the game's combat log file. The addon switches
> combat logging on at login; a small helper in the `Helper` folder, started
> with Windows, reads `Logs\WoWCombatLog-*.txt` and writes `Records.lua` in
> this folder, which the game loads at login and on `/reload` (the "Update"
> button in the list). Records.lua is overwritten by the helper; do not edit
> it. The helper only reads the log files; it never touches the game. It
> deletes log files it has finished reading once they are an hour old.
>
> Updates: with ForeverAI installed, its helper installs new versions of
> this copy by itself while the game is closed (from
> github.com/h67w8mszct-boop/ForeverAI, signed). Your records stay.
> ForeverAI's `AutoUpdate.bat` turns this off and on. The CurseForge
> project id is removed from the .toc so that the CurseForge app does not
> replace this copy with the original.

## Install

1. Close the game.
2. Put the whole `ForeverCrit` folder into
   `World of Warcraft\_forever_\Interface\AddOns`.
3. Open that folder and double-click `Install.bat` once. It starts the helper
   and makes it start with Windows. Nothing else has to be installed.

`Uninstall.bat` stops the helper and removes its startup entry. If you move
the game folder, run `Install.bat` again.

Remembers your best normal hit and your best crit for every spell, damage and
healing, per character, for World of Warcraft: Forever.

## Use

- `/fcrit` opens the record list: one row per spell with its best normal hit
  and best crit, damage first, then healing. Hover a row for the spell
  tooltip plus rank, target and date of both records.
- `/fcrit reset` clears all records of this character.
- `/fcrit debug` starts and stops a raw event capture for bug reports. After
  stopping, `/reload` writes it to
  `WTF\Account\<account>\<realm>\<character>\SavedVariables\ForeverCrit.lua`
  (the `debug` list). It is dropped again on the next login or reload.
- The minimap button opens the list as well and can be dragged around the
  minimap. It uses LibDBIcon, so button collectors like Leatrix Plus handle it.
- Every new record prints a chat line. A new crit record also shows a short
  notice in the middle of the screen.
- Broker displays such as EllesmereUI's data bars show the newest record. With
  EllesmereUI installed the list also takes its look; that can be switched off
  in EllesmereUI under the third-party addon skins.

Records are kept per spell name, so a higher rank competes with the lower one
it replaced. Auto attack counts as its own entry.

## How it works

WoW Forever runs on the Midnight engine, where addons have no access to the
combat log. ForeverCrit reads `UNIT_COMBAT` instead, the event behind the hit
numbers on the player portrait. It reports amount, school and the critical
flag, but not the spell and not who dealt the hit, so the spell is taken from
your own casts:

- Damage counts on your current hostile target only. A hit belongs to the
  newest attack spell the game reported before it, within the last three
  seconds, that no other hit has claimed. On-next-attack abilities such as
  Raptor Strike or Heroic Strike report an empty hit for the swing they
  replace; that one is skipped. Instant spells land in the same frame as their cast, projectiles a
  little later. The game delivers events in batches, so a bolt's hit can
  arrive together with your next cast; attack spells therefore win over
  totems and other utility spells.
- The spell text names the damage school ("Nature damage"), and a hit of
  another school cannot belong to that spell. A melee swing never takes your
  Earth Shock, a weapon proc never takes your Lightning Bolt.
- A physical hit without a cast in the same frame is your auto attack while
  you swing. Without auto attack it goes to your last unclaimed cast, which
  covers ranged shots. A shot fired in the last 1.5 seconds keeps its hit
  even if you already swing, since the arrow is still in the air.
- Heals land in the same frame as their cast. Only those count, on you, your
  target and your group. HoT ticks and other players' heals stay out.
- While you channel, every hit or heal belongs to the channel.

## Known limits

- Damage over time is not tracked. A pure DoT such as Serpent Sting has no
  direct hit, and its ticks arrive seconds later without a cast to match them
  to. Counting every unmatched hit of the same school would also count other
  players' and pets' damage.
- In a group, another player's crit on your target can pass for yours.
- A DoT tick can claim a projectile of the same school still in flight, and
  that projectile's hit is then not counted.
- Area spells count only on your current target. Physical area attacks the
  game does not mark as attack spells count as auto attack, or not at all.
- Weapon procs, totems and pet hits without a matching cast are ignored.
- Where the game makes combat values secret (possibly in instances), nothing
  is recorded.

## Bundled libraries

In `Libs/`, unmodified: LibStub (public domain), CallbackHandler-1.0,
LibDataBroker-1.1 and LibDBIcon-1.0. They keep their own terms; the MIT license
covers ForeverCrit's own code.

## License

MIT, see `LICENSE`.
