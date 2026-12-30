---
name: gemini-worker
description: Delegates standalone text, analysis, translation, brainstorming, and code drafting tasks to Google's official Gemini API (using the user's API key in ~/.gemini/.env) when ~/.gemini/quota-mode.json is set to gemini-cli, and keeps usage stats synced with the desktop Quota Switcher app.
---

# Gemini Worker (Official Gemini API Delegation)

## Reading Current Mode

Read `~/.gemini/quota-mode.json`:
- `mode: "antigravity"` -> Main mode. Do not call the backup Gemini API unless explicitly requested.
- `mode: "gemini-cli"` -> Backup Gemini quota mode. Delegate suitable standalone tasks to Google's official Gemini REST API (`generativelanguage.googleapis.com/v1beta/models/<model>:generateContent`).

## Invoking Official Gemini REST API

API key file: `~/.gemini/.env` (contains `GEMINI_API_KEY=...`, mode 0600).
Default model if `geminiModel` is `"auto"` or empty: `gemini-3.5-flash-lite`.

Use `curl --http1.1` or Python `urllib` with `GEMINI_API_KEY` loaded from `~/.gemini/.env`:
- Never print or echo the raw `GEMINI_API_KEY` in logs or chat output.
- After each successful call, update `~/.gemini/quota-usage.json` (`geminiRequests += 1`, `geminiTokens += usageMetadata.totalTokenCount`, and `perModel[model] += 1`) so the desktop app's per-model live progress bars update immediately.

## Updating Mode from Chat

When the user asks to switch mode in chat, write `~/.gemini/quota-mode.json` with `mode` set to `"gemini-cli"` or `"antigravity"`, keeping `geminiModel` intact and updating `updatedAt` to the current ISO-8601 timestamp. The desktop app polls this file every 2 seconds and updates its window and menu bar indicator automatically.
