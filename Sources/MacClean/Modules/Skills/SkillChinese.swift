import Foundation

/// Display text only. Keep the original front matter and update checks untouched.
enum SkillChinese {
    static func summary(for skill: InstalledSkill) -> String? {
        let original = skill.manifest.summary
        if original.unicodeScalars.lazy.filter({ (0x4E00...0x9FFF).contains($0.value) }).prefix(6).count == 6 {
            return original
        }
        let name = skill.name.lowercased()
        if name == "skill-creator", skill.directory.deletingLastPathComponent().lastPathComponent == ".system" {
            return "创建或更新 Codex 技能，编写触发条件、使用说明并整理配套资源。"
        }
        if name == "pdf", skill.provider.contains(" · pdf ") {
            return "制作和填写 PDF 表单，逐页渲染并检查版式、字体和内容。"
        }
        if skill.manifest.publisher.lowercased() == "google" {
            if original.contains("Analytics Data API") {
                return "通过 Google Analytics 数据接口查询访问指标，校验维度组合并生成自定义报表。"
            }
            if name.hasSuffix("-basics"), original.contains("CLI login"), original.contains("project creation") {
                let product = name.split(separator: "-").first?.capitalized ?? "Google"
                return "安装并登录 \(product) 命令行工具，创建或切换项目并下载应用配置。"
            }
        }
        if original.contains("browser profiles"), original.contains("authorized browsing") {
            return "通过本机命令行切换浏览器配置，在独立环境中测试表单、查看页面并截图。"
        }
        return descriptions[name] ?? CommunitySkill.catalog.first {
            $0.name == skill.name && $0.source.repository.lowercased() == skill.source.repository.lowercased()
                && $0.source.path == skill.source.path
        }?.summary
    }

