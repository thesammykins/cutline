# Windows troubleshooting

This page covers the `log4cplus` message that has appeared around Cutline on
Windows, how to identify which program actually emits it, what the Windows
release zip contains, and why Windows shows SmartScreen or publisher warnings.

## The log4cplus message is not from Cutline

If Windows shows these two lines somewhere:

```text
log4cplus:ERROR No appenders could be found for logger (SomeName).
log4cplus:ERROR Please initialize the log4cplus system properly.
```

they are written by [log4cplus](https://github.com/log4cplus/log4cplus), a
third-party C++ logging library. Cutline does not contain or load log4cplus.
The logger name in parentheses varies by program (`AdSyncNamespace`,
`AdWebServices`, `Provider`, ...). A line starting `log4j:WARN` is Java's log4j,
not log4cplus, and also does not come from Cutline.

What log4cplus actually does, from its source: when a log event is emitted with
no appender configured, `LoggerImpl::callAppenders` calls
`helpers::getLogLog().error(...)` with those two strings
([`src/loggerimpl.cxx`](https://github.com/log4cplus/log4cplus/blob/master/src/loggerimpl.cxx)),
and `LogLog::error` writes the `log4cplus:ERROR ` prefix plus the message to
`tcerr`, the process's standard error stream
([`src/loglog.cxx`](https://github.com/log4cplus/log4cplus/blob/master/src/loglog.cxx)).
It does not show a message box. A visible "popup" is therefore either a console
window, an application displaying captured stderr, or a different logging
library.

### What we checked in the v0.4.0 and v0.4.1 release files

| Check | Result |
|---|---|
| Binary strings in `Cutline.exe` | 0 matches for `log4cplus`, `appender` or `No appenders`, in ASCII or UTF-16LE |
| Every entry in `cutline-windows-x86_64.zip` | no matches for `log4cplus` or `appender` except the sentence in `Cutline/README.md` that says Cutline has no log4cplus dependency. No extra DLLs or logger configuration files |
| Import table | Windows and Microsoft runtime modules only: `SETUPAPI`, `WINUSB`, `COMDLG32`, `USER32`, `d3d12`, `dxgi`, `DWrite`, `dcomp`, `dwmapi`, `IMM32`, `ole32`, `OLEAUT32`, `KERNEL32`, `bcrypt`, `WS2_32`, `VCRUNTIME140` and the `api-ms-win-crt-*` API sets. No log4cplus DLL, no JVM, no .NET CLR (the CLR runtime header is empty) |
| Process and shell calls | no `CreateProcess`, `ShellExecute` or `SHELL32` import. Cutline opens files only through the native `comdlg32` dialogs (`GetOpenFileNameA`, `GetSaveFileNameA`) and reads/writes them directly |
| Source tree and Blood runtime | no `log4cplus` or appender references in Cutline's `*.blood` files, the Blood compiler standard library, or the `ui` package's Windows renderer |
| PE subsystem | `Cutline.exe` in v0.4.0 and v0.4.1 is PE32+ x86-64 with subsystem 2 (Windows GUI). The v0.3.2 executable was subsystem 3 (Windows console) |
| Embedded resources | `RT_GROUP_ICON` with 9 icon frames, `RT_VERSION` with FileDescription `Cutline`, ProductName `Cutline`, FileVersion/ProductVersion `0.4.1`, and an `RT_MANIFEST` (asInvoker, Windows 10 supportedOS, UTF-8 code page, long paths, PerMonitorV2 DPI) |
| Authenticode signature | none (`Security Directory` is empty in the PE header); expected, see below |

The v0.4.0 and v0.4.1 files have the same layout, GUI subsystem and zero
log4cplus matches; the v0.5.0 and later packages keep the same layout, resources and
no-log4cplus contents. The release workflow enforces these checks with
`packaging/verify_windows_zip.py` before upload. The v0.3.2 console executable
also contained no log4cplus strings, so even the old build did not generate
the text.

### Why it appeared with older Cutline builds and not v0.4.x

Cutline opens its file dialogs through `comdlg32`. Windows loads registered
shell extensions into the calling process when a common Open/Save dialog is
shown. A known example that uses log4cplus without configuring an appender is
Autodesk 360's `AdSyncNamespace.dll`, which has been reported to print these
exact two lines when file dialogs open in unrelated programs.

In v0.3.2, `cutline.exe` was a console-subsystem program, so it had a console
window (v0.4.0 and v0.4.1 are GUI-subsystem). When Cutline opened a file dialog,
stderr output from any
third-party shell extension loaded into Cutline's process was printed into that
console, right next to Cutline. Cutline did not produce it, but its console made
it visible.

v0.4.0 changed `Cutline.exe` to the Windows GUI subsystem, embedded the icon and
version resources, and packaged the app in a `Cutline\` folder. A GUI-subsystem
process gets no console window, so the same third-party stderr output is no
longer displayed. Cutline still uses the standard Open/Save dialogs, so a
shell extension is still loaded while a dialog is open; it just has nowhere
visible to print unless Cutline was started with redirected stderr (for example
from a PowerShell pipeline that captures error output). That is not Cutline
emitting log4cplus.

On a PC where the message still appears, look at what is running around it.
The inspected Brother CanvasWorkspace app folder (85 files, including `Driver\`,
`Plugin\` shell handlers, `runtimes\` and localized resources) contains no
`log4cplus` or appender strings in any file, so that copy cannot produce it;
it is a .NET 10 WPF app using `Microsoft.Extensions.Logging.Abstractions`. Other
Brother utilities, other versions of CanvasWorkspace, or other installed
software are not covered by that check.

## Find which process is emitting the message

`log4cplus` writes to the stderr of the process that loaded it. The goal is to
find that process, or the third-party DLL loaded into `cutline.exe`.

### 1. Check the Cutline build you are running

From PowerShell in the extracted `Cutline\` folder:

```powershell
(Get-Item .\Cutline.exe).VersionInfo |
    Format-List FileDescription,ProductName,FileVersion,ProductVersion,OriginalFilename,CompanyName
Get-AuthenticodeSignature .\Cutline.exe | Format-List Status,StatusMessage
Get-FileHash .\Cutline.exe -Algorithm SHA256
```

Expected: FileVersion and ProductVersion `0.6.0` (or the current release),
`Status: NotSigned`, and a SHA-256 that matches the release you downloaded.
Extract the zip with Explorer (or `Expand-Archive`) and run `Cutline.exe` from a
local folder such as `%USERPROFILE%\Downloads\Cutline\`, not from inside the zip
or from a synced/network folder.

### 2. If the message appears while Cutline is running

Use this sequence so the trigger is clear:

1. Close other apps you can and start `Cutline.exe` from Explorer. Wait a
   minute without opening Import, Open, Save or Export. If the message appears
   now, before any dialog, it is not coming from a Cutline file dialog. Find the
   window's process as described under "If Cutline is closed" below.
2. Now click **Import** (or **Open project**, **Save project**, **Export FCM**).
   If the message appears at that moment, Windows loaded a third-party shell
   extension into `cutline.exe` for the file dialog.
3. Keep the file dialog open and inspect `cutline.exe` with Process Explorer
   (Microsoft Sysinternals):
   - Download it from <https://learn.microsoft.com/sysinternals/downloads/process-explorer>.
   - Select `cutline.exe` in the process tree, then **View -> Lower Pane ->
     DLLs** (Ctrl+D toggles the lower pane). Sort or look at the **Company
     Name** column. Third-party DLLs that appear while the dialog is open, and
     disappear when it closes, are the candidates. Look for names such as
     `AdSyncNamespace.dll` (Autodesk 360) or any non-Microsoft shell extension.
   - Optional: **Process -> Properties -> Strings** (if present in your Process
     Explorer version), filter for `log4cplus`, and see which loaded module
     contains the string.
   - `listdlls64.exe -v cutline.exe` from
     <https://learn.microsoft.com/sysinternals/downloads/listdlls> gives a
     command-line list of every loaded DLL with its path and signature status.
     Run it once before opening the dialog and once while the dialog is open,
     then compare the lists.

   Only a DLL loaded into `cutline.exe` that contains log4cplus can print those
   lines in Cutline's process. None of Cutline's own modules do.

### 3. If the message appears while Cutline is closed

It is another program's console or dialog. Identify the window owner:

1. When the message or window appears, leave it open.
2. In Process Explorer, drag the **Find Window's Process** crosshair (the
   bullseye on the toolbar) onto the window and release.
   - A legacy console window may resolve to `conhost.exe`; `conhost.exe` is
     normally a child of the console program that owns it. Expand the process
     tree to find the parent application.
   - With Windows Terminal, the window belongs to `WindowsTerminal.exe`; use
     the tab title and expand the process tree under the terminal to find the
     program that was launched (for example a shell, a Java app, or a CAD
     utility).
   - A dialog box usually resolves directly to the program that created it.
     Note its title bar text and publisher; log4cplus itself never creates a
     dialog.
3. In Task Manager, **Details** tab, you can right-click the column headers to
   add **Command line**, **Image path name** and **Description** (where
   available). This helps identify who owns a console host or a similarly named
   process. On the **Processes** tab, right-click the entry and choose **Open
   file location**.
4. Start **Autoruns** from <https://learn.microsoft.com/sysinternals/downloads/autoruns>,
   enable **Options -> Hide Microsoft entries** and **Verify Code Signatures**,
   and look under **Explorer -> Shell Extensions**, **Logon**, **Scheduled
   Tasks** and **Services** for non-Microsoft apps you recognise (Autodesk,
   CAD, printer/scan utilities, Java-based tools). Names vary by version.
   As a test, a single non-Microsoft, non-security shell extension (for example
   an Autodesk 360 sync/namespace entry) can be unchecked, then sign out and
   back in and repeat the file-dialog test; re-enable it if nothing changes.
   Do not uncheck anti-malware, security, driver or Microsoft entries.
5. **Event Viewer** (`eventvwr.msc`) -> **Windows Logs -> Application** can
   show whether an app crashed at the same time: look for `Application Error`
   (Event ID 1000) or `Windows Error Reporting` (Event ID 1001) near that
   timestamp. log4cplus writes its warning to stderr, not to the Event Log, so
   Event Viewer normally has nothing for this message unless the emitting app
   also crashed or logged its own event.

### What is known to produce this text

- Autodesk 360's `AdSyncNamespace.dll` shell extension is the widely reported
  Windows source. It prints the two lines when common file dialogs open in
  other processes, including Qt/Python apps and Git tooling: see the
  [Autodesk forum thread](https://forums.autodesk.com/t5/autocad-forum/log4cplus-error/td-p/5878306),
  the [Stack Overflow report](https://stackoverflow.com/questions/37217556/exclude-or-disable-log4cplus-warnings-when-compiling-or-running-a-pyqt4-gui-ap)
  and the [Qt forum thread](https://forum.qt.io/topic/28608/solved-strange-error-while-opening-file).
- Any other installed program or shell extension that links log4cplus without
  configuring an appender. The library is used by a range of print, CAD,
  scanner and enterprise utilities, so the process name varies.

Update, repair or remove the offending application through its own uninstaller
or vendor support. Do not delete DLLs from `Program Files` by hand and do not
download "log4cplus fixer" DLLs.

## Silencing it with `LOG4CPLUS_LOGLOG_QUIETMODE`

`log4cplus` checks the environment variable `LOG4CPLUS_LOGLOG_QUIETMODE` before
printing its own internal diagnostics:

- Truthy values are `true` (case-insensitive) or a non-zero integer such as
  `1`; `0`, `false`, `yes` and `on` do not silence it (`parse_bool` in
  [`src/env.cxx`](https://github.com/log4cplus/log4cplus/blob/master/src/env.cxx)
  accepts `true`/`false` or a base-10 integer, and only a true value enables
  quiet mode).
- It is read lazily the first time log4cplus needs to report something in a
  process, and the result is cached for that process. Set it before the
  offending program starts; changing it afterwards has no effect until restart.
- It only suppresses log4cplus's internal `LogLog` warnings/errors. It does not
  configure an appender, fix the calling application, or silence that
  application's normal log output.
- It must be in the environment of the process that loaded log4cplus. For a
  shell extension loaded into `cutline.exe`, that means the user environment
  plus a new `Cutline.exe` launch. For a service or an app running as another
  account, a user variable will not reach it; set it for that account or the
  system and restart the service or Windows (Administrator required).

Set it for the current user (no Administrator needed):

```powershell
[Environment]::SetEnvironmentVariable('LOG4CPLUS_LOGLOG_QUIETMODE', '1', 'User')
# Sign out and back in (or restart the offending app), then reproduce.
```

Remove it later:

```powershell
[Environment]::SetEnvironmentVariable('LOG4CPLUS_LOGLOG_QUIETMODE', $null, 'User')
```

For a one-off test launched from PowerShell (applies only to processes started
from that window):

```powershell
$env:LOG4CPLUS_LOGLOG_QUIETMODE = '1'
& .\Cutline.exe
```

Treat quiet mode as a last resort after identifying the source, not as the
first fix. It hides a diagnostic from a third-party component; it is unrelated
to Cutline and does not change anything Cutline does.

## If it still happens, send us this

- The exact message, including the logger name in parentheses, and whether it
  appears in a console window, a dialog box, or somewhere else.
- A screenshot showing the window title bar and taskbar (redact personal
  paths or names).
- When it appears: with Cutline closed, when `Cutline.exe` starts, or only when
  a file dialog opens (Import, Open project, Save project, Export FCM).
- The Cutline version from **Properties -> Details** on `Cutline.exe`, the
  SHA-256 from `Get-FileHash .\Cutline.exe -Algorithm SHA256`, your Windows
  version (`winver`), and whether you launched Cutline from Explorer or from a
  terminal.
- For a file-dialog occurrence: `listdlls64.exe -v cutline.exe` output captured
  while the dialog is open, or a screenshot of Process Explorer's lower DLL
  pane for `cutline.exe`, plus any non-Microsoft shell extensions found in
  Autoruns.
- Any Event Viewer `Application Error` / `Windows Error Reporting` entry at the
  same time, if one exists.

You do not need to send memory dumps or full Process Monitor logs. Do not send
serial numbers, usernames, hostnames, or device identifiers; redact them in
screenshots and logs.

## What the Windows release zip contains

Extract `cutline-windows-x86_64.zip` and run `Cutline\Cutline.exe`. The layout
is:

```text
Cutline\
  Cutline.exe
  README.md
  LICENSE
  docs\
    FCM_COMPAT.md
    MATS.md
    USB.md
    USB_PROTOCOL.md
    USB_WINDOWS.md
    WINDOWS_TROUBLESHOOTING.md
    assets\
      cutline.png
  drivers\
    windows\
      cutline-scanncut.inf
      cutline-scanncut.cat
      cutline-signing.cer
      install-driver.ps1
      README.md
```

The bundled `docs\` folder keeps the relative links in this page and the README
working when the zip is extracted offline.

- `Cutline.exe` is a portable native x86-64 Windows GUI executable. There is no
  installer, no background service, no console window, no bundled Java, Python
  or .NET runtime, and no log4cplus.
- The `drivers\windows\` folder is optional. It installs an equivalent WinUSB
  driver binding for `USB\VID_04F9&PID_210F` only if you cannot or do not want
  to install Brother's own CanvasWorkspace driver once. See
  [drivers/windows/README.md](../drivers/windows/README.md).
- The driver package contains no Brother binaries; its INF uses the in-box
  `winusb.inf`/`winusb.sys`. `install-driver.ps1` runs from an Administrator
  PowerShell, shows the release certificate's subject and thumbprint, and asks
  for consent before adding `cutline-signing.cer` to `LocalMachine\Root` and
  `LocalMachine\TrustedPublisher`. It does not disable Secure Boot, driver
  signature enforcement, SmartScreen or Defender. The certificate is
  self-signed for that release and the private key was discarded after signing.

Requirements:

- 64-bit Windows 10 or 11 on x64. The app imports Windows' Direct3D 12, DXGI,
  DirectComposition, DirectWrite and DWM components, so it needs a
  D3D12-capable GPU and driver.
- The Universal CRT (`api-ms-win-crt-*`/`ucrtbase.dll`) is a Windows 10/11
  component. `Cutline.exe` also imports `VCRUNTIME140.dll`; it is normally
  present on Windows 10/11, but if Windows reports it missing, install
  Microsoft's [Visual C++ 2015-2022 x64 Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).
- Administrator rights are needed only for `install-driver.ps1`.

### Why SmartScreen says "Windows protected your PC" / unknown publisher

`Cutline.exe` is not Authenticode-signed: the PE security directory is empty
and `Get-AuthenticodeSignature` reports `NotSigned`. It therefore has no
publisher identity and little SmartScreen reputation when first downloaded.

- If you downloaded the zip from the official GitHub Releases page, expect a
  SmartScreen prompt: choose **More info -> Run anyway**. You can also right-
  click the downloaded zip or extracted exe, open **Properties**, tick
  **Unblock**, or run `Unblock-File .\Cutline.exe`.
- Verify what you are running with the version fields and SHA-256 command
  above. Do not disable SmartScreen, Defender, or Windows security features to
  run Cutline.
- The driver certificate in `drivers\windows\` is a different thing: it signs
  only the `cutline-scanncut.cat` driver catalog for that release. It is
  self-signed, not a CA-verified publisher identity, and it does not sign
  `Cutline.exe`.

## Related Windows messages

| What you see | What it is | What to do |
|---|---|---|
| `log4cplus:ERROR No appenders could be found...` | Third-party log4cplus user, almost always a shell extension or background app; not Cutline | Update to the GUI-subsystem Cutline (v0.4.0 or later) to remove the console window, identify the process as above, and update/remove that app. `LOG4CPLUS_LOGLOG_QUIETMODE=1` is a last-resort silencer |
| `Windows protected your PC` / `Unknown publisher` for `Cutline.exe` | Expected: unsigned executable with no SmartScreen reputation | Download from the official release, verify version and SHA-256, use **More info -> Run anyway**; never turn off SmartScreen |
| UAC prompt for Windows PowerShell or pwsh when running `install-driver.ps1` | The installer elevates a PowerShell script; the Cutline release certificate is not yet trusted | Continue only if you are running the release zip's installer and consent to trusting its displayed certificate; otherwise cancel and install CanvasWorkspace once |
| Driver install fails with `0xE000022F` or a missing-catalog error | Unsigned INF taken from the source tree, or `cutline-scanncut.cat`/`cutline-signing.cer` missing | Use the full `Cutline\drivers\windows\` folder from a release zip, or install official CanvasWorkspace. This is unrelated to log4cplus |
| `VCRUNTIME140.dll was not found` | Microsoft Visual C++ runtime not present on that PC | Install the Microsoft Visual C++ 2015-2022 x64 Redistributable; does not involve log4cplus |
| `d3d12.dll` / `dxgi.dll` missing or Cutline exits on launch | Windows older than 10/11, or no usable Direct3D 12 GPU/driver | Use 64-bit Windows 10/11 on a PC with D3D12 support |
| `log4j:WARN No appenders could be found for logger` | Java log4j warning, not log4cplus | Belongs to the Java application named in the window; update or repair that application |

The log4cplus warning and the unsigned-INF error are independent. `pnputil`
installing a WinUSB INF never initialises log4cplus, and none of Cutline's
INF, catalog, certificate, installer script or `Cutline.exe` contains it. If
both messages appear in the same session, the log4cplus line comes from a
third-party app or shell hook, while the driver error comes from the driver
package being unsigned.

## References

- log4cplus source: [`src/loggerimpl.cxx`](https://github.com/log4cplus/log4cplus/blob/master/src/loggerimpl.cxx),
  [`src/loglog.cxx`](https://github.com/log4cplus/log4cplus/blob/master/src/loglog.cxx),
  [`src/env.cxx`](https://github.com/log4cplus/log4cplus/blob/master/src/env.cxx)
- Autodesk forum, log4cplus error solved with `LOG4CPLUS_LOGLOG_QUIETMODE=1`:
  <https://forums.autodesk.com/t5/autocad-forum/log4cplus-error/td-p/5878306>
- Stack Overflow, log4cplus warnings from Autodesk 360's `AdSyncNamespace.dll`:
  <https://stackoverflow.com/questions/37217556/exclude-or-disable-log4cplus-warnings-when-compiling-or-running-a-pyqt4-gui-ap>
- Microsoft Universal CRT deployment:
  <https://learn.microsoft.com/en-us/cpp/windows/universal-crt-deployment>
- Sysinternals Process Explorer, Autoruns, ListDLLs:
  <https://learn.microsoft.com/sysinternals/downloads/process-explorer>,
  <https://learn.microsoft.com/sysinternals/downloads/autoruns>,
  <https://learn.microsoft.com/sysinternals/downloads/listdlls>
