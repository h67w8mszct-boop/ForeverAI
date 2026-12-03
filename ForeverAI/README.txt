ForeverAI 2.4.0 for World of Warcraft: Forever
=============================================
Ask Google Gemini about your gear in a small in-game window.

INSTALL (Windows)
1. Close World of Warcraft completely.
2. Unzip, and put the "ForeverAI" folder into
   World of Warcraft\_forever_\Interface\AddOns
   so that this file exists: ...\AddOns\ForeverAI\ForeverAI.toc
   (not ...\AddOns\ForeverAI-2.0.1\ForeverAI\...)
3. Get your own free Gemini API key at https://aistudio.google.com/apikey
   and treat it like a password.
4. Double-click Install.bat in the ForeverAI folder and paste the key.
   If Windows shows a blue warning: More info, then Run anyway.
   Wait for "Done. The helper is running".
5. Start the game. In the AddOns list keep ForeverAI and all
   "ForeverAI (answer ...)" entries enabled.

USE
Click the book icon on the minimap or type /fai. Type a question, or shift-click
items into the box, press Enter, then Ctrl+C. The answer appears by itself.
The button at the top chooses your spec and PvP.
Quests: "which Sunken Temple quests am I missing?", "what should I do here?",
"which reward from The God Hakkar?". Name a dungeon, a zone or a quest.
Also: "what drops for me in ZF?", "best enchants?", "what is my rotation?",
"which elixirs?", "how do I level tailoring?", "reputation gear?", "Onyxia attunement?",
"how do I get more dps?". Open your bank once so that its gear is known.
The GearQuest Forever addon is optional and adds more upgrade ideas.
Optional: a file Notes.txt in this folder is sent along with every question
(your own gear advice).

WHAT RUNS ON YOUR PC
Install.bat starts a small helper (Helper\ForeverAIHelper.cs, plain source code)
that also starts with Windows. It
- takes copied text only if it starts with "ForeverAI2;"
- reads the addon's own saved file and writes the answers into the AddOns folder
- sends your question, gear, stats, talents, quest log, bank
  gear, professions, gold and reputation to Google, not your character's name
- downloads item data from foreverdb.net
- looks for new versions of this addon, and of ForeverCrit if you have it,
  on GitHub and installs them (see UPDATE)
The key is stored encrypted for your Windows user, outside this folder.
On Gemini's free tier Google may use what you send to improve its products.
The helper never touches the game program. Nobody can promise zero ban risk.

UPDATE
Automatic: the helper looks for a new version at start and every 6 hours and
installs it while the game is closed. ForeverCrit, if installed, is kept up to
date the same way; its records stay. Only versions signed by the author are taken.
Turn this off and on with AutoUpdate.bat. The version before is kept in
%APPDATA%\ForeverAI\backup.
By hand: close the game, replace the ForeverAI folder, start the game. The helper notices
the new version and restarts itself within about 10 seconds. Your key is kept.
Coming from 2.2.0 or older, run Install.bat once more and press Enter at the key
question (or restart the PC): the old helper can't do this yet.

REMOVE
Run Uninstall.bat, then delete the ForeverAI folder and all ForeverAI_Answer folders.

LIMITS
The quest database can miss quests and is partly Classic data.
Verdicts come from stat weights. Procs, conditions and set bonuses are rough
averages. Effect texts are read in English only. The feral cat weights are
ForeverAI's own estimate.

CREDITS AND LICENCE
Data from ForeverDB.net (https://foreverdb.net), GPL-3.0 with attribution: see
Data\LICENSE.txt, Data\NOTICE.txt and Data\COPYING.txt.
ForeverAI's own code is shared under GPL-3.0 as well (Data\COPYING.txt).
Quest data partly from CMaNGOS classic-db (GPL-3.0), through ForeverDB.net.
Hit caps: foreverdb.net/stats. Fury second opinion: mythicsim.com.
Dual-wield hit past 8%: conquestcapped.com.
Libraries by their authors: LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0.
Not affiliated with Blizzard Entertainment, Google or ForeverDB.
