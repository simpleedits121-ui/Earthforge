# Game Forge Live Sync

This editor plugin syncs the public GitHub branch configured in its dock into the **currently open Godot project directory**. It does not download a ZIP or create/import a second project. After writing files it requests an EditorFileSystem scan.

## Setup once
1. Copy this add-on folder into the existing project's `addons/game_forge_sync/` directory (or bring this branch into the existing project using your current one-time source setup).
2. Enable **Game Forge Live Sync** in Project > Project Settings > Plugins.
3. Keep this same project open. The dock defaults to the EARTHFORGE sync branch.
4. Press **SYNC INTO THIS OPEN PROJECT** when GitHub has new commits.

Only supported source/resource extensions are synced. Files are added/replaced; remote deletions are intentionally not applied. This initial version targets public repositories and does not require a token.

## Important limitations
- Godot must reimport resources after the filesystem scan. A currently running game may need to be stopped/restarted; this is not guaranteed live hot reload.
- This plugin has not yet been verified on the user's Android Godot Editor/device. Android networking, write access to the project folder, and resource reimport need a real-device check.
- Existing local files are replaced by the selected branch. Commit local work before syncing or keep a backup.
