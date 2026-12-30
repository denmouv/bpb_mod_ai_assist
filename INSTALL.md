## 游戏内安装

Windows x64 · Steam 1.1.10。已有游戏内 Mod 管理器的玩家，从 [Mod 市场](https://bpb.iotun.com/mods/ai_assist) 启用「AI 辅助」并按提示重启。在「选项 → Mod 管理器 → AI 辅助 → 设置」点击「安装运行环境」。请预留 1.5 GB。后台程序未签名，插件会校验长度和 SHA-256。请保持游戏开启，无需手动运行 EXE。

- 内置 A2A P3 第 332 代仅支持紫人（收割者）遗物箱开局。作者估计约为铂金水平，未做独立测评。
- 手动进入商店后点「自动」。每轮战前最多比较 10 个布局，每个面对相同的 1,000 个固定对手。整局结束后停止。
- 在设置页下载[已审核天梯权重](https://bpb.iotun.com/ai-weights)，或导入[同结构 NPZ](https://github.com/denmouv/bpb_mod_ai_assist/blob/v1.1.2/p3_format.json)。P3 支持 FP32、动态 INT8、BF16、FP16。更改后重启生效。低精度不保证提速。
- 自有架构可接入[本机 HTTP 协议](https://github.com/denmouv/bpb_mod_ai_assist/blob/v1.1.2/protocol.txt)，自行管理推理与精度，无需下载 P3 环境。
- 战斗引擎来自 [cttt-des/BackpackBattles-Simulator v0.7.8](https://github.com/cttt-des/BackpackBattles-Simulator/releases/tag/v0.7.8)。首次安装会从原仓库下载并核对，完成后内置模型可离线使用。

## 附件

`ai_assist-1.1.2.zip` 是手动导入用的插件包。带 `-runtime.zip` 的小包供游戏内市场加载。约 174.3 MiB 的 `Runtime.exe` 仅供设置页调用。

## SHA-256

```
cf604016721bcf6dea15ddeee3b3460c940e436f89cbe9f4befe4299d360cb3e  BPB-AI-P3-1.1.2-Runtime.exe
3225b3b910dd41a72db5396cd3751167efd89e8469dfbe14de171fcf2325ea18  ai_assist-1.1.2.zip
c9809c976064952b93b45ef1cf2fa2b6f5062f6b49c1ae5ac8d2a5b7d07ab82f  ai_assist-1.1.2-runtime.zip
```

## 复现插件包

```sh
python build.py --manifest-sha b6f512e22d1e1c65d4faa58445f2f4db24278d1e8f942937e03d4614cd9e9624 --runtime-sha cf604016721bcf6dea15ddeee3b3460c940e436f89cbe9f4befe4299d360cb3e --runtime-bytes 182721536
```
