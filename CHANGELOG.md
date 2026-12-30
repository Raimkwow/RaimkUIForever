# Changelog

## 1.6.0 — Bags

### New: the RaimkUI bag window
- One window for all your bags, wearing Forever's own bag frame: the same metal, title, portrait, close button, search box and money as the game's bags.
- Items sorted into sections on their own: **New**, your **Hearthstone**, **Quest**, **Equipment**, **Potions**, **Elixirs**, **Flasks**, **Food & Drink**, **Bandages**, **Scrolls**, other **Consumables**, **Trade Goods**, **Recipes**, **Other** and **Junk**, named in your game's language. Inside each section the best quality comes first.
- Sections sit **side by side** and start a new row when one is full, so small ones share a row and the window stays compact. A long title ends in "..." and shows whole on its tooltip.
- Special bags keep a section of their own under their name, such as your **quiver** or ammo pouch, with every slot in place and how many are used.
- The **keyring** has its own section too.
- An **Empty** section shows every free slot left, ready to drop items into.
- Click a section's title to fold it away, and click again to bring it back. A folded section shrinks to its title with a plus sign, and the window remembers it.
- **Each bag apart**: click the window's portrait (or choose it in **Bags**) to see every bag as its own section, like the quiver, with its empty slots in place and how many are used. Click again to sort by type.
- Search box centred under the title, with the sort button beside it, and free slots and your gold at the bottom. Drag the window by its title, and choose the number of columns and its size.
- **Item level search**: type a range in the search box, such as `200-300`, `>250`, `<100` or `=226`, and the weapons and armour in it stay lit while the rest dims. The range turns green when the window understands it.
- The free slot count uses your game's language and turns orange when only a few slots are left, red when the bags are full.
- The **Junk** title shows what your junk sells for.
- **Dark Mode** darkens the window like Blizzard's bags: its metal, search box, money box and empty slots.
- Blizzard still decides when bags open and close, so keybinds, merchants, the bank and Esc work as always. Items are used with a click, in or out of combat, as in Blizzard's bags.
- **Bags → Bag window**, off by default. Turning it off brings Blizzard's bags straight back.

### New: a Bags page
Extras drawn on Blizzard's own bags, combined or separate, and on the RaimkUI window. Every one is off until you choose it in **Bags**.
- **Item level** on weapons and armour, in the item's quality colour if you like.
- **Upgrade arrow**: the game's green arrow when an item has a higher level than what you wear in that slot and your class can wear it. An empty slot counts too.
- **Quest glow**: a golden glow around quest items. Items that start a quest always pulse; the others pulse or stay steady, your choice.
- **Stronger quality borders** for green, blue and purple items.
- **Usable mark**: a small green corner on anything you can use, such as potions, food and quest tools.
- **Fade junk**: gray items that sell are darkened and show the coin all the time, not only at a merchant.
- **Quest bag**: pick bag 1 to 4 and the game's own **Assign To: Quest Items** is set on it. New quest items go there, and **Sort bags now** moves the ones you already carry. Switching or turning it off only removes the assignment the addon made.

### New: the bank and your other characters
- The same extras on **Blizzard's bank**: item level, upgrade arrow, quest glow, stronger borders, usable mark and faded junk follow your choices in **Bags**, on every page of the bank and the warband bank.
- **Item counts**: an item's tooltip shows how many of it each of your characters keeps in their bags and bank, and how many wait in the warband bank, with a total. Names in class colour, this character first. It only shows when the item is somewhere besides the bags you carry, so your own potions stay clean.
- A character is counted from its next login with counts on, and its bank from its next visit to a banker. **Bags → Item counts** lists them; **Forget** removes one you deleted or renamed.
- **Bags → Item counts**, off by default. Counts are saved for the whole account, outside profiles.

### New: the settings panel
- A new look in the addon's copper and charcoal colours, with eleven pages in three groups: **Interface**, **Gameplay** and **System**.
- Every page opens with its icon, its title and how many of its options are switched on.
- Settings read as one list per card: the name and what it does on the left, the control on the right.
- A card with its own switch folds to its title while it is off, so a page only shows what matters right now. Cards that need another option first, such as Retail Style or Dark Mode, fold the same way and say what they need.
- Changes apply at once, and the panel fits your screen at any interface scale.

