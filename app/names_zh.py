# -*- coding: utf-8 -*-
"""战地5 离线连队：阵营、兵种、武器、瞄具、皮肤、衣物、载具与地图中文译名映射。"""

import re

FACTION_ZH = {
    "US": "美军",
    "UK": "英军",
    "GBR": "英军",
    "GER": "德军",
    "JPN": "日军",
    "ALLIED": "盟军",
    "AXIS": "轴心国",
}

CLASS_ZH = {
    "Assault": "突击兵",
    "Medic": "医疗兵",
    "Support": "支援兵",
    "Recon": "侦察兵",
}

COMBAT_ROLE_ZH = {
    ("Assault", False): "轻步兵",
    ("Assault", True): "载具克星",
    ("Medic", False): "战地医护兵",
    ("Medic", True): "战斗医护兵",
    ("Support", False): "工程师",
    ("Support", True): "机枪手",
    ("Recon", False): "狙击手",
    ("Recon", True): "探路者",
}

WEAPON_SLOT_ZH = {
    "0": "主武器",
    "1": "副武器",
    "2": "配备 1",
    "3": "工程工具",
    "4": "槽位 4",
    "5": "配备 2",
    "6": "手雷",
    "7": "近战武器",
}

OUTFIT_SLOT_ZH = {
    "Head": "面部 / 涂装",
    "Headgear": "头饰 / 头盔",
    "Torso": "上衣 / 制服",
    "Legs": "裤子 / 下装",
}

SKIN_ZH = {
    "engravedgold": "镀金雕花",
    "chromed": "镀铬银钢",
    "damascus": "大马士革钢",
    "factorynew": "薄荷 / 出厂全新",
    "burnt": "焦黑战损",
    "bone": "象牙白",
    "commando": "突击队暗黑",
    "urbantactical": "城市战术",
    "nightoperation": "夜战迷彩",
    "customdesert": "自定义沙漠",
    "customwinter": "自定义雪地",
    "customwoodland": "自定义丛林",
    "patterndesert": "沙漠迷彩",
    "patternwinter": "雪地迷彩",
    "patternwoodland": "丛林迷彩",
    "captured": "缴获涂装",
    "christmas": "圣诞节限定",
    "halloween": "万圣节限定",
    "firestarter": "纵火狂",
    "scavenger": "拾荒者",
    "survivalist": "生存主义者",
    "twotonebluing": "双色蓝钢",
    "raincoat": "雨衣涂装",
    "tripoli": "的黎波里",
    "tripoli_tier1": "的黎波里 T1",
    "tripoli_tier2": "的黎波里 T2",
    "tripoli_tier3": "的黎波里 T3",
    "tripoli_tier4": "的黎波里 T4",
    "tripoli_tier5": "的黎波里 T5",
    "hoarder": "囤积者",
    "preorder01": "预购限定 01",
    "preorder02": "预购限定 02",
    "sprayedbrown": "喷漆棕",
    "sprayedgreen": "喷漆绿",
    "sprayedwhite": "喷漆白",
    "camo11": "迷彩 11",
    "tier0": "基础原始",
    "pacific": "太平洋涂装",
    "valentine": "情人节涂装",
    "oceanglory": "海洋荣耀",
}

