# marco-sub — 聚合订阅源（仅本 fork 使用）

这个目录只存在于你的 fork (`335459215/MarcoMovie`) 里，用来把多个公开 TVBox / CatVod
配置汇聚成 **一份** Marco Movie 可直接导入的配置。

- 聚合结果：仓库根目录 [`marco-direct.json`](../marco-direct.json)
- 源清单：[`sources.txt`](sources.txt)
- 聚合脚本：[`scripts/aggregate_sources.py`](scripts/aggregate_sources.py)
- 最近一次报告：[`report.md`](report.md)

## 导入方式

Marco Movie 首页粘贴下面任一链接（或复制 JSON 文本后「一键读取剪贴板导入」）：

```
https://cdn.jsdelivr.net/gh/335459215/MarcoMovie@main/marco-direct.json
https://gh-proxy.com/https://raw.githubusercontent.com/335459215/MarcoMovie/main/marco-direct.json
```

`@main` 链接在 GitHub Actions 重建后约 1–2 分钟生效（jsDelivr 有缓存，想立刻拿到新版用 commit sha 链接）。

## 怎么工作

1. 读 `sources.txt` 里每一行 URL（`#` 开头是注释；支持 `分组,URL` 和 `名字=URL`）。
2. 抓取每个地址，依次尝试：完整配置 JSON（带 BOM / 注释 / 尾逗号都能解析）→
   URL 索引（`{urls:[...]}` / `{items:[...]}`，TVboxorg 那种，展开一层）→ 裸 macCMS 接口。
3. 只保留 **type 0 / type 1** 且 api 是 http(s) 的站点（Marco Movie 无需 jar 的直连 CMS）；
   `csp_*`、`.js`、`.jar`、emby/alist 等脚本或非 CMS 站点全部丢掉。
4. 按归一化后的 api 去重（去掉 `ac=list`/`ac=detail` 尾参、统一主机名小写），先出现者胜。
5. `--check` 时逐个探测接口是否仍返回 `list`，死掉的不写进结果。
6. 输出 `{"sites": [...], "parses": [], "flags": [...]}`，站点数超过 500 会被截断（Marco Movie 的上限）。

## 手动跑

```bash
python3 marco-sub/scripts/aggregate_sources.py \
  --sources marco-sub/sources.txt \
  --out marco-direct.json \
  --check \
  --report marco-sub/report.md
```

纯标准库，Python 3.8+ 即可，没有第三方依赖。

## 自动更新

`.github/workflows/marco-sub-aggregate.yml`：

- 每天一次（UTC 03:17）自动重建；
- 改 `sources.txt` 或脚本推送后也会触发；
- 结果有变化才 commit（`chore: refresh aggregated subscription config`）；
- 也可以在 Actions 页面手动点 **Run workflow**。

## 往 sources.txt 加源

- 公开的 TVBox 多仓配置：直接贴一行 URL，脚本会自动挑出里面的直连 CMS 站点。
- 单独的 macCMS 接口：贴一行 URL 即可（脚本会当裸 CMS 接口探测）。
- 想给分组/命名：`我的分组,https://...` 或 `名字=https://...`。

## 提醒

- 这些接口都是第三方公共资源，可能随时失效、换域名或返回广告；`--check` 只能代表跑脚本那一刻的状态。
- 脚本只做聚合与去重，不生成、不托管任何影视内容。