### Fixes
- **Upgrade arrow:** with a two-hander on, one-handers, shields and held items no longer get an arrow for the off hand it leaves empty; shields and held items compare with the two-hander. A one-hander counts a free off hand only if your character can dual wield.
- **Bag window:** upgrade arrows and item levels now follow a change of gear, and item data that arrives late, without closing the bags.
- **Bag window:** every slot has its own button, made before a fight starts, so a right click on an item in combat no longer brings up the game's "blocked action" warning.
- **Bag window:** it no longer goes through the game's own bag functions to see or close your bags. After a visit to the bank that could leave potions, food and other items refused from the bags until a reload.
- **Bag window:** the saved size is always one the game accepts, a quest change inside a dungeon no longer causes an error, and turning the window on and off again before it takes effect (during a fight) no longer leaves Blizzard's bags invisible.
- **Item counts:** a bank page the game has not loaded yet, or a bank it gives no answer about, no longer erases the counts saved for it.
- **Cast bars:** switching Dark Mode recolours their metal at once, and going back to **Native** always brings back Blizzard's "cannot interrupt" shield and spell icon.
- **Cast bars:** changing their size no longer runs the game's screen layout from the addon, which could block actions in combat such as the extra action button. Resized just after a loading screen, a bar now waits until its place can be read instead of creeping up the screen a little each time.
- **Flyouts:** in a vehicle or on an override bar, a slot's key works that bar instead of a flyout hidden with the main bar. A fight ends placing at once, so its overlays no longer take the clicks meant for your bars, and the settings window no longer comes back over the screen afterwards.
- **Action bars:** back in range, an icon returns to the game's own colour (grey when it cannot be cast, blue without enough mana), not white, even if the game hid that colour for a moment.
- **Unit frames:** turning an option off gives back Blizzard's exact look, also after a dungeon: fill direction, text alignment and masks, the right target outline (no longer a rare one after a rare target), and Blizzard's own colours on health bars and the name strip behind the target's name.
- **Dark Mode:** turning it off together with **Hide bag art** no longer leaves the bag bar's art invisible.
- **Totems:** with **Native** the totem frame is never touched, and your class is remembered while the game hides it.
- **Unit frames (Retail Style):** a frame still waiting for the game after a loading screen is finished after combat if a fight starts first.
- **Druid mana:** turning Retail Style on while in Cat or Bear form gives the power bar its square corner straight away.
- **PvP / Group:** crowd control icons the game refuses during a fight are asked for again when it ends, instead of staying off until a reload.
- **Graphics:** if the game refuses an image look and a value cannot be put back, its original is kept so **Keep your own** can restore it.
- **Profiles:** long names with accents are no longer cut in the middle of a letter, and profiles saved by older versions keep their hidden names and stay within valid values. A damaged settings file no longer breaks switching, copying or resetting profiles.
- **Graphics:** a damaged saved report no longer causes an error.
- **Buff timers:** no more "10.0" just after "10", and readable timers no longer cause an error on auras the game hides in combat.
- **Settings panel:** its scroll bar and size keep working right after a loading screen, and its footer follows the start and end of a fight straight away.

### Light
- Nothing runs per frame. The extras update when Blizzard updates an open bag or the open bank. Closed bags cost nothing, and each item is looked up once.
- Item counts read only the bag that changed, after the game's own batch of bag updates, and wait for the end of combat. The bank is read only while it is open.
- Nothing of Blizzard's bag or bank buttons is changed: the extras sit on a layer of their own.
- The item level search reads each weapon's and armour's level once per search, only while the window is open.
- Flyouts refresh once per frame however many cooldown events the game sends at once.
- A stance or form change in combat only makes the bars wait for the end of the fight, not a pass over the whole interface.
- Changing target or focus and every full refresh leave far less memory behind for the game to clean up, and Dark Mode keeps less per texture.
- The settings panel opens with a third fewer pieces and only refreshes the page you are looking at.

## 1.5.0 — Druid mana

