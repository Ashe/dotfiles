# Builds llama-swap's config from the run configs Strata writes for each installed model
{
  healthCheckTimeout: 600,
  globalTTL: $ttl,

  # Keep no copies of prompts, and let no website read replies
  captureBuffer: 0,
  security: { cors: { allowedOrigins: ["http://127.0.0.1:\($port)", "http://localhost:\($port)"] } },

  models: (
    [
      inputs
      | input_filename as $file
      | (.args | index("--max-context")) as $context
      | {
          key: ($file | split("/") | last | ltrimstr("strata-") | rtrimstr(".json")),
          value: {
            cmd: "\($cli) serve --profile \($file | @sh) --host 127.0.0.1 --port ${PORT}",
            useModelName: .model_name,
            capabilities: (
              {
                in: (["text"] + if .vision then ["image"] else [] end),
                out: ["text"],
                tools: true
              }
              + if $context then { context: (.args[$context + 1] | tonumber) } else {} end
            )
          }
        }
    ]
    | from_entries
  )
}