WEAPON_ZH = {
    # Recon
    "U_LeeEnfieldNo4": "李-恩菲尔德 No.4",
    "U_Kar98k": "Kar98k 毛瑟步枪",
    "U_KragJorgensen": "克拉格-约根森",
    "U_Gewehr9530": "Gewehr M95/30",
    "U_Ross": "罗斯步枪 Mk III",
    "U_Type99Rifle": "九九式有坂步枪",
    "U_K3143": "K31/43 步枪",
    "U_Boys": "博斯反坦克步枪",
    "U_Panzerbuchse39": "PzB 39 反坦克步枪",
    "U_RemingtonModel8": "Model 8 自动步枪",
    "U_ZH29": "ZH-29 半自动",
    "U_RSC1917": "RSC 半自动",
    "U_Luger1906": "Selbstlader 1906",
    "U_P08Carbine": "P08 卡宾枪",
    "U_C96TrenchCarbine": "战壕卡宾枪",
    "U_M3Carbine": "M3 红外线卡宾枪",
    # Assault
    "U_STG44": "StG 44 突击步枪",
    "U_Sturmgewehr15": "Sturmgewehr 1-5",
    "U_Gustloff": "人民突击步枪 1-5",
    "U_M1Garand": "M1 加兰德",
    "U_M1Carbine": "M1A1 卡宾枪",
    "U_M2Carbine": "M2 卡宾枪",
    "U_TurnerSMLE": "特纳 SMLE",
    "U_Gewehr43": "Gewehr 43",
    "U_MAS44": "MAS 44",
    "U_AGm42": "Ag m/42",
    "U_Ribeyrolles": "利贝罗勒 1918",
    "U_Breda1935": "布雷达 M1935 PG",
    "U_M1907": "M1907 SF",
    "U_M1941_JohnsonRifle": "约翰逊 M1941",
    "U_MauserSL1916": "Selbstlader 1916",
    # Medic
    "U_STEN": "司登冲锋枪",
    "U_MP40": "MP40 冲锋枪",
    "U_Suomi": "索米 KP/-31",
    "U_Thompson": "M1928A1 汤姆逊",
    "U_Type100": "百式冲锋枪",
    "U_Type2A": "二式冲锋枪",
    "U_MP28": "MP28",
    "U_MP34": "MP34",
    "U_EMP": "EMP 冲锋枪",
    "U_M3GreaseGun": "M3 油脂枪",
    "U_ZK383": "ZK-383",
    "U_Welgun": "威尔甘冲锋枪",
    "U_MAB38": "MAB 38",
    "U_DeLisle": "突击队卡宾枪",
    "U_JungleCarbine": "丛林卡宾枪",
    "U_Tromboncino": "M28 榴弹卡宾枪",
    # Support
    "U_SIGKE7": "KE7 轻机枪",
    "U_Bren": "布伦轻机枪",
    "U_Lewis": "刘易斯机枪",
    "U_FG42": "FG-42 伞兵步枪",
    "U_MG34": "MG 34 通用机枪",
    "U_MG42": "MG 42 通用机枪",
    "U_M1922": "M1922 机枪",
    "U_VGO": "VGO 维克斯机枪",
    "U_M1919": "勃朗宁 M1919A6",
    "U_Bar1918_A2": "BAR M1918A2",
    "U_MadsenMG": "麦德森机枪",
    "U_LS26": "LS/26 轻机枪",
    "U_Type97": "九七式车载机枪",
    "U_Type11": "十一年式轻机枪",
    "U_Chauchat": "绍沙机枪",
    "U_S2200": "S2-200 机枪",
    "U_M30_Drilling": "M30 三管猎枪",
    "U_Model37": "Model 37 霰弹枪",
    "U_BrowningA5": "12g 自动霰弹枪",
    "U_M1897": "M1897 战壕枪",
    "U_Sjogren": "舍格伦霰弹枪",
    # Sidearms
    "U_WaltherP38": "瓦尔特 P38",
    "U_LugerP08": "鲁格 P08",
    "U_SteyrM1912": "斯太尔 M1912",
    "U_M1911": "柯尔特 M1911",
    "U_M1911_Suppressed": "M1911 消音版",
    "U_M1911_Origin": "M1911 银色版",
    "U_Ruby": "鲁比手枪",
    "U_WebleyMkVI": "韦伯利 Mk VI 左轮",
    "U_Liberator": "FP-45 解放者",
    "U_Type94": "九四式手枪",
    "U_SW27": "Model 27 左轮",
    "U_PPK": "瓦尔特 PPK",
    "U_PPK_Suppressed": "PPK 消音版",
    "U_Welrod": "威尔罗德消音手枪",
}

