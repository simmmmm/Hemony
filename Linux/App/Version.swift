// Linux's version, the same as the Apple apps' (project.yml's
// MARKETING_VERSION): its About and what it tells the server. One number on
// every client (Linux once stayed on 1.1 while Apple's was 1.3).
// dev/linux-build.sh
// stops when the two differ.

let appVersion = "1.4.1"

/// "1.4 (607.1)": the version with the build, as TestFlight shows it, so a
/// Linux build can be matched to the Apple build of the same commit.
/// `appBuild` comes from dev/linux-build.sh; empty, the version alone.
let appVersionAndBuild = appBuild.isEmpty ? appVersion : "\(appVersion) (\(appBuild))"
