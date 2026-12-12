# Summoner installation and verification

Deploy the repository using the existing MMMerge Waffel Edition layout. The root General, Global and Structs folders belong under the matching game's Scripts directory. Data/waffel.icons.lod belongs under Data. This LOD adds the 25 Summoning page, tab and ability resources to the existing Waffel Edition archive. Use the matching installed executable, MMExtension, base LODs and data tables. The release was tested with MM8.exe SHA-256 8E466318BD3419E585D37B46CF5C542B67B817B6FBF9943A6297A608BB2AB986C. Back up scripts, the icon LOD and saves before deploying. Tests and documentation stay outside Scripts.

The GitHub integration keeps Mind damage color 0xFF8C8A from the existing Combat Log. The other production bytes match the frozen Phase 6G overlay. The original archive and SHA-256 remain unchanged. The installation dependency list and historical evidence are in that archive.

The repository includes 14 directly runnable frozen Lua mocks, listed in Tests/SummonerRegression.txt, plus a shared action-correlation fixture used by the Sacrifice mock. Run each listed file from the repository root with a matching 32-bit MMExtension Lua 5.1 runtime. The complete 19-suite runner and historical diagnostic-dependent fixtures belong to the separate frozen Phase 6G archive. Test scripts must remain outside the game's startup paths.

[Release notes](SUMMONER_RELEASE_NOTES.md) · [Master specification](SUMMONER_MASTER_SPECIFICATION.md) · [Acceptance](SUMMONER_ACCEPTANCE.md)
