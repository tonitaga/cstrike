from pathlib import Path
import re
from json import dumps

from build_newyear_skins import (
    knife_art_rarity, knife_model_path, model_filename, OUTPUT, ROOT, TIERS, VARIANT_TIERS,
    winter_catalog_policy,
)
from preview_newyear_skins import png, render

# Order matches the case drop API, not the skin build order.
WEAPONS = ("m4a1", "ak47", "glock18", "deagle", "awp", "usp", "knife")


def main():
    source = (ROOT / "cstrike/addons/amxmodx/scripting/incom_newyear_gifts.sma").read_text(encoding="utf-8")
    names = re.findall(r'"([^"]+)"', source.split("new const SKIN_NAMES", 1)[1].split("};", 1)[0])
    extra_names = re.findall(r'"([^"]+)"', source.split("new const SKIN_EXTRA_NAMES", 1)[1].split("};", 1)[0])
    knife_names = re.findall(r'"([^"]+)"', source.split("new const KNIFE_EXTRA_NAMES", 1)[1].split("};", 1)[0])
    knife_labels = re.findall(r'"([^"]+)"', source.split("new const KNIFE_NAMES", 1)[1].split("};", 1)[0])
    labels = re.findall(r'"([^"]+)"', source.split("new const WEAPON_NAMES", 1)[1].split("};", 1)[0])
    rarities = re.findall(r'"([^"]+)"', source.split("new const RARITY_NAMES", 1)[1].split("};", 1)[0])
    target = ROOT / "cstrike/motd/newyear"
    pictures = target / "skins"
    pictures.mkdir(parents=True, exist_ok=True)
    cards = []
    case_skin_ids = []
    replacements, active_knives = winter_catalog_policy()
    for weapon_index, weapon in enumerate(WEAPONS):
        folder = "butterfly" if weapon == "knife" else weapon
        ids = []
        for rarity, tier in enumerate(TIERS):
            index = weapon_index * len(TIERS) + rarity
            ids.append(index)
            if index in replacements or (weapon == "knife" and rarity not in active_knives):
                cards.append(None)
                continue
            model = OUTPUT / folder / tier / model_filename("v",weapon,tier=rarity)
            if weapon == "knife":
                model = model.with_stem(model.stem + "s3")
            card = f"skins/{index}.png"
            png(target / card, 480, 224, render(model.read_bytes(), 480, 224, idle=True))
            cards.append({"weapon": knife_labels[0] if weapon == "knife" else labels[weapon_index],
                          "name": names[index], "rarity": rarities[rarity], "tier": tier,
                          "image": card, **({"knife": True} if weapon == "knife" else {})})
        if weapon != "knife":
            case_skin_ids.append(ids)

    knife_ids = list(range(len(names) - len(TIERS),len(names)))
    for weapon_index, weapon in enumerate(WEAPONS[:-1]):
        for variant, rarity in enumerate(VARIANT_TIERS, 1):
            index = len(cards)
            if index in replacements:
                cards.append(None)
                case_skin_ids[weapon_index].append(index)
                continue
            model = OUTPUT / weapon / TIERS[rarity] / model_filename("v",weapon,variant)
            card = f"skins/{index}.png"
            png(target / card, 480, 224, render(model.read_bytes(), 480, 224, idle=True))
            name = extra_names[weapon_index * len(VARIANT_TIERS) + variant - 1]
            cards.append({"weapon": labels[weapon_index], "name": name, "rarity": rarities[rarity],
                          "tier": TIERS[rarity], "image": card})
            case_skin_ids[weapon_index].append(index)
    for variant, name in enumerate(knife_names, 4):
        index = len(cards)
        knife_ids.append(index)
        if variant not in active_knives:
            cards.append(None)
            continue
        rarity = knife_art_rarity(variant)
        model = knife_model_path(variant)
        if variant == 22:
            model = model.with_stem(model.stem + "s1")
        card = f"skins/{index}.png"
        png(target / card, 480, 224, render(model.read_bytes(), 480, 224, idle=True))
        cards.append({"weapon": knife_labels[variant // 8], "name": name, "rarity": rarities[rarity],
                      "tier": TIERS[rarity], "image": card, "knife": True})
    for ids in case_skin_ids:
        ids.extend(knife_ids)
    drops = (ROOT / "cstrike/addons/amxmodx/scripting/include/incom_case_drops.inc").read_text(encoding="utf-8")
    definitions = ("M4A1", "AK47", "GLOCK", "DEAGLE", "AWP", "USP")
    group_table = drops.split("new const CASE_GROUP_WEAPONS", 1)[1].split("};", 1)[0]
    for first, second in re.findall(r"\{CASE_WEAPON_(\w+),\s*CASE_WEAPON_(\w+)\}", group_table):
        first_ids = case_skin_ids[definitions.index(first)]
        second_ids = case_skin_ids[definitions.index(second)]
        case_skin_ids.append(first_ids + second_ids[:-len(knife_ids)])
    legacy_knives = {85: 27, 101: 100, 108: 109}
    for position, ids in enumerate(case_skin_ids):
        fallback = next(index for index in ids if index not in knife_ids
                        and cards[index] is not None and cards[index]["tier"] == "epic")
        case_skin_ids[position] = [
            replacements.get(index, legacy_knives.get(index, fallback if index in knife_ids
                                                        and cards[index] is None else index))
            for index in ids
        ]
    (target / "catalog.js").write_text("var caseCards = " + dumps(cards, ensure_ascii=False)
                                      + ";\nvar caseSkinIds = " + dumps(case_skin_ids) + ";\n", encoding="utf-8")



if __name__ == "__main__":
    main()
