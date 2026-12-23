# BFV Offline Company · 战地 5 离线连队

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Platform: Windows](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6.svg)](#)
[![Mode: Offline TONGA Only](https://img.shields.io/badge/Mode-Offline%20TONGA%20Only-success.svg)](#快速开始)

面向《战地风云 5》（Battlefield V）本地离线人机（**Project TONGA + Tonga-Bots**）的一体化桌面「离线连队」工作台与服务端插件。无需连接 EA 连队服务器，即可在本地持久化配置**步兵武器/瞄具/专长树/皮肤/角色换装**、**35 辆载具 6 槽位互斥改装与 17 辆主战坦克车体/炮塔装饰**、**局内免重启实时伤害热调（含战地 1 致死距离区间）**、**一键编译 Frosty `.fbmod`** 以及**战地 5 原生风格本地精通度**。

> **人机模组致谢**　[Tonga-Bots](https://github.com/MarneBF/Tonga-Bots) 由 [xOnlyFadi](https://github.com/xOnlyFadi) 创建并主导开发，[dm_tomhe（DmTomHL）](https://github.com/DmTomHL) 参与开发。本项目提供单独加载的配装插件 `Tonga-Loadout` 和桌面工具。需要机器人对战时，请另行安装上游人机插件。

---

> ### ⚠️ 开源协议、非商用倡议与反倒卖声明（请务必阅读）
>
> 1. **开源协议（GNU GPL-3.0）**：本项目全部原创源代码依据 [GNU General Public License v3.0](LICENSE) 开源发布。再分发时请保留版权与许可声明。分发修改版须标明改动并按 GPLv3 授权，分发二进制须按协议提供对应源码。
> 2. **严正反对任何形式的倒卖与付费整合包**：本项目完全免费开源，面向《战地风云 5》正版玩家个人离线单机娱乐与技术交流。**强烈反对并谴责任何人在闲鱼、淘宝、拼多多、爱发电、付费群等平台将本项目打包成“收费离线整合包 / 付费一键包”进行商业倒卖牟利！** [点这里免费下载源码](https://github.com/yuriyuri-unoffical/BFV-Offline-Company/archive/refs/heads/main.zip)。如遇冒充官方、隐瞒免费来源等欺骗行为，可向平台申诉。
>    **非商用与反倒卖是作者倡议，不附加许可限制。GPLv3 允许收费再分发，分发者须遵守许可证。**
> 3. **离线合规与版权声明**：
>    - 本项目**仅适用于本地离线 TONGA 服务器**，绝不提供任何绕过 EA Anti-Cheat（EAAC）或连接 EA 官方多人服务器的功能，请勿在启用任何 Mod/插件的情况下登录 EA 官方联机服；
>    - 仓库随附界面截图和部分装备、外观及载具标识映射表。图标库和运行时数据库由安装脚本从玩家本机的正版游戏生成。游戏本体、TONGA、Tonga-Bots 与 Frosty Mod Manager 均需另行获取。
>    - 本项目未得到 EA 的认可，也与 EA 或其许可方无任何附属关系。

---

## ✨ 核心功能一览

### 1. 🪖 步兵连队（32 套兵种持久化 + 局内热同步）
- 覆盖美/英/德/日 4 大阵营 × 突击/医疗/支援/侦察 4 大兵种 × 双战斗角色（支持勾选「同步双战斗角色」）；
- **主武器官方 4 层专长树**（带面板属性实时联动预览）、**瞄具/倍镜**（显示当前地图加载状态）、**整枪皮肤与部位混搭**、**副武器 / 近战 / 战术配备**；
- **角色与精英英雄 + 分槽位衣物换装**（附带官方军械库套装预览图）；保存后局内自动热重载。

### 2. 🚜 载具连队（35 辆载具 · 45 个子型号 · 严格 6 槽位互斥）
- 基于游戏原生 `VeniceVehicleCustomizationAsset` 实现 **6 大战斗槽位严格单选互斥**（主武器 / 副武器 / 装备 1–3 / 被动专长），支持 10 架双型号战机子型号切换（如 `Bf 109 G-2 / G-6`、`零式一一型 / 五二型`、`海盗 F4U-1A / 1C`）；
- 太平洋与 7.0 载具采用精确 `_mua_` 多合一解锁名，自动标注并联动配套炮塔与车体；
- 内置全部 **43 棵官方 4 层 / 6 层载具专长树**，与下方战斗槽位双向同步；
- 收录全部 **17 辆主战坦克的车体装饰（`DressingBody`）与炮塔装饰（`DressingTurret`）**（沙袋、伪装网、树叶、猛虎末路等）及全量涂装。

### 3. ⚡ 伤害热调（免重启秒生效 + 战地 1 致死距离区间）
- 基于 `Tonga.dll` 原生 `Hooks:Install("Soldier:Damage")` 实现局内实时热改伤害，**无需重启游戏、不冲突 `Tonga-Bots`**；
- 支持 **仅玩家 / 玩家+友军 AI / 全员（含敌方 AI）** 三档范围、全局攻击与玩家受击倍率、15 大武器分类与单枪精细规则（`倍率 ×` / `保底 ≥` / `固定 =` / **`🎯 致死区`**）；
- **战地 1 风格致死距离（Sweet Spot）**：一键为 7 把侦察兵栓动步枪开启差异化 `0m – 上限` 致死区（九九式 `0–60m`、李-恩菲尔德/罗斯 `0–75m`、格韦尔 M95/30 `0–90m`、K31/43 `0–100m`、Krag `0–120m`、Kar98k `0–125m`），区间内躯干一枪致死，超距恢复原版伤害奖励爆头；
- 右侧自带**实时命中监控流**（实时显示中文武器名、原伤 → 实伤、命中规则与距离），并支持局内聊天 `!dmg on / off / mult <倍率>`。

![伤害热调与致死距离预览](docs/images/preview-damage-sweetspot.png)

### 4. 📦 自动编译 Frosty Mod（`.fbmod`）
- 利用本机已安装的 `FrostySdk.dll` 一键编译生成标准 Frosty Mod v5 格式的 `BFV-Offline-Company-Custom.fbmod` 并自动在 Frosty 当前模组包中勾选启用；
- 同时锁定 `VehicleDefinition` 默认槽位与 `VisualParts`，让 **载具涂装与 17 辆主战坦克车体/炮塔装饰在局内真正渲染生效**；
- 可选调节**载具炮弹 / 航炮 / 炸弹底层伤害倍率**（补齐 Lua 钩子无法修改坦克对轰/反装甲伤害的短板）与步兵底层弹道倍率，并内置 Frosty 已装模组一键开关。

![Frosty 模组自动编译预览](docs/images/preview-fbmod-builder.png)

### 5. 🏆 战地 5 原生风格本地精通度
- 彻底归并同类多兵种手雷与固定火炮/近战/碾压记录，全部显示官方中文名与原生 SVG 图标；
- 贴合战地 5 原生体系：**主武器 `Rank 0–10`（专长成长 → 熟练度 Proficiency → 黄金精通 MAX）**、**欧洲载具 `Rank 0–4` / 太平洋与 7.0 载具 `Rank 0–6`**、**副武器/手雷/配备/固定火炮/近战铜银金狗牌**。

![BFV 原生精通度预览](docs/images/preview-mastery.png)

---

<a id="快速开始"></a>

## 🚀 快速开始 / Quick Start

### 前置条件 / Prerequisites
1. Windows 10 / 11 + 正版《战地风云 5》（Steam / EA App）；
2. Python 3.10+（无任何第三方 pip 依赖，纯标准库）；
3. 已安装 [Project TONGA](https://marne.io/) 离线工具与 [Frosty Mod Manager](https://github.com/CadeEvs/FrostyToolsuite)（且已用 Frosty 打开过一次 BFV，生成 `FrostyModManager\Caches\bfv.cache`）。
4. 如需人机对战，请按 [Tonga-Bots 安装说明](https://github.com/MarneBF/Tonga-Bots#install) 单独安装并启用它。安装向导只部署本项目的 `Tonga-Loadout`。

### 3 步部署 / Installation

```powershell
# 1. 克隆或下载解压本仓库（建议放在不含中文/空格的路径，或任意目录均可）
git clone https://github.com/yuriyuri-unoffical/BFV-Offline-Company.git
cd BFV-Offline-Company

# 2. 运行首次初始化向导（自动探测 Steam/BFV/Frosty 路径、安装 Tonga-Loadout 插件、从本机正版游戏提取图标与数据库、创建桌面快捷方式）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-FirstRun.ps1

# 3. 启动离线连队桌面面板（或直接双击桌面生成的「战地5 离线连队」快捷方式）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Launch-OfflineCompany.ps1
```

> 如需手动指定游戏或 Frosty 路径，可复制 [config.example.json](config.example.json) 为 `config.json` 并填写 `gameDir` / `frostyDir`，或在运行 `Setup-FirstRun.ps1` 时传入 `-GameDir "..." -FrostyDir "..."`。

### 局内常用指令
- `!gun help`：查看步兵配装聊天指令；
- `!veh <载具关键词>`：在部署界面召唤带自定义配装的载具（推荐直接在桌面面板「🚜 载具连队」点击一键出击）；
- `!dmg on | off | status | mult <倍率>`：局内即时开关或调整全局伤害倍率。

---

## 🏗️ 项目结构 / Architecture

```text
BFV-Offline-Company/
├── Setup-FirstRun.ps1               # 一键初始化向导（路径探测 / 插件安装 / 本地资源提取）
├── Launch-OfflineCompany.ps1        # 桌面应用模式启动器（自动热重启旧后台）
├── config.example.json              # 本地配置模板（config.json 自动忽略不入库）
├── app/
│   ├── server.py                    # 零依赖本地 HTTP 服务（127.0.0.1:18555）
│   ├── official_resolver.py         # 官方简中图鉴、载具互斥槽位、专长树与原生精通度解析
│   ├── names_zh.py                  # 中文译名与兵种/地图映射
│   ├── index.html                   # 零外部 CDN 单页应用
│   └── data/                        # 纯结构映射索引（无版权贴图、无个人数据）
├── scripts/
│   ├── _CommonPaths.ps1             # 共享自动路径探测模块
│   ├── extract_official_data.ps1    # 本地只读提取官方图鉴与图标
│   ├── extract_vehicle_structure.ps1# 本地只读提取载具槽位/专长树/车体炮塔装饰
│   ├── build_exact_vehicle_map.ps1  # 补全太平洋/斯图卡配件映射与缺失图标
│   ├── export_set_previews.ps1      # 本地只读导出军械库套装预览图
│   └── build_custom_fbmod.ps1       # 自动编译标准 Frosty Mod v5 (.fbmod)
└── tonga-plugin/
    └── Tonga-Loadout/               # TONGA 服务端 Lua 插件（武器/换装/载具/热改伤/精通）
```

---

## 🤝 致谢与许可 / Credits & License

| 项目 | 作者及贡献 |
| --- | --- |
| [Tonga-Bots](https://github.com/MarneBF/Tonga-Bots#credits) | [xOnlyFadi](https://github.com/xOnlyFadi) 创建并主导开发人机插件。[dm_tomhe（DmTomHL）](https://github.com/DmTomHL) 参与改进重生、寻路、掩体搜索、坦克及固定火炮的炮手行为。 |
| [TONGA](https://marne.io/) | [MARNE Project](https://github.com/MarneBF) 提供《战地风云 5》社区服务器平台和插件运行环境。 |
| [Frosty Toolsuite](https://github.com/CadeEvs/FrostyToolsuite) | 感谢 Frosty 开发团队提供模组制作与加载工具。本项目的提取和编译脚本调用玩家本机安装的 Frosty SDK。 |

`Tonga-Loadout` 与 `Tonga-Bots` 分别由 TONGA 加载。本项目不分发或覆盖人机插件，聊天指令仅处理 `!gun`、`!veh` 和 `!dmg`，保留 `!bots` 给人机插件。

[GNU GPL v3.0](LICENSE) 适用于本项目的原创代码。第三方工具、插件、游戏内容和商标的权利归各自权利人所有。使用 TONGA 时请遵守 [MARNE 使用条款](https://marne.io/terms/)。**本项目免费提供，强烈反对倒卖与违规闭源分发。**
