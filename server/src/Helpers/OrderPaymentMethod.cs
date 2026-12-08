using System.Text.Json;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// FUP-71 (order-lifecycle.md 2.34.0): the payment rails an order's <c>paymentMethod</c> may name.
/// The buyer names one on <c>payment_submitted</c>; apps released before FUP-71 also send
/// <c>cbe_transfer</c> on every create, so both known rails stay accepted on create and on update,
/// in mock and in live mode. Any other value is refused with <c>ORDER_VALIDATION</c> by the field
/// rules. A missing, null or empty value names no method: a create stores none (never a default)
/// and an update leaves the stored one alone. Which rail the live gateway funds is a separate gate
/// (FUP-20: only <see cref="Telebirr"/>).
/// </summary>
public static class OrderPaymentMethod
{
    /// <summary>The order attribute and the wire name.</summary>
    public const string Field = "paymentMethod";

    /// <summary>The Telebirr checkout (ESC-01), the only rail the live gateway funds.</summary>
    public const string Telebirr = "telebirr";

    /// <summary>The bank transfer of demo builds; no live funding path until ESC-46.</summary>
    public const string CbeTransfer = "cbe_transfer";

    /// <summary>Every rail an order may name, compared exactly (the apps send these spellings).</summary>
    public static readonly IReadOnlySet<string> Known = new HashSet<string>(StringComparer.Ordinal)
    {
        Telebirr, CbeTransfer
    };

    /// <summary>The field rule's sentence for a value that is not a known rail.</summary>
    public const string UnknownMessage = Field + " must be " + Telebirr + " or " + CbeTransfer + ".";

    /// <summary>
    /// Why <paramref name="raw"/> (a sync payload value) is not a payment method, or null when it is
    /// a known rail or names none (null or empty text).
    /// </summary>
    public static string? ValidationError(object? raw)
    {
        if (!TryText(raw, out var text))
        {
            return UnknownMessage;
        }

        return text.Length == 0 || Known.Contains(text) ? null : UnknownMessage;
    }

    /// <summary>
    /// Drop a <c>paymentMethod</c> that names no method (null or empty) from the payload, so a create
    /// stores none and an update keeps what is stored. Call after <see cref="ValidationError"/>
    /// returned null; a known rail is kept as sent.
    /// </summary>
    public static void DropWhenNone(Dictionary<string, object> data)
    {
        if (data.TryGetValue(Field, out var raw) && TryText(raw, out var text) && text.Length == 0)
        {
            data.Remove(Field);
        }
    }

    private static bool TryText(object? raw, out string text)
    {
        switch (raw)
        {
            case null:
                text = string.Empty;
                return true;
            case string s:
                text = s;
                return true;
            case JsonElement { ValueKind: JsonValueKind.String } je:
                text = je.GetString() ?? string.Empty;
                return true;
            case JsonElement { ValueKind: JsonValueKind.Null }:
                text = string.Empty;
                return true;
            default:
                text = string.Empty;
                return false;
        }
    }
}