### New: your mana in Cat and Bear form
- Druids no longer lose sight of their mana when they shift. In **Cat** and **Bear** form the player frame grows a third slot under the energy or rage bar, fused into the frame like Retail's alternate power bar: same metal, same dividers and shadows, the portrait ring on top: its left end follows the ring down, and the mana fill meets the ring as health and energy do.
- With **Native Forever** frames the frame's art is Forever's own, so the mana hangs just under it in a small slot of the same metal.
- It shows only out of a mana form: caster, Travel and Aquatic form keep mana as the main bar, so the slot hides.
- Text in the slot: **Percent** (default), **Value** or **No text**. **Unit Frames → Druid mana**, on by default. It follows Dark Mode like the frame.
- Blizzard's combo points move 10 points lower to make room, exactly where the game puts them when it shows its own third bar. That move is made out of combat and kept in every form, so shifting mid-fight never touches anything protected.

### Fixes
- **Player frame (Retail Style):** the mana, energy and rage fill now reaches the portrait ring, as health always did. Its left end used to stop a few pixels short, leaving a dark wedge between the ring and the bar.
- **Player frame (Retail Style):** the mana, energy and rage fill also meets the ring without the thin dark seam along it. Health and power bars now reach the frame's right border, ending in a darker shade of their own colour instead of a black line; the power bar follows the frame's bevelled corner. With the druid mana slot on, that corner is part of the energy or rage slot and fills square.

### Light
- Other classes: nothing runs at all. Druids: no per-frame updates; the slot listens to power changes only while it is visible.
- `/ruif status` reports the druid mana slot.

## 1.4.2 — Flyouts stay put

### Flyouts
- A bar carrying flyouts no longer drifts from the spot you set in **Edit Mode** after you close it, reload or log in. Each flyout now hangs from the action button it covers, as the game's own spell flyouts do, instead of sitting straight inside the bar, so the bar's size and position are Blizzard's alone. It still shows, hides and scales with its bar.
- A flyout on an empty slot that the game hides ("Always show buttons" off) stays visible on its slot.
- New `/ruif fly where`: prints where each flyout, its slot, its bar and the bags sit, in case anything ever looks off.

## 1.4.1 — Polish

### Flyouts
- A flyout on a slot past the bar's **Number of icons** (Edit Mode) is no longer shown in an odd spot: Blizzard hides that slot, so its flyout steps aside too. `/ruif fly scan` says which flyouts are not shown and why.
- With **Show on mouseover**, the Blizzard button under a flyout no longer peeks through when Blizzard shows it again (bar page change, Edit Mode).
- While **Edit Mode** is open, flyouts are shown in full and let the pointer through, so you can grab the bar anywhere. They lay themselves out again as soon as Edit Mode applies a layout.
- Each flyout keeps the same button from one session to the next.

### Lighter
- **PvP / Group:** with crowd control on group frames off, group changes (a battleground filling up, people joining or leaving) cost nothing at all.
- **Totems & Summons:** while every icon shows minutes, the bar updates once a second instead of five times.
- **Unit frames:** a frame waiting for values the game keeps hidden (for example on the Deeprun Tram) stops retrying after a few minutes; the next loading screen or target change picks it up again.

### Fixes
- **Profiles:** a name pasted with colour codes keeps only the text ("Raid |cffff0000" used to become "Raid cffff0000"). Settings older versions left inside a profile no longer come back when you load it.
- The temporary `/ruif ccdiag` diagnostic is gone.

## 1.4.0 — Flyouts

### New: flyouts on your action bars
One button on your bar opens a column with a whole family of things, **the best one first**. No more ten slots of food, water and potions: one button each, and the rest folds away.

- **Families for everyone:** Food, Drink, Potions (healthstones included), Elixirs & Flasks, Scrolls and Bandages, taken from your bags with their stack counts. Items above your level stay out.
- **Class families:** Rogue poisons (left-click for the main hand, right-click for the off-hand), Hunter pet (call, dismiss, revive, mend, feed…), Warlock demons, Mage teleports & portals and conjuring, Shaman weapon imbues. Only what you have learned shows, cast at your highest rank.
- **Place them:** press **Place flyouts** (or `/ruif fly`), click an action button and pick its family. Right-click removes it.
- **Move them:** **Shift-drag** a flyout onto any action button. The empty slots of your bars appear like Blizzard's own grid while you drag, and the one it will land on lights up. Drop it on another flyout and the two swap.
- **Open them your way:** click, the slot's own key, or just hover with **Open on mouseover**. The column closes when you use something or move the pointer away (or stays open, if you prefer).
- **Show on mouseover:** flyout buttons stay invisible until the pointer reaches them; the flyouts of one bar show together.
- **Your look:** opens up, down, left or right; the column's buttons from 50% to 100% of the slot; the same silver, bronze or thin frame as your bars, and Dark Mode.
- **Works in combat:** opening, closing and using all work mid-fight, and counts and cooldowns keep up. Items you pick up in combat join their flyout when it ends.
- **Safe:** flyouts are buttons of our own laid over the slot. Blizzard's bars are never moved and your Blizzard settings are not changed; the slot's key is lent to the flyout with a temporary binding that is never saved.
- `/ruif fly scan` lists what landed in each family. Off by default: find it under **Action Bars & Auras → Flyouts**.

