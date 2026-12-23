# Security Policy

## Supported Versions

| Version | Supported |
|---------|-----------|
| ≥ 1.4.x | ✅ Yes     |
| < 1.4   | ❌ No      |

## How It Works (Transparency)

ClaudeUsageMonitor reads your usage by calling Claude.ai's internal API directly. A web view is used only for the login window, which has its own cookie store, separate from Safari's.

**What it stores on your Mac**

- After you sign in, the app saves your Claude.ai session key (the `sessionKey` cookie) in its preferences: `~/Library/Preferences/com.yourname.ClaudeUsageMonitor.plist`. **The key is not encrypted.** Other software running under your macOS user account could read it and use your Claude.ai session. Moving it to the Keychain is planned in [#22](https://github.com/theDanButuc/Claude-Usage-Monitor/issues/22).
- The login window keeps its cookies in the app's own data folders under `~/Library`.
- The app never reads or saves your password. You type it into the sign-in page itself.

**What it connects to**

- `claude.ai`: to sign in and to read your organizations, usage and routine runs. The session key is sent only here.
- The sign-in pages you choose, such as Google or Apple.
- `github.com`: to check for a new version at launch and every hour, and to download it if you click "Update Now". No account or usage data is sent.

It has no analytics and no server of its own, and it doesn't need an API key.

**How to remove your data**

1. Quit the app.
2. In a browser, sign out of all devices from your Claude.ai settings if you think the session key was exposed. Deleting the app doesn't end the session.
3. Delete the app, then its data:

```bash
defaults delete com.yourname.ClaudeUsageMonitor
rm -rf ~/Library/{WebKit,Caches,HTTPStorages}/com.yourname.ClaudeUsageMonitor
rm -f ~/Library/HTTPStorages/com.yourname.ClaudeUsageMonitor.binarycookies
```

The app is open source — you can audit every line at [github.com/theDanButuc/Claude-Usage-Monitor](https://github.com/theDanButuc/Claude-Usage-Monitor).

## Reporting a Vulnerability

If you discover a security vulnerability, please **do not open a public GitHub Issue**.

Instead, report it privately:

1. Go to the [Security tab](https://github.com/theDanButuc/Claude-Usage-Monitor/security/advisories/new) on GitHub
2. Click **"Report a vulnerability"**
3. Describe the issue with as much detail as possible

You can expect a response within **48 hours**. If the vulnerability is confirmed, a fix will be released as soon as possible and you will be credited in the release notes (unless you prefer to remain anonymous).
