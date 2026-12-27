# Software Installations

Datto RMM components for silently installing (and removing) software on Windows endpoints. Each component lives in its own folder with the script, a README covering setup and usage, and a Detailed Review documenting how it was reviewed and what changed.

## Components

| Component | What it does | Install source | Review status |
|-----------|--------------|----------------|---------------|
| [Generic EXE Installer](Generic%20EXE%20Installer/) | Reusable template that silently installs any application from a local `.exe` attached to the Datto component | Local file (attached to component) | 🔄 In progress: 5 of 7 sections reviewed |
| [Logitech Unifying Software Install](Logitech%20Unifying%20Software%20Install/) | Downloads, signature-checks, and silently installs Logitech Unifying Software for pairing mice and keyboards; includes a companion uninstall script | Vendor download | 🔄 Claude review done; Copilot review and VM test pending |

*More components will be added over time.*

## Shared Conventions

Every component in this section follows the same baseline so it behaves predictably in Datto RMM:

- **Runs as SYSTEM.** Scripts are written for the Datto agent's SYSTEM context: machine-wide registry hives, `C:\Windows\Temp` for temporary files, and no user interaction.
- **Silent installs.** No prompts, windows, or reboots forced on the user.
- **Checks before installing.** If the software is already present, the job exits successfully instead of reinstalling, so components are safe to re-run.
- **Verifies after installing.** An installer's exit code alone isn't trusted. Each script confirms the software is actually installed before reporting success.
- **Exit codes Datto can act on.** `0` means success (installed, or already present); non-zero means the job failed and should show up as a failure in Datto.
- **Readable job output.** Each step writes to StdOut, so the Datto job log shows exactly what happened and where a failure occurred.
- **Cleans up after itself.** Downloaded installers and other temporary files are removed whether the install succeeds or fails.

Components that download from a vendor also verify the installer's Authenticode signature before running it as SYSTEM.

## Folder Structure

Each component folder contains:

| File | Purpose |
|------|---------|
| `*.ps1` | The component script(s). Older scripts may include an `_Original` version kept for comparison with the reviewed version. |
| `README.md` | What the component does, Datto setup, variables, exit codes, and usage notes |
| `Detailed Review.md` | Section-by-section review with reviewer findings, analysis, and before/after code for every change |

## How These Are Reviewed

New scripts go through my AI-assisted workflow: drafted with Claude, reviewed section by section with GitHub Copilot and other LLMs, every finding checked against how the script actually runs in Datto RMM, then tested in an isolated Windows VM before deployment. Each component's Detailed Review records what the reviewers found, whether it applied in practice, and what changed.

Some scripts here predate that workflow and were already running in production. Those are reviewed before publishing, and their Detailed Review notes which steps are complete and which are still pending.

## Using a Component in Datto RMM

1. Create a new component in Datto RMM (category: **Applications**, script type: **PowerShell**).
2. Paste in the script from the component's folder.
3. Attach any required files and add any component variables listed in that component's README.
4. Run it against a test device first, then deploy as a quick job or as part of a policy.

See each component's README for its exact settings.
