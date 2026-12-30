## 游戏内升级

1. 在「选项 → Mod 管理器」检查更新，应用「AI 辅助」1.1.3，保存并重启。首次使用请从[工坊](https://bpb.iotun.com/mods/ai_assist)安装。
2. 进入「AI 辅助 → 设置 → 安装运行环境」。从 1.1.2 升级也需点击一次。校验通过后替换旧环境，保留设置和个人权重。后台 EXE 未签名，不需要单独打开。
3. 手动开局，进店点「自动」。内置 A2A P3 第 332 代仅支持紫人（收割者）遗物箱开局，约铂金水平为作者估计。

Windows x64、Steam 1.1.10，需 AVX2，FP16 另需 F16C。预留 1.5 GB。原生运行环境约 13.4 MiB，无需 Python 或 PyTorch。首次安装从 [cttt-des/BackpackBattles-Simulator v0.7.8](https://github.com/cttt-des/BackpackBattles-Simulator/releases/tag/v0.7.8) 获取并验证模拟器。外部模型可直接使用[本机 HTTP 接口](https://github.com/denmouv/bpb_mod_ai_assist/blob/v1.1.3/protocol.txt)。

清理空间时，请重启游戏后在标题页打开 AI 设置，先卸载运行环境，再从管理器卸载插件。运行环境卸载不会删除存档、个人权重和设置。

## 附件校验

以下为 SHA-256。手工导入用 ai_assist-1.1.3.zip。带 -runtime 的小包供游戏内管理器使用。

```
10a149c3e353102b5b4bdbaabf03365c36d5a8257c725022348def7b5a67af72  ai_assist-1.1.3.zip
6425b87faf7c813f3bc8776c4c5a8a61dc5579c4a9dd59bd5238a4bc4eb59a01  ai_assist-1.1.3-runtime.zip
86e82fdd06bf0078ed5f2a9ec83731813f086db760c196e0ca4dd52d733fd08d  BPB-AI-P3-1.1.3-Runtime.exe
```
