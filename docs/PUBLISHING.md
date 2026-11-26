# Publishing Subassembly to CurseForge

## 1. Test in game first
Copy `Subassembly.toc`, `*.lua`, `Bindings.xml` and `media/` to
`E:\World of Warcraft\_forever_\Interface\AddOns\Subassembly` and work through
[TESTING.md](TESTING.md). Take 3–4 screenshots (the tree, the Shopping tab, the Queue tab,
Opportunities) for the CurseForge Images tab.

## 2. Create the CurseForge project
1. https://authors.curseforge.com → **Create Project** → World of Warcraft → Addons.
2. Fill in:
   - **Name:** Subassembly (checked free on 2026-11-26)
   - **Summary** and **Description:** from `docs/CURSEFORGE_DESCRIPTION.md`
   - **Avatar:** `assets/avatar.png` (400×400) or `assets/avatar-1024.png`
   - **Categories:** Professions (primary), Auction & Economy
   - **License:** MIT
   - **Source:** https://github.com/42ndDesign/Subassembly
3. Submit for moderation.

## 3. Hook up automatic uploads
1. Copy the **Project ID** from the project sidebar into `Subassembly.toc`:
   `## X-Curse-Project-ID: 123456`
2. API token: https://legacy.curseforge.com/account/api-tokens
3. GitHub repo → Settings → Secrets and variables → Actions → `CF_API_KEY` = the token.
4. Commit, then:
   ```
   git tag v0.1.0
   git push origin main --tags
   ```
5. Watch **Actions**: the packager builds `Subassembly-v0.1.0.zip`, makes a GitHub release and uploads
   to CurseForge with `CHANGELOG.md` as the notes. Check the file shows game version **1.60.1 (Forever)**;
   if not, set it by hand or add `with: { args: -g 1.60.1 }` to the packager step.

## Each new version
1. Add a section at the top of `CHANGELOG.md`.
2. Commit, `git tag vX.Y.Z`, `git push origin main --tags`.
3. When Blizzard bumps the Forever client, update `## Interface:` in the TOC.