VEHICLE_ZH = {
    "sherman": "M4 谢尔曼坦克",
    "sherman_calliope": "谢尔曼风琴火箭车",
    "lvt": "LVT 两栖坦克",
    "greyhound": "M8 灰狗装甲车",
    "corsair": "F4U 海盗舰载战机",
    "mustang": "P-51 野马战机",
    "a20": "A-20 浩劫轰炸机",
    "tigeri": "虎式 I 重型坦克",
    "panzeriv": "四号中型坦克",
    "panzer38t": "38(t) 轻型坦克",
    "puma": "Sd.Kfz.234 彪马装甲车",
    "sturmgeschutziv": "四号突击炮 (StuG IV)",
    "sturmtiger": "突击虎",
    "wirbelwind": "旋风防空坦克",
    "grille": "蟋蟀自行火炮",
    "hummel": "野蜂自行火炮",
    "bf109": "Bf 109 战斗机",
    "ju88": "Ju 88 轰炸机",
    "stuka": "Ju 87 斯图卡俯冲轰炸机",
    "valentine": "瓦伦丁 Mk VIII 坦克",
    "valentineaa": "瓦伦丁防空坦克",
    "churchillmkviii": "丘吉尔 Mk VII 重坦",
    "churchillgc": "丘吉尔火炮运载车",
    "churchillcrocodile": "丘吉尔鳄鱼喷火坦",
    "churchillpetard": "丘吉尔臼炮坦克",
    "staghoundat": "T17E1 猎鹿犬装甲车",
    "archer": "弓箭手坦克歼击车",
    "bishop": "主教自行火炮",
    "spitfire": "喷火战斗机",
    "mosquito": "蚊式战斗轰炸机",
    "blenheim": "布伦海姆轰炸机",
    "chi-nu": "三式中战车 (Chi-Nu)",
    "chi-ha_hachi": "九七式火箭坦克",
    "ka-mi": "特二式内火艇 (Ka-Mi)",
    "zero": "A6M 零式舰载战机",
}

ELITE_ZH = {
    "CD_Allies_Hero_Seamus": "精英 · 谢默斯 (Seamus)",
    "CD_Allies_Hero_Laura": "精英 · 汉娜 (Hanna/Laura)",
    "CD_Allies_Hero_Jack": "精英 · 杰克 (Jack)",
    "CD_Axis_Hero_Horst": "精英 · 恩斯特 (Ernst/Horst)",
    "CD_Axis_Hero_Wilhelm": "精英 · 威廉 (Wilhelm)",
    "CD_WW2_UK_Elite_03": "精英 · 英军精英 03 (Norman)",
    "CD_WW2_US_Elite_02": "精英 · 美军精英 02 (Steve)",
    "CD_WW2_US_Elite_03": "精英 · 美军精英 03 (Jonathan)",
    "CD_WW2_GER_Elite_04": "精英 · 德军精英 04 (Ilse)",
    "CD_WW2_GER_Elite_05": "精英 · 德军精英 05 (Siegfried)",
    "CD_WW2_JPN_Elite_01": "精英 · 日军精英 01 (Keisuke)",
    "CD_WW2_JPN_Elite_03": "精英 · 日军精英 03 (Misaki)",
    "CD_WW2_JPN_Elite_04": "精英 · 日军精英 04 (Akira)",
}

MAP_ZH = {
    "MP_WakeIsland": "威克岛",
    "MP_IwoJima": "硫磺岛",
    "MP_PacificStorm": "太平洋风暴",
    "MP_SolomonIslands": "所罗门群岛",
    "MP_Rotterdam": "鹿特丹",
    "MP_Devastation": "荒废之地",
    "MP_Arras": "阿拉斯",
    "MP_TwistedSteel": "扭曲钢铁",
    "MP_Panzerstorm": "装甲风暴",
    "MP_Hamada": "岩漠",
    "MP_Aerodrome": "机场",
    "MP_Narvik": "纳尔维克",
    "MP_Fjell": "菲耶尔 652",
    "MP_Mercury": "水星",
    "MP_Marita": "马里塔",
    "MP_AlSundan": "艾尔·苏丹",
    "MP_OperationUnderground": "地下行动",
    "MP_Provence": "普罗旺斯",
    "MP_AlMarj": "马吉营地",
    "MP_Libya": "利比亚 (艾尔·苏丹)",
}


