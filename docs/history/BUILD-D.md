# Step D: skills, crafting, the field and the switch

Step D finishes what his PC needs before it switches to `AddOns/ArthasForever2`. Builders work in
parallel, each in its own files, as in step C. Written 2026-11-16.

**Read BUILD-C.md first.** Its ground rules, contracts, test practice and report format all still hold.
This file adds only what is new.

## What changed since step C
- **The rule checker** (RULES.md OTHER-14):
  - `Rules/Guard.lua` holds any part that breaks his never-lists.
  - `tests2/test_rules_check.py` fails when a RULES.md rule is neither cited in the code nor listed in
    `tests2/rules_later.txt`.
  - **When you build a rule:** cite its ID in a comment, and delete its line from `tests2/rules_later.txt`
    (each builder edits only its own rules' lines there). A citation counts as built, so name a rule only
  where the code builds it.
  - `python rules_check.py <ID>` shows where a rule lives and its neighbours.
- **Wants carry any extra field to the errands.**
  - `onlyMail = true`: only another character's spare fills it.
  - `order = n`: orders one rule's wants.
- **Errands:**
  - A step of kind `craft` with `parts = {{item = key, count = n}}` waits for the fetches of those parts.
  - Stops follow the walk's order.

## Contracts for step D

### The `recipes` fact
Written by the crafting builder's profession window reader; read by every rule.
```
recipes[char] = {[profession] = {_at = server time of the read,
    [spellId] = {name, item (the product's key), qty, learned (bool), header (the window's category,
                 e.g. 'Camping'), diff ('orange'|'yellow'|'green'|'grey'), skillUps,
                 reagents = {{item = key, count = n}}, tools = {itemId, ...}, station (e.g. 'Anvil'),
                 recipe (the item that teaches it, when known), cooldown}}}
```
- Bag.lua, Mail.lua, Fight.lua and Camp.lua already read entries by `name`, `item`, `learned`, `recipe`
  and `header`. Keep those names.
- A profession whose window was never read has no entry: unknown, not empty (FACTS.md principle 3).

### How a craft is planned
- The crafting rules decide **whether** to craft and **what**, by price (PROF-15, PROF-21).
- For a planned craft they emit two things:
  1. **Wants for its parts.**
     - `where = 'bags'` in a town (BANK-11: only what is made this visit), else `'any'`.
     - A tier that says what the craft is for: `gear`, `prof`, `fight` (kits), or `ahead`.
  2. **A craft reminder.**
     ```
     ctx:remind{kind = 'craft', text = 'Make N X', item = product key, count = crafts, spell = spellId,
                profession = ..., parts = {{item, count}}, place = {kind = 'trainer', npcs = {...}}
                (anvil and forge crafts, PROF-33) or nil (made anywhere), tier = ..., why = 'for ...'}
     ```
- A source offer of kind `craft` (cost 0, minutes) is also fine where a want is the product (poisons do
  this). The craft executor then finds the recipe by the product item.
- Every craft and buy says what it is for (UI-04).

### Reference data
- `guide.lessons` and `guide.trainers` (GuideData): profession trainers' recipes.
- `guide.nodes` (new, from the gathering builder's `Data/NodeData.lua`): gathering nodes by zone, the
  skill each needs, and zone level bands (PROF-04a).

## Who owns what

| Builder | Rules | Files |
|---|---|---|
| Craft plan | PROF-01..03, 04, 05, 06..40 (not 37), GEAR-24, GEAR-30, BAG-12, BAG-13, BAG-30, BANK-11, BANK-13, BANK-22, MAIL-11, MAIL-29, AH-56, MONEY-22, MONEY-24 | `Rules/Prof.lua`, `Rules/Recipes.lua`, `tests2/test_rules_prof.py` |
| Gathering, skills, disenchanting | PROF-04a, PROF-04b, PROF-04c, PROF-44..49, MAIL-10, FARM-17..23, FIELD-04, SKILL-01, SKILL-02, SKILL-04, SKILL-06, SKILL-08, MONEY-23 | `Rules/Gather.lua`, `Rules/Skill.lua`, `Rules/Disenchant.lua`, `Data/NodeData.lua`, `build_nodedata.py`, `tests2/test_rules_gather.py`, `tests2/test_rules_skill.py` |
| Crafting actions | PROF-31..37, PROF-53, CAMP-02, UI-11, the profession window reader (the `recipes` fact) and the craft executor (the Poisons window and campfires too) | `Game/Professions.lua`, `Game/ExecCraft.lua`, `Rules/Windows.lua` (the "Open your X window" rows), `tests2/test_craft.py` |
| Field | FIELD-05..10 (the poison reminder and chooser), Q-SPELL-10/11 | `Game/Field.lua`, `Rules/Field.lua`, `UI/Poisons.lua`, `tests2/test_field.py`; in `UI/Companion.lua` only the big button's pulsing border |
| Switch-over | DATA-01, DATA-15, DATA-16, DATA-17, the importer, the desktop's data for v2, the installer | `import_old.py`, `Game/Import.lua`, `Game/Readouts.lua`, `AddOns/ArthasForever2/Data/Import.lua` and `Data/Feed.lua` (generated: the feed as the global `ArthasForever2Data`, which Boot reads), `forever/sync.py` and `install_addon.py` (shared with the old addon: keep it working, and keep `tests/` passing), `tests2/test_switch.py` |

- **`/af` words:** add them to `NS.commands` (word -> function(rest)) from your own file.
- **The toc:** placeholder files are listed already. A file you add beyond those goes in your report;
  don't edit the toc.
- **Gold between characters** (MONEY-13, MONEY-26, MAIL-24..28) is the coordinator's: the planner, the
  errands and the mail action.
