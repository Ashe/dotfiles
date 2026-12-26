// Runs the agents hook in opencode, whose plugins see tool calls and permission checks
import { execFile } from "node:child_process"
import { isAbsolute, join } from "node:path"

const hook = "@hook@"

// agents-hook exits 0 to allow and 2 to block
function run(args: string[]): Promise<{ code: number; message: string }> {
  return new Promise((resolve) => {
    execFile(hook, args, { maxBuffer: 1 << 24 }, (error: any, _stdout: string, stderr: string) => {
      const code = !error ? 0 : typeof error.code === "number" ? error.code : 1
      resolve({ code, message: String(stderr).trim() })
    })
  })
}

export default {
  id: "agents",
  async setup(ctx: any) {
    const cwd: string = ctx.location.directory
    const edits = new Map<string, string[]>()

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
