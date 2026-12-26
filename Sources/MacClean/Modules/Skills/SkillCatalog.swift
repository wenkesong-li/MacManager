/// A curated list, grouped by task. A skill's manifest name can differ from its folder.
struct CommunitySkill: Identifiable, Sendable {
    let name: String
    let source: SkillSource
    let summary: String
    let english: String
    let icon: String
    let category: String

    var id: String { source.repository + "/" + source.path }

    static let catalog: [CommunitySkill] = [
        CommunitySkill(
            name: "gh-fix-ci",
            source: SkillSource(repository: "openai/skills", path: "skills/.curated/gh-fix-ci"),
            summary: "用 GitHub CLI 查看 PR 中失败的 Actions 任务，从日志中定位报错并拟定修复方案。",
            english: "Use GitHub CLI to identify failing Actions checks on a pull request, trace errors in the logs and propose a fix.",
            icon: "hammer", category: "开发"
        ),
        CommunitySkill(
            name: "using-git-worktrees",
            source: SkillSource(repository: "obra/superpowers", path: "skills/using-git-worktrees"),
            summary: "为新需求创建独立的 Git 工作树，方便同时开发多个分支并保留当前改动。",
            english: "Set up a separate Git worktree for a feature so you can switch tasks without disturbing local changes.",
            icon: "point.3.connected.trianglepath.dotted", category: "开发"
        ),
        CommunitySkill(
            name: "vercel-react-best-practices",
            source: SkillSource(repository: "vercel-labs/agent-skills", path: "skills/react-best-practices"),
            summary: "审查 React 和 Next.js 页面，找出拖慢加载的串行请求、过大的依赖和重复渲染。",
            english: "Review React and Next.js pages for request waterfalls, oversized bundles and unnecessary renders.",
            icon: "speedometer", category: "开发"
        ),
        CommunitySkill(
            name: "find-skills",
            source: SkillSource(repository: "vercel-labs/skills", path: "skills/find-skills"),
            summary: "根据任务描述，用 npx skills 搜索社区技能，查看候选项目和安装方式。",
            english: "Search the community catalog with npx skills and compare options and installation steps for your task.",
            icon: "magnifyingglass", category: "效率"
        ),
        CommunitySkill(
            name: "obsidian-markdown",
            source: SkillSource(repository: "obsidianmd/obsidian-skills", path: "plugins/obsidian/skills/obsidian-markdown"),
            summary: "把零散资料整理成 Obsidian 笔记，用双向链接、属性和嵌入内容串联相关主题。",
            english: "Organize notes in Obsidian Markdown using internal links, properties and embedded content.",
            icon: "book.closed", category: "效率"
        ),
        CommunitySkill(
            name: "gh-address-comments",
            source: SkillSource(repository: "openai/skills", path: "skills/.curated/gh-address-comments"),
            summary: "用 GitHub CLI 汇总当前分支的 PR 评审意见，按你选定的条目逐项修改。",
            english: "Collect review comments on the current branch's pull request with GitHub CLI and address the ones you select.",
            icon: "text.bubble", category: "效率"
        ),
        CommunitySkill(
            name: "web-design-guidelines",
            source: SkillSource(repository: "vercel-labs/agent-skills", path: "skills/web-design-guidelines"),
            summary: "对照 Vercel 网页界面指南审查代码，找出键盘操作、可访问性和交互反馈问题。",
            english: "Check interface code against Vercel's guidelines for keyboard navigation, accessibility and interaction feedback.",
            icon: "macwindow", category: "设计"
        ),
        CommunitySkill(
            name: "figma-implement-design",
            source: SkillSource(repository: "openai/skills", path: "skills/.curated/figma-implement-design"),
            summary: "连接 Figma MCP 后，把设计稿转换成项目组件，并对照原稿核对间距、字体和布局。",
            english: "Use Figma MCP to turn a design into project components and check spacing, typography and layout against the original.",
            icon: "square.on.square", category: "设计"
        ),
        CommunitySkill(
            name: "json-canvas",
            source: SkillSource(repository: "obsidianmd/obsidian-skills", path: "plugins/obsidian/skills/json-canvas"),
            summary: "将需求或业务流程绘成可编辑的 .canvas 文件，在 Obsidian 中调整节点、分组和连线。",
            english: "Map requirements or workflows to editable .canvas files with nodes, groups and connections for Obsidian.",
            icon: "rectangle.3.group", category: "设计"
        ),
        CommunitySkill(
            name: "defuddle",
            source: SkillSource(repository: "obsidianmd/obsidian-skills", path: "plugins/obsidian/skills/defuddle"),
            summary: "用 Defuddle CLI 提取网页正文并转成 Markdown，减少导航栏等无关内容，方便整理资料。",
            english: "Extract the main text of a webpage as Markdown with Defuddle CLI, leaving out clutter such as navigation links.",
            icon: "doc.plaintext", category: "研究"
        ),
        CommunitySkill(
            name: "jupyter-notebook",
            source: SkillSource(repository: "openai/skills", path: "skills/.curated/jupyter-notebook"),
            summary: "从模板创建或编辑 Jupyter 笔记本，把数据探索、实验步骤和结果整理在同一份文件中。",
            english: "Create or edit Jupyter notebooks from templates to keep data exploration, experiment steps and results together.",
            icon: "chart.xyaxis.line", category: "研究"
        ),
        CommunitySkill(
            name: "notion-research-documentation",
            source: SkillSource(repository: "openai/skills", path: "skills/.curated/notion-research-documentation"),
            summary: "连接 Notion MCP 后，跨页面汇总资料，生成附原始出处的调研简报或方案对比。",
            english: "Use Notion MCP to combine material from several pages into a research brief or comparison with source citations.",
            icon: "doc.text.magnifyingglass", category: "研究"
        )
    ]
}
