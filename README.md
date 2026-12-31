<div align="center">
  <img src="plugin/translate.svg" width="62" height="62" alt="ParallelPDF">
  <h1>双页译读 · ParallelPDF</h1>
  <p>在 Zotero 中把英文论文排成左英文、右中文的同页对照 PDF。</p>
  <p><a href="https://github.com/leota101/ParallelPDF/releases">下载安装包</a> · <a href="docs/API.md">接口配置</a> · <a href="PRIVACY.md">隐私说明</a> · <a href="https://github.com/leota101/ParallelPDF/issues">反馈问题</a></p>
  <p>Zotero 10.x &nbsp;·&nbsp; Windows x64 &nbsp;·&nbsp; macOS 13+ Apple Silicon &nbsp;·&nbsp; MIT</p>
</div>

## 从原文到双语附件

在文献库中右键英文 PDF，选择 **双页译读 · 翻译全文**。每个原页对应一张加宽的双语页面。英文原件保留在原条目下，生成的 PDF 作为同一条目的新附件保存。可以同时选择多篇文献加入队列，在搜索栏左侧的翻译按钮中查看进度或取消任务。

| 功能 | 工作方式 |
| --- | --- |
| 自选翻译服务 | 22 种预设及协议选项，支持自有 API、OpenAI 兼容服务、DeepSeek、Claude、Gemini、DeepL 和本地模型 |
| 阅读顺序 | 根据文字坐标、栏宽、行距和留白组织正文，尝试合并跨栏和跨页句子 |
| 图注与公式 | 分别处理图注、分图编号、引用上标、上下角标和单位，无法确认对应关系时保留原文 |
| 图中文字 | 默认关闭。图注仍按正文处理。开启后额外使用本机 OCR，并将提取到的文字交给所选接口 |
| 参考文献与批注 | 尝试识别参考文献范围并保留英文。忽略独立批注，已合并进原页面的标记可能仍会显示 |
| 错误恢复 | 尝试按编号对齐、补译漏段、拆分异常批次。任务完成后提示保留原文的情况 |

## 安装

1. 打开 [Releases](https://github.com/leota101/ParallelPDF/releases)，在版本的 **Assets** 中下载文件名以 .xpi 结尾的通用安装包。Windows x64 与 Apple 芯片 Mac 使用同一文件，无需单独安装 Python。
2. 在 Zotero 的 **工具 → 插件** 中选择从文件安装，选中下载的 XPI。已安装 0.7.0 的用户可直接覆盖安装，原接口地址与模型设置继续使用。
3. 打开 **设置 → 双页译读**，选择翻译服务并填写地址、模型与密钥。点击 **测试连接**，看到中文测试结果后保存。密钥仅在本次 Zotero 会话中保留。
4. 右键原始 PDF 选择 **双页译读 · 翻译全文**。独立附件需要先创建父条目。翻译时可关闭任务窗口，退出 Zotero 会中止尚未完成的任务。

## 兼容性与边界

| 平台 | 本机引擎 | 说明 |
| --- | --- | --- |
| Windows 10/11 x64 | 内置 CPython、PDFium 与字形子集 | 首个 Windows 适配版本。可选 OCR 依赖系统的文字识别语言包。组织策略可能限制从临时目录启动程序 |
| macOS 13+，Apple Silicon | Swift、PDFKit、CoreText、Vision | 本机临时签名，未做 Apple 公证 |

当前面向英文转简体中文。复杂表格、扫描件、竖排、图内标记、低分辨率页面和密集公式可能保留原文或出现错位。Windows 引擎遇到整页旋转时保留该页原貌。两平台引擎的字体和断行会有所不同。右侧是渲染的原页背景与可选择的译文，原文批注、书签与交互链接不会同步到双语版。学术数据请与左页核对。

**数据与费用**　翻译会把待译文字及必要的符号说明发送到所选服务。排版分析在本机完成，不上传 PDF 或页面截图。测试、补译和重试均可能产生服务费用。详见 [数据处理说明](PRIVACY.md)。

## 开发

[构建、验证和发布](docs/BUILD.md) · [版本记录](CHANGELOG.md) · [贡献说明](CONTRIBUTING.md) · [第三方声明](THIRD_PARTY_NOTICES.md)

项目自身代码采用 [MIT 许可](LICENSE)。打包的解释器、PDF 库、字体等分别遵循其许可。ParallelPDF 是独立插件项目，与 Zotero 官方及各翻译服务商无隶属关系。

## English

ParallelPDF is a Zotero 10 add-on for side-by-side English and Simplified Chinese PDFs. Install the universal XPI from [Releases](https://github.com/leota101/ParallelPDF/releases), configure your provider and right-click an original PDF under a bibliographic item. The resulting bilingual PDF is added as a sibling attachment. The interface is in Chinese. The plugin sends text to your chosen provider. Layout analysis and optional OCR run locally.
