// Runs the agents hook in opencode, whose plugins see tool calls, permission checks and finished turns
import { execFile } from "node:child_process"
import { isAbsolute, join } from "node:path"

const hook = "@hook@"

// agents-hook maps its internal codes to these exits: 0 allows, 1 warns, 2 blocks and 3 asks
function run(args: string[]): Promise<{ code: number; message: string }> {
  return new Promise((resolve) => {
    execFile(hook, args, { maxBuffer: 1 << 24 }, (error: any, _stdout: string, stderr: string) => {
      const code = !error ? 0 : typeof error.code === "number" ? error.code : 1
      resolve({ code, message: String(stderr).trim() })
    })
  })
}

// Edits arrive as unified diffs, and the hook compares the removed lines with the added ones
function sides(patch: string): [string, string] {
  const removed: string[] = []
  const added: string[] = []
  for (const line of patch.split("\n")) {
    if (line.startsWith("--- ") || line.startsWith("+++ ")) continue
    if (line.startsWith("-")) removed.push(line.slice(1))
    else if (line.startsWith("+")) added.push(line.slice(1))
  }
  return [removed.join("\n"), added.join("\n")]
}

export default {
  id: "agents",
  async setup(ctx: any) {
    const cwd: string = ctx.location.directory
    const asks = new Map<string, string>()
    const edits = new Map<string, string[]>()
    const sentBack = new Set<string>()

    // Shell commands are checked whole here, since the permission check splits compound commands
    await ctx.tool.hook("execute.before", async (event: any) => {
      if (event.tool !== "shell") return
      const command = String(event.input?.command ?? "")
      if (!command) return
      const workdir = event.input?.workdir
      const dir = typeof workdir === "string" ? (isAbsolute(workdir) ? workdir : join(cwd, workdir)) : cwd
      const result = await run(["bash", dir, command])
      if (result.code === 2) throw new Error(result.message)
      if (result.code === 3) asks.set(event.id, result.message || "The agents hook asks for approval")
    })

    // The permission check runs after execute.before with the call's id, and is where opencode can ask
    await ctx.permission.hook("evaluate", async (event: any) => {
      const id: string | undefined = event.source?.id
      const resources: string[] = [...(event.resources ?? [])]
      if (event.action === "shell") {
        if (!id || !asks.has(id)) return
        event.effect = "ask"
        event.message = asks.get(id)
        asks.delete(id)
        return
      }
      if (event.action === "edit") {
        const patches = new Map<string, string>()
        for (const file of event.metadata?.files ?? []) patches.set(file.file, String(file.patch ?? ""))
        for (const path of resources) {
          const patch = patches.get(path)
          const result = await run(patch === undefined ? ["write", cwd, path] : ["write", cwd, path, ...sides(patch)])
          if (result.code === 2) {
            event.effect = "deny"
            event.message = result.message
            return
          }
          if (result.code === 3) {
            event.effect = "ask"
            event.message = result.message || "The agents hook asks for approval"
          }
        }
        for (const path of resources) await run(["watch", event.sessionID, cwd, path])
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

    // A failed Stop check sends the agent back once, and warnings are dropped since any message a plugin adds starts a turn
    const stop = async (sessionID: string) => {
      const again = sentBack.delete(sessionID)
      const result = await run(["stop", sessionID, String(again), cwd])
      if (result.code !== 2) return
      sentBack.add(sessionID)
      await ctx.session.prompt({ sessionID, text: result.message })
    }
    const controller = new AbortController()
    void (async () => {
      for await (const event of ctx.event.subscribe({ signal: controller.signal, types: ["session.execution.succeeded"] })) {
        const sessionID = event.data?.sessionID
        if (typeof sessionID === "string") void stop(sessionID).catch(() => {})
      }
    })().catch(() => {})
    return () => controller.abort()
  },
}
