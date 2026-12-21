using System.Globalization;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;

namespace WeredaConnect.Server.Services;

/// <summary>
/// The shares of a buyer's cancel fee (order-lifecycle.md 2.36.0), each in ETB with 2 decimals: what the farmer, the
/// trucker and the platform keep of the money the buyer paid. The rest goes back to the buyer.
/// </summary>
public sealed record CancelFeeShares(decimal Farmer, decimal Trucker, decimal Platform)
{
    public decimal Total => Farmer + Trucker + Platform;

    /// <summary>The map stored on the order's escrow (<see cref="LedgerEscrowFields.CancelFee"/>) with the refund arm.</summary>
    public Dictionary<string, object> ToMap() => new(StringComparer.Ordinal)
    {
        [LedgerFields.PayeeFarmer] = Farmer,
        [LedgerFields.PayeeTrucker] = Trucker,
        [PlatformKey] = Platform
    };

    private const string PlatformKey = "platform";

    /// <summary>The stored map, or null when the escrow carries none or one that cannot be read.</summary>
    public static CancelFeeShares? From(IReadOnlyDictionary<string, object> escrow)
    {
        if (!escrow.TryGetValue(LedgerEscrowFields.CancelFee, out var raw) || raw is not Dictionary<string, object> map)
        {
            return null;
        }

        return BuyerCancelFee.ReadDecimal(map, LedgerFields.PayeeFarmer) is { } farmer
               && BuyerCancelFee.ReadDecimal(map, LedgerFields.PayeeTrucker) is { } trucker
               && BuyerCancelFee.ReadDecimal(map, PlatformKey) is { } platform
            ? new CancelFeeShares(farmer, trucker, platform)
            : null;
    }
}

/// <summary>
/// The buyer's cancel fee (order-lifecycle.md 2.36.0), as pure rules. An order created while the fee is on carries its
/// own rate (<see cref="RateField"/>), and every later rule reads that stamp, so the terms never change under a buyer
/// and orders from before keep the old rules. The buyer who cancels after the farmer accepted loses the rate on each
/// leg: the crop share goes to the farmer, the transport share to the trucker who accepted, the commission share to
/// the platform. Nobody is charged before the farmer accepted or after the transport failed.
/// </summary>
public static class BuyerCancelFee
{
    /// <summary>Server-only order field: the fee rate the order was created under (0.01 is 1 %).</summary>
    public const string RateField = "cancelFeeRate";

    /// <summary>Server-only order field of a truck order: until when the buyer may cancel against the fee (ISO 8601, UTC).</summary>
    public const string CancelUntilField = "buyerCancelUntil";

    /// <summary>Server-only order field, stamped at funding: how many paid orders the buyer cancelled in 90 days.</summary>
    public const string RecentCancelsField = "buyerCancels90d";

    /// <summary>Client field of the cancel command: the fee in ETB the buyer saw and agreed to. Never stored.</summary>
    public const string AcceptedField = "cancelFeeAccepted";

    public const string TotalField = "cancelFeeTotal";
    public const string FarmerField = "cancelFeeFarmer";
    public const string TruckerField = "cancelFeeTrucker";
    public const string PlatformField = "cancelFeePlatform";

    /// <summary>The <c>cancelReason</c> of a buyer's own cancel, with or without a fee.</summary>
    public const string CancelReason = "buyer_cancelled";

    /// <summary>The <c>refundReason</c> stamped on the escrow of a buyer's own cancel.</summary>
    public const string RefundReason = "order_buyer_cancelled";

    /// <summary>First token of the refusal of a cancel that agreed to no fee, or to another one.</summary>
    public const string FeeChangedReason = "cancel_fee_changed";

    /// <summary>First token of the refusal of a truck order whose trip is close.</summary>
    public const string TripCloseReason = "trip_leaves_soon";

    /// <summary>First token of the refusal of a self-pickup order whose pickup was started.</summary>
    public const string PickupStartedReason = "pickup_started";

    /// <summary>How far back <see cref="RecentCancelsField"/> counts.</summary>
    public const int CountWindowDays = 90;

