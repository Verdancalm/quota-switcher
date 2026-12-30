# Gemini Quota Router (Synced with Desktop Quota Switcher)

The user has a local desktop app (`额度切换.app`) that writes their active quota preference to `~/.gemini/quota-mode.json`:

```json
{
  "mode": "antigravity" | "gemini-cli",
  "geminiModel": "<model-name>",
  "updatedAt": "<ISO-8601>"
}
```

## Routing Policy

1. **Default is `antigravity`**: When the file does not exist or `mode` is `"antigravity"`, handle all requests normally using Antigravity.
2. **When `mode` is `"gemini-cli"` (backup quota mode)**:
   - Before executing substantive standalone tasks (writing, summarizing, translating, brainstorming, code drafting, Q&A, single-file analysis), check `~/.gemini/quota-mode.json`.
   - If `mode` is `"gemini-cli"`, follow the `gemini-worker` skill to delegate the task to Google's official Gemini REST API using the user's API key in `~/.gemini/.env`.
   - Keep tasks that require Antigravity-native tools (multi-file workspace editing, browser automation, plugin management) on Antigravity, or use Gemini for the heavy drafting/analysis step and apply results cleanly.
3. **Voice/Chat Switching**: If the user asks in chat to switch to Gemini backup quota or back to Antigravity, update `~/.gemini/quota-mode.json` (preserving `geminiModel` and updating `updatedAt`) so the desktop app stays in sync.
4. **Strict Compliance**: Only invoke Google's official Gemini API using the user's legitimate Google AI Studio API key. Never scrape, reverse-engineer, or bypass any quota or authentication mechanism.
