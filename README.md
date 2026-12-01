# Codex Screen Bar

A Windows screenshot assistant that sends an image to the installed Codex CLI and displays the answer on the Ctrl+Alt+Delete desktop. Screenshots share one saved Codex conversation until you choose **Fresh context**.

The screenshot worker runs under your normal Windows account. A separate SYSTEM process displays the answer bar. Setup uses standard Windows administrator approval to install that helper.

## Requirements

- Windows 11 on x64 hardware. Other Windows versions and ARM64 are untested.
- Windows PowerShell 5.1 and the 64-bit .NET Framework C# compiler supplied with the Windows .NET Framework installation.
- A signed-in Windows account with administrator rights. Accept UAC using that same account. Setup under a different administrator account is unsupported.
- An installed and authenticated Codex CLI, with access to a model that accepts images. The implementation was tested with Codex CLI 0.172.0 and its JSON event and session-resume interfaces.
- Internet access for Codex requests.
- Optional ASUS ROG-key integration requires G-Helper, an existing `GHelper_<your Windows SID>` scheduled task, and `%APPDATA%\GHelper\config.json`. The supplied binding uses G-Helper's M4 action. Devices with different ROG-key mappings need separate testing.

Check your Codex installation before setup.

```powershell
codex --version
codex login
codex login status
```

