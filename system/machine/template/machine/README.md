# What Golem recorded about this computer

These files are **data**. Golem reads them as text, validates every line and
looks every name up; none of them is ever run as code. They are written by
Golem itself (the installer, the dock's installer, the Modules page);
you can edit them by hand too.

| File | What | Written by |
|---|---|---|
| `facts.json` | What the hardware census measured: processor, graphics, memory, firmware, the panel. Golem chooses this computer's hardware modules from it at every build. Safe to regenerate. | the installer (`golem-hw-detect`) |
| `install.json` | The shape chosen at install: `{"profile": "desktop"}`, the name the computer was installed with. | the installer |
| `apps.list` | The programs installed from the dock: one nixpkgs name per line. | the dock |
| `answers.list` | The answers given to Golem's questions after the install (`"question" = "answer";`). | the post-install questions |
| `modules.list` | The app modules that are on. By hand, at the top: one `<module>` or `<module>.<program>` per line. Under them, the dock's own block: `<module>:chosen` for each module switched on in its Modules page (the module's plumbing; its programs are in `apps.list`). | you, and the dock |

Which hardware modules the facts lead to, and why each one, is in
`/etc/golem/layout.json` on the running system.
