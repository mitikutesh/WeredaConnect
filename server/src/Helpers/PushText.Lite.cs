using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Helpers;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 6): the push words of a request when
/// <c>PAYMENTS_ENABLED</c> is <c>false</c>. They speak of a request and never of payment, payout,
/// refund, escrow or a dispute window. am and om are machine drafted and await native review.
/// </summary>
public static partial class PushText
{
    /// <summary>The (type, reason) pair of an accepted request the cron closed, with words of its own.</summary>
    private static readonly string LiteClosedUnconfirmedKey =
        ReasonKey(NotificationTypes.OrderCancelled, LiteRequests.ClosedUnconfirmedReason);

    /// <summary>The types (and the one type#reason pair) with Lite words, in all three languages (parity-tested).</summary>
    public static IReadOnlyCollection<string> LiteKeys => EnLite.Keys;

    /// <summary>
    /// The push title and body of <paramref name="type"/> in Lite. A type without Lite words (a
    /// reputation notice) keeps the full app's.
    /// </summary>
    public static (string Title, string Body) RenderLite(string type, string? language, IReadOnlyDictionary<string, string> p)
    {
        var lang = LanguageOf(language);
        var templates = lang switch
        {
            "en" => EnLite,
            "om" => OmLite,
            _ => AmLite
        };
        if (!templates.TryGetValue(type, out var template))
        {
            return Render(type, language, p);
        }

        if (p.TryGetValue(NotificationParams.Reason, out var reason)
            && templates.TryGetValue(ReasonKey(type, reason), out var specific))
        {
            template = specific;
        }

        return (Cap(Fill(template.Title, lang, p), MaxTitleLength), Cap(Fill(template.Body, lang, p), MaxBodyLength));
    }

    private static readonly Dictionary<string, Template> EnLite = new(StringComparer.Ordinal)
    {
        [NotificationTypes.OrderRequest] = new(
            "New request[: {qty} {crop}]",
            "Buyer {buyer} sent you a request. Please accept or decline it."),
        [NotificationTypes.OrderConfirmed] = new(
            "Request accepted",
            "Farmer {farmer} accepted your request[ for {qty} {crop}]. Call or message them to arrange the handover."),
        [NotificationTypes.OrderRejected] = new(
            "Request declined",
            "Farmer {farmer} declined your request[ for {qty} {crop}]."),
        [NotificationTypes.OrderSettled] = new(
            "Request complete",
            "The request[ for {qty} {crop}] was marked complete. Thank you."),
        [NotificationTypes.OrderCancelled] = new(
            "Request cancelled",
            "The request[ for {qty} {crop}] was cancelled."),
        [NotificationTypes.RequestExpired] = new(
            "Request closed",
            "The request[ for {qty} {crop}] closed because it was not answered in time."),
        [LiteClosedUnconfirmedKey] = new(
            "Request closed",
            "The request[ for {qty} {crop}] closed because it was not marked complete in time.")
    };

    private static readonly Dictionary<string, Template> AmLite = new(StringComparer.Ordinal)
    {
        [NotificationTypes.OrderRequest] = new(
            "አዲስ ጥያቄ[: {qty} {crop}]",
            "ገዢ {buyer} ጥያቄ ልኮልዎታል። እባክዎ ይቀበሉ ወይም አይቀበሉ።"),
        [NotificationTypes.OrderConfirmed] = new(
            "ጥያቄዎ ተቀባይነት አግኝቷል",
            "ገበሬ {farmer}[ የ{qty} {crop}] ጥያቄዎን ተቀብሏል። ርክክቡን ለማመቻቸት ይደውሉ ወይም መልእክት ይላኩ።"),
        [NotificationTypes.OrderRejected] = new(
            "ጥያቄዎ ተቀባይነት አላገኘም",
            "ገበሬ {farmer}[ የ{qty} {crop}] ጥያቄዎን አልተቀበለም።"),
        [NotificationTypes.OrderSettled] = new(
            "ጥያቄው ተጠናቋል",
            "[የ{qty} {crop} ]ጥያቄው እንደተጠናቀቀ ተመዝግቧል። እናመሰግናለን።"),
        [NotificationTypes.OrderCancelled] = new(
            "ጥያቄው ተሰርዟል",
            "[የ{qty} {crop} ]ጥያቄው ተሰርዟል።"),
        [NotificationTypes.RequestExpired] = new(
            "ጥያቄው ተዘግቷል",
            "በጊዜው መልስ ስላልተሰጠ ጥያቄው ተዘግቷል።[ ጥያቄ: {qty} {crop}።]"),
        [LiteClosedUnconfirmedKey] = new(
            "ጥያቄው ተዘግቷል",
            "በጊዜው እንደተጠናቀቀ ስላልተመዘገበ ጥያቄው ተዘግቷል።[ ጥያቄ: {qty} {crop}።]")
    };

    private static readonly Dictionary<string, Template> OmLite = new(StringComparer.Ordinal)
    {
        [NotificationTypes.OrderRequest] = new(
            "Gaaffii haaraa[: {crop} {qty}]",
            "Bitataan {buyer} gaaffii isiniif ergeera. Maaloo fudhadhaa ykn didaa."),
        [NotificationTypes.OrderConfirmed] = new(
            "Gaaffiin keessan fudhatameera",
            "Qonnaan bulaan {farmer} gaaffii keessan[ {crop} {qty}] fudhateera. Walitti kennuu qindeessuuf bilbilaa ykn ergaa ergaa."),
        [NotificationTypes.OrderRejected] = new(
            "Gaaffiin keessan didameera",
            "Qonnaan bulaan {farmer} gaaffii keessan[ {crop} {qty}] hin fudhanne."),
        [NotificationTypes.OrderSettled] = new(
            "Gaaffiin xumurameera",
            "Gaaffiin[ {crop} {qty}] akka xumurametti galmaa'eera. Galatoomaa."),
        [NotificationTypes.OrderCancelled] = new(
            "Gaaffiin haqameera",
            "Gaaffiin[ {crop} {qty}] haqameera."),
        [NotificationTypes.RequestExpired] = new(
            "Gaaffiin cufameera",
            "Yeroon deebii waan darbeef gaaffiin[ {crop} {qty}] cufameera."),
        [LiteClosedUnconfirmedKey] = new(
            "Gaaffiin cufameera",
            "Yeroo isaatti akka xumurametti waan hin galmoofneef gaaffiin[ {crop} {qty}] cufameera.")
    };
}
