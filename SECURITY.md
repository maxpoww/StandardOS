# Security

**Found a security problem? Send it in private.**

On this repository's page on GitHub, open **Security → Report a vulnerability**.
Only the maintainers see what you send. Please do not put the details in a
public issue: the fix should reach every machine before the weakness is known.

A good report says:

- what you found and what somebody could do with it,
- where: the version shown in **Controls → Updates**, or the commit,
- the steps to see it happen.

This repository is the system: the installer, updates, the lock screen, the
desktop's settings. The shell ([launcher](https://github.com/maxpoww/launcher))
and the compositor plugin ([waveview](https://github.com/maxpoww/waveview))
take reports the same way; if you are not sure where a weakness belongs, send
it here.

Fixes ship with the normal update: installed machines follow `stable`, and no
machine has to do anything. How Standard protects a machine, and what it does
not protect against, is in the manual: `docs/manual/expert/11-security.md`.
