# ForeverAI

An addon for **World of Warcraft: Forever** that lets you ask Google Gemini about your character in a small in-game window: gear, quests, loot, enchants, rotation, consumables, professions, raids and reputation. Gear verdicts are calculated with ForeverDB.net data; Gemini explains them.

Windows only. You need your own free Gemini API key from https://aistudio.google.com/apikey.

## Install

1. Download `ForeverAI-x.y.z.zip` from the [latest release](../../releases/latest) and unzip it.
2. Close the game and put the `ForeverAI` folder into `World of Warcraft\_forever_\Interface\AddOns`.
3. Run `Install.bat` in that folder and paste your key.
4. Start the game and type `/fai`.

`README.txt` in the folder has the full steps, what the helper program does on your PC, what is sent to Google, and the limits.

## Updates

The helper installs new releases by itself while the game is closed. It only takes versions signed by the author. `AutoUpdate.bat` turns this off and on. `update.txt` and `ForeverAI.pack` in the releases are for that; people need only the zip.

## Credits and licence

Data from [ForeverDB.net](https://foreverdb.net), GPL-3.0 with attribution; see `ForeverAI/Data/LICENSE.txt` and `ForeverAI/Data/NOTICE.txt`. Quest data is partly from CMaNGOS classic-db (GPL-3.0). ForeverAI's own code is GPL-3.0 as well. The libraries in `ForeverAI/Libs` belong to their authors.

Not affiliated with Blizzard Entertainment, Google or ForeverDB. Use at your own risk.
