# ForeverAI

Two addons for **World of Warcraft: Forever**, Windows only.

- **ForeverAI** lets you ask Google Gemini about your character in a small in-game window: gear, quests, loot, enchants, rotation, consumables, professions, raids and reputation. Gear verdicts are calculated with ForeverDB.net data; Gemini explains them. You need your own free Gemini API key from https://aistudio.google.com/apikey.
- **ForeverCrit** remembers your best normal hit and best crit for every spell. This is a modified copy of [ForeverCrit by FeuerRabe](https://www.curseforge.com/wow/addons/forevercrit) (MIT); it is not by them. It takes the numbers from the game's combat log file, because the game keeps them secret from addons.

## Install

1. Download `ForeverAI-x.y.z.zip` and/or `ForeverCrit-x.y.z.zip` from the [latest release](../../releases/latest) and unzip them.
2. Close the game and put the `ForeverAI` and `ForeverCrit` folders into `World of Warcraft\_forever_\Interface\AddOns`.
3. Run `Install.bat` in each folder. ForeverAI asks for your key.
4. Start the game. `/fai` opens ForeverAI, `/fcrit` the records.

`README.txt` in the ForeverAI folder and `README.md` in the ForeverCrit folder have the full steps, what the helper programs do on your PC, what is sent to Google, and the limits.

## Updates

The ForeverAI helper installs new releases of ForeverAI, and of ForeverCrit when that is installed, by itself while the game is closed. It only takes versions signed by the author. Your answers, notes and records stay. `AutoUpdate.bat` in the ForeverAI folder turns this off and on. `update.txt`, `ForeverCrit.txt` and the `.pack` files in the releases are for that; people need only the zips.

## Credits and licence

Data from [ForeverDB.net](https://foreverdb.net), GPL-3.0 with attribution; see `ForeverAI/Data/LICENSE.txt` and `ForeverAI/Data/NOTICE.txt`. Quest data is partly from CMaNGOS classic-db (GPL-3.0). ForeverAI's own code is GPL-3.0 as well (`LICENSE`). ForeverCrit is MIT, copyright FeuerRabe, see `ForeverCrit/LICENSE`. The libraries in the `Libs` folders belong to their authors.

Not affiliated with Blizzard Entertainment, Google, ForeverDB or FeuerRabe. Use at your own risk.
