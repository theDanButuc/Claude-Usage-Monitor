# Security Policy

## Supported Versions

| Version | Supported |
|---------|-----------|
| ≥ 1.4.x | ✅ Yes     |
| < 1.4   | ❌ No      |

## How It Works (Transparency)

ClaudeUsageMonitor reads your usage by calling Claude.ai's internal API directly. A web view is used only for the login window, which has its own cookie store, separate from Safari's.

**What it stores on your Mac**

- After you sign in, the app saves your Claude.ai session key (the `sessionKey` cookie). Where depends on how your copy is signed:
  - **Signed with a Developer ID:** in your login keychain, encrypted. macOS asks for your permission before another app can read it. A key saved by an older version is moved there at the first launch, and the unencrypted copies are deleted.
  - **Ad-hoc signed (all releases up to v2.3.4, and local builds):** in the app's preferences, `~/Library/Preferences/com.yourname.ClaudeUsageMonitor.plist`, and in the login window's cookies. **These copies are not encrypted.** Other software running under your macOS user account could read them and use your Claude.ai session. The Keychain can't be used here because an ad-hoc signature changes with every version, so macOS would block the key after each update.
  - To check your copy, run `codesign -dv /Applications/ClaudeUsageMonitor.app`. `Signature=adhoc` means ad-hoc.
- The login window keeps its other cookies in the app's own data folders under `~/Library`.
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
security delete-generic-password -s com.yourname.ClaudeUsageMonitor   # "could not be found" is fine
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
