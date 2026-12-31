# 构建、验证与发布

## 结构

- api.js 实现服务协议、请求调度、编号校验和图注补译。
- zotero.js 注册菜单与设置页，选择平台，使用标准输入输出与本机排版引擎交换 JSON，最后导入附件。
- tasks.js 和 panel.js 管理任务队列与设置。plugin 目录保存清单、图标与语言资源。
- 根目录的 Swift 文件为 macOS 引擎。windows 目录内的 geometry、compose、parallel 和 ocr 模块分别处理版面、绘制、页间流程和可选本机 OCR。
- scripts/deps.lock.json 锁定 Windows 运行环境、字体及其散列值。构建时按需下载到 build/cache，安装或翻译时无需联网下载依赖。

## 单独构建 Windows x64 版

使用 64 位 Python 3.14，在源码根目录执行以下命令。构建过程可以在 Windows 或 macOS 上运行。

    python scripts/build.py --target windows
    python tests/windows.py build/ParallelPDF-0.8.0-win-x64.xpi

Windows 测试会直接解压 XPI 并运行内置解释器。其他系统需在测试环境安装 pypdfium2==5.16.1，脚本会替换宿主解释器和对应平台的 PDFium 库。测试 PDF 在临时目录内生成，无需 API Key。Windows 测试失败时，请检查原生库载入、临时目录执行权限和系统架构，勿关闭系统防护。

## 本地生成通用包

使用 Apple 芯片 Mac、Xcode Command Line Tools、Python 3.14 和 Node.js 22 或更高版本。为测试建立独立虚拟环境。在项目根目录执行以下命令。

    python3 -m venv .venv
    source .venv/bin/activate
    python3 -m pip install pypdfium2==5.16.1 "Pillow>=12,<14"
    bash build.sh --repo leota101/ParallelPDF
    bash scripts/check-mac.sh
    python3 tests/windows.py build/ParallelPDF-0.8.0.xpi
    python3 scripts/release.py --repo leota101/ParallelPDF
    (cd dist && shasum -a 256 -c SHA256SUMS.txt)

执行 build.sh 会为 arm64 编译 Swift 引擎并验证本机签名，再将两个平台引擎和共用插件代码装入同一个 XPI。只需要 macOS 包时，编译完成后可运行 python3 scripts/build.py --target mac。测试会生成虚拟文档，使用模拟翻译并检查排版。若本机存在默认安装路径的 Zotero，还会验证实际清单规则。

## GitHub 发布

1. 保持 plugin/manifest.json 的插件 ID 不变。更新版本号、CHANGELOG.md 和 docs/RELEASE.md。派生项目若需要独立安装和更新，请同时更改插件 ID、首选项前缀、主页和更新地址。
2. 将源码提交至 main 分支。推送和拉取请求默认只构建及测试，不创建 Release。
3. 在 Actions → Build and test ParallelPDF → Run workflow 中选择 main，勾选创建草稿选项。工作流先在 macOS 构建通用包，再在 Windows 上解压并运行同一个 XPI 内的解释器与测试文档。两项成功后才创建草稿。需要仓库允许工作流写入 Releases，无需提供翻译密钥。
4. 打开 Releases 检查草稿。版本 0.8.0 对应标签 v0.8.0。下载草稿内 XPI，在 Windows 与 macOS 的 Zotero 10.x 中分别核对安装、设置、右键、进度、取消、带批注文档及新附件归属。系统 OCR 需要另测。确认后选择 Publish release。
5. 手动发布时，上传同一次构建的 dist 目录中三个文件。切勿混用不同构建的 XPI 与更新清单。自动更新跟随 GitHub 最新正式 Release，草稿及预发布版不会作为默认更新来源。检查 latest/download/updates.json 能被访问，下载地址指向当前版本且 SHA-256 相符。

插件兼容范围目前限定为 Zotero 10.x。更新清单内的版本、散列值和下载链接均由 scripts/release.py 从实际包生成。0.7.0 使用占位更新地址，需要手动安装一次新版。
