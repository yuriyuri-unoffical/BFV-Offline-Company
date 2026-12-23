# -*- coding: utf-8 -*-
"""BFV Official Metadata & Preview Asset Resolver for Offline Company V2.0.

Loads official_db.json (extracted read-only from BFV Frostbite EBX + fs_cn_loc)
and weapon_parts.json, providing deterministic matching for:
  - Primary / Sidearm / Melee / Gadget / Grenade official Chinese names, descriptions, SVG icons
  - Official weapon stats & per-weapon DynamicStatModifiers
  - 4-tier weapon specialization trees with official Chinese names, descriptions, SVG icons & GUID|path tokens
  - Weapon sights with official Chinese names, zoom levels & Reticle SVG icons
  - Weapon skins & per-part skin mix-and-match with official Chinese names & PNG thumbnails
  - All 71 characters (incl. Elites with bios & portrait PNGs) & outfit items (Head/Headgear/Torso/Legs)
  - All 35 vehicles & their weapons/equipment/passives/turrets/skins with official Chinese names,
    effect descriptions, stats & SVG/PNG previews
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

import names_zh as nz


def _norm(s: str) -> str:
    return re.sub(r"[^a-z0-9]", "", (s or "").lower())


def _clean_text(s: str) -> str:
    if not s:
        return ""
    s = s.strip()
    if "VVVVV" in s or "PLACEHOLDER" in s.upper() or "Replace me please" in s or "请替换" in s:
        return ""
    return s


# Explicit normalization aliases when BFV asset folder/unlock names differ from UI telemetryId
WEAPON_ALIASES: dict[str, list[str]] = {
    "remingtonmodel8": ["remingtonmodel8", "model8"],
    "mausersl1916": ["mauserselbstlader", "selbstlader1916", "sl1916"],
    "luger1906": ["lugerrifle", "selbstlader1906", "sl1906"],
    "gustloff": ["gustloffvolkssturmgewehr", "gewehr15", "volkssturmgewehr"],
    "gustloffar": ["gustloffar", "sturmgewehr15"],
    "sturmgewehr15": ["gustloffar", "sturmgewehr15"],
    "browninga5": ["browningauto5", "12gautomatic", "12g"],
    "delisle": ["delislecarbine", "commandocarbine"],
    "tromboncino": ["m9128contromboncino", "m28tromboncino", "tromboncino"],
    "sigke7": ["ke7", "sigke7"],
    "m1941johnsonrifle": ["johnsonrifle", "m1941johnson", "johnsonm1941"],
    "bar1918a2": ["barm1918a2", "bar1918"],
    "c96trenchcarbine": ["trenchcarbine", "p08trench"],
    "gewehr9530": ["gewehrm95", "gewehrm9530", "m9530"],
    "k3143": ["k3143"],
    "s2200": ["s2200"],
    "m30drilling": ["luftwaffedrilling", "m30drilling", "drilling"],
    "panzerbuchse39": ["pzb39", "panzerbuchse39", "panzerbchse39"],
    "type99rifle": ["type99", "type99arisaka"],
    "m1carbine": ["m1carbine", "m1a1carbine"],
    "leeenfieldno4": ["leeenfield", "leeenfieldno4mki", "leeenfieldno4"],
    "leeenfieldno5": ["junglecarbine"],
    "thompson": ["thompson", "m1928a1"],
    "m1922": ["darne", "m1922mg", "m1922"],
    "m1919": ["m1919a6", "m1919"],
    "chauchat": ["chauchat"],
    "suomi": ["suomi", "suomikp31"],
    "ross": ["rossrifle", "rossriflemarkiii", "rossmkiii"],
    "kragjorgensen": ["kragjorgensen"],
    "kar98k": ["kar98k"],
    "breda1935": ["bredapg", "breda", "bredam1935pg", "breda1935"],
    "ribeyrolles": ["ribeyrolles", "ribeyrolles1918"],
    "winchesterm1907": ["winchester1907", "m1907sl", "m1907sf", "m1907"],
    "m1907": ["winchester1907", "m1907sl", "m1907sf", "m1907"],
    "agm42": ["agm42"],
    "mas44": ["mas44"],
    "turnersmle": ["turnersmle"],
    "gewehr43": ["gewehr43"],
    "m1garand": ["m1garand"],
    "m2carbine": ["m2carbine"],
    "stg44": ["stg44"],
    "sten": ["sten"],
    "mp40": ["mp40"],
    "mp28": ["mp28"],
    "mp34": ["mp34"],
    "emp": ["emp"],
    "type100": ["type100"],
    "type2a": ["type2a", "nambutype2a"],
    "m3greasegun": ["m3smg", "m3", "m3greasegun"],
    "m3smgsuppressed": ["m3smg", "m3", "m3greasegun"],
    "zk383": ["zk383"],
    "welgun": ["welgun"],
    "mab38": ["mab38"],
    "junglecarbine": ["junglecarbine"],
    "bren": ["bren", "brengun"],
    "lewis": ["lewis", "lewisgun"],
    "fg42": ["fg42"],
    "mg34": ["mg34"],
    "mg42": ["mg42"],
    "vgo": ["vickersk", "vgo"],
    "madsenmg": ["madsen", "madsenmg"],
    "ls26": ["ls26"],
    "type97machinegun": ["type97", "type97mg"],
    "type97": ["type97", "type97mg"],
    "type11": ["type11", "type11lmg"],
    "model37": ["ithaca37", "model37"],
    "winchester1897": ["winchester1897", "m97trechgun", "m1897shotgun", "m1897"],
    "m1897": ["winchester1897", "m97trechgun", "m1897shotgun", "m1897"],
    "sjogren": ["sjogren", "sjogrenshotgun"],
    "sjogrenshotgun": ["sjogren", "sjogrenshotgun"],
    "boys": ["boys", "boysatrifle"],
    "zh29": ["zh29"],
    "rsc1917": ["rsc1917", "rsc"],
    "p08carbine": ["p08carbine"],
    "m3carbine": ["m3carbine", "m3infrared"],
    # Sidearms
    "waltherp38": ["p38", "waltherp38"],
    "lugerp08": ["p08", "p08artillery", "lugerp08"],
    "steyrm1912": ["m1912", "repetierpistolem1912", "steyrm1912"],
    "m1911": ["m1911"],
    "m1911suppressed": ["m1911suppressed", "m1911"],
    "m1911origin": ["m1911silver", "m1911"],
    "coltm1911": ["m1911"],
    "ruby": ["ruby"],
    "webleymkvi": ["webley", "mkvi", "mkvirevolver"],
    "liberator": ["liberator", "fp45liberator"],
    "type94": ["type94"],
    "sw27": ["sw27", "model27"],
    "ppk": ["ppk"],
    "ppksuppressed": ["ppksuppressed", "ppk"],
    "welrod": ["welrod"],
    # Melee aliases
    "bologunaknife": ["usmcboloknife", "boloknife"],
    "fairbairnsykescommandoblack": ["fairbairnsykes"],
    "machete": ["okinawamachete", "machete"],
    "mark3selitecombatdagger": ["mkiiiselitecombatdagger", "firestormknife"],
    "gerelite05": ["germannavaldagger"],
    "arditidaggerold": ["arditidagger"],
}

# Explicit mapping from U_Spec_* debugId -> spec metadata telemetryId
SPEC_DEBUG_MAP: dict[str, list[str]] = {
    "u_spec_extendedmagazine": ["ExtendedMagazine"],
    "u_spec_fastmoveads": ["FastMove"],
    "u_spec_reducedhrecoil": ["HRecoil"],
    "u_spec_reducedvrecoil": ["VRecoil"],
    "u_spec_improvedhipfire": ["Improved Hipfire"],
    "u_spec_magdumphipfire": ["MagdumpHipfire"],
    "u_spec_quickads": ["Quick ADS"],
    "u_spec_quickdeploy": ["Quick Deploy"],
    "u_spec_rofboost": ["ROF Boost"],
    "u_spec_rofboost_burst": ["ROF Boost Burst (Bursts per Minute)", "Improved Trigger"],
    "u_spec_extendedbelt": ["ExtendedBelt"],
    "u_spec_fastbullets": ["FastBullets"],
    "u_spec_improvedcooling": ["Improved Cooling"],
    "u_spec_improvedflashhider": ["Improved Flash Hider"],
    "u_spec_incendiarybullets": ["Incendiary Bullets"],
    "u_spec_quickreload": ["Quick Reload"],
    "u_spec_bayonet": ["Bayonet"],
    "u_spec_bipod": ["Bipod"],
    "u_spec_choke": ["Choke"],
    "u_spec_detachablemagazines": ["Detachable Magazines"],
    "u_spec_drummagazine": ["Drum Magazine"],
    "u_spec_heavyload": ["Heavy Load"],
    "u_spec_heavyload_rifle": ["Heavy Load Rifle", "Heavy Load"],
    "u_spec_improvedads": ["Improved ADS"],
    "u_spec_improvedads_m": ["Improved ADS M"],
    "u_spec_improvedads_s": ["Improved ADS S"],
    "u_spec_improvedbipod": ["Improved Bipod"],
    "u_spec_improvedpenetration": ["Improved Penetration"],
    "u_spec_improvedtrigger": ["Improved Trigger"],
    "u_spec_increasedheadshotdamage": ["Increased Headshot Damage"],
    "u_spec_longrangebullet": ["Long Range Bullet"],
    "u_spec_quickcycle": ["Quick Cycle"],
    "u_spec_quickcycle_burst": ["Quick Cycle Burst (Burst Cyclic ROF)", "Light Bolt"],
    "u_spec_quickcycle_pzb": ["Quick Cycle"],
    "u_spec_slugs": ["Slugs"],
    "u_spec_variablezeroing": ["Zeroing"],
    "u_spec_apcrbullets": ["APCR Bullets"],
    "u_spec_improvedgrenades": ["Improved Grenades"],
    "u_spec_selectfire": ["Select Fire"],
    "u_spec_improvedzoom": ["Improved Zoom"],
    "u_spec_grenadelauncher": ["Grenade Launcher"],
    "u_spec_suppressed": ["Suppressor"],
    "u_spec_topup": ["Top Up"],
}

PART_SLOT_ZH: dict[str, str] = {
    "receiver": "机匣",
    "stock": "枪托",
    "handguard": "护手",
    "handguardspecial": "特种护手",
    "barrel": "枪管",
    "magazine": "弹匣",
    "muzzle": "枪口",
    "frontsight": "准星",
    "grip": "握把",
    "grips": "握把",
    "handle": "提把 / 握把",
    "pumphandle": "前护木",
    "bipod": "双脚架",
    "charm": "饰物",
    "body": "枪身",
    "trigger": "扳机",
    "bolt": "枪机",
    "shroud": "枪管护筒",
    "foregrip": "前握把",
    "bayonet": "刺刀座",
}

ELITE_CODE_TO_HERO: dict[str, tuple[str, str]] = {
    # (UIHeroDescription telemetryId or zh name, hero png prefix)
    "cd_allies_hero_seamus": ("Seamus", "seamus"),
    "cd_allies_hero_laura": ("Laura", "laura"),
    "cd_allies_hero_jack": ("Jack Culver", "jack"),
    "cd_axis_hero_horst": ("Horst", "horst"),
    "cd_axis_hero_wilhelm": ("Wilhelm", "wilhelm"),
    "cd_ww2_uk_elite_03": ("Norman", "norman"),
    "cd_ww2_us_elite_02": ("Steve", "steve"),
    "cd_ww2_us_elite_03": ("乔纳森", "jonathan"),
    "cd_ww2_ger_elite_04": ("Ilse", "ilse"),
    "cd_ww2_ger_elite_05": ("Siegfried", "siegfried"),
    "cd_ww2_jpn_elite_01": ("Keisuke Nakamura", "keisuke"),
    "cd_ww2_jpn_elite_03": ("Misaki", "misaki"),
    "cd_ww2_jpn_elite_04": ("Akira", "akira"),
}

VEHICLE_ID_ALIASES: dict[str, list[str]] = {
    "sherman": ["sherman"],
    "sherman_calliope": ["shermancalliope", "calliope"],
    "lvt": ["lvt"],
    "greyhound": ["m8greyhound", "greyhound"],
    "corsair": ["corsairf4u1a", "corsairf4u1c", "corsair"],
    "mustang": ["mustangp51d", "mustangp51k", "mustang"],
    "a20": ["a20havoc", "a20"],
    "tigeri": ["tigeri", "tiger"],
    "panzeriv": ["panzeriv"],
    "panzer38t": ["panzer38t"],
    "puma": ["sdkfz234puma", "puma"],
    "sturmgeschutziv": ["sturmgeschutziv", "stugiv"],
    "sturmtiger": ["reinforcementsturmtiger", "sturmtiger"],
    "wirbelwind": ["wirbelwind"],
    "grille": ["grille"],
    "hummel": ["hummel"],
    "bf109": ["messerschmidttbf109g2", "messerschmidttbf109g6", "bf109"],
    "ju88": ["junkersju88a", "junkersju88c", "ju88"],
    "stuka": ["stukaju87b1", "stukaju87b2", "stuka"],
    "valentine": ["valentine"],
    "valentineaa": ["valentineaa"],
    "churchillmkviii": ["churchillmkvii", "churchillmarkvii", "churchillmkviii"],
    "churchillgc": ["churchillgc"],
    "churchillcrocodile": ["churchillcrocodile"],
    "churchillpetard": ["churchillpetard"],
    "staghoundat": ["staghoundat", "staghound"],
    "archer": ["archer"],
    "bishop": ["bishop"],
    "spitfire": ["spitfiremkva", "spitfiremkvb", "spitfire"],
    "mosquito": ["mosquitofbmkvi", "mosquitofmkii", "mosquito"],
    "blenheim": ["blenheimmki", "blenheimmkif", "blenheim"],
    "chi-nu": ["type97", "chiha", "chinu"],
    "chi-ha_hachi": ["chihahachi", "hachi"],
    "ka-mi": ["kami"],
    "zero": ["zeroa6m2", "zeroa6m5", "zero"],
}

VEHICLE_ACC_SOURCE_HINTS: dict[str, list[str]] = {
    "sherman": ["tankshermanaccessory"],
    "sherman_calliope": ["tankshermancalliopeaccessory"],
    "lvt": ["tanklvtaccessory"],
    "greyhound": ["tankgreyhoundaccessory"],
    "corsair": ["airplanecorsairaccessory"],
    "mustang": ["airplanemustangaccessory"],
    "a20": ["airplanea20accessory"],
    "tigeri": ["tanktigeriaccessory"],
    "panzeriv": ["tankpanzerivaccessory"],
    "panzer38t": ["tankpanzer38taccessory"],
    "puma": ["tankpumaaccessory"],
    "sturmgeschutziv": ["tanksturmgeschutzivaccessory"],
    "sturmtiger": ["sturmtigeraccessory"],
    "wirbelwind": ["tankwirbelwindaccessory"],
    "grille": ["tankgrilleaccessory"],
    "hummel": ["tankhummelaccessory"],
    "bf109": ["airplanebf109accessory", "airplanebf109extraaccessory"],
    "ju88": ["airplaneju88accessory"],
    "stuka": ["airplanestukaaccesory", "airplanestukaaccessory"],
    "valentine": ["tankvalentineaccessory"],
    "valentineaa": ["tankvalentineaaaccessory"],
    "churchillmkviii": ["churchillmkviiaccessory"],
    "churchillgc": ["tankchurchillgcaccessory"],
    "churchillcrocodile": ["churchillcrocodileaccessory"],
    "churchillpetard": ["tankchurchillpetardaccessory"],
    "staghoundat": ["tankstaghoundataccessory"],
    "archer": ["tankarcheraccessory"],
    "bishop": ["tankbishopaccessory"],
    "spitfire": ["airplanespitfireaccessory"],
    "mosquito": ["airplanemosquitoaccessory"],
    "blenheim": ["airplaneblenheimaccessory"],
    "chi-nu": ["tanktype97accessory"],
    "chi-ha_hachi": ["tankchi-ha_hachiaccessory"],
    "ka-mi": ["tankka-miaccessory"],
    "zero": ["airplanezeroaccessory"],
}

# Fallback vehicle silhouette when BFV metadata points to Placeholder (e.g. cut Grille SPG)
VEHICLE_IMAGE_FALLBACK: dict[str, str] = {
    "grille": "ui/images/metadata/vehicles/panzer38marder",
}

# Mapping from vehicle id -> playable customization variants [(variant_id, label_zh, cust_asset_short), ...]
VEHICLE_VARIANTS_MAP: dict[str, list[tuple[str, str, str]]] = {
    "blenheim": [
        ("mki", "Mk I 轰炸机", "veh_blenheim_mki_customization_asset"),
        ("mkif", "Mk IF 战斗轰炸机", "veh_blenheim_mkif_customization_asset"),
    ],
    "mosquito": [
        ("fbmkvi", "FB Mk VI 战斗轰炸机", "veh_mosquito_fbmkvi_customization_asset"),
        ("fmkii", "F Mk II 重型战斗机", "veh_mosquito_fmkii_customization_asset"),
    ],
    "spitfire": [
        ("mkva", "Mk VA 战斗机", "veh_spitfire_mkva_customization_asset"),
        ("mkvb", "Mk VB 战斗机", "veh_spitfire_mkvb_customization_asset"),
    ],
    "bf109": [
        ("g2", "Bf 109 G-2", "veh_bf109_g2_customization_asset"),
        ("g6", "Bf 109 G-6", "veh_bf109_g6_customization_asset"),
    ],
    "ju88": [
        ("a", "Ju 88 A 型", "veh_ju88_a_customization_asset"),
        ("c", "Ju 88 C 型", "veh_ju88_c_customization_asset"),
    ],
    "stuka": [
        ("b1", "斯图卡 B-1", "veh_stuka_ju87b1_customization_asset"),
        ("b2", "斯图卡 B-2", "veh_stuka_ju87b2_customization_asset"),
    ],
    "zero": [
        ("a6m2", "零式一一型 (A6M2)", "veh_zero_a6m2_customization_asset"),
        ("a6m5", "零式五二型 (A6M5)", "veh_zero_a6m5_customization_asset"),
    ],
    "corsair": [
        ("f4u1a", "F4U-1A 海盗", "veh_corsair_f4u1a_customization_asset"),
        ("f4u1c", "F4U-1C 海盗", "veh_corsair_f4u1c_customization_asset"),
    ],
    "a20": [
        ("havoc", "A-20 浩劫轰炸机", "veh_a20_havoc_customization_asset"),
        ("nighthawk", "P-70 夜间战斗机", "veh_a20_nighthawk_customization_asset"),
    ],
    "mustang": [
        ("p51d", "P-51D 野马", "veh_mustang_p51d_customization_asset"),
        ("p51k", "P-51K 野马", "veh_mustang_p51k_customization_asset"),
    ],
    "archer": [("default", "标准配置", "veh_archer_customization_asset")],
    "bishop": [("default", "标准配置", "veh_bishop_customization_asset")],
    "churchillcrocodile": [("default", "标准配置", "veh_churchillcrocodile_customization_asset")],
    "churchillgc": [("default", "标准配置", "veh_churchillgc_customization_asset")],
    "churchillmkviii": [("default", "标准配置", "veh_churchillmkvii_customization_asset")],
    "churchillpetard": [("default", "标准配置", "veh_churchillpetard_customization_asset")],
    "staghoundat": [("default", "标准配置", "veh_staghoundat_customization_asset")],
    "valentine": [("default", "标准配置", "veh_valentine_customization_asset")],
    "valentineaa": [("default", "标准配置", "veh_valentineaa_customization_asset")],
    "grille": [("default", "标准配置", "veh_grille_customization_asset")],
    "hummel": [("default", "标准配置", "veh_hummel_customization_asset")],
    "panzer38t": [("default", "标准配置", "veh_panzer38t_customization_asset")],
    "panzeriv": [("default", "标准配置", "veh_panzeriv_customization_asset")],
    "puma": [("default", "标准配置", "veh_puma_customization_asset")],
    "sturmgeschutziv": [("default", "标准配置", "veh_sturmgeschutziv_customization_asset")],
    "sturmtiger": [("default", "标准配置", "veh_sturmtiger_customization_asset")],
    "tigeri": [("default", "标准配置", "veh_tigeri_customization_asset")],
    "wirbelwind": [("default", "标准配置", "veh_wirbelwind_customization_asset")],
    "chi-ha_hachi": [("default", "标准配置", "veh_chi-ha_hachi_customization_asset")],
    "chi-nu": [("default", "标准配置", "veh_chi-nu_customization_asset")],
    "ka-mi": [("default", "标准配置", "veh_ka-mi_customization_asset")],
    "greyhound": [("default", "标准配置", "veh_greyhound_customization_asset")],
    "lvt": [("default", "标准配置", "veh_lvt_customization_asset")],
    "sherman": [("default", "标准配置", "veh_sherman_customization_asset")],
    "sherman_calliope": [("default", "标准配置", "veh_sherman_calliope_customization_asset")],
}

WEAPON_SLOT_META: dict[str, tuple[str, str]] = {
    "Primary": ("主武器", "单选互斥（太平洋 / 7.0 载具自动联动配套炮塔与车体）"),
    "Secondary": ("副武器", "单选互斥"),
    "GadgetOne": ("装备槽 1 · 维修 / 加速", "单选互斥"),
    "GadgetTwo": ("装备槽 2 · 烟雾 / 挂架", "单选互斥"),
    "GadgetThree": ("装备槽 3 · 特种弹药 / 配备", "单选互斥（可留空）"),
    "Passive": ("被动专长", "单选互斥（Tonga.dll 出击每次生效 1 项，可留空）"),
}

DRESSING_STYLE_HINT_ZH: dict[str, str] = {
    "none": "原厂洁净无外挂件",
    "default": "标准出厂野战配置",
    "rookie": "轻装基础野战外挂",
    "cargo": "车体补给箱与弹药箱挂件",
    "sandbags": "外挂沙袋防护套件",
    "bags": "随车装备包与沙袋挂件",
    "camonet": "伪装网覆盖套件",
    "net": "战术伪装网套件",
    "foliage": "树枝草叶隐蔽伪装",
    "vegetation": "植被树枝伪装套件",
    "tracks": "备用装甲履带板挂件",
    "flag": "指挥旗帜与识别标识",
    "supplies": "随车补给与油桶挂件",
    "tools": "工兵维修工具套件",
    "utility": "综合野战工具外挂",
    "wooden": "原木防陷与简易护板",
    "wheels": "备用负重轮外挂",
    "helmets": "德军钢盔与老兵标识",
    "lasttiger": "“猛虎末路”战役限定战损套件",
    "rare": "进阶野战外挂套件",
    "epic": "精锐重装野战套件",
}

EXTRA_PAINT_FALLBACK_ZH: dict[str, str] = {
    "karekusa-iro": "枯草色",
    "khaki-iro": "卡其色",
    "kusa-iro": "草绿色",
    "seaworthy": "适航",
    "olivedrab": "橄榄褐",
    "halloween_01": "万圣节限定 I",
    "halloween_02": "万圣节限定 II",
    "lasttiger": "猛虎末路",
}

# Variant prefixes on aircraft skins -> readable Chinese/model tag
AIRCRAFT_SKIN_VARIANT_PREFIX: dict[tuple[str, str], str] = {
    ("blenheim", "mki_"): "[Mk I] ",
    ("blenheim", "mkif_"): "[Mk IF] ",
    ("mosquito", "fbmkvi_"): "[FB Mk VI] ",
    ("mosquito", "fmkii_"): "[F Mk II] ",
    ("spitfire", "mkva_"): "[Mk VA] ",
    ("spitfire", "mkvb_"): "[Mk VB] ",
    ("bf109", "g2_"): "[G-2] ",
    ("bf109", "g6_"): "[G-6] ",
    ("ju88", "a_"): "[A型] ",
    ("ju88", "c_"): "[C型] ",
    ("stuka", "b1_"): "[B-1] ",
    ("stuka", "b2_"): "[B-2] ",
    ("zero", "v1_"): "[一一型] ",
    ("zero", "v2_"): "[五二型] ",
    ("corsair", "v1_"): "[F4U-1A] ",
    ("corsair", "v2_"): "[F4U-1C] ",
}

# Exact (veh_id, skin_token) -> (telemetryId in scoped pool, optional label override)
# Solves base tank skins (common/uncommon/rare/epic -> real paint names) & DICE telemetryId typos
VEHICLE_SKIN_TID_MAP: dict[tuple[str, str], tuple[str, str | None]] = {
    # Blenheim
    ("blenheim", "coastalcommand"): ("BLENHEIM MKIF PAINT COSTAL COMMAND", None),
    ("blenheim", "romanian"): ("BLENHEIM MKI PAINT ROMANIA", None),
    ("blenheim", "freefrench"): ("BLENHEIM MKIF PAINT FREE FRENCH DESERT", None),
    # Mosquito (DICE telemetryId typo: F MKI instead of F MKII)
    ("mosquito", "fmkii_default"): ("MOSQUITO F MKI PAINT DEFAULT", None),
    ("mosquito", "fmkii_common"): ("MOSQUITO F MKI PAINT COMMON", None),
    ("mosquito", "fmkii_uncommon"): ("MOSQUITO F MKI PAINT UNCOMMON", None),
    ("mosquito", "fmkii_rare"): ("MOSQUITO F MKI PAINT RARE", None),
    ("mosquito", "fmkii_epic"): ("MOSQUITO F MKI PAINT EPIC", None),
    ("mosquito", "fmkii_bluesilver"): ("MOSQUITO F MKI PAINT BLUE SILVER", None),
    ("mosquito", "fmkii_brg"): ("MOSQUITO F MKI PAINT BRG", None),
    ("mosquito", "fmkii_seablue"): ("MOSQUITO F MKI PAINT SEA BLUE", None),
    ("mosquito", "fmkii_tug"): ("MOSQUITO F MKI PAINT TUG", None),
    ("mosquito", "fbmkvi_default"): ("MOSQUITO FB MKVI PAINT DEFAULT", None),
    ("mosquito", "fbmkvi_common"): ("MOSQUITO FB MKVI PAINT COMMON", None),
    ("mosquito", "fbmkvi_uncommon"): ("MOSQUITO FB MKVI PAINT UNCOMMON", None),
    ("mosquito", "fbmkvi_rare"): ("MOSQUITO FB MKVI PAINT RARE", None),
    ("mosquito", "fbmkvi_epic"): ("MOSQUITO FB MKVI PAINT EPIC", None),
    ("mosquito", "fbmkvi_blacksilver"): ("MOSQUITO FB MKVI PAINT BLACK SILVER", None),
    ("mosquito", "fbmkvi_dumdum"): ("MOSQUITO FB MKVI PAINT DUM DUM", None),
    ("mosquito", "fbmkvi_prototype"): ("MOSQUITO FB MKVI PAINT PROTOTYPE", None),
    ("mosquito", "fbmkvi_yellowbelly"): ("MOSQUITO FB MKVI PAINT YELLOW BELLY", None),
    # Spitfire
    ("spitfire", "mkvb_brg"): ("SPITFIRE MKVB PAINT BRG", None),
    # Bf-109 (DICE swapped G2/G6 prefixes in metadata + typo CROME)
    ("bf109", "g2_redbelly"): ("BF-109 G6 RED BELLY PAINT", None),
    ("bf109", "g2_russland"): ("BF-109 G6 RUSSLAND PAINT", None),
    ("bf109", "g2_yellow12"): ("BF-109 G6 YELLOW12 PAINT", None),
    ("bf109", "g6_battleforengland"): ("BF-109 G2 BATTLE FOR ENGLAND PAINT", None),
    ("bf109", "g6_chrome"): ("BF-109 G6 CROME", None),
    # Ju-88 (DICE put A-variant bonus skins under JU-88C telemetryIds)
    ("ju88", "a_chrome"): ("JU-88C PAINT CHROME", None),
    ("ju88", "a_condor"): ("JU-88C PAINT CONDOR", None),
    ("ju88", "a_folgore"): ("JU-88C PAINT FOLGORE", None),
    ("ju88", "a_italy"): ("JU-88C PAINT ITALY", None),
    ("ju88", "a_nacht"): ("JU-88C PAINT NACHT", None),
    ("ju88", "a_night"): ("JU-88C PAINT NIGHT", None),
    # Zero / A-20 / Mustang
    ("zero", "v2_dako"): ("ZERO PAINT V2 Daco", None),
    ("a20", "corsica"): ("P70 SKIN BROWN", None),
    ("mustang", "checnose"): ("MUSTANG SKIN V1 CHECKNOSE", None),
    ("mustang", "p51k"): ("MUSTANG SKIN V2 P51K", "P-51K 专属涂装"),
    # Archer
    ("archer", "common"): ("ARCHER PAINT SNOW", None),
    ("archer", "uncommon"): ("ARCHER PAINT MOUSE", None),
    ("archer", "rare"): ("ARCHER PAINT DESERT STRIPE", None),
    ("archer", "epic"): ("ARCHER PAINT CRUSADER", None),
    ("archer", "opcrusader"): ("ARCHER PAINT OPERATION CRUSADER", None),
    # Bishop
    ("bishop", "common"): ("BISHOP PAINT OLIVE DRAB", None),
    ("bishop", "uncommon"): ("BISHOP PAINT WHITE WASH", None),
    ("bishop", "rare"): ("BISHOP PAINT ABERDEEN", None),
    ("bishop", "epic"): ("BISHOP PAINT BRICK", None),
    # Churchill GC
    ("churchillgc", "common"): ("CHURCHILLGC PAINT DESERT MOUSE", None),
    ("churchillgc", "uncommon"): ("CHURCHILLGC PAINT LEND LEASE", None),
    ("churchillgc", "rare"): ("CHURCHILLGC PAINT KESSERINE", None),
    ("churchillgc", "epic"): ("CHURCHILLGC PAINT TIGER PATTERN", None),
    ("churchillgc", "black"): ("CHURCHILLGC PAINT GRAYE-SUR-MER", None),
    # Churchill Mk VII
    ("churchillmkviii", "common"): ("CHURCHILL MKVII PAINT FIELD DRAB", None),
    ("churchillmkviii", "uncommon"): ("CHURCHILL MKVII PAINT HOMEGUARD", None),
    ("churchillmkviii", "rare"): ("CHURCHILL MKVII PAINT ABERDEEN", None),
    ("churchillmkviii", "epic"): ("CHURCHILL MKVII PAINT SHEIK", None),
    ("churchillmkviii", "black"): ("CHURCHILL MKVII PAINT GRAYE-SUR-MER", None),
    ("churchillmkviii", "tiger"): ("CHURCHILL MKVII PAINT TIGER PATTERN", None),
    # Churchill Petard
    ("churchillpetard", "common"): ("CHURCHILL PETARD PAINT OVERWASH", None),
    ("churchillpetard", "uncommon"): ("CHURCHILL PETARD PAINT VULCAN", None),
    ("churchillpetard", "rare"): ("CHURCHILL PETARD PAINT CRUSADER", None),
    ("churchillpetard", "epic"): ("CHURCHILL PETARD PAINT GRAYE-SUR-MER", None),
    # Staghound AT
    ("staghoundat", "common"): ("STAGHOUND AT PAINT FIELD DRAB", None),
    ("staghoundat", "uncommon"): ("STAGHOUND AT PAINT LEND LEASE", None),
    ("staghoundat", "rare"): ("STAGHOUND AT PAINT POLISH FREE FORCES", None),
    ("staghoundat", "epic"): ("STAGHOUND AT PAINT SPOTTED WHITE", None),
    # Valentine Mk VIII
    ("valentine", "common"): ("VALENTINE PAINT FIELD DRAB", None),
    ("valentine", "uncommon"): ("VALENTINE PAINT HOMEGUARD", None),
    ("valentine", "rare"): ("VALENTINE PAINT OPERATION CRUSADER", None),
    ("valentine", "epic"): ("VALENTINE PAINT MALTESE", None),
    ("valentine", "crusader"): ("VALENTINE PAINT CRUSADER", None),
    ("valentine", "warzonereaper"): ("VALENTINE PAINT WARZONE", None),
    # Valentine AA
    ("valentineaa", "common"): ("CRUSADER PAINT OLIVE DRAB", None),
    ("valentineaa", "uncommon"): ("CRUSADER PAINT VULCAN", None),
    ("valentineaa", "rare"): ("CRUSADER PAINT WHITE WASH", None),
    ("valentineaa", "epic"): ("CRUSADER PAINT DRAGOON", None),
    ("valentineaa", "crusader"): ("CRUSADER PAINT CRUSADER", None),
    ("valentineaa", "opcrusader"): ("CRUSADER PAINT OPERATION CRUSADER", None),
    # Grille / Hummel
    ("grille", "common"): ("GRILLE PAINT GETUNCHT", None),
    ("grille", "uncommon"): ("GRILLE PAINT LUTTICH", None),
    ("grille", "rare"): ("GRILLE PAINT JAGER", None),
    ("grille", "epic"): ("GRILLE PAINT WELLENMUSTER", None),
    ("hummel", "common"): ("HUMMEL PAINT GELBBRAUN", None),
    ("hummel", "uncommon"): ("HUMMEL PAINT GETUNCHT", None),
    ("hummel", "rare"): ("HUMMEL PAINT GELBER HINTERHALT (AMBUSH YELLOW)", None),
    ("hummel", "epic"): ("HUMMEL PAINT CAPTAIN HADLOW", None),
    # Panzer 38(t)
    ("panzer38t", "common"): ("PANZER 38T PAINT FRANKREICH", None),
    ("panzer38t", "uncommon"): ("PANZER 38T PAINT AFRIKA", None),
    ("panzer38t", "rare"): ("PANZER 38T PAINT FALL GRUN", None),
    ("panzer38t", "epic"): ("PANZER 38T PAINT GETUNCHT", "灰白 (战损)"),
    ("panzer38t", "gelbbraun"): ("PANZER 38T PAINT DEFAULT", "浅黄"),
    ("panzer38t", "dice"): ("PANZER 38T PAINT DICE", "DICE 开发团队涂装"),
    # Panzer IV
    ("panzeriv", "common1"): ("PANZER IV PAINT GETUNCHT", None),
    ("panzeriv", "atlanticgrey"): ("PANZER IV PAINT ATLANTIK GRAU", None),
    ("panzeriv", "stripegreen"): ("PANZER IV PAINT GREEN STRIPE", None),
    ("panzeriv", "ambushyellow"): ("PANZER IV PAINT HINTERHALT (AMBUSH YELLOW)", None),
    ("panzeriv", "hadlow"): ("PANZER IV PAINT CAPTAIN HADLOW", None),
    # StuG IV
    ("sturmgeschutziv", "common"): ("STURMGESCHUTZ IV PAINT GELBBRAUN", None),
    ("sturmgeschutziv", "ambushyellow"): ("STURMGESCHUTZ IV PAINT HINTERHALT (AMBUSH YELLOW)", None),
    ("sturmgeschutziv", "hadlow"): ("STURMGESCHUTZ IV CAPTAIN HADLOW", None),
    # Tiger I
    ("tigeri", "common1"): ("TIGER PAINT DUNKELGRAU", None),
    ("tigeri", "uncommon1"): ("TIGER PAINT SCHNEETIGER", None),
    ("tigeri", "rare1"): ("TIGER PAINT HINTERHALT-TARNUNG", None),
    ("tigeri", "epic1"): ("TIGER PAINT SCHILDTIGER", None),
    # Wirbelwind
    ("wirbelwind", "common"): ("WIRBELWIND PAINT GELBBRAUN", None),
    ("wirbelwind", "ambushyellow"): ("WIRBELWIND PAINT HINTERHALT (AMBUSH YELLOW)", None),
    ("wirbelwind", "hadlow"): ("WIRBELWIND PAINT CAPTAIN HADLOW", None),
    # Puma
    ("puma", "default"): ("PUMA_PAINT_DEFAULT", None),
    ("puma", "woodland"): ("PUMA_PAINT_WOODLAND", None),
    ("puma", "urbandirt"): ("PUMA_PAINT_URBANDIRT", None),
    ("puma", "forest"): ("PUMA_PAINT_FOREST", None),
    ("puma", "quadcolour"): ("PUMA_PAINT_QUADCOLOUR", None),
    # Chi-Nu (Type 97)
    ("chi-nu", "khaki-iro"): ("TYPE97 PAINT KHAKI", None),
}

# Exact (veh_id, combat_token) -> (telemetryId in scoped pool or "", optional label override)
VEHICLE_COMBAT_TID_MAP: dict[tuple[str, str], tuple[str, str | None]] = {
    # Blenheim
    ("blenheim", "1xhmg_he"): ("BLENHEIM 1 X 50 CAL HE", None),
    ("blenheim", "1xlmg"): ("BLENHEIM 1 X .303 MG", None),
    ("blenheim", "2xlmg"): ("BLENHEIM 2 X .303 MG", None),
    ("blenheim", "4xlmg"): ("BLENHEIM 4 X .303 MG", None),
    ("blenheim", "bombs_2x1000"): ("BLENHEIM 2 X 1000LB BOMBS", None),
    ("blenheim", "bombs_4x500"): ("BLENHEIM 4  X 500LB BOMBS", None),
    ("blenheim", "bombs_8x40"): ("BLENHEIM 8X40LB BOMBS", None),
    # Mosquito
    ("mosquito", "bombs_250lbs"): ("MOSQUITO 4 X 250LB BOMBS", None),
    ("mosquito", "bombs_500lbs"): ("MOSQUITO 2X500LB BOMBS", None),
    ("mosquito", "bombs_4000lbs"): ("MOSQUITO 1X4000LB COOKIECUTTER BOMB", None),
    ("mosquito", "highalititudepackage"): ("MOSQUITO HIGH ALTITUDE PACKAGE", None),
    ("mosquito", "rearmingefficiency"): ("MOSQUITO AUTOLOADER", None),
    ("mosquito", "reinforcedwings"): ("MOSQUITO ARMORED COCKPIT", None),
    # Spitfire
    ("spitfire", "2xbrowning"): ("SPITFIRE PRIMARY 2 X 50CAL", None),
    ("spitfire", "2xhispanos"): ("SPITFIRE PRIMARY 2X20MM HISPANO", "2 门 20 毫米西斯帕诺机炮 (主武器)"),
    ("spitfire", "2xhispanos_secondary"): ("SPITFIRE SECONDARY 2X20MM HISPANO", "2 门 20 毫米西斯帕诺机炮 (副武器)"),
    ("spitfire", "4xlmg"): ("SPITFIRE PRIMARY 4X.303 MG", "4 挺 .303 机枪 (主武器)"),
    ("spitfire", "4xlmg_secondary"): ("SPITFIRE SECONDARY 4X.303 MG", "4 挺 .303 机枪 (副武器)"),
    ("spitfire", "8x303"): ("SPITFIRE PRIMARY 8X.303 MG", None),
    ("spitfire", "bombs_2x250lb"): ("SPITFIRE SECONDARY 2X250LB BOMBS", None),
    ("spitfire", "8xrp3"): ("SPITFIRE 8XRP3 DUMBFIRE ROCKET", None),
    ("spitfire", "nitrous"): ("SPITFIRE SPEED BOOST", None),
    ("spitfire", "nitrouseq1"): ("SPITFIRE SPEED BOOST EQ1", None),
    # Bf-109
    ("bf109", "mg151"): ("BF-109 SECONDARY 151", None),
    ("bf109", "mg151_minen"): ("BF-109 SECONDARY 151 HE", "MG 151/20 高爆薄壁弹 (Minengeschoss)"),
    ("bf109", "mk108"): ("BF-109 SECONDARY MK108", "MK 108 30 毫米机炮"),
    ("bf109", "speedboost"): ("BF-109 SECONDARY NITROUS", None),
    ("bf109", "2xhmg"): ("BF-109 PRIMARY 2XHMG", None),
    ("bf109", "hmgx2"): ("BF-109 PRIMARY 2XHMG", None),
    ("bf109", "hmgx4"): ("BF-109 PRIMARY 4XHMG", None),
    ("bf109", "lmgx2"): ("BF-109 PRIMARY 2XLMG", None),
    ("bf109", "lmgx4"): ("BF-109 PRIMARY 4XLMG", None),
    ("bf109", "4xlmg"): ("BF-109 PRIMARY 4XLMG", None),
    ("bf109", "rockets2x"): ("BF-109 EQ2 2XWFGR-21", None),
    ("bf109", "butterflybombs4x"): ("BF-109 EQ2 BOMBS 4XBUTTERFLY", None),
    ("bf109", "highaltitudekit"): ("BF-109 HIGH ALITITUDE KIT", None),
    ("bf109", "smoke"): ("BF-109 EQ3 SMOKE SCREEN", None),
    ("bf109", "flares"): ("BF-109 EQ3 SPOTTING FLARES", None),
    ("bf109", "enginepower"): ("PASSIVE ENGINE UPGRADE", None),
    ("bf109", "ammo"): ("PASSIVE EXTRA AMMO", None),
    # Ju-88
    ("ju88", "1x20mm"): ("JU-88 1X20MM AUTOCANNON", None),
    ("ju88", "1xlmg"): ("JU-88 1 X 792 MG", None),
    ("ju88", "bombs_4x500kg"): ("JU-88 4X500KG BOMBS", None),
    ("ju88", "bombs_8x250kg"): ("JU-88 4X250KG BOMBS SECONDARY", "8 枚 250 公斤炸弹"),
    ("ju88", "bombs_2x1000kg"): ("JU-88 1X1000KG BOMBS", "2 枚 1000 公斤炸弹"),
    ("ju88", "bombs_32x50kg"): ("JU-88 16X50KG BOMBS", "32 枚 50 公斤炸弹"),
    ("ju88", "passenger_2xlmg_rear"): ("JU-88 2XLMG REAR PASSENGER", None),
    ("ju88", "passenger_lmgtohmgupgrade"): ("JU-88 PASSENGER WEAPON UPGRADE", None),
    ("ju88", "passenger_twinlmg_ventralbola"): ("JU-88 VENTRAL BOLA PASSENGER", None),
    # Stuka
    ("stuka", "2x20mm"): ("STUKA 2 X 151/20MM", None),
    ("stuka", "2xlmg"): ("STUKA 2 X LMG", None),
    ("stuka", "boardkanone"): ("STUKA BORDKANONE", None),
    ("stuka", "250kg_bomb"): ("STUKA 2 x 250KG BOMB", None),
    ("stuka", "bombs_1000kg"): ("STUKA 1 X 1000KG BOMB", None),
    ("stuka", "bombs_4x50kg"): ("STUKA 4 X 50KG BOMB", None),
    ("stuka", "minedrop"): ("STUAK MINE DROP", None),
    ("stuka", "passenger_lmg"): ("STUKA 1 X LMG PASSENGER", None),
    ("stuka", "passenger_2xlmg"): ("STUKA PASSENGER LMG TO HMG UPGRADE", "乘员机枪升级 (双联)"),
    # A-20
    ("a20", "2xlmg_r"): ("A20 EQ 1 2XLMG REAR", None),
    ("a20", "bombs2xglide"): ("A20 EQ 2 BAT GLIDER BOMB", None),
    ("a20", "rocketsm10"): ("A20 EQ 2 M10 ROCKETS", None),
    ("a20", "rockets6x50"): ("A20 EQ 2 M10 ROCKETS X2", None),
    ("a20", "smoke"): ("A20 EQ 1 SMOKE SCREEN", None),
    ("a20", "armour"): ("PASSIVE ARMOR", None),
    ("a20", "lightweight"): ("PASSIVE LIGHT WEIGHT", None),
    ("a20", "radar"): ("PASSIVE AIR RADAR", None),
    ("a20", "ammo"): ("PASSIVE EXTRA AMMO", None),
    ("a20", "enginepower"): ("PASSIVE ENGINE UPGRADE", None),
    # Corsair
    ("corsair", "bombglider"): ("CORSAIR EQ 2 BAT GLIDER BOMB", None),
    ("corsair", "canopy"): ("PASSIVE BLOWN CANOPY", None),
    ("corsair", "armour"): ("PASSIVE ARMOR", None),
    ("corsair", "radar"): ("PASSIVE AIR RADAR", None),
    ("corsair", "ammo"): ("PASSIVE EXTRA AMMO", None),
    ("corsair", "enginepower"): ("PASSIVE ENGINE UPGRADE", None),
    # Mustang
    ("mustang", "parabombs"): ("MUSTANG EQ 3 PARAFRAG", None),
    ("mustang", "highaltitude"): ("MUSTANG PASSIVE COUNTER PROP", None),
    ("mustang", "armour"): ("MUSTANG PASSIVE ARMOR", None),
    ("mustang", "radar"): ("MUSTANG PASSIVE AIR RADAR", None),
    ("mustang", "ammo"): ("MUSTANG PASSIVE EXTRA AMMO", None),
    ("mustang", "enginepower"): ("MUSTANG PASSIVE ENGINE UPGRADE", None),
    # Zero
    ("zero", "angled20mm"): ("ZERO EQ 2 ANGLED 20MM HE", None),
    ("zero", "4xrocketssmall"): ("ZERO EQ 2 4XROCKETS SMALL", "4 枚 三式一番二十八号火箭弹"),
    ("zero", "8xrocketssmall"): ("ZERO EQ 2 8XROCKETS SMALL", "8 枚 三式一番二十八号火箭弹"),
    ("zero", "armour"): ("ZERO PASSIVE ARMOR", None),
    ("zero", "radar"): ("ZERO PASSIVE AIR RADAR", None),
    ("zero", "ammo"): ("ZERO PASSIVE EXTRA AMMO", None),
    ("zero", "enginepower"): ("ZERO PASSIVE ENGINE UPGRADE", None),
    # British tanks
    ("bishop", "emergencyrepair"): ("BISHOP EMERGENCY REPAIR", "紧急修理"),
    ("bishop", "quickrepair"): ("BISHOP FIELD REPAIR", "快速修理"),
    ("bishop", "portmg"): ("BISHOP FRONT PORT MG", None),
    ("bishop", "passenger"): ("BISHOP PASSENGER BREN", None),
    ("churchillcrocodile", "smokegenerator"): ("CROCODILE SMOKE", None),
    ("churchillcrocodile", "hullgunner"): ("CROCODILE PORT MG", None),
    ("churchillcrocodile", "improvedarmor"): ("CROCODILE IMPROVED FRONT ARMOR", None),
    ("churchillgc", "qf3pdr"): ("CHURCHILL GC QF3IN", None),
    ("churchillgc", "improvedrof"): ("CHURCHILL GC IMPROVED RATE OF FIRE", None),
    ("churchillgc", "increasedammocap"): ("CHURCHILL GC IMPROVED AMMO CAP", None),
    ("churchillmkviii", "95mmhowitzer"): ("CHURCHILL MKVII 95MM HOWIZTER", None),
    ("churchillmkviii", "passengeropenposition"): ("CHURCHILL MKVII OPEN PASSENGER POSITION", None),
    ("churchillmkviii", "passengerport"): ("CHURCHILL MKVII PORT PASSENGER POSITION", None),
    ("churchillpetard", "11inpetard"): ("CHURCHILL PETARD 11IN PETARD", "11 英寸炸药筒 (直射)"),
    ("churchillpetard", "11inpetardindirect"): ("CHURCHILL PETARD INDIRECT FRIE SCOPE", "11 英寸炸药筒 (间接曲射)"),
    ("churchillpetard", "quickrepair"): ("CHURCHILL PETARD QUICK REPAIR", "快速修理"),
    ("churchillpetard", "emergencyrepair"): ("CHURCHILL PETARD EMERGENCY REPAIR", "紧急修理"),
    ("churchillpetard", "passengerport"): ("CHURCHILL PETARD FRONT PASSENGER", None),
    ("churchillpetard", "passengeropenposition"): ("CHURCHILL PETARD OPEN PASSENGER", None),
    ("churchillpetard", "deploymine"): ("CHURCHILL PETARD DEPLOY MINES", None),
    ("staghoundat", "littlejohn"): ("STAGHOUND AT 37MM M6", None),
    ("staghoundat", "tuliprockets"): ("STAGHOUND AT TUPLIP ROCKETS", None),
    ("staghoundat", "passenger"): ("STAGHOUND HULL GUNNER", None),
    ("staghoundat", "openpassenger"): ("STAGHOUND AT OPEN PASSENGER", None),
    ("staghoundat", "deploysupplies"): ("STAGHOUND AT SUPPLY DROP", None),
    ("staghoundat", "incendiarylauncher"): ("STAGHOUND AT INCENDIARY GRENADE LAUNCER", None),
    ("staghoundat", "trackrepair"): ("STAGHOUND AT TRACK REPIAR", None),
    ("staghoundat", "improvedloadingmechanism"): ("STAGHOUND AT IMPROVED LOADING MECH", None),
    ("valentine", "2pdr"): ("VALENTINE QF2PDR", None),
    ("valentine", "mclc"): ("MINE CLEARING LINE CHARGE", None),
    ("valentine", "apcrshell"): ("ARMOR PIERCING COMPOSITE RIGID", None),
    ("valentine", "deploymines"): ("ANTI-VEHICLE MINES", None),
    ("valentineaa", "quickrepair"): ("CRUSADER QUICK REPAIR", "快速修理"),
    ("valentineaa", "emergencyrepair"): ("CRUSADER TRACK REPAIR", "紧急修理"),
    ("valentineaa", "passiverepairupgrade"): ("CRUSADER MAINTENANCE DRILLS", None),
    ("archer", "deploymines"): ("ARCHER DEPLOY ANTI VEHICLE MINES", None),
    # German tanks
    ("grille", "apcrshell"): ("GRILLE APCR ROUND", None),
    ("grille", "improvedloadingmech"): ("GRILLE IMPROVED LOADING MEC", None),
    ("hummel", "quickrepair"): ("HUMMEL FIELD REPAIR", "快速修理"),
    ("hummel", "emergencyrepair"): ("HUMMEL EMERGENCY REPAIR", "紧急修理"),
    ("hummel", "frontalarmor"): ("HUMMEL FRONT ARMOR PLATES", None),
    ("panzer38t", "kwk38l47"): ("PANZER 38T KWK 38T L/47.8", None),
    ("panzer38t", "kwk38l55"): ("PANZER 38T KWK 38 L55 20MM", None),
    ("panzer38t", "quickrepair"): ("PANZER 38T QUICK REPAIR", "快速修理"),
    ("panzer38t", "emergencyrepair"): ("PANZER 38T TRACK REPAIR", "紧急修理"),
    ("panzer38t", "deploymines"): ("PANZER 38T AV MINE", None),
    ("panzer38t", "pineapplewrench"): ("PANZER 38T IMPROVED SELF REPAIR", None),
    ("panzeriv", "792mgfrontport"): ("FRONT PORT PASSENGER", None),
    ("panzeriv", "mg34topgunner"): ("TOP GUNNER", None),
    ("panzeriv", "smine"): ("SMINE LAUNCHER", None),
    ("puma", "20mmk30l55he"): ("PUMA 20mm", "20 毫米 KwK 30 L/55 机炮 (高爆弹)"),
    ("puma", "20mmk30l55smokeburst"): ("PUMA SMOKE BURST", "20 毫米空爆烟雾弹"),
    ("puma", "50mmk39l60at"): ("PUMA 50mm", "50 毫米 KwK 39 L/60 炮 (穿甲弹)"),
    ("puma", "50mmk39l60he"): ("PUMA 50mm", "50 毫米 KwK 39 L/60 炮 (高爆弹)"),
    ("puma", "75mmk37l27at"): ("PUMA 75mm Howitzer", "75 毫米 KwK 37 L/24 炮 (穿甲弹)"),
    ("puma", "75mmk37l27he"): ("PUMA 75mm Howitzer", "75 毫米 KwK 37 L/24 炮 (高爆弹)"),
    ("puma", "portmg"): ("PUMA HULL GUNNER MG", None),
    ("puma", "openmg"): ("PUMA TOP GUNNER MG", None),
    ("puma", "smokelauncher"): ("PUMA SMOKE LUNCHER", None),
    ("puma", "smokescreen"): ("PUMA SMOKE DISCHARGER", None),
    ("puma", "deploymines"): ("PUMA DEPLOY ANTI VEHICLE MINES", None),
    ("puma", "improvedselfrepair"): ("PUMA SELF REPAIR UPGRADE", None),
    ("puma", "reloadefficiency"): ("PUMA FASTER RELOADER", None),
    ("sturmgeschutziv", "sminelauncher"): ("STURMGESCHUTZ IV MINE", None),
    ("sturmgeschutziv", "portmg"): ("STURMGESCHUTZ IV MG24 PORT GUN", None),
    ("sturmgeschutziv", "trackskirt"): ("STURMGESCHUTZ IV ARMOURED SKIRT", None),
    ("sturmtiger", "frontleftportgunner"): ("STURMTIGER FRONT LEFT PORT GUNNER", "乘员舱机枪 (左前)"),
    ("sturmtiger", "frontrightportgunner"): ("STURMTIGER FRONT RIGHT PORT GUNNER", "乘员舱机枪 (右前)"),
    ("tigeri", "improvedturrettransverse"): ("TIGER HYDRAULIC TURRET TRANSVERSE", None),
    ("tigeri", "zimmeritpaste"): ("TIGER ZIMMERIT", None),
    ("wirbelwind", "flamingonionshells"): ("WIRBELWIND FLAMING ONION ROUNDS", None),
    ("wirbelwind", "airradarpackage"): ("WIRBELWIND AIR RADAR", None),
    ("wirbelwind", "smokelauncher"): ("WIRBELWIND SMOKE GRENADE LAUNCHER", None),
    # Japanese tanks
    ("chi-ha_hachi", "47mmhe"): ("CHI-HA HACHI 47mm", None),
    ("chi-ha_hachi", "rockets"): ("CHI-HA HACHI ROCKET LAUNCHER", None),
    ("chi-ha_hachi", "portmg"): ("CHI-HA HACHI HULL GUNNER MG", None),
    ("chi-ha_hachi", "openmg"): ("CHI-HA HACHI TOP GUNNER MG", None),
    ("chi-nu", "57mmat"): ("TYPE97 57mm", "九七式 57 毫米坦克炮 (穿甲弹)"),
    ("chi-nu", "57mmhe"): ("TYPE97 57mm", "九七式 57 毫米坦克炮 (高爆弹)"),
    ("chi-nu", "120mmhe"): ("TYPE97 120mm Howitzer", None),
    ("chi-nu", "37mmhullgunner"): ("TYPE97 HULL GUNNER 37mm", None),
    ("chi-nu", "portmg"): ("TYPE97 HULL GUNNER MG", None),
    ("chi-nu", "openmg"): ("TYPE97 TOP GUNNER MG", None),
    ("chi-nu", "smokescreen"): ("TYPE97 SMOKE DISCHARGER", None),
    ("chi-nu", "upgradedtrack"): ("TYPE97 REINFORCED TRACK", None),
    ("chi-nu", "improvedselfrepair"): ("TYPE97 SELF REPAIR UPGRADE", None),
    ("chi-nu", "reloadefficiency"): ("TYPE97 FASTER RELOADER", None),
    ("ka-mi", "37mmat"): ("KA-MI 37mm", "37 毫米一式坦克炮 (穿甲弹)"),
    ("ka-mi", "37mmhe"): ("KA-MI 37mm", "37 毫米一式坦克炮 (高爆弹)"),
    ("ka-mi", "75mmhe"): ("KA-MI 75mm", None),
    ("ka-mi", "120mmhe"): ("KA-MI 120mm Howitzer", None),
    ("ka-mi", "13mmmultiaa"): ("KA-MI 13mm AA", "13 毫米九三式双联机枪 (防空弹)"),
    ("ka-mi", "13mmmultiat"): ("KA-MI 13mm AA", "13 毫米九三式双联机枪 (穿甲弹)"),
    ("ka-mi", "portmg"): ("KA-MI HULL GUNNER MG", None),
    ("ka-mi", "openmg"): ("KA-MI TOP GUNNER MG", None),
    ("ka-mi", "smokescreen"): ("KA-MI SMOKE DISCHARGER", None),
    ("ka-mi", "upgradedtrack"): ("KA-MI REINFORCED TRACK", None),
    ("ka-mi", "improvedselfrepair"): ("KA-MI SELF REPAIR UPGRADE", None),
    ("ka-mi", "reloadefficiency"): ("KA-MI FASTER RELOADER", None),
    # US tanks
    ("greyhound", "37mmat"): ("GREYHOUND 37mm", "37 毫米 M6 坦克炮 (穿甲弹)"),
    ("greyhound", "37mmhe"): ("GREYHOUND 37mm", "37 毫米 M6 坦克炮 (高爆弹)"),
    ("greyhound", "50calmultiaa"): ("GREYHOUND 50cal AA", "点五零防空重机枪 (防空弹)"),
    ("greyhound", "50calmultiat"): ("GREYHOUND 50cal AA", "点五零防空重机枪 (穿甲弹)"),
    ("greyhound", "75mmm2howitzerhe"): ("GREYHOUND 75mm Howitzer", None),
    ("greyhound", "75mmm2incendiarysmoke"): ("GREYHOUND 75mmM2 INCENDIARY SMOKE", None),
    ("greyhound", "portmg"): ("GREYHOUND HULL GUNNER MG", None),
    ("greyhound", "openmg"): ("GREYHOUND TOP GUNNER MG", None),
    ("greyhound", "smokelauncher"): ("GREYHOUND SMOKE LUNCHER", None),
    ("greyhound", "smokescreen"): ("GREYHOUND SMOKE DISCHARGER", None),
    ("greyhound", "deploymines"): ("GREYHOUND DEPLOY ANTI VEHICLE MINES", None),
    ("greyhound", "improvedselfrepair"): ("GREYHOUND SELF REPAIR UPGRADE", None),
    ("greyhound", "reloadefficiency"): ("GREYHOUND FASTER RELOADER", None),
    ("lvt", "37mmat"): ("LVT 37mm", "37 毫米 M6 坦克炮 (穿甲弹)"),
    ("lvt", "37mmhe"): ("LVT 37mm", "37 毫米 M6 坦克炮 (高爆弹)"),
    ("lvt", "50calmultiaa"): ("LVT 50cal AA", "点五零双联防空重机枪 (防空弹)"),
    ("lvt", "50calmultiat"): ("LVT 50cal AA", "点五零双联防空重机枪 (穿甲弹)"),
    ("lvt", "75mmhe"): ("LVT 75mm", None),
    ("lvt", "75mmhowitzerhe"): ("LVT 75mm Howitzer", None),
    ("lvt", "flamethrowerhullgunner"): ("LVT HULL GUNNER FLAMETHROWER", None),
    ("lvt", "portmg"): ("LVT HULL GUNNER MG", None),
    ("lvt", "openmg"): ("LVT TOP GUNNER MG", None),
    ("lvt", "smokescreen"): ("LVT SMOKE DISCHARGER", None),
    ("lvt", "upgradedtrack"): ("LVT REINFORCED TRACK", None),
    ("lvt", "improvedselfrepair"): ("LVT SELF REPAIR UPGRADE", None),
    ("lvt", "reloadefficiency"): ("LVT FASTER RELOADER", None),
    ("sherman", "76mmm1a1he"): ("SHERMAN 76mmM1A1HE", "76 毫米 M1A1 坦克炮 (高爆弹)"),
    ("sherman", "76mmm1a1heat"): ("SHERMAN 76mmM3 HEAT", "76 毫米 M1A1 坦克炮 (破甲弹 HEAT)"),
    ("sherman", "portmg"): ("SHERMAN HULL GUNNER MG", None),
    ("sherman", "openmg"): ("SHERMAN TOP GUNNER MG", None),
    ("sherman", "smokescreen"): ("SHERMAN SMOKE DISCHARGER", None),
    ("sherman", "upgradedtrack"): ("SHERMAN REINFORCED TRACK", None),
    ("sherman", "improvedselfrepair"): ("SHERMAN SELF REPAIR UPGRADE", None),
    ("sherman", "reloadefficiency"): ("SHERMAN FASTER RELOADER", None),
    ("sherman_calliope", "75mmm3_at"): ("SHERMAN CALLIOPE 75mm AT", None),
    ("sherman_calliope", "rockets"): ("SHERMAN CALLIOPE ROCKET LAUNCHER", None),
    ("sherman_calliope", "portmg"): ("SHERMAN CALLIOPE HULL GUNNER MG", None),
    ("sherman_calliope", "openmg"): ("SHERMAN CALLIOPE TOP GUNNER MG", None),
}

# Explicit Chinese definitions for structural/cut unlocks absent from BFV UI metadata
VEHICLE_CUSTOM_ACC_ZH: dict[tuple[str, str], tuple[str, str]] = {
    # Tank turrets & chassis
    ("sherman", "turrett23"): ("T23 炮塔 (适配 76mm 长管炮)", "换装更大空间的美军 T23 炮塔，以搭载 76 毫米高速反坦克炮。"),
    ("sherman", "turrett6"): ("T6 标准铸造炮塔 (75mm / 105mm)", "谢尔曼原厂铸造炮塔，适配 75 毫米 M3 与 105 毫米榴弹炮。"),
    ("lvt", "turretaa"): ("防空炮塔 (双联 .50 重机枪)", "换装敞顶防空炮塔，可搭载双联 .50 口径防空机枪。"),
    ("lvt", "turretm24"): ("M24 霞飞炮塔 (75mm 坦克炮)", "换装 M24 轻坦炮塔，可搭载 75 毫米高初速反坦克炮。"),
    ("lvt", "turretm3"): ("M3 斯图亚特炮塔 (37mm 炮)", "LVT(A)-1 原厂轻型炮塔，搭载 37 毫米反坦克炮。"),
    ("lvt", "turretm8"): ("M8 榴弹炮塔 (75mm 榴弹炮)", "LVT(A)-4 敞顶火力支援炮塔，搭载 75 毫米 M2 榴弹炮。"),
    ("greyhound", "turretaa"): ("防空炮塔 (.50 重机枪)", "灰狗防空改装炮塔，提供大仰角对空与步兵压制火力。"),
    ("greyhound", "turretm6"): ("M6 标准炮塔 (37mm / 75mm)", "M8 灰狗标准敞顶炮塔，适配 37 毫米炮与 75 毫米榴弹炮。"),
    ("puma", "turrethla38"): ("H.L.A.38 防空机炮塔 (20mm)", "Sd.Kfz.234/1 敞顶侦察机炮塔，搭载 20 毫米速射机炮。"),
    ("puma", "turretvk1602"): ("VK 16.02 豹式炮塔 (50mm / 75mm)", "Sd.Kfz.234/2 封闭式装甲炮塔，适配 50 毫米与 75 毫米主炮。"),
    ("chi-nu", "chassichiha"): ("九七式中战车 (Chi-Ha) 车体", "九七式标准车体底盘。"),
    ("chi-nu", "chassichinu"): ("三式中战车 (Chi-Nu) 车体", "三式中战车改进型车体底盘。"),
    ("chi-nu", "turretchiha"): ("九七式标准炮塔 (57mm)", "九七式中战车初期型炮塔，适配 57 毫米榴弹炮。"),
    ("chi-nu", "turretchihakai"): ("九七式改 (Chi-Ha Kai) 炮塔", "九七式改型加长炮塔，适配 47mm / 120mm 主炮。"),
    ("chi-nu", "turretchinu"): ("三式 (Chi-Nu) 六角炮塔 (75mm)", "三式中战车大型六角焊接炮塔，适配三式/五式 75 毫米长管炮。"),
    ("ka-mi", "turretaa"): ("防空炮塔 (双联 13mm 重机枪)", "特二式防空改装炮塔，搭载九三式 13 毫米双联防空重机枪。"),
    ("ka-mi", "turretstandard"): ("特二式标准炮塔 (37mm / 75mm / 120mm)", "特二式内火艇标准炮塔，适配反坦克炮与 120 毫米短管榴弹炮。"),
    # Special / cut unlocks
    ("spitfire", "saxophoneexhaust"): ("萨克斯消焰排气管 (外观)", "夜间战机专用消焰排气管模型外观。"),
    ("bishop", "chemicalshells"): ("化学烟雾炮弹", "向目标区域投射持续杀伤的化学烟雾弹幕。"),
    ("hummel", "spottingshells"): ("侦察标记炮弹", "命中区域后在周围标记敌军单位，为友军提供炮击指引。"),
    ("corsair", "defaultprop"): ("标准螺旋桨 (原厂配置)", "F4U 海盗战机原厂标准螺旋桨配置。"),
    ("churchillcrocodile", "apc"): ("被帽穿甲弹", "反装甲穿透力更强，但对步兵的溅射伤害有所降低。"),
}

# Universal non-weapon/non-skin perks allowed to fall back strictly within SAME category (tank vs aircraft)
SHARED_GENERIC_TOKENS: set[str] = {
    "quickrepair", "fieldrepair", "trackrepair", "wingrepair",
    "smokescreen", "smokelauncher", "smoke", "deploymines",
    "towhitch", "towinghitch", "improvedselfrepair", "reloadefficiency",
    "engineupgrade", "enginepower", "zoomoptics", "spottingscope",
    "increasedammocap", "shieldedengine", "reinforcedturretring",
    "improvedturrettraverse", "improvedturrettransverse",
    "spottingcamera", "spottingflares", "supplydrop", "spawnbeacon",
    "atmines", "radar", "reinforcedwings", "armoredfuselage",
    "ammo", "fastresupply", "heatsink", "clippedwings",
    "passiverepairupgrade", "reinforcedsuperstructure",
    "improvedrof", "improvedarmor", "improvedloadingmechanism",
    "rearmingefficiency", "portmg", "openmg", "coaxmg",
}


def _veh_norm(s: str) -> str:
    """Normalize vehicle token/telemetryId while fixing known BFV DICE typos."""
    t = (s or "").lower()
    for src, dst in (
        ("armoured", "armored"),
        ("armour", "armor"),
        ("transverse", "traverse"),
        ("alititude", "altitude"),
        ("repiar", "repair"),
        ("luncher", "launcher"),
        ("tuplip", "tulip"),
        ("howizter", "howitzer"),
        ("crome", "chrome"),
        ("boardkanone", "bordkanone"),
        ("dako", "daco"),
        ("checnose", "checknose"),
        ("frie", "fire"),
        ("divebreaks", "divebrakes"),
        ("launcer", "launcher"),
        ("stuak", "stuka"),
    ):
        t = t.replace(src, dst)
    return re.sub(r"[^a-z0-9]", "", t)

GADGET_MANUAL_ZH: dict[str, tuple[str, str]] = {
    "u_buildtool_shared": ("建造工具", "用来修筑沙袋掩体、补给站和战壕工事。"),
    "u_buildtool_specialized": ("工兵建造工具", "支援兵专属建造工具，建造速度更快并可修理友军载具。"),
    "u_buildtool_specialized_engineer": ("工程师修理工具", "支援兵工程师专精建造工具，大幅加快防御工事建造与载具维修速度。"),
    "u_panzerfaust100_assault": ("反坦克铁拳 (Panzerfaust)", "单发一次性反坦克火箭筒，对敌军坦克装甲造成高额伤害。"),
    "u_piat": ("PIAT 榴弹发射器", "英军步兵反坦克抛射器，开镜时可在小地图查看落点。"),
    "u_m1a1bazooka": ("M1A1 巴祖卡火箭筒", "射程远、弹道平直的美军反坦克火箭筒。"),
    "u_flamethrowerpistol": ("手枪火焰喷射器", "近距离喷射致命火焰，压制掩体内的敌军步兵。"),
    "u_lungemine": ("刺雷", "手持长杆聚能反坦克冲锋武器，命中坦克可造成重创但也会震伤自己。"),
    "u_atgrenade": ("反坦克捆绑式手雷", "命中载具即引爆的高威力反坦克集束手雷。"),
    "u_stickygrenade": ("黏性手雷", "可吸附在载具表面再延时引爆的反坦克手雷。"),
    "u_hawkinsgrenade": ("爆破手雷 (霍金斯)", "反载具爆破雷，对坦克履带与底盘有效。"),
    "u_type99_mine": ("九九式磁性反坦克雷", "可吸附在敌军载具装甲上的日军反坦克地雷。"),
    "u_m80firecracker": ("M80 爆竹", "投掷后连续发出类似枪声的爆响并在敌方小地图制造虚假红点干扰。"),
    "u_helmetdecoy_recon": ("狙击手诱饵", "放置假人头盔诱饵，敌军射击诱饵后会暴露自身位置。"),
    "u_newspottingscope_recon": ("标记瞄准镜", "远距离望远镜，瞄准即可持续为全队3D标记敌军步兵与载具。"),
}

SIGHT_TACTICAL_HINTS: dict[str, str] = {
    "longscope": "6倍远距狙击瞄准镜（高倍光学放大，适合远距离精确狙击）",
    "mediumscope": "3倍中距离瞄准镜（兼顾中远距清晰视野与快速跟枪）",
    "aperture": "2倍孔径式瞄具（比铁瞄更高放大倍率，中近距离稳定）",
    "zf41": "2倍近距离瞄准镜（低倍率光学镜，开镜视野清晰）",
    "nydar": "1倍尼达尔反射瞄具（清晰视野无遮挡，适合近中距移动射击）",
    "reflex": "1倍反射式红点瞄具（清晰瞄准点，适合快速拉枪与巷战）",
    "lattey": "1.25倍拉提瞄具（轻度放大玻璃镜片，兼顾近中距离）",
    "aa": "1.25倍防空环瞄具（环形准星便于提前量预判移动目标）",
    "buckhorn": "2倍鹿角式机械瞄具（开放式缺口视野更宽阔）",
    "rib": "1倍导轨式瞄具（简洁霰弹枪/步枪导轨准星）",
    "infrared": "3倍红外夜视瞄准镜（高亮凸显目标轮廓）",
    "iron": "1.5倍标准机械瞄具（原厂铁瞄，无反光且开镜利落）",
}

# Patch 6.0 / 7.0 outfits whose UIAppearanceDescription uses shared set telemetryIds
# Format: (FAC, part_kind, num, tier_or_empty) -> telemetryId in items_post_pacific_uimetadata_manual / item_sets_armory_manual
PATCH_SET_TELEMETRY_MAP: dict[tuple[str, str, int, str], str] = {
    # GER Torso/Legs 13..24
    ("GER", "SET", 13, ""): "Set_GER_13_Valentine",
    ("GER", "SET", 14, ""): "GER_14_B1",
    ("GER", "SET", 14, "R1"): "GER_14_R1",
    ("GER", "SET", 14, "E1"): "GER_14_E1",
    ("GER", "SET", 15, ""): "GER_15_B1",
    ("GER", "SET", 15, "R1"): "GER_15_R1",
    ("GER", "SET", 15, "E1"): "GER_15_E1",
    ("GER", "SET", 16, ""): "GER_16_B1",
    ("GER", "SET", 17, ""): "GER_17_B1",
    ("GER", "SET", 19, ""): "GER_19_B1",
    ("GER", "SET", 21, ""): "GER_21_B1",
    ("GER", "SET", 22, ""): "GER_22_B1",
    ("GER", "SET", 23, ""): "GER_23_B1",
    ("GER", "SET", 24, ""): "GER_24_B1",
    # GER Headgear 39..55 -> corresponding Patch 6.0/7.0 set
    ("GER", "HG", 39, ""): "Set_GER_13_Valentine",
    ("GER", "HG", 40, ""): "GER_14_B1",
    ("GER", "HG", 41, ""): "GER_14_R1",
    ("GER", "HG", 42, ""): "GER_14_E1",
    ("GER", "HG", 43, ""): "GER_15_B1",
    ("GER", "HG", 44, ""): "GER_15_R1",
    ("GER", "HG", 45, ""): "GER_15_E1",
    ("GER", "HG", 46, ""): "GER_16_B1",
    ("GER", "HG", 47, ""): "GER_17_B1",
    ("GER", "HG", 49, ""): "GER_19_B1",
    ("GER", "HG", 51, ""): "GER_21_B1",
    ("GER", "HG", 52, ""): "GER_22_B1",
    ("GER", "HG", 53, ""): "GER_23_B1",
    ("GER", "HG", 54, ""): "GER_23_B1",
    ("GER", "HG", 55, ""): "GER_24_B1",
    # UK Torso/Legs 13..15 & Headgear 40..46
    ("UK", "SET", 13, ""): "UK_13_B1",
    ("UK", "SET", 13, "R1"): "UK_13_R1",
    ("UK", "SET", 13, "E1"): "UK_13_E1",
    ("UK", "SET", 14, ""): "UK_14_B1",
    ("UK", "SET", 15, ""): "UK_15_B1",
    ("UK", "HG", 40, ""): "UK_13_B1",
    ("UK", "HG", 41, ""): "UK_13_R1",
    ("UK", "HG", 42, ""): "UK_13_E1",
    ("UK", "HG", 45, ""): "UK_14_B1",
    ("UK", "HG", 46, ""): "UK_15_B1",
    # US Torso/Legs 09..22 & Headgear 25..47
    ("US", "SET", 9, ""): "Set_US_09",
    ("US", "SET", 9, "R1"): "Set_US_09_R",
    ("US", "SET", 9, "E1"): "Set_US_09_E",
    ("US", "SET", 10, ""): "Set_US_10",
    ("US", "SET", 10, "R1"): "Set_US_10_R",
    ("US", "SET", 10, "E1"): "Set_US_10_E",
    ("US", "SET", 12, ""): "Set_US_12_HG33",
    ("US", "SET", 13, ""): "Set_US_13",
    ("US", "SET", 14, ""): "Set_US_14_HG35",
    ("US", "SET", 16, ""): "US_16_B1",
    ("US", "SET", 17, ""): "US_17_B1",
    ("US", "SET", 19, ""): "US_19_B1",
    ("US", "SET", 21, ""): "US_21_B1",
    ("US", "SET", 22, ""): "Set_US_22_Challenge",
    ("US", "HG", 25, ""): "Set_US_09",
    ("US", "HG", 27, ""): "Set_US_09_R",
    ("US", "HG", 26, ""): "Set_US_09_E",
    ("US", "HG", 28, ""): "Set_US_10",
    ("US", "HG", 29, ""): "Set_US_10_R",
    ("US", "HG", 30, ""): "Set_US_10_E",
    ("US", "HG", 33, ""): "Set_US_12_HG33",
    ("US", "HG", 34, ""): "Set_US_13",
    ("US", "HG", 35, ""): "Set_US_14_HG35",
    ("US", "HG", 37, ""): "Set_US_Headgear_37",
    ("US", "HG", 41, ""): "US_16_B1",
    ("US", "HG", 42, ""): "US_17_B1",
    ("US", "HG", 44, ""): "US_19_B1",
    ("US", "HG", 46, ""): "US_21_B1",
    ("US", "HG", 47, ""): "Set_US_22_Challenge",
    # JPN Torso/Legs 07..10 & Headgear 19..28
    ("JPN", "SET", 7, ""): "Set_JPN_07",
    ("JPN", "SET", 7, "R1"): "Set_JPN_07_R",
    ("JPN", "SET", 7, "E1"): "Set_JPN_07_E",
    ("JPN", "SET", 8, ""): "Set_JPN_08",
    ("JPN", "SET", 8, "R1"): "Set_JPN_08_R",
    ("JPN", "SET", 8, "E1"): "Set_JPN_08_E",
    ("JPN", "SET", 9, ""): "Set_JPN_09_HG24",
    ("JPN", "SET", 10, ""): "Set_JPN_10_HG25",
    ("JPN", "HG", 19, ""): "Set_JPN_07",
    ("JPN", "HG", 20, ""): "Set_JPN_07_R",
    ("JPN", "HG", 21, ""): "Set_JPN_07_E",
    ("JPN", "HG", 22, ""): "Set_JPN_08",
    ("JPN", "HG", 23, ""): "Set_JPN_08_R",
    ("JPN", "HG", 24, ""): "Set_JPN_09_HG24",
    ("JPN", "HG", 25, ""): "Set_JPN_10_HG25",
    ("JPN", "HG", 27, ""): "JPN_Headgear_27",
    ("JPN", "HG", 28, ""): "Set_JPN_08_E",
}

FOREIGN_HELMET_ANNOT: dict[str, str] = {
    "plattenpanzer": "Plattenpanzer · 德军板甲面罩",
    "schneemaske": "Schneemaske · 德军雪地伪装面罩",
    "abschuss": "Abschuss · 德军王牌钢盔",
    "luftgefahr": "Luftgefahr · 德军防空钢盔",
    "brille": "Brille · 德军风镜钢盔",
    "mk 1": "Mk 1 · 英军布罗迪钢盔",
    "hsat": "HSAT · 英军伞兵钢盔",
    "pbi": "PBI · 英军步兵套装",
    "oskar mike": "Oskar Mike · 纪念钢盔",
}

RARITY_ZH: dict[str, str] = {
    "Common": "普通",
    "Uncommon": "罕见",
    "Rare": "稀有",
    "Epic": "史诗",
    "Legendary": "传奇",
}


class OfficialResolver:
    def __init__(self, app_dir: Path):
        self.app_dir = app_dir
        self.db: dict[str, Any] = {}
        self.weapon_parts: dict[str, Any] = {}
        self.exported_images: dict[str, str] = {}
        self.image_by_basename: dict[str, str] = {}

        # Indexed metadata structures
        self._primary_meta: list[dict] = []
        self._sidearm_meta: list[dict] = []
        self._melee_meta: list[dict] = []
        self._gadget_meta: list[dict] = []
        self._spec_by_tid: dict[str, dict] = {}
        self._spec_by_img_norm: dict[str, dict] = {}
        self._sight_meta: list[dict] = []
        self._weapon_stats_primary: list[dict] = []
        self._weapon_stats_sidearm: list[dict] = []
        self._vehicle_descs: list[dict] = []
        self._vehicle_accs: list[dict] = []
        self._vehicle_stats: list[dict] = []
        self._soldier_bodies: dict[str, dict] = {}
        self._heroes: dict[str, dict] = {}
        self._appearances: list[dict] = []
        self._appearance_variants: list[dict] = []
        self._hero_pngs: dict[str, str] = {}
        self._skin_sets: dict[str, dict] = {}
        self._spec_trees: dict[str, dict] = {}
        self._all_kits: dict[str, dict] = {}
        self._all_chars: dict[str, dict] = {}
        self._outfit_exact_map: dict[str, dict] = {}
        self._veh_struct_by_short: dict[str, dict] = {}
        self._set_bg_by_rel: dict[str, str] = {}
        self._set_bg_by_norm: dict[str, str] = {}
        self._appearance_by_tid: dict[str, dict] = {}
        self._appearance_by_exact: dict[str, dict] = {}
        self._appearance_by_genderless: dict[str, dict] = {}
        self._appearance_by_code: dict[str, dict] = {}
        self._appearance_by_norm: dict[str, dict] = {}
        self._variant_by_key: dict[str, dict] = {}

        self._load()

    def _find_json(self, fname: str) -> Path:
        p1 = self.app_dir / fname
        if p1.exists():
            return p1
        p2 = self.app_dir / "data" / fname
        if p2.exists():
            return p2
        return p1

    def _load(self) -> None:
        db_path = self._find_json("official_db.json")
        if db_path.exists():
            try:
                self.db = json.loads(db_path.read_text(encoding="utf-8", errors="replace"))
            except Exception:
                self.db = {}

        wp_path = self._find_json("weapon_parts.json")
        if wp_path.exists():
            try:
                self.weapon_parts = json.loads(wp_path.read_text(encoding="utf-8", errors="replace"))
            except Exception:
                self.weapon_parts = {}

        om_path = self._find_json("outfit_exact_map.json")
        if om_path.exists():
            try:
                raw_om = json.loads(om_path.read_text(encoding="utf-8", errors="replace"))
                self._outfit_exact_map = {k.lower(): v for k, v in raw_om.items()}
            except Exception:
                self._outfit_exact_map = {}

        vs_path = self._find_json("vehicle_structure.json")
        if vs_path.exists():
            try:
                raw_vs = json.loads(vs_path.read_text(encoding="utf-8-sig", errors="replace"))
                self._veh_struct_by_short = {
                    (r.get("short") or "").lower(): r for r in raw_vs if isinstance(r, dict) and r.get("short")
                }
            except Exception:
                self._veh_struct_by_short = {}

        # Index exported images from official_db + dynamic disk scan of assets/
        raw_imgs = dict(self.db.get("exportedImages") or {})
        assets_root = self.app_dir / "assets"
        if assets_root.exists():
            for p in assets_root.rglob("*"):
                if p.is_file() and p.suffix.lower() in (".svg", ".png"):
                    rel = p.relative_to(assets_root).as_posix().lower()
                    no_ext = rel[:-4]
                    raw_imgs.setdefault(no_ext, "/assets/" + rel)
        for k, url in raw_imgs.items():
            kl = k.replace("\\", "/").lower()
            self.exported_images[kl] = url
            base = kl.rsplit("/", 1)[-1]
            # Prefer non-placeholder and shorter canonical paths
            if base not in self.image_by_basename:
                self.image_by_basename[base] = url
            if "/hero/" in kl:
                # e.g. ui/textures/metadata/hero/akira_422x720 or horst_offer_medium
                hkey = base.split("_", 1)[0]
                # prefer *_offer_medium or *_422x720 (portrait aspect) over wide banners
                if hkey not in self._hero_pngs or ("422x720" in base) or ("offer_medium" in base):
                    self._hero_pngs[hkey] = url
            if "/soldiersettexture/" in kl:
                sub = kl.split("/soldiersettexture/", 1)[1]
                self._set_bg_by_rel[sub] = url
                bn = sub.rsplit("/", 1)[-1]
                self._set_bg_by_norm[_norm(bn)] = url
                # Also index without faction prefix (e.g. ger_stormchaser -> stormchaser, us_wildeagle -> wildeagle)
                stripped_fac = re.sub(r"^(?:ger|uk|us|jpn|fra|ita)_", "", bn)
                if stripped_fac:
                    self._set_bg_by_norm.setdefault(_norm(stripped_fac), url)
            elif "/soldiercamoicons/" in kl and url.endswith(".png"):
                sub = kl.split("/soldiercamoicons/", 1)[1]
                bn = sub.rsplit("/", 1)[-1]
                self._set_bg_by_norm.setdefault(_norm(bn), url)
                stripped_fac = re.sub(r"^(?:ger|uk|us|jpn|fra|ita)_(?:po_)?", "", bn)
                if stripped_fac and not stripped_fac.startswith("cur_"):
                    self._set_bg_by_norm.setdefault(_norm(stripped_fac), url)

        buckets = self.db.get("metaBuckets") or {}
        self._primary_meta = buckets.get("primary") or []
        self._sidearm_meta = buckets.get("sidearm") or []
        self._melee_meta = buckets.get("melee") or []
        self._gadget_meta = buckets.get("gadget") or []
        self._sight_meta = buckets.get("sight") or []

        for sp in buckets.get("spec") or []:
            nm = _clean_text(sp.get("name", ""))
            if not nm:
                continue
            tid = (sp.get("telemetryId") or "").strip()
            if tid:
                # Keep first or prefer entries with non-empty desc
                if tid not in self._spec_by_tid or (sp.get("desc") and not self._spec_by_tid[tid].get("desc")):
                    self._spec_by_tid[tid] = sp
                self._spec_by_tid[_norm(tid)] = sp
            ip = sp.get("imagePath") or ""
            if ip:
                bn = ip.rsplit("/", 1)[-1]
                self._spec_by_img_norm[_norm(bn)] = sp

        for ws in self.db.get("weaponStats") or []:
            src = (ws.get("source") or "").lower()
            if "sidearm" in src:
                self._weapon_stats_sidearm.append(ws)
            else:
                self._weapon_stats_primary.append(ws)

        # Split vehicle descriptions vs vehicle accessories (note BFV typo 'accesory' in stuka!)
        seen_vacc: set[tuple[str, str, str]] = set()
        for item in buckets.get("vehicle") or []:
            t = item.get("type", "")
            if t == "UIVehicleDescription":
                self._vehicle_descs.append(item)
            elif t == "UIVehicleLargeWeaponDescription":
                k = ((item.get("source") or "").lower(), (item.get("telemetryId") or "").lower(), item.get("name") or "")
                if k not in seen_vacc:
                    seen_vacc.add(k)
                    self._vehicle_accs.append(item)
        for item in buckets.get("vehicleAccessory") or []:
            k = ((item.get("source") or "").lower(), (item.get("telemetryId") or "").lower(), item.get("name") or "")
            if k not in seen_vacc:
                seen_vacc.add(k)
                self._vehicle_accs.append(item)

        # Also merge vehicle_exact_map.json (ensures Stuka 40 accessories are always present)
        vem_path = self.app_dir / "vehicle_exact_map.json"
        if vem_path.exists():
            try:
                vem = json.loads(vem_path.read_text(encoding="utf-8", errors="replace"))
                for item in vem.get("stukaAccessories") or []:
                    k = ((item.get("source") or "").lower(), (item.get("telemetryId") or "").lower(), item.get("name") or "")
                    if k not in seen_vacc:
                        seen_vacc.add(k)
                        self._vehicle_accs.append(item)
            except Exception:
                pass

        self._vehicle_stats = self.db.get("vehicleStats") or []

        # Characters / Heroes / Outfits
        for item in buckets.get("character") or []:
            t = item.get("type", "")
            tid = (item.get("telemetryId") or "").strip()
            if t == "UISoldierBodyDescription" and tid:
                self._soldier_bodies[tid.lower()] = item
            elif t == "UIHeroDescription":
                if tid:
                    self._heroes[tid.lower()] = item
                nm_h = _clean_text(item.get("name", ""))
                if nm_h:
                    self._heroes[nm_h.lower()] = item
            elif t == "UIAppearanceDescription":
                self._appearances.append(item)
                if tid:
                    self._appearance_by_tid[tid.lower()] = item
                stem = re.sub(r"_MetaData$", "", tid, flags=re.I)
                stem_low = stem.lower()
                if stem_low and (stem_low not in self._appearance_by_exact or (item.get("name") and not self._appearance_by_exact[stem_low].get("name"))):
                    self._appearance_by_exact[stem_low] = item
                # Gender-stripped variant key: e.g. WW2_GER_Torso_01_M_E1 -> ww2_ger_torso_01_e1
                gless = re.sub(r"_(?:m|f)(?=_|$)", "", stem_low)
                if gless and (gless not in self._appearance_by_genderless or (item.get("name") and not self._appearance_by_genderless[gless].get("name"))):
                    self._appearance_by_genderless[gless] = item
                # Base code fallback: prefer plain base entry (without _E1/_E2/_Burnt/_PreOrder/_Survivalist) over variants!
                m = re.match(r"^(WW2_[A-Z]+_(?:Headgear|Torso|Legs|Hair)_\d+[A-Za-z]?)(.*)$", stem, re.I)
                if m:
                    code = m.group(1).lower()
                    tail = re.sub(r"^_(?:m|f)(?=_|$)", "", (m.group(2) or "").lower())
                    is_plain = (tail == "" or tail in ("_b1", "_c1"))
                    prev = self._appearance_by_code.get(code)
                    if prev is None:
                        self._appearance_by_code[code] = item
                    elif is_plain and item.get("name"):
                        # Overwrite earlier variant entry with the true base set name (e.g. 掘墓人 over 哈迪斯)
                        self._appearance_by_code[code] = item
                self._appearance_by_norm[_norm(stem)] = item
            elif t == "UIAppearanceVariantDescription":
                self._appearance_variants.append(item)
                stem = re.sub(r"_MetaData$", "", tid, flags=re.I)
                self._variant_by_key[_norm(stem)] = item

        self._skin_sets = {k.lower(): v for k, v in (self.db.get("skinSets") or {}).items()}
        self._spec_trees = {k.lower(): v for k, v in (self.db.get("specTrees") or {}).items()}
        self._all_kits = self.db.get("allKits") or {}
        self._all_chars = self.db.get("allChars") or {}

    @property
    def all_kits(self) -> dict[str, dict]:
        return self._all_kits

    @property
    def all_chars(self) -> dict[str, dict]:
        return self._all_chars

    def resolve_image(self, image_path: str | None) -> str | None:
        if not image_path:
            return None
        key = image_path.strip().replace("\\", "/").lower()
        for ext in (".svg", ".png"):
            if key.endswith(ext):
                key = key[:-4]
        if key in self.exported_images:
            url = self.exported_images[key]
            if "placeholder" not in url.lower():
                return url
        # Try stripping leading Live/Pacific/ etc.
        if "/ui/" in key:
            sub = key[key.index("/ui/") + 1 :]
            if sub in self.exported_images and "placeholder" not in self.exported_images[sub].lower():
                return self.exported_images[sub]
        base = key.rsplit("/", 1)[-1]
        if base and base != "placeholder" and base in self.image_by_basename:
            return self.image_by_basename[base]
        return None

    def weapon_key_of(self, asset_path: str) -> str | None:
        parts = (asset_path or "").replace("\\", "/").lower().split("/")
        if len(parts) >= 4 and parts[0] == "gameplay" and parts[1] == "weapons":
            return f"{parts[2]}/{parts[3]}"
        return None

    def _candidate_norms_for_weapon(self, asset_path: str) -> list[str]:
        parts = (asset_path or "").replace("\\", "/").split("/")
        sn = parts[-1] if parts else ""
        folder = parts[-2] if len(parts) >= 2 else ""
        raw_cands = []
        for x in (re.sub(r"^U_", "", sn, flags=re.I), folder):
            if not x:
                continue
            nx = _norm(x)
            if nx and nx not in raw_cands:
                raw_cands.append(nx)
            for al in WEAPON_ALIASES.get(nx, []):
                if al not in raw_cands:
                    raw_cands.append(al)
        return raw_cands

    def _match_weapon_in_bucket(self, asset_path: str, bucket: list[dict]) -> dict | None:
        cands = self._candidate_norms_for_weapon(asset_path)
        if not cands:
            return None
        best = None
        best_score = 0
        for item in bucket:
            nm = _clean_text(item.get("name", ""))
            if not nm:
                continue
            tid_raw = item.get("telemetryId") or ""
            tid_clean = re.sub(r"^[A-Za-z0-9]+\s*-\s*", "", tid_raw)
            tid_n = _norm(tid_clean)
            tid_full_n = _norm(tid_raw)
            img_base = _norm((item.get("imagePath") or "").rsplit("/", 1)[-1])

            score = 0
            for idx, c in enumerate(cands):
                bonus = 10 if idx == 0 else (6 if idx == 1 else 4)
                if c == tid_n or c == tid_full_n:
                    score = max(score, 100 + bonus)
                elif img_base and c == img_base:
                    score = max(score, 95 + bonus)
                elif len(c) >= 4 and tid_n and (c in tid_n or tid_n in c):
                    # Penalize length mismatch to avoid e.g. M1 matching M1911
                    ratio = min(len(c), len(tid_n)) / max(len(c), len(tid_n))
                    if ratio >= 0.55:
                        score = max(score, int(70 * ratio) + bonus)
                elif len(c) >= 4 and img_base and (c in img_base or img_base in c):
                    ratio = min(len(c), len(img_base)) / max(len(c), len(img_base))
                    if ratio >= 0.55:
                        score = max(score, int(65 * ratio) + bonus)
            if score > best_score:
                best_score = score
                best = item
        return best if best_score >= 45 else None

    def _match_weapon_stats(self, asset_path: str, is_sidearm: bool, matched_meta: dict | None) -> dict | None:
        pool = self._weapon_stats_sidearm if is_sidearm else self._weapon_stats_primary
        cands = self._candidate_norms_for_weapon(asset_path)
        if matched_meta:
            mtid = _norm(re.sub(r"^[A-Za-z0-9]+\s*-\s*", "", matched_meta.get("telemetryId") or ""))
            if mtid and mtid not in cands:
                cands.insert(0, mtid)
            mimg = _norm((matched_meta.get("imagePath") or "").rsplit("/", 1)[-1])
            if mimg and mimg not in cands:
                cands.append(mimg)

        best = None
        best_score = 0
        for ws in pool:
            tid_raw = ws.get("telemetryId") or ""
            tid_clean = re.sub(r"^[A-Za-z0-9]+\s*-\s*", "", tid_raw)
            tid_n = _norm(tid_clean)
            score = 0
            for idx, c in enumerate(cands):
                bonus = 10 if idx == 0 else (5 if idx == 1 else 2)
                if c == tid_n:
                    score = max(score, 100 + bonus)
                elif len(c) >= 4 and tid_n and (c in tid_n or tid_n in c):
                    ratio = min(len(c), len(tid_n)) / max(len(c), len(tid_n))
                    if ratio >= 0.58:
                        score = max(score, int(75 * ratio) + bonus)
            if score > best_score:
                best_score = score
                best = ws
        if best and best_score >= 45:
            return best
        return None

    def _match_gadget(self, asset_path: str) -> dict | None:
        sn = nz.short_name(asset_path)
        sn_low = sn.lower()
        parts = (asset_path or "").replace("\\", "/").split("/")
        folder = parts[-2] if len(parts) >= 2 else ""

        # Normalize strip class suffixes (_Assault, _Medic, _Support, _Recon, _MP)
        sn_strip = re.sub(r"^U_", "", sn, flags=re.I)
        sn_strip = re.sub(r"_(Assault|Medic|Support|Recon|MP|Shared)$", "", sn_strip, flags=re.I)

        cands = [_norm(folder), _norm(sn_strip), _norm(re.sub(r"^U_", "", sn, flags=re.I))]
        # Special BFV folder -> telemetryId hints
        fl = folder.lower()
        if "smine" in fl:
            cands.insert(0, "deployabletripwirefrag")
        elif "mk2frag" in fl:
            cands.insert(0, "grenadeantipersonalfragfuseus")
        elif "type97grenade" in fl:
            cands.insert(0, "grenadeantipersonalfragfusejpn")
        elif "throwing_blade_kunai" in fl:
            cands.insert(0, "throwingbladekunai")
        elif "throwing_blade" in fl:
            cands.insert(0, "throwingblademp")
        elif "firecracker" in fl or "m80" in sn_low:
            cands.insert(0, "m80firecracker")
        elif "hawkins" in fl:
            cands.insert(0, "hawkinsgrenade")
        elif "type99_mine" in fl:
            cands.insert(0, "type99mine")
        elif "lungemine" in fl:
            cands.insert(0, "deployablelungemine")
        elif "m1a1_bazooka" in fl:
            cands.insert(0, "launcherantitankrocketfrag04")
        elif "rmn50" in fl:
            cands.insert(0, "launcherantipersonalrmn50frag")
        elif "antitank_pistol_frag" in fl and "antipersonal" in sn_low:
            cands.insert(0, "launcherantipersonalpistolfrag")
        elif "antipersonal_pistol_fire" in fl:
            cands.insert(0, "launcherantipersonalpistolfire")
        elif "antitank_rocket_frag_03" in fl or "piat" in sn_low:
            cands.insert(0, "launchersantitankrocketfrag03")
        elif "antitank_rocket_frag_01" in fl or "panzerfaust" in sn_low:
            cands.insert(0, "launcherantitankrocketfrag01")
        elif "spottingscope" in fl:
            cands.insert(0, "intelspottingscope")
        elif "sniperdecoy" in fl or "helmetdecoy" in sn_low:
            cands.insert(0, "intelsniperdecoy")

        best = None
        best_score = 0
        for g in self._gadget_meta:
            nm = _clean_text(g.get("name", ""))
            if not nm:
                continue
            if g.get("source") == "uisponlygadgetmetadata":
                # Deprioritize single-player duplicates
                sp_penalty = -15
            else:
                sp_penalty = 0
            tid_n = _norm(g.get("telemetryId") or "")
            img_n = _norm((g.get("imagePath") or "").rsplit("/", 1)[-1])
            score = 0
            for idx, c in enumerate(cands):
                if not c:
                    continue
                bonus = 12 if idx == 0 else (6 if idx == 1 else 2)
                if c == tid_n:
                    score = max(score, 100 + bonus + sp_penalty)
                elif img_n and c == img_n:
                    score = max(score, 90 + bonus + sp_penalty)
                elif len(c) >= 5 and tid_n and (c in tid_n or tid_n in c):
                    ratio = min(len(c), len(tid_n)) / max(len(c), len(tid_n))
                    if ratio >= 0.5:
                        score = max(score, int(75 * ratio) + bonus + sp_penalty)
            if score > best_score:
                best_score = score
                best = g

        if best and best_score >= 45:
            return best
        # Manual fallback for BuildTool etc.
        if sn_low in GADGET_MANUAL_ZH:
            nm, desc = GADGET_MANUAL_ZH[sn_low]
            return {"name": nm, "desc": desc, "imagePath": ""}
        for k, (nm, desc) in GADGET_MANUAL_ZH.items():
            if sn_low.startswith(k):
                return {"name": nm, "desc": desc, "imagePath": ""}
        return None

    def resolve_sight(self, rel_path: str) -> dict:
        sn = nz.short_name(rel_path).lower()
        fam = "iron"
        match_tid = "Sight - Iron Sights"

        if "infrared" in sn or "m3carbine_sight" in sn:
            fam, match_tid = "infrared", "Sight - Infrared"
        elif "unertl" in sn:
            fam, match_tid = "longscope", "Sight - Unertl"
        elif "no32" in sn:
            fam, match_tid = "longscope", "Sight - No.32"
        elif "longscope" in sn or "longrangescope" in sn or "longrangesight" in sn or "zf39" in sn:
            fam, match_tid = "longscope", "Sight - ZF39 - Long Range Scope - 6X"
        elif "zfg42" in sn:
            fam, match_tid = "mediumscope", "Sight - ZFG42"
        elif "m84" in sn:
            fam, match_tid = "mediumscope", "Sight - M84 - Medium Range - 3X"
        elif "zf41" in sn:
            fam, match_tid = "zf41", "Sight - ZF41 - Short Range - 2X"
        elif "mediumscope" in sn or "mediumsight" in sn or "zf4" in sn or "_pu_" in sn or "scope_3x" in sn:
            fam, match_tid = "mediumscope", "Sight - ZF4"
        elif "aperture" in sn or "diopter" in sn:
            fam, match_tid = "aperture", "Sight - Aperture"
        elif "aasight" in sn or "aa_sight" in sn or "_aa_" in sn or "extrasight" in sn:
            fam, match_tid = "aa", "Sight - AA"
        elif "nydar" in sn:
            fam, match_tid = "nydar", "Sight - Nydar"
        elif "reflex" in sn or "relflex" in sn or "reflector" in sn:
            fam, match_tid = "reflex", "Sight - Reflector"
        elif "lattey" in sn or "lense" in sn or "lens" in sn:
            fam, match_tid = "lattey", "Sight - Lattey"
        elif "buckhorn" in sn:
            fam, match_tid = "buckhorn", "Sight - Buckhorn"
        elif "rib" in sn:
            fam, match_tid = "rib", "Sight - Rib"
        elif "integral" in sn or "k31_43_sights" in sn:
            fam, match_tid = "mediumscope", "Sight - Integral "

        meta = None
        for s in self._sight_meta:
            if (s.get("telemetryId") or "").strip().lower() == match_tid.strip().lower():
                meta = s
                break

        zoom = (meta.get("zoom") if meta else "") or ""
        name = _clean_text(meta.get("name", "")) if meta else nz.translate_sight(rel_path)
        label = f"{zoom} {name}".strip() if zoom and zoom not in name else (name or nz.translate_sight(rel_path))
        reticle_url = self.resolve_image(meta.get("reticlePath")) if meta else None
        desc = SIGHT_TACTICAL_HINTS.get(fam, "")
        return {
            "rel": rel_path,
            "short": nz.short_name(rel_path),
            "label": label,
            "name": name,
            "zoom": zoom,
            "desc": desc,
            "reticleUrl": reticle_url,
        }

    def resolve_skin(self, skin_key: str) -> dict:
        low = (skin_key or "").lower()
        ss = self._skin_sets.get(low)
        # Try stripping _tierN or matching base skin set
        if not ss and "_" in low:
            ss = self._skin_sets.get(low.split("_", 1)[0])
        if not ss:
            # Check normalized match against skinSets keys
            ln = _norm(low)
            for k, v in self._skin_sets.items():
                if _norm(k) == ln:
                    ss = v
                    break

        label = _clean_text(ss.get("name", "")) if ss else ""
        if not label:
            label = nz.translate_skin(skin_key)
        img_url = self.resolve_image(ss.get("imagePath")) if ss else None
        if not img_url:
            # Direct probe in exported weaponsets textures
            for cand in (
                f"ui/textures/metadata/weaponsets/{low}",
                f"ui/textures/metadata/weaponsets/{low}_set",
                f"ui/textures/metadata/weaponsets/pacific/{low}",
                f"ui/textures/metadata/weaponsets/pacific/{low}_set",
            ):
                img_url = self.resolve_image(cand)
                if img_url:
                    break
        return {
            "key": skin_key,
            "label": label,
            "imageUrl": img_url,
        }

    def _resolve_spec_node_meta(self, debug_id: str) -> dict:
        dl = (debug_id or "").lower()
        cands = SPEC_DEBUG_MAP.get(dl, [])
        for c in cands:
            if c in self._spec_by_tid:
                return self._spec_by_tid[c]
            cn = _norm(c)
            if cn in self._spec_by_tid:
                return self._spec_by_tid[cn]
        # Strip U_Spec_ and match
        stripped = _norm(re.sub(r"^u_spec_", "", dl))
        if stripped in self._spec_by_tid:
            return self._spec_by_tid[stripped]
        for k, v in self._spec_by_img_norm.items():
            if stripped and stripped in k:
                return v
        return {}

    def resolve_spec_tree(self, wkey: str | None, weapon_stats: dict | None) -> list[dict]:
        if not wkey or wkey.lower() not in self._spec_trees:
            return []
        tree = self._spec_trees[wkey.lower()]
        mods_by_guid: dict[str, list[dict]] = {}
        if weapon_stats:
            for m in weapon_stats.get("modifiers") or []:
                ug = (m.get("unlockGuid") or "").lower()
                if ug:
                    mods_by_guid.setdefault(ug, []).append(
                        {
                            "statName": m.get("statName", ""),
                            "op": m.get("op", ""),
                            "value": m.get("value", 0),
                        }
                    )

        out = []
        for n in tree.get("nodes") or []:
            ug = (n.get("unlockGuid") or "").lower()
            upath = n.get("unlockPath") or ""
            did = n.get("debugId") or ""
            meta = self._resolve_spec_node_meta(did)
            name = _clean_text(meta.get("name", "")) or re.sub(r"^U_Spec_", "", did)
            desc = _clean_text(meta.get("desc", ""))
            img_url = self.resolve_image(meta.get("imagePath"))
            token = f"{ug}|{upath}" if upath else ug
            out.append(
                {
                    "index": n.get("index", 0),
                    "tier": n.get("tier", 0),
                    "col": n.get("col", 0),
                    "parents": n.get("parents") or [],
                    "unlockGuid": ug,
                    "unlockPath": upath,
                    "token": token,
                    "name": name,
                    "desc": desc,
                    "imageUrl": img_url,
                    "modifiers": mods_by_guid.get(ug, []),
                }
            )
        out.sort(key=lambda x: (x["tier"], x["col"], x["index"]))
        return out

    def resolve_weapon_full(self, asset_path: str, slot: str, live_weapon_info: dict | None = None) -> dict:
        slot_s = str(slot)
        sn = nz.short_name(asset_path)
        wkey = self.weapon_key_of(asset_path)
        is_bolt = "/boltaction/" in (asset_path or "").lower()

        if slot_s == "0":
            meta = self._match_weapon_in_bucket(asset_path, self._primary_meta)
            wstats = self._match_weapon_stats(asset_path, False, meta)
        elif slot_s == "1":
            meta = self._match_weapon_in_bucket(asset_path, self._sidearm_meta)
            wstats = self._match_weapon_stats(asset_path, True, meta)
        elif slot_s == "7":
            meta = self._match_weapon_in_bucket(asset_path, self._melee_meta)
            wstats = None
        else:
            meta = self._match_gadget(asset_path)
            wstats = None

        label = _clean_text(meta.get("name", "")) if meta else ""
        if not label:
            label = nz.translate_weapon(asset_path)
        desc = _clean_text(meta.get("desc", "")) if meta else ""
        img_url = self.resolve_image(meta.get("imagePath")) if meta else None
        if not img_url and slot_s in ("0", "1"):
            for c in self._candidate_norms_for_weapon(asset_path):
                if c in self.image_by_basename:
                    img_url = self.image_by_basename[c]
                    break
        if not img_url and slot_s == "6":
            if "impact" in asset_path.lower() or "frag" in asset_path.lower():
                img_url = self.resolve_image("ui/images/metadata/gadget/grenade/grenade_antipersonal_fraggrenade_us")

        stats_out = None
        if wstats:
            stats_out = {
                "damage": wstats.get("damage", 0),
                "accuracy": wstats.get("accuracy", 0),
                "hipFire": wstats.get("hipFire", 0),
                "control": wstats.get("control", 0),
                "rpm": wstats.get("rpm", 0),
                "ammoMag": wstats.get("ammoMag", 0),
                "ammoTotal": wstats.get("ammoTotal", 0),
            }

        res: dict[str, Any] = {
            "name": asset_path,
            "short": sn,
            "wkey": wkey,
            "label": label,
            "desc": desc,
            "imageUrl": img_url,
            "isBoltAction": is_bolt,
        }
        if stats_out:
            res["stats"] = stats_out

        # For primary weapons (slot 0), include sights, skins, per-part mix-and-match, and 4-tier spec tree
        if slot_s == "0":
            wp_info = self.weapon_parts.get(wkey or "") or {}
            # Build sights: ALWAYS union weapon_parts sights + live sights so stale partial dumps never hide optics
            live_loaded_map: dict[str, bool] = {}
            live_rels: list[str] = []
            if live_weapon_info:
                for s in live_weapon_info.get("sights") or []:
                    srel = s.get("rel", "")
                    if not srel:
                        continue
                    skey = srel.lower()
                    live_loaded_map[skey] = live_loaded_map.get(skey, False) or bool(s.get("loaded", True))
                    live_rels.append(srel)

            raw_sights: list[str] = []
            seen_srel: set[str] = set()
            for rel in list(wp_info.get("sights") or []) + live_rels:
                if not rel:
                    continue
                rl = rel.lower()
                # Skip plain default iron frontsight duplicates (already covered by "默认原厂瞄具")
                if "frontsight_01" in rl or "frontsight_02" in rl or rl.endswith("frontsight_default_unlock"):
                    continue
                if rl not in seen_srel:
                    seen_srel.add(rl)
                    raw_sights.append(rel)

            sights_out = []
            for rel in raw_sights:
                sdec = self.resolve_sight(rel)
                sdec["loaded"] = live_loaded_map.get(rel.lower(), True)
                sights_out.append(sdec)

            # Drop unloaded leftover *_rearsight_* entries when the weapon already has working optics
            if any(s["loaded"] for s in sights_out):
                sights_out = [s for s in sights_out if s["loaded"] or "rearsight" not in s["rel"].lower()]

            wp_skins = wp_info.get("skins") or []
            wp_skins_list = sorted(wp_skins.keys()) if isinstance(wp_skins, dict) else list(wp_skins)
            raw_skins = (live_weapon_info.get("skins") or []) if live_weapon_info and live_weapon_info.get("skins") else wp_skins_list
            skins_out = [self.resolve_skin(sk) for sk in raw_skins]

            # Per-part customization slots
            part_slots_out = []
            raw_ps = wp_info.get("partSlots") or {}
            # Consistent tactical slot ordering
            slot_order = ["receiver", "stock", "handguard", "barrel", "magazine", "muzzle", "frontsight", "grip", "pumphandle", "handle", "bipod"]
            ordered_keys = [k for k in slot_order if k in raw_ps] + sorted(k for k in raw_ps if k not in slot_order)
            for pslot in ordered_keys:
                pmap = raw_ps.get(pslot) or {}
                if len(pmap) <= 1 and "default" in pmap:
                    continue
                opts = []
                for sk in sorted(pmap.keys()):
                    smeta = self.resolve_skin(sk) if sk != "default" else {"key": "default", "label": "默认原厂部件", "imageUrl": None}
                    opts.append(
                        {
                            "skinKey": sk,
                            "label": smeta["label"],
                            "rel": pmap[sk],
                            "imageUrl": smeta["imageUrl"],
                        }
                    )
                if opts:
                    part_slots_out.append(
                        {
                            "slot": pslot,
                            "labelZh": PART_SLOT_ZH.get(pslot.lower(), pslot),
                            "options": opts,
                        }
                    )

            res["sightsLoaded"] = live_weapon_info.get("sightsLoaded", len(sights_out)) if live_weapon_info else len(sights_out)
            res["sights"] = sights_out
            res["skins"] = skins_out
            res["partSlots"] = part_slots_out
            res["specTree"] = self.resolve_spec_tree(wkey, wstats)

        return res

    def resolve_character(self, char_path: str) -> dict:
        sn = nz.short_name(char_path)
        sn_low = sn.lower()

        # Check Elite / Hero first
        if sn_low in ELITE_CODE_TO_HERO:
            hero_tid, png_key = ELITE_CODE_TO_HERO[sn_low]
            hmeta = self._heroes.get(hero_tid.lower()) or {}
            zh_name = _clean_text(hmeta.get("name", ""))
            desc = _clean_text(hmeta.get("desc", ""))
            label = f"精英 · {zh_name}" if zh_name else nz.translate_character(char_path)[0]
            img_url = self._hero_pngs.get(png_key)
            return {"name": char_path, "label": label, "desc": desc, "isElite": True, "imageUrl": img_url}

        # Check regular soldier body official Chinese name (e.g. CD_Allies_Female_01 -> 琼)
        bmeta = self._soldier_bodies.get(sn_low)
        fallback_label, is_elite = nz.translate_character(char_path)
        if bmeta:
            official_nm = _clean_text(bmeta.get("name", ""))
            if official_nm:
                # Include gender/number tag subtly so users recognize e.g. "琼 (英军女兵 #01)"
                m = re.match(r"CD_([A-Za-z]+)_(Male|Female)_(\d+)", sn)
                if m:
                    gzh = "女" if m.group(2) == "Female" else "男"
                    label = f"{official_nm} ({gzh}#{m.group(3)})"
                else:
                    label = official_nm
                return {"name": char_path, "label": label, "desc": "", "isElite": is_elite, "imageUrl": None}

        return {"name": char_path, "label": fallback_label, "desc": "", "isElite": is_elite, "imageUrl": None}

    def _resolve_patch_set_meta(self, stem: str) -> tuple[dict | None, str]:
        """Resolve Patch 6.0/7.0 shared-set outfits (GER 13..24, UK 13..15, US 09..22, JPN 07..10, Christmas, Halloween)."""
        sl = stem.lower()
        # Christmas 2019 sets
        cm = re.match(r"^ww2_(ger|uk|us|jpn)_christmas", sl)
        if cm:
            fac = cm.group(1).upper()
            hit = self._appearance_by_tid.get(f"{fac.lower()}_items_christmas_2019")
            if hit:
                return hit, "圣诞"
        # Halloween sets
        hm = re.match(r"^ww2_(ger|uk)_halloween", sl)
        if hm:
            fac = hm.group(1).lower()
            for suffix in ("headgear_01_m_metadata", "torso_01_m_metadata", "legs_01_m_metadata"):
                hit = self._appearance_by_tid.get(f"ww2_{fac}_halloween{suffix}")
                if hit:
                    return hit, "万圣节"
        # Patch 6.0/7.0 numbered sets (Headgear / Torso / Legs)
        pm = re.match(r"^ww2_(ger|uk|us|jpn)_(headgear|torso|legs)_(\d+)(?:_[mf])?(?:_(e1|r1|b1|c1))?", sl)
        if pm:
            fac = pm.group(1).upper()
            part = pm.group(2).lower()
            num = int(pm.group(3))
            tier = (pm.group(4) or "").upper()
            kind = "HG" if part == "headgear" else "SET"
            tkey = tier if tier in ("R1", "E1") else ""
            tid = PATCH_SET_TELEMETRY_MAP.get((fac, kind, num, tkey)) or PATCH_SET_TELEMETRY_MAP.get((fac, kind, num, ""))
            if tid:
                hit = self._appearance_by_tid.get(tid.lower())
                if hit:
                    return hit, ""
        return None, ""

    def _resolve_outfit_bg(self, img_path: str | None, rarity: str) -> str | None:
        """Find matching official 256x256 full-color Armory backdrop (soldiersettexture / soldiercamoicons)."""
        ip = (img_path or "").strip().replace("\\", "/").lower()
        if "/soldiersetsicons/" in ip:
            sub = ip.split("/soldiersetsicons/", 1)[1]
            # Strip soldiervisual_ / soldier_visual_ from filename
            parts = sub.split("/")
            bn = re.sub(r"^soldier_?visual_", "", parts[-1])
            rel_cand = "/".join(parts[:-1] + [bn]) if len(parts) > 1 else bn
            if rel_cand in self._set_bg_by_rel:
                return self._set_bg_by_rel[rel_cand]
            # Try pacific/6.0/ww2_us_09_c1 vs _b1 / _c variants
            bn_norm = _norm(bn)
            if bn_norm in self._set_bg_by_norm:
                return self._set_bg_by_norm[bn_norm]
            # Try swapping _b1 <-> _c1 or dropping trailing 1
            for alt in (
                re.sub(r"_b1$", "_c1", rel_cand),
                re.sub(r"_c1$", "_b1", rel_cand),
                re.sub(r"_([cre])1$", r"_\1", rel_cand),
                re.sub(r"_([cre])$", r"_\g<1>1", rel_cand),
                re.sub(r"_(?:c1|r1|e1|b1)$", "", rel_cand),
            ):
                if alt in self._set_bg_by_rel:
                    return self._set_bg_by_rel[alt]
                an = _norm(alt.rsplit("/", 1)[-1])
                if an in self._set_bg_by_norm:
                    return self._set_bg_by_norm[an]
            if "hairstyle" in ip:
                return self._set_bg_by_rel.get("hairstyles/hairstyle_genericbg")
            if "headgear_rarity_icon" in ip:
                rk = (rarity or "Common").lower()
                if rk == "legendary":
                    rk = "epic"
                return self._set_bg_by_rel.get(f"headgear_rarity_icons/headgear_icon_{rk}") or self._set_bg_by_rel.get("headgear_rarity_icons/headgear_icon_common")
        # Default subtle rarity/camo backdrop fallback
        rk = (rarity or "").lower()
        if rk in ("epic", "legendary"):
            return self._set_bg_by_rel.get("headgear_rarity_icons/headgear_icon_epic")
        if rk == "rare":
            return self._set_bg_by_rel.get("headgear_rarity_icons/headgear_icon_rare")
        if rk == "uncommon":
            return self._set_bg_by_rel.get("headgear_rarity_icons/headgear_icon_uncommon")
        return self._set_bg_by_norm.get("curdefault")

    def resolve_outfit_item(self, item_path: str) -> dict:
        sn = nz.short_name(item_path)
        stem = re.sub(r"^PF_", "", sn, flags=re.I)
        sl = stem.lower()
        gless = re.sub(r"_(?:m|f)(?=_|$)", "", sl)

        # Look up exact CatalogData rarity if available
        cat_info = self._outfit_exact_map.get(item_path.lower()) or {}
        rarity = cat_info.get("rarity", "")
        rarity_zh = RARITY_ZH.get(rarity, "")

        # 1. Exact variant match -> 2. Gender-stripped exact variant match -> 3. Patch 6.0/7.0 set map -> 4. Base code fallback
        matched = None
        exact_hit = False
        extra_tag = ""

        for cand_key in (sl, re.sub(r"_b1$", "", sl)):
            if cand_key in self._appearance_by_exact:
                matched = self._appearance_by_exact[cand_key]
                exact_hit = True
                break
        if not matched:
            for cand_key in (gless, re.sub(r"_b1$", "", gless)):
                if cand_key in self._appearance_by_genderless:
                    matched = self._appearance_by_genderless[cand_key]
                    exact_hit = True
                    break
        if not matched:
            matched, extra_tag = self._resolve_patch_set_meta(stem)
            if matched:
                exact_hit = True
        if not matched:
            # Handle hair items where e.g. WW2_UK_Hair_07_F matches _appearance_by_exact or base
            m = re.match(r"^(WW2_[A-Z]+_(?:Headgear|Torso|Legs|Hair)_\d+[A-Za-z]?)", stem, re.I)
            if m:
                matched = self._appearance_by_code.get(m.group(1).lower())
        if not matched:
            matched = self._appearance_by_norm.get(_norm(stem))

        # Facepaint / variant color suffix
        variant_label = ""
        variant_img = None
        fp_m = re.search(r"(spo_facepaint_[a-z0-9_]+|dakar_facepaint_[a-z0-9_]+)", sl)
        if fp_m:
            fp_code = _norm(fp_m.group(1))
            for vk, vitem in self._variant_by_key.items():
                if fp_code in vk or vk in fp_code:
                    variant_label = _clean_text(vitem.get("name", ""))
                    variant_img = self.resolve_image(vitem.get("imagePath"))
                    break
            if not variant_img:
                variant_img = self.resolve_image(f"ui/images/metadata/facepaintcamoicons/{fp_m.group(1)}")

        # Descriptive tags only when NOT already implied by an exact variant match
        tag_map = [
            ("bloodndirt", "战损血污"),
            ("gasmask", "防毒面具"),
            ("goggles", "风镜"),
            ("firestarter", "纵火狂"),
            ("net", "盔网"),
            ("scrim", "伪装网"),
            ("hair", "发型"),
            ("desert", "沙漠"),
            ("winter", "雪地"),
            ("woodland", "丛林"),
        ]
        tags = [zh for kw, zh in tag_map if kw in sl]
        if extra_tag and extra_tag not in tags:
            tags.insert(0, extra_tag)

        if matched:
            base_nm = _clean_text(matched.get("name", ""))
            if base_nm.lower() in FOREIGN_HELMET_ANNOT:
                base_nm = FOREIGN_HELMET_ANNOT[base_nm.lower()]
            raw_img_path = matched.get("imagePath")
            img_url = self.resolve_image(raw_img_path) or variant_img
            bg_url = self._resolve_outfit_bg(raw_img_path, rarity)
            suffix_parts = []
            if variant_label:
                suffix_parts.append(variant_label)
            for t in tags:
                if t not in base_nm and t not in suffix_parts:
                    suffix_parts.append(t)
            if not exact_hit:
                tier_m = re.search(r"_([CUREB]\d+)(?:_|$)", stem, re.I)
                if tier_m:
                    suffix_parts.append(tier_m.group(1).upper())
            if rarity_zh and rarity_zh in ("史诗", "传奇") and rarity_zh not in suffix_parts:
                suffix_parts.append(rarity_zh)
            label = f"{base_nm} ({'·'.join(suffix_parts[:2])})" if suffix_parts else base_nm
            return {"name": item_path, "label": label, "imageUrl": img_url, "bgImageUrl": bg_url, "rarity": rarity}

        # Elite hero outfits (in case inspected outside hero bio)
        for hero_kw, hero_zh in [
            ("seamus", "西莫斯专属"),
            ("laura", "汉娜专属"),
            ("jack", "杰克专属"),
            ("horst", "恩斯特专属"),
            ("wilhelm", "威尔海姆专属"),
            ("elitehead", "精英专属面部"),
            ("eliteheadgear", "精英专属头饰"),
            ("elitetorso", "精英专属上衣"),
            ("elitelegs", "精英专属裤子"),
        ]:
            if hero_kw in sl:
                return {"name": item_path, "label": f"精英 · {hero_zh}", "imageUrl": variant_img, "bgImageUrl": None, "rarity": "Epic"}

        # Fallback for Head base items (PF_Head_US_Female_01...)
        if sl.startswith("head_"):
            default_fp_img = self.resolve_image("ui/images/metadata/facepaintcamoicons/facepaint_common_brown")
            if variant_label:
                label = f"面部涂装 · {variant_label}"
                img = variant_img or default_fp_img
            elif "bloodndirt" in sl:
                label = "面部 · 战损泥污"
                img = self.resolve_image("ui/images/metadata/facepaintcamoicons/facepaint_epic_brown") or default_fp_img
            elif "facepaint_dev" in sl:
                label = "面部油彩 · 战术迷彩"
                img = variant_img or default_fp_img
            elif "facepaint" in sl:
                fp_tail = re.sub(r".*facepaint_?", "", stem, flags=re.I)
                label = f"面部油彩 · {fp_tail}"
                img = variant_img or default_fp_img
            else:
                label = "标准面部"
                img = self.resolve_image("ui/images/metadata/noselection")
            return {"name": item_path, "label": label, "imageUrl": img, "bgImageUrl": None, "rarity": rarity}

        return {"name": item_path, "label": nz.translate_outfit_item(item_path), "imageUrl": variant_img, "bgImageUrl": None, "rarity": rarity}

    def resolve_vehicle(self, veh_raw: dict) -> dict:
        vid = veh_raw["id"]
        vid_low = vid.lower()
        vcat = (veh_raw.get("category") or "tank").lower()
        cands = VEHICLE_ID_ALIASES.get(vid_low, [_norm(vid)])

        # 1. Match UIVehicleDescription (strongly prefer non-dakar)
        best_desc = None
        best_score = 0
        for vd in self._vehicle_descs:
            nm = _clean_text(vd.get("name", ""))
            if not nm:
                continue
            tid_n = _norm(vd.get("telemetryId") or "")
            dakar_pen = -30 if "dakar" in (vd.get("source") or "").lower() else 0
            score = 0
            for idx, c in enumerate(cands):
                bonus = 10 if idx == 0 else 4
                if c == tid_n:
                    score = max(score, 100 + bonus + dakar_pen)
                elif len(c) >= 3 and (c in tid_n or tid_n in c):
                    ratio = min(len(c), len(tid_n)) / max(len(c), len(tid_n))
                    score = max(score, int(75 * ratio) + bonus + dakar_pen)
            if score > best_score:
                best_score = score
                best_desc = vd

        # 2. Match vehicleStats
        best_stat = None
        best_sscore = 0
        for vs in self._vehicle_stats:
            tid_n = _norm(vs.get("telemetryId") or "")
            score = 0
            for c in cands:
                if len(c) >= 3 and c in tid_n:
                    score = max(score, 80 + len(c))
            if score > best_sscore:
                best_sscore = score
                best_stat = vs

        # 3. Build strictly vehicle-scoped accessory pools (separated into skins vs combat!)
        src_hints = VEHICLE_ACC_SOURCE_HINTS.get(vid_low, [_norm(vid)])
        scoped_all = [
            a for a in self._vehicle_accs
            if any(h in (a.get("source") or "").lower() for h in src_hints)
        ]

        def _is_dressing(a: dict) -> bool:
            return "DRESSING" in (a.get("telemetryId") or "").upper()

        def _is_skin_meta(a: dict) -> bool:
            tid_u = (a.get("telemetryId") or "").upper()
            ip_l = (a.get("imagePath") or "").lower()
            if "DRESSING" in tid_u:
                return False
            if "PAINT" in tid_u or "SKIN" in tid_u or "/vehicleskins/" in ip_l or "/vehiclerarities/" in ip_l:
                return True
            # Bf-109 special named paints whose telemetryIds omit the word PAINT
            if vid_low == "bf109" and any(k in tid_u for k in ("WW1", "WILDE SAU", "TA152", "NIGHT", "LOZENGE", "FUZZY", "FINLAND", "CROME")):
                return True
            return False

        scoped_skins = [a for a in scoped_all if _is_skin_meta(a)]
        scoped_combat = [a for a in scoped_all if not _is_skin_meta(a) and not _is_dressing(a)]

        # Same-category fallback pool ONLY for universal non-weapon/non-skin generic perks
        def _same_category_pool() -> list[dict]:
            out = []
            for a in self._vehicle_accs:
                src = (a.get("source") or "").lower()
                if "noseart" in src or "transportpaint" in src or "emplacement" in src or "stationary" in src:
                    continue
                is_air = "airplane" in src
                if (vcat == "aircraft") != is_air:
                    continue
                if _is_skin_meta(a) or _is_dressing(a):
                    continue
                out.append(a)
            return out

        same_cat_pool: list[dict] | None = None

        def _find_by_exact_tid(pool: list[dict], target_tid: str, want_name: str | None = None) -> dict | None:
            t_low = target_tid.strip().lower()
            for a in pool:
                if (a.get("telemetryId") or "").strip().lower() == t_low:
                    if want_name and _clean_text(a.get("name", "")) != want_name:
                        continue
                    return a
            # Second pass ignoring want_name
            for a in pool:
                if (a.get("telemetryId") or "").strip().lower() == t_low:
                    return a
            return None

        def _apply_skin_variant_prefix(token: str, label: str) -> str:
            t_low = token.lower()
            for (vkey, pref), tag in AIRCRAFT_SKIN_VARIANT_PREFIX.items():
                if vkey == vid_low and t_low.startswith(pref):
                    if not label.startswith(tag):
                        return tag + label
            return label

        def resolve_acc(token: str, kind: str) -> dict:
            tok_low = token.lower()

            # A. Custom structural / cut-content definitions (turrets, chassis, cut shells)
            if (vid_low, tok_low) in VEHICLE_CUSTOM_ACC_ZH:
                lbl, desc_c = VEHICLE_CUSTOM_ACC_ZH[(vid_low, tok_low)]
                # Try grabbing an authentic SVG icon from scoped_combat if matching name exists (e.g. crocodile APC)
                img_c = None
                if vid_low == "churchillcrocodile" and tok_low == "apc":
                    for a in scoped_combat:
                        if _clean_text(a.get("name", "")) == "被帽穿甲弹":
                            img_c = self.resolve_image(a.get("imagePath"))
                            break
                return {"token": token, "label": lbl, "desc": desc_c, "imageUrl": img_c}

            # B. Explicit per-vehicle skin mapping
            if kind == "skins" and (vid_low, tok_low) in VEHICLE_SKIN_TID_MAP:
                target_tid, lbl_ovr = VEHICLE_SKIN_TID_MAP[(vid_low, tok_low)]
                hit = _find_by_exact_tid(scoped_skins, target_tid, want_name=lbl_ovr) or _find_by_exact_tid(scoped_all, target_tid, want_name=lbl_ovr)
                if hit:
                    nm = lbl_ovr or _clean_text(hit.get("name", "")) or nz.translate_vehicle_token(token)
                    nm = _apply_skin_variant_prefix(token, nm)
                    desc = _clean_text(hit.get("desc", ""))
                    if best_desc and desc == _clean_text(best_desc.get("name", "")):
                        desc = ""
                    return {"token": token, "label": nm, "desc": desc, "imageUrl": self.resolve_image(hit.get("imagePath"))}
                if lbl_ovr:
                    return {"token": token, "label": _apply_skin_variant_prefix(token, lbl_ovr), "desc": "", "imageUrl": None}

            # C. Explicit per-vehicle combat/equipment/passive mapping
            if kind != "skins" and (vid_low, tok_low) in VEHICLE_COMBAT_TID_MAP:
                target_tid, lbl_ovr = VEHICLE_COMBAT_TID_MAP[(vid_low, tok_low)]
                hit = _find_by_exact_tid(scoped_combat, target_tid) if target_tid else None
                if hit:
                    nm = lbl_ovr or _clean_text(hit.get("name", "")) or nz.translate_vehicle_token(token)
                    desc = _clean_text(hit.get("desc", ""))
                    return {"token": token, "label": nm, "desc": desc, "imageUrl": self.resolve_image(hit.get("imagePath"))}
                if lbl_ovr:
                    return {"token": token, "label": lbl_ovr, "desc": "", "imageUrl": None}

            # D. Scoped fuzzy matching strictly inside this vehicle's OWN pool (skins vs combat separated!)
            t_norm = _veh_norm(token)
            # Strip skin variant prefix for tail matching (e.g. g2_finland -> finland, v1_rabaul -> rabaul)
            t_tail = _veh_norm(re.sub(
                r"^(paint|skin|chassis|turret|dressing|wp|eq|pa|mki|mkif|fbmkvi|fmkii|mkva|mkvb|g2|g6|b1|b2|a|c|v1|v2)_",
                "", token, flags=re.I
            ))

            def search_pool(pool: list[dict], strict_exact: bool = False) -> dict | None:
                b = None
                bs = 0
                for a in pool:
                    nm = _clean_text(a.get("name", ""))
                    if not nm or nm == "无":
                        continue
                    tid_raw = a.get("telemetryId") or ""
                    # Normalize telemetryId words and remove filler tokens like PAINT / SKIN / EQ / EQ1 / PRIMARY / SECONDARY / PASSIVE
                    words = tid_raw.split()
                    tid_cands = {_veh_norm(tid_raw)}
                    for skip in (1, 2, 3, 4):
                        if len(words) > skip:
                            tid_cands.add(_veh_norm(" ".join(words[skip:])))
                    # Strip PAINT/SKIN words for skin matching
                    if kind == "skins":
                        cleaned_words = [w for w in words if w.upper() not in ("PAINT", "SKIN")]
                        for skip in (0, 1, 2, 3):
                            if len(cleaned_words) > skip:
                                tid_cands.add(_veh_norm(" ".join(cleaned_words[skip:])))
                    img_base = _veh_norm((a.get("imagePath") or "").rsplit("/", 1)[-1])

                    # For variant-prefixed skins, boost entries whose telemetryId mentions the same variant
                    var_boost = 0
                    if kind == "skins":
                        tid_n_full = _veh_norm(tid_raw)
                        m_var = re.match(r"^(mki|mkif|fbmkvi|fmkii|mkva|mkvb|g2|g6|b1|b2|v1|v2)_", tok_low)
                        if m_var:
                            vtag = m_var.group(1)
                            if vtag in tid_n_full:
                                var_boost = 20
                            else:
                                var_boost = -10
                        elif tok_low.startswith("a_") and "ju88a" in tid_n_full:
                            var_boost = 20
                        elif tok_low.startswith("c_") and "ju88c" in tid_n_full:
                            var_boost = 20

                    kind_boost = 0
                    if kind == "weapons" and ("PRIMARY" in (a.get("category") or "") or "SECONDARY" in (a.get("category") or "")):
                        kind_boost = 6

                    sc = 0
                    for tn in tid_cands:
                        if not tn:
                            continue
                        if t_norm == tn:
                            sc = max(sc, 110 + var_boost + kind_boost)
                        elif t_tail and t_tail == tn:
                            sc = max(sc, 102 + var_boost + kind_boost)
                        elif not strict_exact and len(t_norm) >= 5 and (t_norm in tn or tn in t_norm):
                            ratio = min(len(t_norm), len(tn)) / max(len(t_norm), len(tn))
                            if ratio >= 0.62:
                                sc = max(sc, int(78 * ratio) + var_boost + kind_boost)
                        elif not strict_exact and t_tail and len(t_tail) >= 5 and (t_tail in tn or tn in t_tail):
                            ratio = min(len(t_tail), len(tn)) / max(len(t_tail), len(tn))
                            if ratio >= 0.68:
                                sc = max(sc, int(74 * ratio) + var_boost + kind_boost)
                    if not strict_exact and img_base:
                        if t_norm == img_base or (t_tail and t_tail == img_base):
                            sc = max(sc, 88 + var_boost + kind_boost)
                        elif len(t_norm) >= 6 and t_norm in img_base:
                            sc = max(sc, 66 + var_boost + kind_boost)

                    if sc > bs:
                        bs = sc
                        b = a
                min_sc = 95 if strict_exact else 52
                return b if bs >= min_sc else None

            if kind == "skins":
                hit = search_pool(scoped_skins, strict_exact=False)
            elif kind == "turrets":
                # Never fuzzy-match tank turrets against weapon/aircraft pools
                hit = search_pool(scoped_combat, strict_exact=True)
            else:
                hit = search_pool(scoped_combat, strict_exact=False)
                # ONLY allow same-category exact fallback for universal non-weapon perks/equipment!
                if not hit and tok_low in SHARED_GENERIC_TOKENS:
                    nonlocal same_cat_pool
                    if same_cat_pool is None:
                        same_cat_pool = _same_category_pool()
                    hit = search_pool(same_cat_pool, strict_exact=True)

            if hit:
                nm = _clean_text(hit.get("name", ""))
                desc = _clean_text(hit.get("desc", ""))
                if kind == "skins":
                    nm = _apply_skin_variant_prefix(token, nm)
                    if best_desc and desc == _clean_text(best_desc.get("name", "")):
                        desc = ""
                img = self.resolve_image(hit.get("imagePath"))
                return {"token": token, "label": nm or nz.translate_vehicle_token(token), "desc": desc, "imageUrl": img}
            return {"token": token, "label": nz.translate_vehicle_token(token), "desc": "", "imageUrl": None}

        label = (_clean_text(best_desc.get("name", "")) if best_desc and best_score >= 55 else "") or nz.translate_vehicle(vid)
        desc = _clean_text(best_desc.get("desc", "")) if best_desc and best_score >= 55 else ""
        img_url = self.resolve_image(best_desc.get("imagePath")) if best_desc else None
        if not img_url and vid_low in VEHICLE_IMAGE_FALLBACK:
            img_url = self.resolve_image(VEHICLE_IMAGE_FALLBACK[vid_low])

        stats_out = None
        if best_stat:
            stats_out = {
                "acceleration": best_stat.get("acceleration", 0),
                "defense": best_stat.get("defense", 0),
                "offense": best_stat.get("offense", 0),
                "seats": best_stat.get("seats", 1),
            }

        # 4. Build structured mutually exclusive WeaponParts slots, 4/6-tier SpecTree, Dressings & full Skins
        scoped_dressings = [a for a in scoped_all if _is_dressing(a)]

        def _strip_unlock_token(u_short: str) -> str:
            ul = (u_short or "").strip().lower()
            for pat in (r"_(?:wp)_(.+)$", r"_(?:eq\d*)_(.+)$", r"_(?:pa|p)_(.+)$", r"_(?:mua)_(.+)$", r"_(?:ms)_(.+)$", r"_(?:ov)_(.+)$"):
                m = re.search(pat, ul)
                if m:
                    return m.group(1)
            return ul

        def _resolve_slot_unlock(u_short: str, sub_unlocks: list[str], slot_name: str) -> dict:
            ul = (u_short or "").strip().lower()
            subs = [s.lower() for s in (sub_unlocks or [])]
            kind = "weapons" if slot_name in ("Primary", "Secondary") else ("passives" if slot_name == "Passive" else "equipment")

            # Collect bundled structural turret/chassis labels from _ms_ sub-unlocks
            bundled: list[str] = []
            for su in subs:
                if "_ms_" in su:
                    st = _strip_unlock_token(su)
                    if (vid_low, st) in VEHICLE_CUSTOM_ACC_ZH:
                        bundled.append(VEHICLE_CUSTOM_ACC_ZH[(vid_low, st)][0])

            # Pick best semantic token to look up official Chinese name/desc/icon
            core_tok = _strip_unlock_token(ul)
            if "_mua_" in ul:
                # Special cases for generic _mua_ names like mua_atshell / mua_apshell / mua_caseshell / mua_apc / mua_hesh
                mua_overrides: dict[str, tuple[str, str]] = {
                    "atshell": ("AT ROUND", "穿甲弹"),
                    "apshell": ("AP ROUND", "穿甲弹"),
                    "caseshell": ("CASE", "霰弹"),
                    "apc": ("APC SHELL", "被帽穿甲弹"),
                    "hesh": ("HESH", "黏着榴弹"),
                    "apcr": ("APCR", "硬芯穿甲弹"),
                    "case": ("CASE", "霰弹"),
                }
                if core_tok in mua_overrides:
                    # Try finding AT ROUND / AP ROUND / CASE / APC / HESH inside scoped_combat directly
                    key_sub, fallback_lbl = mua_overrides[core_tok]
                    hit_mua = None
                    for a in scoped_combat:
                        tid_u = (a.get("telemetryId") or "").upper()
                        if key_sub in tid_u or (core_tok == "apcr" and "COMPOSITE RIGID" in tid_u):
                            hit_mua = a
                            break
                    # Collect legacy tokens from sub-unlocks
                    leg = [core_tok, "mua_" + core_tok]
                    for su in subs:
                        if any(k in su for k in ("_wp_", "_eq", "_pa_", "_p_")):
                            leg.append(_strip_unlock_token(su))
                    if hit_mua:
                        return {
                            "token": u_short,
                            "label": _clean_text(hit_mua.get("name", "")) or fallback_lbl,
                            "desc": _clean_text(hit_mua.get("desc", "")),
                            "imageUrl": self.resolve_image(hit_mua.get("imagePath")),
                            "bundled": bundled,
                            "legacyTokens": list(dict.fromkeys(leg)),
                        }
                    return {
                        "token": u_short,
                        "label": fallback_lbl,
                        "desc": "",
                        "imageUrl": None,
                        "bundled": bundled,
                        "legacyTokens": list(dict.fromkeys(leg)),
                    }

                # Otherwise find the primary gameplay sub-unlock (skip _ms_, stance, unlock_*, _vu_, noselection, openmg, coaxmg if cannon exists)
                sub_cands = []
                for su in subs:
                    if any(sk in su for sk in ("_ms_", "stance", "_unlock_", "_vu_", "noselection")):
                        continue
                    if "_wp_" in su or "_eq" in su or "_pa_" in su or "_p_" in su:
                        sub_cands.append(_strip_unlock_token(su))
                # Prefer non-coax/non-openmg weapon sub-unlock when multiple exist (e.g. Puma 50mm mua bundles coaxmg + openmg + 50mmhe)
                primary_cands = [t for t in sub_cands if t not in ("coaxmg", "openmg", "portmg", "coax")]
                if primary_cands:
                    # For guns having both HE and AT in the same _mua_, pick HE or first non-at token
                    non_at = [t for t in primary_cands if not t.endswith("at")]
                    core_tok = non_at[0] if non_at else primary_cands[0]
                elif sub_cands:
                    core_tok = sub_cands[0]

            resolved = resolve_acc(core_tok, kind)
            lbl = resolved["label"]
            # For _mua_ primary guns that bundle both HE & AT (or turret+chassis), strip redundant "(高爆弹)" suffix if the single primary slot represents the whole gun
            if slot_name == "Primary" and "_mua_" in ul:
                lbl = re.sub(r"\s*\((?:高爆弹|防空弹)\)$", "", lbl)
                if core_tok == "50calmultiaa" and "防空" not in lbl:
                    lbl += " (防空)"
            # Build legacyTokens so user's existing preset.txt automatically maps cleanly
            leg_toks = [core_tok]
            raw_stripped = _strip_unlock_token(ul)
            if raw_stripped not in leg_toks:
                leg_toks.append(raw_stripped)
            if "_mua_" in ul:
                leg_toks.append("mua_" + raw_stripped)
            for su in subs:
                if any(sk in su for sk in ("_ms_", "stance", "_unlock_", "_vu_", "noselection")):
                    continue
                st = _strip_unlock_token(su)
                if st not in ("coaxmg", "openmg", "portmg", "coax") and st not in leg_toks:
                    leg_toks.append(st)

            return {
                "token": u_short,
                "label": lbl,
                "desc": resolved.get("desc", ""),
                "imageUrl": resolved.get("imageUrl"),
                "bundled": bundled,
                "legacyTokens": leg_toks,
            }

        def _resolve_dressing_list(paths: list[str], is_turret: bool) -> list[dict]:
            if not paths:
                return []
            out: list[dict] = []
            seen_none = False
            seen_tok: set[str] = set()
            seen_lbl: dict[str, int] = {}
            want_part = "TURRET" if is_turret else "CHASSIS"

            for p in paths:
                sn = p.rsplit("/", 1)[-1].strip()
                sn_l = sn.lower()
                if "dressing_chassis_none" in sn_l or "dressing_turret_none" in sn_l or sn_l.endswith("_none"):
                    if seen_none:
                        continue
                    seen_none = True
                    out.append({
                        "token": sn,
                        "label": "工厂（无挂件）",
                        "desc": DRESSING_STYLE_HINT_ZH["none"],
                        "isDefault": True,
                    })
                    continue
                if sn_l in seen_tok:
                    continue
                seen_tok.add(sn_l)

                # Extract style word from e.g. pf_tank_tiger_i_lasttiger_chassi / pf_armoredcar_puma_epic_body / pf_tank_panzeriv_defualt_turret
                m = re.match(r"^pf_(?:tank|armoredcar)_.+?_([a-z0-9]+)_(?:chassi|chassis|body|turret)$", sn_l)
                style = m.group(1) if m else sn_l
                style_norm = {
                    "defualt": "default",
                    "tracked": "tracks",
                    "sandbag": "sandbags",
                    "camonet": "camo net",
                    "lasttiger": "last tiger",
                    "utiliity": "utility",
                }.get(style, style)

                # Match against scoped_dressings official Chinese names!
                hit = None
                for a in scoped_dressings:
                    tid_u = (a.get("telemetryId") or "").upper()
                    if want_part not in tid_u:
                        continue
                    if style_norm.upper() in tid_u or style.upper() in tid_u:
                        hit = a
                        break
                if not hit:
                    for a in scoped_dressings:
                        tid_u = (a.get("telemetryId") or "").upper()
                        if style_norm.upper() in tid_u or style.upper() in tid_u:
                            hit = a
                            break

                hint_key = style_norm.replace(" ", "")
                desc_d = DRESSING_STYLE_HINT_ZH.get(hint_key, "炮塔外观装饰套件" if is_turret else "车体外观装饰套件")
                lbl_d = _clean_text(hit.get("name", "")) if hit else ""
                if not lbl_d:
                    lbl_d = desc_d.replace("套件", "").replace("挂件", "")
                if lbl_d in seen_lbl:
                    seen_lbl[lbl_d] += 1
                    lbl_d = f"{lbl_d} ({style})"
                else:
                    seen_lbl[lbl_d] = 1
                out.append({
                    "token": sn,
                    "label": lbl_d,
                    "desc": desc_d,
                    "isDefault": False,
                })
            return out

        variants_out: list[dict] = []
        chassis_dressings: list[dict] = []
        turret_dressings: list[dict] = []
        extra_def_paints: list[str] = []

        var_defs = VEHICLE_VARIANTS_MAP.get(vid_low, [])
        for v_id, v_lbl, asset_short in var_defs:
            st_data = self._veh_struct_by_short.get(asset_short.lower())
            if not st_data:
                continue

            # Extract tank body/turret dressings & extra paints from VehicleDefinition (present on 17 tanks)
            def_slots = st_data.get("definitionSlots") or {}
            if def_slots and not chassis_dressings:
                chassis_dressings = _resolve_dressing_list(def_slots.get("DressingBody") or [], is_turret=False)
                turret_dressings = _resolve_dressing_list(def_slots.get("DressingTurret") or [], is_turret=True)
                extra_def_paints = def_slots.get("Paint") or []

            # Build 6 mutually exclusive combat slots
            slots_out: list[dict] = []
            unlock_to_slot: dict[str, dict] = {}
            for ws in st_data.get("weaponSlots") or []:
                sname = (ws.get("slot") or "").replace("VehicleWeaponSlot_", "")
                if not sname:
                    continue
                stitle, shint = WEAPON_SLOT_META.get(sname, (sname, "单选互斥"))
                allow_none = False
                items_out: list[dict] = []
                seen_item_tok: set[str] = set()
                seen_item_lbl: dict[str, int] = {}
                for raw_it in ws.get("items") or []:
                    u_short = raw_it.get("unlock") or ""
                    ul = u_short.lower()
                    if not ul:
                        continue
                    if "noselection" in ul:
                        allow_none = True
                        continue
                    if ul in seen_item_tok:
                        continue
                    seen_item_tok.add(ul)
                    resolved_it = _resolve_slot_unlock(u_short, raw_it.get("subUnlocks") or [], sname)
                    # Disambiguate rare same-slot duplicate labels
                    lbl = resolved_it["label"]
                    if lbl in seen_item_lbl:
                        seen_item_lbl[lbl] += 1
                        resolved_it["label"] = f"{lbl} #{seen_item_lbl[lbl]}"
                    else:
                        seen_item_lbl[lbl] = 1
                    items_out.append(resolved_it)
                    unlock_to_slot[ul] = {"slot": sname, "item": resolved_it}

                if not items_out:
                    continue
                def_idx = ws.get("defaultIndex", 0)
                def_tok = None
                if not allow_none and items_out:
                    def_tok = items_out[0]["token"]
                slots_out.append({
                    "slot": sname,
                    "title": stitle,
                    "hint": shint,
                    "allowNone": allow_none,
                    "defaultToken": def_tok,
                    "items": items_out,
                })

            # Build official 4-tier / 6-tier SpecializationTree
            raw_tree = st_data.get("specTree") or []
            tree_nodes: list[dict] = []
            max_tier = 0
            for n in raw_tree:
                u_short = n.get("unlock") or ""
                if not u_short:
                    continue
                ul = u_short.lower()
                tier = int(n.get("tier", 0))
                max_tier = max(max_tier, tier + 1)
                slot_link = unlock_to_slot.get(ul)
                if slot_link:
                    it_ref = slot_link["item"]
                    sname = slot_link["slot"]
                    node_tok = it_ref["token"]
                    node_lbl = it_ref["label"]
                    node_desc = it_ref.get("desc", "")
                    node_img = it_ref.get("imageUrl")
                    node_bundled = it_ref.get("bundled") or []
                else:
                    # Rare unslotted spec node (e.g. Bishop superpluscharges, A-20 Havoc 4x20mm)
                    r_it = _resolve_slot_unlock(u_short, n.get("subUnlocks") or [], "Passive")
                    sname = "Secondary" if "_wp_" in ul else "Passive"
                    node_tok = r_it["token"]
                    node_lbl = r_it["label"]
                    node_desc = r_it.get("desc", "")
                    node_img = r_it.get("imageUrl")
                    node_bundled = r_it.get("bundled") or []
                tree_nodes.append({
                    "index": int(n.get("index", 0)),
                    "tier": tier,
                    "col": int(n.get("col", 0)),
                    "parents": list(n.get("parents") or []),
                    "token": node_tok,
                    "slot": sname,
                    "label": node_lbl,
                    "desc": node_desc,
                    "imageUrl": node_img,
                    "bundled": node_bundled,
                })

            variants_out.append({
                "id": v_id,
                "label": v_lbl,
                "asset": asset_short,
                "slots": slots_out,
                "specTree": {"tiers": max_tier, "nodes": tree_nodes},
            })

        # Merge skins from vehicles_catalog.json + any extra VehicleDefinition paints (Puma, Greyhound, Pacific tanks!)
        skins_out = [resolve_acc(x["token"], "skins") for x in veh_raw.get("skins", [])]
        existing_skin_labels = {s["label"] for s in skins_out}
        existing_skin_norms = {_veh_norm(s["token"]) for s in skins_out}
        for ep in extra_def_paints:
            sn = ep.rsplit("/", 1)[-1].strip()
            # Extract trailing paint key from e.g. veh_skin_tank_sherman_tempest / veh_armoredcar_puma_woodland / veh_skin_tank_panzeriv_halloween_01
            m_p = re.search(r"(?:veh_skin_(?:tank|armoredcar|airplane)_[^_]+_|veh_armoredcar_[^_]+_|rendermesh_|object_)(.+)$", sn, re.I)
            pkey = (m_p.group(1) if m_p else sn).strip().lower()
            if not pkey or pkey in ("default", "common", "common1", "uncommon", "uncommon1", "rare", "rare1", "epic", "epic1"):
                if pkey == "default" and not skins_out:
                    pass
                else:
                    continue
            if _veh_norm(pkey) in existing_skin_norms:
                continue
            res_sk = resolve_acc(pkey, "skins")
            if not re.search(r"[\u4e00-\u9fff]", res_sk["label"]):
                # Try explicit extra paint fallback
                fb = EXTRA_PAINT_FALLBACK_ZH.get(pkey) or EXTRA_PAINT_FALLBACK_ZH.get(pkey.replace("-", ""))
                if fb:
                    res_sk["label"] = fb
                else:
                    continue
            if res_sk["label"] in existing_skin_labels:
                continue
            existing_skin_labels.add(res_sk["label"])
            existing_skin_norms.add(_veh_norm(pkey))
            skins_out.append(res_sk)

        return {
            "label": label,
            "desc": desc,
            "imageUrl": img_url,
            "stats": stats_out,
            "variants": variants_out,
            "chassisDressings": chassis_dressings,
            "turretDressings": turret_dressings,
            "weapons": [resolve_acc(x["token"], "weapons") for x in veh_raw.get("weapons", [])],
            "equipment": [resolve_acc(x["token"], "equipment") for x in veh_raw.get("equipment", [])],
            "passives": [resolve_acc(x["token"], "passives") for x in veh_raw.get("passives", [])],
            "turrets": [resolve_acc(x["token"], "turrets") for x in veh_raw.get("turrets", [])],
            "skins": skins_out,
        }

    def resolve_mastery_item_rich(self, wname: str) -> dict:
        """Resolve mastery.txt ID into authentic BFV native progression info:
        - group: 'primary' (Rank 0-10), 'vehicle' (Rank 0-4/6), or 'combat' (Sidearm/Gadget/Stationary/Melee/RoadKill Dogtag tiers)
        - mergeKey: canonical key so e.g. U_FragGrenade_US_Recon & U_FragGrenade_US_Assault aggregate cleanly
        - label: official Simplified Chinese name (zero raw slot/kit suffixes)
        - imageUrl: verified local SVG asset path
        """
        raw = str(wname or "").strip()
        sn = nz.short_name(raw)
        low = sn.lower()

        # 1. Special generic combat kill sources
        if low == "melee":
            return {
                "mergeKey": "combat:melee",
                "label": "近战击杀",
                "subType": "近战",
                "imageUrl": "/assets/ui/images/metadata/melee/kabarknife.svg",
                "group": "combat",
                "maxRank": 3,
                "rankThresholds": [10, 35, 100],
                "isDogtag": True,
            }
        if low == "roadkill":
            return {
                "mergeKey": "combat:roadkill",
                "label": "载具碾压",
                "subType": "特殊击杀",
                "imageUrl": "/assets/live/pacific/ui/images/metadata/vehicles/car_willys.svg",
                "group": "combat",
                "maxRank": 3,
                "rankThresholds": [10, 35, 100],
                "isDogtag": True,
            }
        if low in ("explosion", "unknown", ""):
            return {
                "mergeKey": f"combat:{low or 'unknown'}",
                "label": "爆炸伤害" if low == "explosion" else "其他击杀",
                "subType": "战斗统计",
                "imageUrl": "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_fraggrenade_us.svg",
                "group": "combat",
                "maxRank": 3,
                "rankThresholds": [10, 35, 100],
                "isDogtag": True,
            }

        # 2. Stationary weapons & Vehicles (VEH_*)
        if low.startswith("veh_") or "stationary" in low:
            STATIONARY_MAP = [
                ("aa_40mm", "40mm 博福斯高射炮", "/assets/ui/images/metadata/vehicles/weaponry/stationary_aa_40mm.svg"),
                ("bofors", "40mm 博福斯高射炮", "/assets/ui/images/metadata/vehicles/weaponry/stationary_aa_40mm.svg"),
                ("pak40", "PaK 40 反坦克炮", "/assets/ui/images/metadata/vehicles/pak40.svg"),
                ("flak38", "Flak 38 防空炮", "/assets/ui/images/metadata/vehicles/flak38aa.svg"),
                ("6pounder", "QF 6 磅反坦克炮", "/assets/ui/images/metadata/vehicles/pak40.svg"),
                ("type10", "十年式 120mm 高射炮", "/assets/ui/images/metadata/vehicles/weaponry/stationary_aa_40mm.svg"),
                ("coastal", "海岸要塞炮", "/assets/ui/images/metadata/vehicles/pak40.svg"),
                ("mg34", "MG 34 固定重机枪", "/assets/ui/images/metadata/stationeries/mg34_stationary.svg"),
                ("vickers", "维克斯固定重机枪", "/assets/ui/images/metadata/stationeries/mg34_stationary.svg"),
                ("browning", "勃朗宁固定重机枪", "/assets/ui/images/metadata/stationeries/mg34_stationary.svg"),
                ("type93", "九三式固定机枪", "/assets/ui/images/metadata/stationeries/mg34_stationary.svg"),
                ("stationary", "固定防御武器", "/assets/ui/images/metadata/stationeries/mg34_stationary.svg"),
            ]
            if "stationary" in low or any(k in low for k, _, _ in STATIONARY_MAP[:-1]):
                for kw, zh, ico in STATIONARY_MAP:
                    if kw in low:
                        return {
                            "mergeKey": f"stationary:{kw}",
                            "label": zh,
                            "subType": "固定武器",
                            "imageUrl": ico,
                            "group": "combat",
                            "maxRank": 3,
                            "rankThresholds": [10, 35, 100],
                            "isDogtag": True,
                        }

            # Transport / Boat / Reinforcements
            TRANSPORT_MAP = [
                ("jb2", "JB-2 飞弹（战区支援）", "/assets/ui/images/metadata/vehicles/additional_svg/vehicle_specs__4000lb_bomb.svg"),
                ("v1", "V-1 飞弹（战区支援）", "/assets/ui/images/metadata/vehicles/additional_svg/vehicle_specs__4000lb_bomb.svg"),
                ("halftrack", "半履带装甲运兵车", "/assets/ui/images/metadata/vehicles/pak40_towable.svg"),
                ("universalcarrier", "通用履带运载车", "/assets/ui/images/metadata/vehicles/pak40_towable.svg"),
                ("kubelwagen", "桶车（军用吉普）", "/assets/live/pacific/ui/images/metadata/vehicles/car_willys.svg"),
                ("willys", "威利斯吉普车", "/assets/live/pacific/ui/images/metadata/vehicles/car_willys.svg"),
                ("kurogane", "九五式小型军用车", "/assets/live/pacific/ui/images/metadata/vehicles/car_type95_kurogane.svg"),
                ("kettenkrad", "半履带摩托车", "/assets/live/pacific/ui/images/metadata/vehicles/car_willys.svg"),
                ("higgins", "希金斯登陆艇", "/assets/live/pacific/ui/images/metadata/vehicles/boat_higgins.svg"),
                ("dinghy", "橡皮突击艇", "/assets/live/pacific/ui/images/metadata/vehicles/boat_dinghy.svg"),
                ("ptboat", "PT 鱼雷艇", "/assets/live/pacific/ui/images/metadata/vehicles/elcoptboat.svg"),
                ("daihatsu", "大发登陆艇", "/assets/live/pacific/ui/images/metadata/vehicles/boat_higgins.svg"),
            ]
            for kw, zh, ico in TRANSPORT_MAP:
                if kw in low.replace("_", "").replace("-", ""):
                    return {
                        "mergeKey": f"transport:{kw}",
                        "label": zh,
                        "subType": "运输/支援载具",
                        "imageUrl": ico,
                        "group": "combat",
                        "maxRank": 3,
                        "rankThresholds": [10, 35, 100],
                        "isDogtag": True,
                    }

            # Main playable Tanks & Aircraft -> native Vehicle Rank 0-4 (Euro) or 0-6 (Pacific/7.0)
            vnorm = _norm(sn.replace("VEH_", ""))
            SIX_TIER_VEHICLES = {"lvt", "sherman", "chi-nu", "ka-mi", "zero", "corsair", "p51", "p70", "a20", "greyhound", "puma"}
            for vid, cands in VEHICLE_ID_ALIASES.items():
                if any(c in vnorm for c in cands if len(c) >= 3):
                    vres = self.resolve_vehicle({"id": vid})
                    is_six = (vid in SIX_TIER_VEHICLES) or any(
                        ((vr.get("specTree") or {}).get("tiers") or 4) >= 6 for vr in (vres.get("variants") or [])
                    )
                    return {
                        "mergeKey": f"vehicle:{vid}",
                        "label": vres["label"],
                        "subType": "太平洋/7.0 载具" if is_six else "主力载具",
                        "imageUrl": vres["imageUrl"],
                        "group": "vehicle",
                        "maxRank": 6 if is_six else 4,
                        "rankThresholds": [5, 12, 22, 35, 55, 80] if is_six else [5, 15, 30, 50],
                        "isDogtag": False,
                    }

            return {
                "mergeKey": f"vehicle:{low}",
                "label": nz.translate_weapon(wname),
                "subType": "载具",
                "imageUrl": None,
                "group": "vehicle",
                "maxRank": 4,
                "rankThresholds": [5, 15, 30, 50],
                "isDogtag": False,
            }

        # 3. Known Grenades / Launchers / Deployables (strip kit/faction suffixes so U_FragGrenade_US_Recon merges cleanly!)
        stripped = re.sub(
            r"^(?:u_)?", "", low
        )
        stripped = re.sub(
            r"(?:_(?:assault|medic|support|recon|scout|pilot|tanker|combatrole\d*|base|us|uk|ger|jpn|allied|axis|pacific))+$",
            "",
            stripped,
        )
        GADGET_EXACT = [
            ("germanstick", "gadget:german_stick", "柄式破片手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_frag_fuse_ger.svg"),
            ("stickgrenade", "gadget:german_stick", "柄式破片手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_frag_fuse_ger.svg"),
            ("fraggrenade", "gadget:frag_grenade", "破片手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_fraggrenade_us.svg"),
            ("millsbomb", "gadget:frag_grenade", "破片手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_fraggrenade_us.svg"),
            ("type97grenade", "gadget:frag_grenade_jp", "九七式破片手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_fraggrenade_jp.svg"),
            ("antitankbundle", "gadget:at_bundle", "反坦克捆绑式手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antitank_frag_sticky.svg"),
            ("atbundle", "gadget:at_bundle", "反坦克捆绑式手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antitank_frag_sticky.svg"),
            ("impactgrenade", "gadget:impact_grenade", "冲击手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_fraggrenade_us.svg"),
            ("incendiary", "gadget:incendiary", "燃烧手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antipersonal_fire.svg"),
            ("demolitiongrenade", "gadget:demolition", "爆破手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_demolition.svg"),
            ("hawkins", "gadget:demolition", "爆破手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_demolition.svg"),
            ("stickygrenade", "gadget:sticky_grenade", "黏性手雷", "手雷", "/assets/ui/images/metadata/gadget/grenade/grenade_antitank_frag_sticky.svg"),
            ("throwingknife", "gadget:throwing_knife", "飞刀", "投掷物", "/assets/ui/images/metadata/melee/kabarknife.svg"),
            ("bazooka", "gadget:bazooka", "M1A1 巴祖卡火箭筒", "反坦克配备", "/assets/ui/images/metadata/gadget/launcher/launcher_antitank_rocket_frag_04.svg"),
            ("panzerfaust", "gadget:panzerfaust", "铁拳反坦克火箭筒", "反坦克配备", "/assets/ui/images/metadata/gadget/launcher/launcher_antitank_rocket_frag_01.svg"),
            ("piat", "gadget:piat", "PIAT 榴弹发射器", "反坦克配备", "/assets/ui/images/metadata/gadget/launcher/launcher_antitank_rocket_frag_02.svg"),
            ("fliegerfaust", "gadget:fliegerfaust", "防空铁拳", "防空配备", "/assets/ui/images/metadata/gadget/launcher/launcher_antiair_rocket_frag.svg"),
            ("dynamite", "gadget:dynamite", "黏性炸药", "爆破配备", "/assets/ui/images/metadata/gadget/deployable/deployable_dynamite_sticky.svg"),
            ("lungemine", "gadget:lungemine", "刺雷", "反坦克配备", "/assets/ui/images/metadata/gadget/launcher/boomstick.svg"),
            ("boomstick", "gadget:lungemine", "刺雷", "反坦克配备", "/assets/ui/images/metadata/gadget/launcher/boomstick.svg"),
            ("shapedcharge", "gadget:shapedcharge", "锥形装药", "反坦克配备", "/assets/ui/images/metadata/gadget/deployable/deployable_at_shapedcharge.svg"),
            ("type99mine", "gadget:type99mine", "九九式地雷", "反坦克配备", "/assets/ui/images/metadata/gadget/deployable/deployable_type99_mine.svg"),
            ("atmine", "gadget:atmine", "反坦克地雷", "地雷", "/assets/ui/images/metadata/gadget/deployable/deployable_at_mine.svg"),
            ("antitankmine", "gadget:atmine", "反坦克地雷", "地雷", "/assets/ui/images/metadata/gadget/deployable/deployable_at_mine.svg"),
            ("apmine", "gadget:apmine", "反人员地雷", "地雷", "/assets/ui/images/metadata/gadget/deployable/deployable_s35_smine_frag.svg"),
            ("smine", "gadget:apmine", "反人员地雷", "地雷", "/assets/ui/images/metadata/gadget/deployable/deployable_s35_smine_frag.svg"),
            ("tripwire", "gadget:apmine", "反人员地雷", "地雷", "/assets/ui/images/metadata/gadget/deployable/deployable_s35_smine_frag.svg"),
            ("rmn50", "gadget:rmn50", "RMN50 手持迫击炮", "配备", "/assets/ui/images/metadata/gadget/launcher/launcher_rmn_grenade.svg"),
            ("riflegrenade", "gadget:riflegrenade", "破片榴弹步枪", "配备", "/assets/ui/images/metadata/gadget/launcher/launcher_smle_grenade.svg"),
            ("flamethrower", "gadget:flamethrower", "M2 火焰喷射器", "配备", "/assets/ui/images/metadata/gadget/launcher/flamethrower_m2.svg"),
            ("grenadepistol", "gadget:atpistol", "反坦克榴弹手枪", "配备", "/assets/ui/images/metadata/gadget/launcher/launcher_antitank_pistol_frag.svg"),
            ("atpistol", "gadget:atpistol", "反坦克榴弹手枪", "配备", "/assets/ui/images/metadata/gadget/launcher/launcher_antitank_pistol_frag.svg"),
            ("flaregun", "gadget:flaregun", "信号枪", "侦察配备", "/assets/ui/images/metadata/gadget/intel/intel_flaregun.svg"),
        ]
        s_flat = stripped.replace("_", "").replace("-", "")
        for kw, mkey, zh, sub_t, ico in GADGET_EXACT:
            if kw in s_flat or kw in low.replace("_", ""):
                return {
                    "mergeKey": mkey,
                    "label": zh,
                    "subType": sub_t,
                    "imageUrl": ico,
                    "group": "combat",
                    "maxRank": 3,
                    "rankThresholds": [10, 35, 100],
                    "isDogtag": True,
                }

        # 4. Primary weapons (authentic BFV Weapon Rank 0-10!)
        pm = self._match_weapon_in_bucket(wname, self._primary_meta)
        if pm:
            return {
                "mergeKey": f"primary:{low}",
                "label": _clean_text(pm.get("name", "")) or nz.translate_weapon(wname),
                "subType": "主武器",
                "imageUrl": self.resolve_image(pm.get("imagePath")),
                "group": "primary",
                "maxRank": 10,
                "rankThresholds": [5, 12, 22, 35, 50, 70, 95, 125, 160, 200],
                "isDogtag": False,
            }

        # 5. Sidearms (Dogtag tiers in BFV, clean Chinese label!)
        sm = self._match_weapon_in_bucket(wname, self._sidearm_meta)
        if sm:
            lbl = _clean_text(sm.get("name", "")) or nz.translate_weapon(wname)
            if lbl.upper() == "PPKS":
                lbl = "PPK 手枪（消音）"
            return {
                "mergeKey": f"sidearm:{low}",
                "label": lbl,
                "subType": "副武器手枪",
                "imageUrl": self.resolve_image(sm.get("imagePath")),
                "group": "combat",
                "maxRank": 3,
                "rankThresholds": [10, 35, 100],
                "isDogtag": True,
            }

        # 6. Specific Melee weapons
        mm = self._match_weapon_in_bucket(wname, self._melee_meta)
        if mm:
            return {
                "mergeKey": f"melee:{low}",
                "label": _clean_text(mm.get("name", "")) or nz.translate_weapon(wname),
                "subType": "近战武器",
                "imageUrl": self.resolve_image(mm.get("imagePath")),
                "group": "combat",
                "maxRank": 3,
                "rankThresholds": [10, 35, 100],
                "isDogtag": True,
            }

        # 7. Remaining Gadgets via metadata bucket
        gm = self._match_gadget(wname)
        if gm:
            return {
                "mergeKey": f"gadget:{stripped or low}",
                "label": _clean_text(gm.get("name", "")) or nz.translate_weapon(wname),
                "subType": "战术配备",
                "imageUrl": self.resolve_image(gm.get("imagePath")),
                "group": "combat",
                "maxRank": 3,
                "rankThresholds": [10, 35, 100],
                "isDogtag": True,
            }

        return {
            "mergeKey": f"other:{low}",
            "label": nz.translate_weapon(wname),
            "subType": "其他",
            "imageUrl": None,
            "group": "combat",
            "maxRank": 3,
            "rankThresholds": [10, 35, 100],
            "isDogtag": True,
        }

    def resolve_mastery_item(self, wname: str) -> tuple[str, str | None]:
        """Backwards-compatible wrapper -> (Chinese label, SVG url)."""
        info = self.resolve_mastery_item_rich(wname)
        return info["label"], info["imageUrl"]
