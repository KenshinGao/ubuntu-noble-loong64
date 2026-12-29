# DSH 权限与多会话能力核查

> 核查时间：2026-12-26
> 运行版本：DeepSeek Harness `0.3.0-rc.4`
> 运行 profile：`web`；GUI：`http://127.0.0.1:3080`

## 1. 当前权限

- 文件策略：`danger-full-access`（用户已授权全部权限）。
- 审批策略：`never ask`（不再弹出审批）。
- 可用的 Host Service 包括 `agents`、`sessions`、`agentTeams`、`workspaceController`、
  `workspaceRegistry`、`plugin_manager`、`schedule` 等；`cordis_inspect` 可只读查看。
- 当前会话可直接调用的工具包括：
  - `subagent`、`subagent_fork`、`send_message`、`list_agents`、`wait_agent`
  - `workflow`
  - `plugin_manager`、`schedule_create/list/edit`、`present`
  - 文件/命令/网络工具（`bash`、`read/write/edit/apply_patch`、`web_search/web_fetch` 等）

## 2. 多会话/多员工能力

### 已确认可用的方式：Subagent（AI 员工）

- 已实际创建 6 个 subagent，均与 lead 使用同一模型
  `workbuddy-global/deepseek-v4.1-flash`，在同一工作区
  `/data/dsh/ubuntu-loongarch64` 工作，拥有独立上下文。
- Subagent 容量：当前 6/8 running；最多 8 个并发。
- 每个 subagent 有独立 session 日志；可通过 `send_message` 继续对话，
  通过 `list_agents` 查看树；完成后 lead 自动收到完成通知。
- 这满足“AI 多会话、同工作区、写清任务即可开始”的需求。

### 独立 root 会话

- 当前 lead 工具集中没有“直接创建独立 root session”的工具。
- DSH 有 `schedule_create` 的 `target: new` / `new_once`，会在定时任务投递时
  打开新 root 会话；这是定时任务机制，本次未使用（用户未要求定时任务）。
- 如果需要在 GUI 侧栏出现独立的 root 会话，可由用户在 GUI 新建会话，
  或由 lead 在获得明确要求后通过 DSH profile/plugin 方式扩展。
- **Agent Teams**：Host 已挂载 `@deepseek-ai/dsh-agent-team`，但
  `defaultEnabled=false`；当前会话没有 Team 工具（Team 任务板）。
  团队目前用共享文件 `docs/team/backlog.md` + subagent 消息协作，不依赖 Team 工具。

## 3. 结论

- 可以自己创建 AI 员工会话（subagent），已创建 6 个并开始工作。
- 不能从当前接口直接创建独立 root 会话；如用户需要独立侧栏会话，可手动创建。
- 用户授予的全部权限已生效；为安全起见，团队约定除 `toolchain-eng` 的固定交叉工具链
  安装外，不做宿主系统修改。
