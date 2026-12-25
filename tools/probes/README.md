# tools/probes — probe experiments and recon tools

Small self-contained probes that answer one question each with little or no
dependence on this repo's code. Moved here from nativizer's `probes/`.

| Probe | Question it answers | How |
| --- | --- | --- |
| `inspect-steam-game.sh` | What is in a Steam game install (depot type, JRE, jars, LWJGL/steamworks4j natives, launch command)? | Read-only shell script; `APPID=1169040 ./inspect-steam-game.sh [--hashes] [--symbols]`; never writes inside the Steam install |
| `fex-cpu-probe/` | Does FEX mis-emulate the x86-64 that HotSpot generates? | `CpuProbe.java` runs 13 checksummed sections in the guest JVM (through Proton/FEX) and a native JVM and compares; plus `SteamProbe`, `ExitDumpAgent`, Eden capture scripts — see `fex-cpu-probe/README.md` and `docs/plans/eden-fex-crash.md` |
| `NetworkingProbe.java` | Do the FAIR-only Steamworks JNI natives (SteamNetworkingMessages, utils debug hook, apps callback) work against real Steam? | Compile with the FAIR jar, run with a real Steam client (`doc/plans/steamworks4j.md` in the nativizer repo describes the validation) |
| `SteamInitProbe.java` | What does `SteamAPI.init()` do in a Necesse-shaped depot layout (initEx, failure path, restart)? | Compile against the depot's `lib/*.jar`, run with the depot JRE or a JDK 17 |

These are Java/shell probes, not part of `just test`. The devcontainer image has no
JDK; use a JDK 17 container (`eclipse-temurin:17-jdk`) or the nativizer devcontainer
to build the Java probes.

Paths referenced in old nativizer docs (`probes/NetworkingProbe.java`,
`probes/fex-cpu-probe/...`, `probes/inspect-necesse.sh`) now mean these files
(`inspect-necesse.sh` is `inspect-steam-game.sh`).
