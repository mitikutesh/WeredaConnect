namespace WeredaConnect.Server.Helpers;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md): the two flags of the Lite release, read once per process
/// from the Lambda environment. Both default to <c>true</c>, which is the full app: an unset or
/// unreadable value never turns Lite on. "Lite mode" on the server means <see cref="PaymentsEnabled"/>
/// is <c>false</c>. Handlers copy the value into an init property (as they do with
/// <c>OrderCommitment.IsEnabled</c>), so a test sets the property instead of the environment.
/// </summary>
public static class LiteFlags
{
    public const string PaymentsEnabledEnv = "PAYMENTS_ENABLED";
    public const string FaydaRequiredEnv = "FAYDA_REQUIRED";

    /// <summary>
    /// <c>PAYMENTS_ENABLED</c>. Off, orders are requests without money (no payment, escrow, delivery or
    /// trip), listing contact is revealed on request, crop and trip chat is open and the Lite abuse
    /// controls run.
    /// </summary>
    public static bool PaymentsEnabled { get; } = ReadDefaultTrue(PaymentsEnabledEnv);

    /// <summary><c>FAYDA_REQUIRED</c>. Off, registration takes no Fayda token and always proves the phone by SMS.</summary>
    public static bool FaydaRequired { get; } = ReadDefaultTrue(FaydaRequiredEnv);

    /// <summary>Lite mode: <see cref="PaymentsEnabled"/> is off.</summary>
    public static bool IsLite => !PaymentsEnabled;

    /// <summary>
    /// The product a deployment is, as <c>GET /health</c> reports it: <c>lite</c> (WeredaConnect Lite)
    /// or <c>full</c>. The same two words as the app's <c>AppEdition</c> ids.
    /// </summary>
    public static string EditionFor(bool lite) => lite ? "lite" : "full";

    /// <summary>Only the literal <c>false</c> (any case, trimmed) turns a flag off.</summary>
    internal static bool ParseDefaultTrue(string? raw)
        => !string.Equals(raw?.Trim(), "false", StringComparison.OrdinalIgnoreCase);

    private static bool ReadDefaultTrue(string env) => ParseDefaultTrue(Environment.GetEnvironmentVariable(env));
}
