// The one switch for everything FastConfig itself sends over the network (settings.netChoice, src\core\NetChoice.ps1).
// Closed until the app opens it. Every class that would connect asks Try() first: lyrics, ping (stats and network check),
// Discord token, and the update worker (src\app\Updater.ps1). Links the player clicks open in their browser and do not
// pass here. A new network call must pass here too (tests\NetGateTests.ps1 looks for it).
using System.Threading;

public static class NetGate {
    static volatile bool allowed;
    static int refused;
    public static bool Allowed { get { return allowed; } set { allowed = value; } }
    public static int Refused { get { return refused; } }   // tests: connections that were stopped here
    public static bool Try() { if (allowed) return true; Interlocked.Increment(ref refused); return false; }
}
