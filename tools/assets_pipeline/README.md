# assets_pipeline

视觉资产管线：概念设计 → 生图 → 原始版本归档 → 派生资产 → 入库验收。流程与参考图纪律见 [`docs/技术/教程/概念设计工作流.md`](../../docs/技术/教程/概念设计工作流.md)。

## 层级与路径

| 层 | 路径 | 说明 |
|---|---|---|
| 生成原始版 | `stick-world/assets/_raw/视觉/<类型>/<批次>/originals/` | 生图模型的原始输出，原分辨率、未裁切、未压缩；只增不改，不入 Git |
| 工作中间版 | `stick-world/assets/_raw/视觉/<类型>/<批次>/work/` | 放大、修图、拼图等中间产物，可从原始版重跑 |
| 游戏派生版 | `stick-world/assets/` 或模块 `assets/` | 缩放、通道拆分、压缩后的入库资产；可从原始版重建 |
| 批次登记 | `tools/assets_pipeline/batches/<类型>_<批次>.md` | 入库的追溯记录：模型、prompt、参考图路径与校验值、原始输出、验收结论 |

`<类型>`：`概念设计` / `PBR` / `UI图标`。 `<批次>` 用稳定短名，如 `M0街景`、`M0首批材质`、`风格统一第一波_128`。

## 两种入口，同一契约

手动网页生图与未来直接调用生图 API 的 AI 走同一套入库约定，下游只认批次目录，不认来源：

| 入口 | 做法 |
|---|---|
| **手动转交** | 网页端下载压缩包/图片 → 放到任意位置 → 跑 `tools/assets_pipeline/ingest_batch.py` |
| **API 直出** | AI 调生图 API 拿到原始输出 → 存到临时目录或直接写指定批次 → 同样跑 `ingest_batch.py --via api`（或直接按同一目录/登记契约落盘） |

```bash
# 手动压缩包（--ref 可重复，记录入参参考图与 sha256）
.venv/Scripts/python.exe -I tools/assets_pipeline/ingest_batch.py \
  --source F:/Downloads/某个压缩包.zip \
  --type UI图标 --batch 风格统一第一波_128 --via manual \
  --ref stick-world/assets/icons/齿轮_128.png \
  --note "批次备注"

# 目录 / 多文件 / API 直出
python tools/assets_pipeline/ingest_batch.py \
  --source path/to/originals_dir --type PBR --batch M0首批材质 --via api
```

脚本行为：图片原样复制到 `originals/`（压缩包额外保留到 `source/`）；生成批次登记（尺寸、模式、字节、sha256）；同批次内容不一致时拒绝覆盖，内容一致时幂等通过。脚本只依赖 Python 标准库，Pillow 可用时额外记录尺寸/模式。

## 2×2 网格切图与批量生成

```bash
# 切图（透明底或纯色底自动泛洪去底 + 深色轮廓反白边 + 双底 QA 拼图）
python tools/assets_pipeline/slice_icon_grid.py \
  --source <网格目录|zip> --out temp/imagegen/<批次>_128 \
  [--remove-bg] [--preview temp/imagegen/<批次>_qa.png]

# 剩余 111 枚 AI 图标分批生成（28 组 2×2 网格，支持 Gemini / 火山 Ark）
python tools/assets_pipeline/generate_remaining_icons.py --status
GEMINI_API_KEY=... python tools/assets_pipeline/generate_remaining_icons.py --provider gemini --apply
ARK_API_KEY=... python tools/assets_pipeline/generate_remaining_icons.py --provider ark --apply
```

输入文件名约定 `序号_名1_名2_名3_名4_2x2.png`（按左上/右上/左下/右下次序；分类前缀名写作 `技能-近战` 会在输出转为 `技能_近战_128.png`）；每格按 alpha 包围盒裁切、统一留白居中、LANCZOS 缩到 128×128 RGBA。切图结果经暗/浅双底审阅图复核后复制进正式 `stick-world/assets/icons/ai/`。

## 批次登记模板

```text
批次：
日期：
模型 / 版本：
操作者：
参考图：<仓库相对路径> [sha256]
Prompt：<文件路径或全文>
原始输出：<文件名> <尺寸> [sha256]
验收：通过 / 返工点
派生目标：<游戏内路径>
```

## 纪律

- 参考图不复制进 `_raw`；登记里写仓库原图路径与校验值，同类参考同类。
- 原始版本不覆盖、不删；返工新版本递增 `v01/v02`，旧版保留。
- 概念设计阶段只产目标图，不直接当贴图或成品；PBR/UI 进入派生阶段才处理通道、透明与压缩。
- UI 图标全量走 AI 重做（旧图只作风格与内容参考）；新图标验收通过前不替换 `stick-world/assets/icons/` 现有成品。
