# One Identity Manager 9.2.2 -> 10 migration

| Folder | Content |
|---|---|
| `sync-templates/` | Synchronization Editor project templates ("recipes") that mirror 9.2.2 data into v10 with the generic MSSQL connector (insert + update, matching by UID) |
| `sql/` | Analysis and check queries; each query is marked [9.2.2] or [v10] |
| `docs/` | Local only (in .gitignore): HLD/LLD document and other files |

## Templates

- Edit `sync-templates/CCC-OIMMirror.base.vb` and `sync-templates/build.py`, then run `python build.py`. It generates one `CCC-OIMMirror-<KEY>.vb` per recipe and `Install-OIMMirrorTemplates.ps1`.
- Install on the **v10** database only:
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-OIMMirrorTemplates.ps1 -SqlServer <server> -Database <db>`
  (or paste the script into PowerShell ISE when the execution policy is enforced by group policy).
- Create one project per recipe in the Synchronization Editor (generic database connector -> SQL Server -> the 9.2.2 database, read-only) and run them in order:
  1 Base data -> 2 Identities -> 3 Roles and service items -> 4 IT Shop -> 5 Target system roots and account definitions -> 6a Active Directory -> 6b Custom target systems -> 6c Entra ID -> 7 Assignments -> 8 Attestation.
- Recipe 9 (active IT Shop requests) is not a Synchronization Editor project: v10 lets only its own IT Shop logic write request states and product node memberships, so a synchronization is refused. Run `sql/19_Recipe9_ITShopRequests_Load.sql` on v10 after recipe 7 (report first with `@Apply = 0`, then `@Apply = 1`).
- Before the first data load: configuration (step 0) transported, account automation processes disabled in v10, customer ImportSource values present (see `sql/`).
