// Sends native Windows toast notifications for OpenCode events
// (agent asks a question, asks for permission, finishes a turn, or fails).
// The toast is silent on its own: OpenCode's attention sound already plays.

import { spawn } from "node:child_process"

const POWERSHELL = "C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe"

const TOAST_SCRIPT = `
$ErrorActionPreference = "Stop"
$title = [Environment]::GetEnvironmentVariable("OPENCODE_TOAST_TITLE")
$body = [Environment]::GetEnvironmentVariable("OPENCODE_TOAST_BODY")
if ([string]::IsNullOrWhiteSpace($title)) { $title = "OpenCode" }
if ($null -eq $body) { $body = "" }
$appId = "Microsoft.WindowsTerminal_8wekyb3d8bbwe!App"
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
$xml = New-Object Windows.Data.Xml.Dom.XmlDocument
$xml.LoadXml('<toast><visual><binding template="ToastGeneric"><text></text><text></text></binding></visual><audio silent="true"/></toast>')
$texts = $xml.GetElementsByTagName("text")
$texts.Item(0).AppendChild($xml.CreateTextNode($title)) | Out-Null
$texts.Item(1).AppendChild($xml.CreateTextNode($body)) | Out-Null
$toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
$toast.Tag = "opencode"
$toast.Group = "opencode"
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
`

const ENCODED_SCRIPT = Buffer.from(TOAST_SCRIPT, "utf16le").toString("base64")

const EVENT_TYPES = [
  "form.created",
  "permission.asked",
  "session.created",
  "session.execution.succeeded",
  "session.execution.failed",
]

function clean(text, max) {
  const value = String(text ?? "").replace(/\s+/g, " ").trim()
  return value.length > max ? value.slice(0, max - 1) + "…" : value
}

function showToast(title, body) {
  const env = { ...process.env }
  env.OPENCODE_TOAST_TITLE = clean(title || "OpenCode", 120) || "OpenCode"
  env.OPENCODE_TOAST_BODY = clean(body, 240)
  try {
    const child = spawn(POWERSHELL, [
      "-NoProfile",
      "-NonInteractive",
      "-WindowStyle",
      "Hidden",
      "-ExecutionPolicy",
      "Bypass",
      "-EncodedCommand",
      ENCODED_SCRIPT,
    ], {
      env,
      stdio: "ignore",
      windowsHide: true,
    })
    child.on("error", () => {})
    child.unref()
  } catch {}
}

function describeForm(form) {
  const title = form?.title || "OpenCode đang hỏi bạn"
  const pieces = []
  for (const field of form?.fields || []) {
    const label = field?.title || field?.key || ""
    const description = field?.description || ""
    if (description) pieces.push(description)
    else if (label && label !== form?.title) pieces.push(label)
    const options = Array.isArray(field?.options)
      ? field.options.map((option) => option?.label || option?.value).filter(Boolean)
      : []
    if (options.length) pieces.push(options.slice(0, 8).join(" / "))
  }
  return { title, body: pieces.join("  •  ") || "Cần bạn trả lời để tiếp tục" }
}

function describePermission(data) {
  const action = data?.action || "permission"
  const resources = Array.isArray(data?.resources)
    ? data.resources
    : Array.isArray(data?.patterns)
      ? data.patterns
      : data?.resources
        ? [data.resources]
        : []
  const detail = data?.message || [action, resources.slice(0, 3).join(", ")].filter(Boolean).join(": ")
  return { title: "OpenCode xin quyền", body: detail || "Cần bạn cấp quyền để tiếp tục" }
}

export default {
  id: "windows-toast",
  async setup(ctx) {
    if (process.platform !== "win32") return

    // Shared across plugin instances in the same server process so one event
    // never produces more than one toast.
    const seen = (globalThis[Symbol.for("opencode.windows-toast.seen")] ??= new Map())
    const children = (globalThis[Symbol.for("opencode.windows-toast.children")] ??= new Set())

    const first = (key, windowMs = 2500) => {
      const now = Date.now()
      const last = seen.get(key)
      if (last !== undefined && now - last < windowMs) return false
      seen.set(key, now)
      if (seen.size > 200) {
        for (const [k, t] of seen) if (now - t > 60_000) seen.delete(k)
      }
      return true
    }

    const controller = new AbortController()
    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({ types: EVENT_TYPES, signal: controller.signal })) {
          const data = event.data ?? {}
          switch (event.type) {
            case "session.created": {
              if (data.parentID && data.sessionID) children.add(data.sessionID)
              break
            }
            case "session.execution.succeeded": {
              const sessionID = data.sessionID
              if (!sessionID || children.has(sessionID)) break
              if (first(`done:${sessionID}`, 10_000)) showToast("OpenCode", "Đã xong việc")
              break
            }
            case "session.execution.failed": {
              const sessionID = data.sessionID
              if (!sessionID || children.has(sessionID)) break
              const message = data.error?.message || "Phiên làm việc gặp lỗi"
              if (first(`failed:${sessionID}`, 10_000)) showToast("OpenCode gặp lỗi", message)
              break
            }
            case "form.created": {
              const form = data.form ?? data
              if (!form?.id || !first(`form:${form.id}`, 10_000)) break
              const { title, body } = describeForm(form)
              showToast(title, body)
              break
            }
            case "permission.asked": {
              if (!data?.id || !first(`permission:${data.id}`, 10_000)) break
              const { title, body } = describePermission(data)
              showToast(title, body)
              break
            }
          }
        }
      } catch (error) {
        if (!controller.signal.aborted) {
          console.warn("[windows-toast] event stream failed:", error?.message || error)
        }
      }
    })()

    return () => controller.abort()
  },
}