def short_name(path: str) -> str:
    if not path:
        return ""
    return path.rsplit("/", 1)[-1]


def parse_kit_meta(kit_key: str) -> dict:
    """Parse e.g. 'AlliedRecon_Base_CombatRole2_US' -> faction, class, isRole2, zh labels."""
    is_role2 = "CombatRole2" in kit_key
    cls = "Assault"
    for c in ("Assault", "Medic", "Support", "Recon"):
        if c in kit_key:
            cls = c
            break
    if kit_key.endswith("_US") or "_US" in kit_key:
        faction = "US"
    elif kit_key.endswith("_JPN") or "_JPN" in kit_key:
        faction = "JPN"
    elif kit_key.startswith("Allied"):
        faction = "UK"
    elif kit_key.startswith("Axis"):
        faction = "GER"
    else:
        faction = "OTHER"

    fac_zh = FACTION_ZH.get(faction, faction)
    cls_zh = CLASS_ZH.get(cls, cls)
    role_zh = COMBAT_ROLE_ZH.get((cls, is_role2), "分支 2" if is_role2 else "分支 1")
    return {
        "faction": faction,
        "factionZh": fac_zh,
        "class": cls,
        "classZh": cls_zh,
        "isRole2": is_role2,
        "roleZh": role_zh,
        "label": f"{fac_zh} · {cls_zh} ({role_zh})",
    }


def translate_weapon(asset_path_or_id: str) -> str:
    sn = short_name(asset_path_or_id)
    if sn in WEAPON_ZH:
        return WEAPON_ZH[sn]
    # Vehicle kill IDs in mastery.txt (e.g. VEH_Tank_LVT, VEH_Plane_Corsair...)
    if sn.startswith("VEH_"):
        low = sn.lower()
        for vid, vzh in VEHICLE_ZH.items():
            if vid.replace("-", "").replace("_", "") in low.replace("-", "").replace("_", ""):
                return f"{vzh} ({sn})"
        return sn.replace("VEH_", "载具 · ")
    clean = re.sub(r"^U_", "", sn).replace("_", " ")
    return clean


def translate_sight(rel_path: str) -> str:
    sn = short_name(rel_path).lower()
    if "longscope" in sn or "zf39" in sn:
        return "6x 长倍狙击镜"
    if "mediumscope" in sn or "zf41" in sn or "zf4" in sn or "zfg42" in sn or "m84" in sn or "_pu_" in sn:
        return "3x 中倍瞄准镜"
    if "aperture" in sn or "diopter" in sn:
        return "2x 孔式瞄具"
    if "aasight" in sn or "aa_sight" in sn or "_aa_" in sn:
        return "防空环瞄具"
    if "nydar" in sn:
        return "1x 尼达尔反射镜"
    if "reflex" in sn or "relflex" in sn:
        return "1x 反射红点镜"
    if "lense" in sn or "lens" in sn:
        return "1x 透镜瞄具"
    if "lattey" in sn:
        return "1.25x 拉蒂瞄具"
    if "buckhorn" in sn:
        return "鹿角机械瞄具"
    if "rearsight" in sn or "ironsight" in sn:
        return "机械铁瞄"
    return short_name(rel_path)


def translate_skin(skin_key: str) -> str:
    low = (skin_key or "").lower()
    return SKIN_ZH.get(low, skin_key)


def translate_character(char_path: str) -> tuple[str, bool]:
    sn = short_name(char_path)
    if sn in ELITE_ZH:
        return ELITE_ZH[sn], True
    m = re.match(r"CD_([A-Za-z]+)_(Male|Female)_(\d+)", sn)
    if m:
        fac, gender, num = m.group(1).upper(), m.group(2), m.group(3)
        fzh = FACTION_ZH.get(fac, fac)
        gzh = "女兵" if gender == "Female" else "男兵"
        return f"{fzh}{gzh} #{num}", False
    return sn, ("Elite" in sn or "Hero" in sn)