The scripts use the existing Codex installation and account. They do not install Codex or store a second copy of your credentials. Consult the [official Codex CLI documentation](https://developers.openai.com/codex/cli/) for installation and authentication.

## One-command setup

Download or clone this repository, open **Windows PowerShell** in its root folder, and run one of these commands. Setup displays a UAC prompt, compiles the source, installs the components, creates desktop shortcuts, configures automatic startup, and starts the workflow.

For the ASUS ROG key through G-Helper:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -RogKey
```

For the keyboard shortcut without changing G-Helper:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1
```

The native `codex.exe` is discovered from PATH or the standard npm installation layout. For a different layout, supply its full path.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -CodexPath "D:\Tools\Codex\codex.exe"
```

Use `-CaptureMethod screen` during installation to select direct screen capture. The default `window` mode first attempts the foreground window and falls back to the primary display.

Setup is intended for a single configured Windows user at the local console. It creates scheduled tasks named `CodexScreenBar-Worker` and `CodexScreenBar-SecureRenderer`. The worker starts at sign-in with a two-second delay. The secure-bar launcher starts with a ten-second delay. Codex starts automatically when a screenshot is requested.

## Everyday use

1. Open the question, code, or app you want to capture.
2. Press **ROG** if configured, or **Ctrl+Alt+F10**.
3. Allow time for capture and the Codex request. Duration depends on connectivity and the model.
4. Press **Ctrl+Alt+Delete** to read the answer in the bottom bar.
5. Press **Esc** to return to your desktop.

If a capture request starts while the security screen is open, it waits up to 15 seconds for an accessible user desktop. Press Esc during that wait. The screenshot is taken on the user desktop.

The response prompt requests short direct answers, exact MCQ option labels, small complete coding solutions, essential instructions, and a short screen description when no task is visible. Image quality and model reasoning still affect correctness.

## Context, start, and stop controls

| Control | Effect |
| --- | --- |
| Fresh context on the secure bar | Starts a separate conversation and cancels a pending answer from the previous context. |
| Fresh Codex Context desktop shortcut | Performs the same reset from the normal desktop. |
| Stop system on the secure bar | Cancels the request and stops the worker and bar. |
| Ctrl+Alt+F9 | Requests the same stop from the normal desktop. |
| Stop Codex Screenshots desktop shortcut | Requests the same stop. |
| Start Codex Screenshots desktop shortcut | Re-enables and starts the installed setup, with UAC approval. |

Stop persists across sign-ins through `control.txt`. Registered startup tasks may launch and immediately exit while that state is disabled. Use Start to resume. Fresh context selects a new conversation without deleting older Codex session history.

For command-line control, use the repository script or its installed copy.

```powershell
# Resume and re-enable sign-in startup.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Start

# Stop without administrator approval.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Stop

# Remove the startup tasks and restore the backed-up G-Helper ROG action.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Disable

# Disable, restore G-Helper, and remove this application's runtime folders.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Uninstall
```

After installation, the management script is also available at `%ProgramFiles%\CodexScreenBar\Setup.ps1`. Uninstall leaves Codex's own account and historical session files in place.

## How it works

The ROG action or capture shortcut launches a disposable user-level worker. `PrintWindow` attempts to capture the foreground window in a child process with a four-second timeout. An unsuccessful or apparently blank window capture falls back to `Graphics.CopyFromScreen` on the primary display.

The worker sends the image through `codex exec --image` and captures the conversation ID from JSON output. Later screenshots use `codex exec resume` with that exact ID. It does not use `--last`, so it does not accidentally select an unrelated Codex conversation. Requests use a read-only sandbox and automatic approval is disabled. A request has a three-minute deadline and runs in a Windows job object so stopping the worker terminates its child processes.

The SYSTEM launcher starts a renderer on `winsta0\winlogon` in the active console session. The renderer reads answer text and supports Stop system and Fresh context. It requests `WDA_EXCLUDEFROMCAPTURE` for its own window and records whether Windows accepted it. The helper does not receive your Codex credentials or run the model under SYSTEM.

## Installed data and privacy

| Location | Contents |
| --- | --- |
| `%LOCALAPPDATA%\CodexScreenBar` | User executable, native Codex path, capture mode, setup configuration, G-Helper key backup, and diagnostics. |
| `%ProgramFiles%\CodexScreenBar` | Protected SYSTEM renderer, management scripts, and source. |
| `%ProgramData%\CodexScreenBar` | Current answer, enabled/disabled flag, conversation identifier, and SYSTEM diagnostics. |
| Codex's own home directory | Authentication and persisted conversation/session history, according to Codex behavior. |

Screenshots are sent to the configured Codex provider. Temporary local PNGs are deleted after each request, but saved Codex conversations can retain image content and history. Fresh context does not erase those sessions. Answer text remains in `answer.txt` until replaced or uninstalled. This is not an offline assistant.

Upload only this repository folder to GitHub. Do not upload an installed runtime folder, your Codex home, logs, screenshots, answers, authentication files, or conversation state. The supplied `.gitignore` excludes common runtime files. This package contains source and scripts rather than your installed data or compiled executables.

## Troubleshooting and limits

- **ROG does nothing.** Test Ctrl+Alt+F10 on the normal desktop. Check that G-Helper is running and that this device uses the M4 action. Re-run setup with `-RogKey` after correcting the G-Helper configuration.
- **Waiting for the desktop.** Press Esc to leave Ctrl+Alt+Delete, or unlock Windows, within 15 seconds. After a timeout, return to the app and request another capture.
- **Black or missing app content.** Apps may intentionally exclude their windows from capture, or use rendering paths incompatible with `PrintWindow`. The fallback is a compatibility option. Successful capture of protected content is not guaranteed.
- **No secure answer bar.** Check Task Scheduler for the two named startup tasks, use Start, and inspect `%ProgramData%\CodexScreenBar\system.log`.
- **Codex login or executable errors.** Run `codex login status` under the configured Windows account. If a Codex update moved the native executable, run Install again with the current `-CodexPath`.
- **A reply is incomplete.** The compact bar can clip long code or explanations. Read the complete latest answer in `%ProgramData%\CodexScreenBar\answer.txt`.
- **A reply is incorrect.** Check that the entire question and all options are visible. Use Fresh context when switching unrelated tasks. The prompt cannot guarantee a correct answer.
- **Remote sessions or another Windows user.** The launcher selects the active physical console session. RDP and multi-user operation are untested.
- **Capture protection.** Secure-desktop access restrictions and window exclusion can affect ordinary recorders. They do not guarantee protection from privileged software, capture hardware, or cameras.
- **Setup failure.** Inspect `%LOCALAPPDATA%\CodexScreenBar\setup-result.txt` if it exists. Build and dependency checks run before installation changes, but an interrupted installation may require another Install or Disable run.

The code uses [Windows desktop security](https://learn.microsoft.com/en-us/windows/win32/winstation/desktops), [PrintWindow](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-printwindow), and [window display affinity](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowdisplayaffinity). Capture affinity is a best-effort OS feature.

## Build and validation

Build without installing or starting the assistant:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build.ps1
```

The output is `.build\CodexScreenBar.exe`, which is ignored by Git. Run the offline smoke check:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Smoke.ps1
```

The smoke check parses every PowerShell script and compiles the C# source in a temporary folder. It does not install tasks, alter G-Helper, send screenshots, or contact Codex. The original local installation was exercised for capture, model responses, conversation resume/reset, file-lock recovery, and stop behavior. This portable installer still needs installation and reboot testing on a clean Windows machine.

## Repository layout

```text
README.md          Setup, use, privacy, removal, and troubleshooting
Setup.ps1          Install, start, stop, disable, and uninstall
Build.ps1          Compile the C# application
src/ScreenBar.cs   Worker, capture methods, context state, and secure renderer
tests/Smoke.ps1    Offline syntax and build checks
.gitignore         Exclusions for binaries and personal runtime data
```

After uploading, replace repository-specific links or add a license of your choice before distributing releases. Review changes to the SYSTEM helper before installing a modified build.
