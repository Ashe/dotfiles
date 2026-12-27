// Runs the agents hook in opencode, whose plugins see tool calls and permission checks
import { execFile } from "node:child_process"
import { isAbsolute, join } from "node:path"

const hook = "@hook@"

// agents-hook exits 0 to allow and 2 to block, and prints a prompt's reminder
function run(args: string[]): Promise<{ code: number; message: string; output: string }> {
  return new Promise((resolve) => {
    execFile(hook, args, { maxBuffer: 1 << 24 }, (error: any, stdout: string, stderr: string) => {
      const code = !error ? 0 : typeof error.code === "number" ? error.code : 1
      resolve({ code, message: String(stderr).trim(), output: String(stdout).trim() })
    })
  })
}

export default {
  id: "agents",
  async setup(ctx: any) {
    const cwd: string = ctx.location.directory
    const edits = new Map<string, string[]>()

    // Prompts are only marked here, since text added now would show up in the user's own message
    await ctx.session.hook("prompt", async (event: any) => {
      // A picked skill is the user's choice of plan
      if (event.prompt.skills?.length) return
      const session = await ctx.session.get({ sessionID: event.sessionID }).catch(() => undefined)
      // Subagents get their brief from an agent that already agreed on the problem
      if (session?.parentID) return
      // Only the start decides, and a long prompt would not fit in an argument
      const { code, output } = await run(["prompt", String(event.prompt.text ?? "").slice(0, 1000)])
      if (code === 0 && output) event.metadata = { ...event.metadata, agentsReminder: output }
    })

    // Every marked message keeps its reminder on every request, so the prompt cache stays valid
    await ctx.session.hook("context", (event: any) => {
      for (const message of event.messages) {
        const reminder = message.metadata?.agentsReminder
        if (message.role !== "user" || typeof reminder !== "string") continue
        message.content = [...message.content, { type: "text", text: `\n\n${reminder}` }]
      }
    })

    // Shell commands are checked whole here, since the permission check splits compound commands
    await ctx.tool.hook("execute.before", async (event: any) => {
      if (event.tool !== "shell") return
      const command = String(event.input?.command ?? "")
      if (!command) return
      const workdir = event.input?.workdir
      const dir = typeof workdir === "string" ? (isAbsolute(workdir) ? workdir : join(cwd, workdir)) : cwd
      const result = await run(["bash", dir, command])
      if (result.code === 2) throw new Error(result.message)
    })

    // Edits and reads are refused in the permission check, which sees every path a tool touches
    await ctx.permission.hook("evaluate", async (event: any) => {
      const id: string | undefined = event.source?.id
      const resources: string[] = [...(event.resources ?? [])]
      if (event.action === "edit") {
        for (const path of resources) {
          const result = await run(["write", cwd, path])
          if (result.code === 2) {
            event.effect = "deny"
            event.message = result.message
            return
          }
        }
        if (id) edits.set(id, resources)
        return
      }
      if (event.action === "read" || event.action === "grep" || event.action === "glob") {
        for (const path of resources) {
          const result = await run(["read", cwd, path])
          if (result.code === 2) {
            event.effect = "deny"
            event.message = result.message
            return
          }
        }
      }
    })

    // Format edited files once the edit has landed
    await ctx.tool.hook("execute.after", async (event: any) => {
      const paths = edits.get(event.id)
      if (!paths) return
      edits.delete(event.id)
      if (event.status !== "completed") return
      for (const path of paths) {
        const result = await run(["edit", cwd, path])
        if (result.code === 2) throw new Error(`The edit was applied, but ${result.message}`)
      }
    })
  },
}