    private static let descriptions = [
        // Codex
        "create-statusline": "为 Codex 命令行创建并启用自定义状态栏，在终端底部显示所需信息。",
        "imagegen": "根据文字或参考图生成和编辑图片，制作插画、贴图、产品样机及透明背景素材。",
        "match-settings-to-the-task": "根据任务对速度、深度和成本的要求，调整 Codex 推理和并行工作设置。",
        "openai-docs": "查阅 OpenAI 官方资料，解答 Codex 和 ChatGPT 的设置、权限及故障问题，指导首次接入 API。",
        "review-agent": "以只读方式审查代码变更，定位可复现的缺陷并说明影响与修复位置。",
        "skill-installer": "查看可安装的 Codex 技能，从精选目录或指定的 GitHub 仓库安装技能。",

        // Shared tools
        "academy-guide": "根据 Claude 使用问题，推荐对应的官方课程、教程和实操案例。",
        "algorithmic-art": "用 p5.js 编写生成式艺术作品，通过随机种子复现图案并交互调整参数。",
        "brand-guidelines": "将 Anthropic 官方配色和字体应用到文档、演示稿和其他设计作品中。",
        "canvas-design": "设计海报、艺术作品和静态视觉稿，输出 PNG 或 PDF 文件。",
        "claude-api": "接入 Claude API 和 Anthropic SDK，处理流式响应、工具调用、缓存、计费及模型迁移。",
        "deep-research": "安排多个智能体并行调研复杂问题，交叉核对信息并汇总研究结论。",
        "discernment-nudge": "针对建议、草稿或分析提出复核问题，帮助检查关键事实、假设和遗漏。",
        "doc-coauthoring": "协作编写提案、技术规范和决策文档，从整理背景到分段修订并检查可读性。",
        "docx": "创建、读取和编辑 Word 文档及模板，调整格式、目录、页眉页脚和修订内容。",
        "frontend-design": "根据产品用途确定界面视觉风格，设计布局、字体、配色和交互细节。",
        "gemini-frontend-design": "设计并实现网站或网页应用，统一布局、字体、配色和定制图像。",
        "impeccable": "审查并改进前端界面的视觉层级、易用性、动效和不同屏幕下的表现。",
        "internal-comms": "按团队惯用格式起草内部公告、项目进展、工作简报和常见问题解答。",
        "mcp-builder": "构建 MCP 服务，设计工具接口，让智能体调用外部服务和数据。",
        "pdf": "提取 PDF 的文字和表格，合并、拆分或旋转页面，识别扫描件并填写表单。",
        "pptx": "创建、读取和修改 PowerPoint 演示文稿及模板，整理页面、版式和演讲备注。",
        "reverse-engineer-anything": "分析编译产物、应用包和运行记录，梳理功能实现、比较版本并重建运行环境。",
        "shadcn": "在项目中搜索、添加、组合和调试 shadcn 界面组件，统一样式并修复显示问题。",
        "skill-creator": "创建、优化和评估技能，通过样例比较效果并改进触发条件。",
        "slack-gif-creator": "制作适合 Slack 发送的 GIF 动图，检查尺寸、文件大小和动画效果。",
        "design-taste-frontend": "设计和评审官网、产品落地页、作品集与工作台，优化排版、视觉识别和交互。",
        "theme-factory": "为文档、幻灯片、报告或网页套用配色和字体主题，也可创建自定义主题。",
        "ui-ux-pro-max": "为网页、移动端和桌面应用制定界面方案，检查组件、配色、交互和可访问性。",
        "web-artifacts-builder": "用 React、Tailwind CSS 和组件库制作支持交互与状态管理的网页作品。",
        "webapp-testing": "用 Playwright 操作本地网页，验证交互流程并通过截图和浏览器日志排查问题。",
        "xlsx": "创建、读取和修复 Excel 或分隔文本表格，整理数据、设置公式并调整格式。",

        // Taste design subskills
        "taste-brand-mark": "为缺少品牌标识的页面设计单色标志、文字标志、组合标识和网站图标。",
        "taste-style-character": "设计能演示操作、响应界面状态的原创角色，帮助用户理解交互流程。",
        "taste-data-picture": "用趋势线、对比图、时间表或仪表呈现数据之间的关系。",
        "taste-illustrate": "为插画风格的网页绘制产品外观、使用效果或游戏场景。",
        "taste-image-direction": "编排本地照片，通过裁剪、大小和顺序展示场所、项目或产品。",
        "taste-style-index": "为作品集、商品目录、出版物和日程表设计易于浏览的索引页面。",
        "taste-mascot": "绘制原创 SVG 品牌吉祥物及多种姿态，让角色在页面中引导用户。",
        "taste-style-objects": "为产品、材料样本和静物选择构图与展示方式，突出形态和质感。",
        "taste-style-operations": "设计适合排班、对账、资源分配、监控和审核等操作的业务界面。",
        "taste-style-photographic": "安排照片和视频的取景与布局，兼顾手机和桌面屏幕。",
        "taste-style-print": "为海报、出版物和邀请函设计印刷风格的版式与信息层级。",
        "taste-style-signal": "为软件宣传、音频展示和数据示例设计突出关键信息的视觉表现。",
        "taste-style-space": "通过构图和版面组织展示建筑、场馆及行进路线。",
        "taste-style-type": "为以文字造型为主的页面设计字体、字号、间距和排版层级。",
        "taste-style-workspace": "为编辑器、设置页、数据看板和任务队列设计工作区布局。",

        // Google developer tools
        "bigquery-ai-ml": "用 BigQuery SQL 训练和调用模型，进行时间序列预测、异常检测和影响因素分析。",
        "cloud-run-basics": "部署和管理 Cloud Run 服务、批处理作业及后台工作进程，查看实例状态。",
        "developing-genkit-js": "用 Node.js 和 TypeScript 开发 Genkit 应用，编排模型、智能体及工具调用流程。",
        "finding-google-skills": "根据开发任务从 Google 技能目录中查找合适的工具、平台方案和配置指南。",
        "gemini-api": "通过 Google Gen AI SDK 接入 Gemini 模型，配置调用参数并处理模型响应。",
        "gemini-interactions-api": "使用 Gemini Interactions API 保存交互上下文，构建多轮对话和多模型协作流程。",
        "gemini-live-api": "通过 WebSocket 接入 Gemini 实时音视频会话，排查连接和双向流传输问题。",
        "gke-basics": "创建和管理 GKE 集群，选择集群模式、获取访问凭据并部署 Kubernetes 工作负载。",
        "google-ads-api-quickstart": "配置 Google Ads API 凭据和客户端，运行首次广告系列查询。",
        "google-cloud-recipe-auth": "配置 Google Cloud 身份认证和 IAM 权限，处理用户及服务账号的授权问题。",
        "google-cloud-recipe-onboarding": "引导首次使用 Google Cloud，完成账号、计费、项目设置和首个资源部署。",
        "google-cloud-release-radar": "跟踪 Google Cloud 产品更新，按关注的服务筛选发布说明并汇总变更。",
        "google-cloud-solution-build-deploy-agents": "规划、构建和部署 Google Cloud 上的单智能体或多智能体应用。",
        "google-cloud-storage-basics": "管理 Google Cloud Storage 存储桶和对象，上传、下载及整理云端文件。",
        "google-mobile-ads-get-started": "接入 Google 移动广告 SDK，完成安装、应用配置和初始化。",
        "litert-google-tensor": "为 Google Tensor 芯片上的 TPU 预编译 LiteRT 模型，支持 Linux 或 Colab 环境。",
        "retrieving-developer-knowledge": "检索 Google 官方开发文档，汇总云平台、人工智能、Android 和网页开发资料。",
        "sign-in-with-google-web": "为网站接入 Google 登录，配置身份服务并检查登录流程与安全设置。",

        // Connected tools
        "plan": "梳理任务目标、关键取舍和待确认问题，形成一份可执行的计划。",
        "visualize": "在对话中创建交互图表、地图和模拟工具，比较方案并观察参数变化的影响。",
        "generate-audio": "生成音效、配乐、环境声或语音，取回已保存的音频供试听和下载。",
        "google-docs": "通过已连接的 Google 文档创建和编辑在线文档。",
        "google-drive": "查找和整理 Google 云端硬盘文件，管理共享、导出文件并查看修订记录。",
        "google-drive-comments": "在 Google 文档、表格、幻灯片和云端硬盘文件的指定位置添加、回复或解决评论。",
        "google-sheets": "按工作表和单元格范围查询、分析并修改 Google 表格数据。",
        "google-slides": "使用 Google 幻灯片创建和编辑演示稿，从参考文件提取版式和设计规范。",
        "maintain-space": "根据新资料更新现有 ChatGPT 页面和空间内容，支持周期性维护。",
        "manage-schedules": "查看空间页面的定时任务，创建、修改或移除周期性自动化安排。",
        "organize-space": "整理 ChatGPT 空间的页面层级和结构，按用途重新组织已有内容。",
        "page-comments": "处理页面、幻灯片或工作簿中的评论任务，在原讨论串中回复。",
        "write-page": "创建和编辑 ChatGPT 页面，保存笔记、整理资料或修改指定文本。",
        "plugin-management": "查找适合任务的插件，协助安装、配置和管理服务连接。",
        "sites": "创建、修改和发布网站，支持落地页、门户、仪表盘和交互工具。",
        "sites-remix": "以指定的现有站点为基础创建新站点，并按需要调整内容和设计。",
        "video-understanding": "查看视频中的画面和声音，概括内容或定位指定片段。",
        "create-pet": "根据创意或参考图制作动画宠物，检查素材、预览效果并启用。",
        "pets": "查看、预览、切换、下载或删除 ChatGPT 中的动画宠物。",
        "update-pet": "更新自定义动画宠物的名称、说明或动画素材，检查并修复显示问题。",
        "documents": "编辑 Word 文档、标记修订并添加批注，逐页检查渲染后的排版。",
        "presentations": "创建和编辑幻灯片，结合已有演示稿、模板及目标平台安排制作流程。",
        "excel-live-control": "通过 Excel 加载项或已连接的会话直接操作当前打开的工作簿。",
        "spreadsheets": "制作、编辑和分析电子表格，处理 Excel、CSV、Google 表格及空间中的在线表格。",
        "template-creator": "将常用文档、电子表格或演示稿的格式制作成可复用的个人模板技能。",

        // Templates
        "artifact-template-analytics-dashboard": "用数据看板模板制作电子表格，跟踪获客、互动和转化指标。",
        "artifact-template-business-review": "用业务回顾模板制作演示稿，展示业绩、关键指标和后续行动。",
        "artifact-template-design-report": "用设计报告模板整理项目背景、设计方案、依据和建议。",
        "artifact-template-experiment-analysis": "用实验分析模板记录假设、实验设计、结果和结论。",
        "artifact-template-financial-budget": "用财务预算模板制作表格，比较预算、实际支出和不同情景。",
        "artifact-template-investment-committee-memo": "用投资委员会备忘录模板梳理投资理由、风险及决策建议。",
        "artifact-template-legal-memorandum": "用法律备忘录模板组织争议问题、相关规则、分析和结论。",
        "artifact-template-market-trends-report": "用市场趋势模板制作演示稿，呈现行业变化和市场机会。",
        "artifact-template-minimal-letterhead": "用简洁信笺模板编写商务信函及正式往来文件。",
        "artifact-template-operating-calendar": "用运营日历模板编排年度和月度工作、关键日期与负责人。",
        "artifact-template-operating-review": "用运营复盘模板制作周会演示稿，回顾指标、问题和行动安排。",
        "artifact-template-project-kickoff": "用项目启动模板介绍目标、范围、职责和里程碑。",
        "artifact-template-project-tracker": "用项目跟踪表管理任务、负责人、期限和完成进度。",
        "artifact-template-sales-pipeline": "用销售跟踪表管理商机阶段、负责人和预期成交金额。",
        "artifact-template-simple-dark-mode": "使用简洁的深色幻灯片模板制作演示文稿。",
        "artifact-template-simple-light-mode": "使用简洁的浅色幻灯片模板制作演示文稿。",
        "artifact-template-strategy-memorandum": "用战略备忘录模板阐述背景、备选方案、建议及实施计划。",
        "artifact-template-system-design": "用系统设计模板记录架构、需求、组件和技术取舍。",
        "artifact-template-team-alignment": "用团队协作模板制作会议演示稿，明确共同目标、角色和工作方式。",
        "artifact-template-three-statement-forecast": "用财务预测模板联动利润表、资产负债表和现金流量表。"
    ]
}