    /// <summary>
    /// A truck order can be cancelled against the fee until this long before the trip leaves, when the pickup check-ins
    /// open: from then on the crops may be loaded with the pickup scan waiting on a phone without network.
    /// </summary>
    public static TimeSpan TruckMargin => PickupJudgement.OpensBeforePickup;

    /// <summary>A rate above this is a configuration mistake: the fee stays off.</summary>
    internal const decimal MaxRate = 0.1m;

    /// <summary>The fee fields only the server writes (stripped from every client payload).</summary>
    public static readonly string[] ServerOnlyFields =
    {
        RateField, CancelUntilField, RecentCancelsField, TotalField, FarmerField, TruckerField, PlatformField
    };

    /// <summary>
    /// The rate new orders are created under: env <c>BUYER_CANCEL_FEE_RATE</c>, read once per process. Null (no fee)
    /// when it is unset, not a number, 0 or less, or above <see cref="MaxRate"/>.
    /// </summary>
    public static decimal? ConfiguredRate { get; } = ParseRate(Environment.GetEnvironmentVariable("BUYER_CANCEL_FEE_RATE"));

    internal static decimal? ParseRate(string? raw)
        => decimal.TryParse(raw, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var rate)
           && rate is > 0m and <= MaxRate
            ? rate
            : null;

    /// <summary>The order was created under the fee.</summary>
    public static bool AppliesTo(IReadOnlyDictionary<string, object> order) => RateOf(order) != null;

    private static decimal? RateOf(IReadOnlyDictionary<string, object> order)
        => ReadDecimal(order, RateField) is { } rate and > 0m and <= MaxRate ? rate : null;

    /// <summary>
    /// What the buyer loses by cancelling the order as it is now; null when the order has no fee: it was created
    /// before the fee, the farmer has not accepted, or its transport failed.
    /// </summary>
    public static CancelFeeShares? SharesOf(IReadOnlyDictionary<string, object> order)
    {
        // An accepted order is one the farmer accepted, also where the answer was not stamped (the commitments switched
        // off meanwhile).
        var status = order.GetValueOrDefault("status")?.ToString();
        var farmerAccepted = status == "accepted"
                             || (status == "funded" && OrderCommitment.FarmerResponseOf(order) == OrderCommitment.Response.Accepted);
        if (!farmerAccepted || RateOf(order) is not { } rate)
        {
            return null;
        }

        var truckerAccepted = OrderCommitment.HasTrip(order)
                              && OrderCommitment.TruckerResponseOf(order) == OrderCommitment.Response.Accepted;
        return new CancelFeeShares(
            Share(order, "cropCost", rate),
            truckerAccepted ? Share(order, "transportCost", rate) : 0m,
            Share(order, "commissionAmount", rate));
    }

    private static decimal Share(IReadOnlyDictionary<string, object> order, string field, decimal rate)
        => EscrowLedgerBook.Round((ReadDecimal(order, field) ?? 0m) * rate);

    /// <summary>The order fields of a cancel with <paramref name="shares"/>.</summary>
    public static Dictionary<string, object> OrderFields(CancelFeeShares shares) => new(StringComparer.Ordinal)
    {
        [TotalField] = shares.Total,
        [FarmerField] = shares.Farmer,
        [TruckerField] = shares.Trucker,
        [PlatformField] = shares.Platform
    };

    /// <summary>The buyer ended the paid <paramref name="order"/>: cancelled it, or never came to collect it.</summary>
    public static bool IsBuyerCancel(IReadOnlyDictionary<string, object> order)
        => order.GetValueOrDefault("status")?.ToString() == "cancelled"
           && order.GetValueOrDefault("cancelReason")?.ToString() is CancelReason or PickupJudgement.BuyerNoShowReason;

    internal static decimal? ReadDecimal(IReadOnlyDictionary<string, object> item, string key)
        => item.TryGetValue(key, out var value) && value != null
           && decimal.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), NumberStyles.Number,
               CultureInfo.InvariantCulture, out var parsed)
            ? parsed
            : null;
}