## 1.3.0 — PvP / Group

### New: crowd control on your group frames
When a party or raid member gets stunned, feared, polymorphed or caught by any other crowd control the game recognises, a **big icon appears right in the middle of their frame**, with the time left and a glow. You see at a glance who needs a trinket, a dispel or a peel, without hunting through tiny debuff rows.

- Works on Blizzard's party and raid frames, raid-style or classic (on the classic frames the icon sits on the portrait).
- **Big defensives** (optional): a smaller icon on the right of the frame when someone uses a major defensive, such as Shield Wall, Ice Block or Divine Shield. You know who is safe and who to heal first. Only short effects count (up to 16 seconds), so drinking, food and class buffs stay out.
- **Your glow:** Pulse, Steady or Off, a colour for crowd control and another for defensives (six to choose from), size and intensity.
- **Test button** (also `/ruif test`): sample icons on every party or raid frame shown, each labelled, without combat. Playing alone? Open Edit Mode to show the party frames.
- Off by default: turn it on in the new **PvP / Group** section.
- Nothing of Blizzard's is changed. The icons are drawn by the game's own aura engine on frames of our own, none of your Blizzard settings are touched, and if Blizzard's own "Center Big Defensives" is on, ours step aside so nothing shows twice.

### Class colours in battlegrounds
- Enemy and allied players now keep their **class colour** on the target, focus and target-of-target frames in battlegrounds too. The game hides the class there, so the addon hands it straight to the game, which paints the colour itself.
- Blizzard repaints health green on every health change. The class colour now goes back on in the very same moment, so it no longer stays green or flashes green.

### Smoother play
- **Fewer hitches when combat ends**, right when you loot. Before, a single target change or a colour the game kept hidden in a dungeon made the addon redo the whole interface after almost every pull. Now only what really changed during the fight is redone, and if nothing did, the end of combat costs nothing.
- **Dark Mode is lighter in combat:** it no longer reacts each time Blizzard recolours an action button icon (range, mana, usable). It only follows Blizzard's own art, which is all it shades.
- The target's mana bar and the cast bar frame do less work on each tick and each cast.
- The bag bar only redoes itself, not the whole interface.

### Fixes
- No more "step" at the moving end of the target's mana bar while it regenerates (drinking).
- Notes about features the game does not offer are shown in `/ruif status` but no longer retried after every combat.

## 1.2.3

- **Unit Frames**: the health and power bars of the target of target and focus target frames now sit inside the RaimkUI outline, like the pet frame. Before, they kept Forever's own bar sizes and spilled out of the frame.

## 1.2.2

- **Unit Frames**: the pet frame's red combat glow (and its attack-mode glow) now fits the RaimkUI outline. Before, it stuck out past the frame on the right and above the bars.

## 1.2.1

- **Unit Frames**: fixed the pet, target of target and focus target frames staying as Blizzard's basic frames with an error ("Compat.lua:113: table index is nil") right after logging in with 1.2.0.

## 1.2.0

