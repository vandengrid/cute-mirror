# Release notes

One folder per release, named after the version: `release-notes/<X.Y.Z>/en-US.txt`.

Every store reads the same file when the `vX.Y.Z` tag is pushed:

- **Google Play** — sent as the release's "What's new".
- **Microsoft Store** — set as "What's new in this version" on the submission before it is committed.
- **App Store** — the "What's New in This Version" text, once the iOS pipeline exists.

The release workflows fail before building if the file is missing or empty, so write it in the same
commit as the version bump. Keep it under **500 characters** (Google Play's limit; the Microsoft
Store allows 1500 and the App Store 4000). Plain text, no Markdown.

1.0.2 was released before this existed, so its notes are recorded here but never reached the stores.