def translate_outfit_item(item_path: str) -> str:
    sn = short_name(item_path)
    s = re.sub(r"^PF_", "", sn)
    s = re.sub(r"^WW2_", "", s)
    # Highlight notable tags
    tags = []
    sl = s.lower()
    if "gasmask" in sl:
        tags.append("防毒面具")
    if "christmas" in sl:
        tags.append("圣诞")
    if "halloween" in sl:
        tags.append("万圣节")
    if "burnt" in sl:
        tags.append("焦黑")
    if "bloodndirt" in sl:
        tags.append("血污战损")
    if "facepaint" in sl:
        tags.append("面部油彩")
    if "hair" in sl:
        tags.append("发型")
    if "net" in sl:
        tags.append("头盔网")
    if "scavenger" in sl:
        tags.append("拾荒者")
    if tags:
        return f"{s} ({'·'.join(tags)})"
    return s


def translate_vehicle(veh_id: str) -> str:
    return VEHICLE_ZH.get(veh_id.lower(), veh_id)


def translate_vehicle_token(token: str) -> str:
    t = token.lower()
    reps = [
        ("quickrepair", "快速维修"),
        ("fieldrepair", "野战紧急维修"),
        ("emergencyrepair", "紧急维修"),
        ("trackrepair", "履带维修"),
        ("wingrepair", "机翼维修"),
        ("smokelauncher", "烟雾发射器"),
        ("smokescreen", "烟幕弹"),
        ("smoke", "拉烟"),
        ("apcrshell", "APCR 硬芯穿甲弹"),
        ("apdsshell", "APDS 脱壳穿甲弹"),
        ("heatshell", "HEAT 破甲弹"),
        ("heshshell", "HESH 碎甲弹"),
        ("heshround", "HESH 碎甲弹"),
        ("apround", "穿甲弹"),
        ("apshell", "穿甲弹"),
        ("caseround", "霰弹 (清步兵)"),
        ("caseshell", "霰弹 (清步兵)"),
        ("sminelauncher", "S型反步兵雷发射器"),
        ("deploymines", "布雷器"),
        ("flarelauncher", "信号弹发射器"),
        ("spottingflares", "侦察信号弹"),
        ("spottingcamera", "侦察相机"),
        ("spottingscope", "侦察镜"),
        ("zoomoptics", "变焦瞄具"),
        ("zimmeritpaste", "防磁装甲涂层"),
        ("improvedturrettraverse", "炮塔转速提升"),
        ("improvedturrettransverse", "炮塔转速提升"),
        ("reinforcedturretring", "加固炮塔座圈"),
        ("reloadefficiency", "装填速度提升"),
        ("increasedammocap", "载弹量提升"),
        ("engineupgrade", "引擎动力升级"),
        ("enginepower", "引擎马力升级"),
        ("supercharger", "机械增压器"),
        ("nitrous", "氮气加速"),
        ("radar", "机载雷达"),
        ("coaxflamethrower", "同轴喷火器"),
        ("flamethrowerhullgunner", "车体喷火手"),
        ("coaxmg", "同轴机枪"),
        ("incendiarylauncher", "燃烧弹发射器"),
        ("bombsincendiary", "燃烧航弹"),
        ("supplydrop", "空投补给"),
        ("spawnbeacon", "空降信标"),
        ("clippedwings", "短翼高机动"),
        ("reinforcedwings", "加固机翼"),
        ("towinghitch", "牵引挂钩"),
        ("towhitch", "牵引挂钩"),
        ("upgradedtrack", "加固履带"),
        ("armour", "装甲机身"),
        ("chemicalshells", "化学烟雾炮弹"),
        ("spottingshells", "侦察标记炮弹"),
        ("defaultprop", "标准螺旋桨"),
        ("tlt", "猛虎末路 (The Last Tiger)"),
        ("dice", "DICE 开发团队涂装"),
        ("default", "默认涂装"),
    ]
    for key, zh in reps:
        if t == key or t.endswith("_" + key):
            return zh
    return token


def translate_map(map_path: str) -> str:
    sn = short_name(map_path)
    return MAP_ZH.get(sn, sn or "未进图")
