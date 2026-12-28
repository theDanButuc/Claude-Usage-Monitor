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
  - **Signed with a Developer ID:** in the macOS Keychain, encrypted. macOS lets only this app read it. A key saved by an older version is moved there at the first launch, and the unencrypted copies are deleted. v2.4.0 left copies in the app's cache and in the login window's cookies; v2.4.1 deletes them.
  - **Ad-hoc signed (all releases up to v2.3.4, and local builds):** in the app's preferences, `~/Library/Preferences/com.yourname.ClaudeUsageMonitor.plist`, in the login window's cookies and, up to v2.3.4, in the app's cache. **These copies are not encrypted.** Other software running under your macOS user account could read them and use your Claude.ai session. macOS doesn't give ad-hoc signed apps access to this part of the Keychain.
  - To check your copy, run `codesign -dv /Applications/ClaudeUsageMonitor.app`. `Signature=adhoc` means ad-hoc.
- The login window keeps its other cookies in the app's own data folders under `~/Library`.
- The app never reads or saves your password. You type it into the sign-in page itself.

**What it connects to**

- `claude.ai`: to sign in and to read your organizations, usage and routine runs. The session key is sent only here.
- The sign-in pages you choose, such as Google or Apple.
- `github.com`: to check for a new version at launch and every hour, and to download it if you click "Update Now". No account or usage data is sent.

It has no analytics and no server of its own, and it doesn't need an API key.

**How to remove your data**

1. In a browser, sign out of all devices from your Claude.ai settings. This ends the session, which deleting the app doesn't do.
2. Choose **Refresh Now** in the app. Claude.ai refuses the old key, so the app deletes it, from the Keychain too, and opens the login window.
3. Quit the app, delete it, then delete its data:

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