- **Unit Frames, one fix for all the "back to Blizzard's frame" cases**: in dungeons, when you die, after loading screens and in combat, the game hides some values of the frames (positions, sizes, textures, colours, opacity), and each hidden value used to send a frame back to Blizzard's look. The addon now knows Blizzard's own value for every piece it changes (from Blizzard's code, or from the last time it could see it), so hidden values no longer stop it. Turning the style off still gives Blizzard's frame back.
- Elite, rare and boss wings now line up with the RaimkUI outline in dungeons too.
- "Hide threat %" and the other hide options also work when the game hides the piece's opacity.
- After a /reload inside a dungeon, a frame that has to wait shows Blizzard's look whole, and restyles itself as soon as the game allows it (before, it could stay native until the next loading screen).
- The Dark Mode shade of the outline can no longer send the frame back to Blizzard's look.
- `/ruif status` explains when values are hidden and known ones are used.

## 1.1.5

- **Unit Frames**: when you died, your frame switched back to Blizzard's normal look, because the game hides which textures the bars use. The addon now knows Blizzard's textures in advance, so the frame keeps the RaimkUI look, and turning the style off still gives Blizzard's textures back.

## 1.1.4

- **Unit Frames**: the same dungeon fix for the player frame. When the game hides the size or position of your health and power bars, the addon uses the values from Blizzard's own code instead of falling back to the normal frame.

## 1.1.3

- **Unit Frames**: in dungeons the target frame stayed as Blizzard's normal frame, because the game hides where the target's artwork is placed. The addon now uses the positions from Blizzard's own code when it cannot read them, so the target (and focus) keep the RaimkUI look in dungeons, and turning the style off still puts everything back where Blizzard has it.

## 1.1.2

- **Unit Frames**: after some loading screens (the Deeprun Tram, for example) the game blocks frame reads for a long while, and your frame could stay half-styled. It now shows Blizzard's normal frame, whole, until the game allows it, and then restyles itself. (A hidden enemy name in dungeons does not count: the frame stays styled.)

## 1.1.1

- **Unit Frames**: incoming heals now fill the health bar slot with the same shape and texture as your health. Before, the healing part looked thinner than the bar.

## 1.1.0

- **New: Totems & summons bar** (Unit Frames > Totems & summons). Shaman totems, temporary summons and effects like Consecration get their own bar instead of Blizzard's icons over the pet frame:
  - framed icons in silver or bronze with the time left and the spell tooltip;
  - copies of the same spell stacked into one icon with a count (1, 2, 3);
  - a fold arrow: folded, the bar shows one icon (the one that ends first) and the arrow says how many more are active; unfolded, every icon in the order the game places them;
  - unlock and drag it anywhere, row or column, size 70-160%, space between icons 0-20, ascending or descending, the time inside each icon, the same frame as your action buttons, reset position.
  - Blizzard's icons stay hidden, also in combat. Stacking also works in combat: one icon, and the count to its right goes up with each new summon. (Shaman totems are different spells, so in combat they stay one icon each.)
  - Right-click dismiss is a protected action, so it stays on the Native style.
- **Bags**: folded bags no longer reappear darkened when a spell asks you to pick an item (Feed Pet, enchants).

## 1.0.2

- **Bags**: folding the bags with the arrow now also hides the bag bar's frame and slot art. Before, the empty frames could stay on screen with the bags hidden.
- **Settings panel**: options that do nothing right now (for example the unit frame switches while Native Forever is selected) now show clearly as off and greyed out. They no longer look stuck halfway, and your choices come back when you switch again.
- **Settings panel**: greyed-out sliders and buttons can no longer be dragged or clicked by accident.

## 1.0.1

- **Unit Frames**: after a loading screen (hearthstone, portal, instance) the player or target frame could stay half-styled until your next fight. It now finishes styling itself a moment later, outside combat.

## 1.0.0

First public release.

- **Unit Frames**: Retail-style player, target, focus, target-of-target and pet frames. Target and focus keep Blizzard's native bars, so they stay stable in combat. Class colors, reversed target bars, name and level options.
- **Cast bars**: shaded fills, the action buttons' metal frame in silver or bronze, spell name inside the bar, centred icon and a size option for your own bar.
- **Dark Mode**: gray or bronze tint with adjustable darkness.
- **Action Bars & Auras**: rounded border styles in silver and bronze, out-of-range colouring, hidden keybinds and macro names, readable aura timers.
- **HUD & Minimap**: clean or hidden bag bar and micro menu, minimap opacity.
- **Quality of Life**: sell junk, repair, accept and turn in quests, hide error messages.
- **Camera & Graphics**: three graphics presets, frame rate limit, two image looks and optional console values, each with a backup of your own settings.
- **Profiles**: named setups shared by all your characters.
