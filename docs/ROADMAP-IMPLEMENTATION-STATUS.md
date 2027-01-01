# Original Optimize-Offline roadmap: implementation audit

Audit date: 2027-01-01  
Audited source: the fork's master branch, which is identical to upstream commit 4db7875d725843a2886bebdd0c4725cba7ba7ab1 at the time of review.

The original Upcoming.md says that most planned features are complete or in debugging. The checked-in source does not contain most of those items. This document records what is actually present in the repository so that future work is based on code, not roadmap wording.

| Roadmap item | What is present in the checked-in source | Assessment |
|---|---|---|
| Managed WimgApi and DismApi assemblies replacing PowerShell DISM cmdlets | The module uses the PowerShell DISM module and DISM-related cmdlets. The repository tree contains no C# source or managed WimgApi/DismApi assemblies. | Not implemented in this source snapshot. A wholesale replacement is a high-risk rewrite and should not be the first task. |
| Offline update integration | The README tells users to integrate offline updates before running Optimize-Offline. No update-download or update-integration workflow is present. | Not implemented. A separate, testable servicing stage is feasible, but needs package-ordering and Windows-build coverage. |
| XML writer for unattended answer files | Existing code can apply an already-created unattend.xml from Content/Additional/Unattend. It does not generate answer files. | Not present in the original code. The new add-on in this branch is the first implementation slice; it still requires Windows SIM validation. |
| Windows Store API package refresh | The project contains bundled Store packages. No Store API client or package-refresh implementation is present. | Not implemented. Do not depend on undocumented endpoints or automatic package replacement without signature, dependency, and version checks. |
| Full core-component removal and advanced imaging | The existing module already removes Appx packages, System Apps, capabilities, cabinet packages, and optional features, and can create optimized ISO media. | Substantial existing functionality; scope needs a precise definition before adding more destructive removal options. |
| Custom WinPE creation | The project can process existing Windows Setup/Recovery images and integrate DaRT content. There is no WinPE image-creation workflow. | Not implemented. A realistic later approach is to orchestrate a locally installed Windows ADK/WinPE add-on rather than redistribute Microsoft's tools. |
| Apply directly to VHD or physical disk | The existing workflow mounts and services installation images and can remaster ISO media. No direct VHD/physical-disk deployment module is present. | Not implemented. VHD deployment can be explored with supported DISM/Storage APIs and dry-run tests; direct physical-disk writes should remain out of scope until robust safeguards exist. |
| Local and network deployment | The project accepts local ISO/WIM/SWM/ESD sources. No deployment service, network share workflow, or remote target-management layer is present. | Not implemented as a deployment feature. Network-hosted source paths should be distinguished from remote deployment. |
| Additional runtime customization modules | Existing setup scripts and registry/service/task templates provide some post-install customization. There is no documented plug-in/runtime-module contract. | Partially represented by existing content hooks; a general extension framework is not present. |
| Full GUI version | No GUI project or GUI source is present in the repository tree. The current public entry point is a PowerShell script/module. | Not present in this source snapshot. It should be designed separately, with screen-reader accessibility as a requirement rather than added as an untested front-end. |

## Recommended implementation order

1. Unattend XML writer foundation — keep it as an isolated add-on, test XML construction and file handling, and clearly require Windows SIM validation.
2. Compatibility and regression baseline — establish an explicit supported host/image matrix, then test the existing PowerShell 5.1 and PowerShell 7 paths before claiming Windows 11 support.
3. Offline servicing/update stage — accept user-supplied signed MSU/CAB packages first; validate package identity, applicability, prerequisites, ordering, DISM exit codes, and post-servicing image health. Add online discovery only as a separate optional layer.
4. WinPE builder integration — detect a locally installed Windows ADK and WinPE add-on, then orchestrate Microsoft's supported tools without bundling their binaries.
5. VHD deployment — add a dry-run plan and VHD-only tests before considering physical disks. Require explicit target confirmation and refuse system/boot disks.
6. Runtime extension contract — define versioning, input/output, logging, error handling, and rollback rules before allowing third-party scripts to run.
7. GUI — consider only after the core operations expose stable functions. Require keyboard-only and NVDA testing for every control.

## Deliberately deferred

- Replacing all DISM PowerShell cmdlets with custom WimgApi/DismApi bindings: too much surface area and too difficult to validate before the compatibility baseline exists.
- Automatic Windows Store package refresh: package feeds, dependencies, signatures, and Windows build compatibility must be proven first.
- Direct writes to physical disks: substantially more dangerous than servicing files or creating a VHD.
